"""CA-2 Stage C: Certified Spectral Bounds, Calibrated Gaussian Uncertainty & Shared-Ancestry Covariances."""
from __future__ import annotations

import os
import sys

for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ.setdefault(_env_k, "1")
sys.dont_write_bytecode = True

import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02_common import (
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    RCOND_FIXED,
    ResourceLedgerMonitor,
    chi2_ppf,
    make_pcg64,
    quantile_summary,
    sample_noise_prefix,
    sample_support_Q,
    sample_target_factors,
    svd_solve_right,
    wilson_ci,
    write_json_checked,
)
from stage_b_continuous import generate_chain_episode


def compute_stage_certificate(
    D_hat: np.ndarray,
    Y_red: np.ndarray,
    B_hat: Optional[np.ndarray],
    eta_support: float,
    eta_audits: List[float],
    eps_prev: Optional[float],
    support_full_rank: bool = True,
) -> Tuple[Optional[float], Dict[str, Any]]:
    """Implements CA-2 exact certified spectral bound:
    (Bhat - B) D = E - R - Bhat (Dhat - D),
    epsilon_i = (eta_total + r + ||Bhat||2 * eps_prev) / (smin(Dhat) - eps_prev) when eps_prev < smin(Dhat).
    """
    if not support_full_rank or B_hat is None or eps_prev is None or not np.all(np.isfinite(B_hat)):
        return None, {"issued": False, "reason": "missing_parent_or_rank_or_fit"}
    eta_total = math.sqrt(float(eta_support) ** 2 + sum(float(e) ** 2 for e in eta_audits))
    r = float(np.linalg.norm(Y_red - B_hat @ D_hat, ord=2))
    s = float(np.linalg.svd(D_hat, compute_uv=False)[-1])
    if not math.isfinite(s) or float(eps_prev) >= s or s <= 1e-15:
        return None, {"issued": False, "reason": "eps_prev_ge_smin_Dhat", "s": s, "eps_prev": float(eps_prev)}
    b_norm2 = float(np.linalg.norm(B_hat, ord=2))
    eps_i = (eta_total + r + b_norm2 * float(eps_prev)) / (s - float(eps_prev))
    if not math.isfinite(eps_i):
        return None, {"issued": False, "reason": "nonfinite_cert"}
    return float(eps_i), {
        "issued": True,
        "eta_total": eta_total,
        "r": r,
        "smin_Dhat": s,
        "b_norm2": b_norm2,
        "eps_prev": float(eps_prev),
        "epsilon_i": float(eps_i),
    }


def propagate_composite_cert(
    M_hat_i: Optional[np.ndarray],
    eps_M_i: Optional[float],
    P_hat_prev: Optional[np.ndarray],
    eps_P_prev: Optional[float],
) -> Optional[float]:
    """Sound public spectral bound for P_hat_i = M_hat_i @ P_hat_prev approximating P_i = M_i @ P_prev."""
    if M_hat_i is None or eps_M_i is None or P_hat_prev is None or eps_P_prev is None:
        return None
    m2 = float(np.linalg.norm(M_hat_i, ord=2))
    p2 = float(np.linalg.norm(P_hat_prev, ord=2))
    # ||Mhat Phat_prev - M P_prev||_2 <= ||Mhat||_2 eps_P_prev + eps_M_i (||Phat_prev||_2 + eps_P_prev)
    return float(m2 * float(eps_P_prev) + float(eps_M_i) * (p2 + float(eps_P_prev)))


def _run_parametric_resampling_u0_u1(
    Xs: List[np.ndarray],
    P_obs_hats: List[np.ndarray],
    M_hats: List[np.ndarray],
    P_hats: List[np.ndarray],
    sigma: float,
    rng: np.random.Generator,
    n_draws: int = 128,
) -> Dict[str, Any]:
    """Batched 128-draw parametric resampling U0 (conditional fixed H) vs U1 (propagated joint ancestors)."""
    K = len(Xs)
    d = Xs[0].shape[0]
    n = Xs[0].shape[1]
    if sigma <= 0.0 or any(m is None for m in M_hats):
        return {"available": False}

    # Cov of each row of E_i X_i^+ is sigma^2 (X_i X_i^T)^-1
    XXt_invs = [np.linalg.inv(X @ X.T) for X in Xs]
    Ls = [np.linalg.cholesky(cov * (sigma * sigma)) for cov in XXt_invs]  # (d, d)

    # Sample independent G_draw for each stage: shape (K, n_draws, d, d)
    # Row covariance L @ L^T -> sample Z ~ N(0, 1) (n_draws, d, d), delta_P = Z @ L^T
    Z_all = rng.standard_normal((K, n_draws, d, d))
    dP_draws = np.einsum("kndj,kj -> kndj", np.zeros((1,)), np.zeros((1,))) if False else [
        Z_all[i] @ Ls[i].T for i in range(K)
    ]

    # Precompute pinvs for U0 (conditional fixed H_prev)
    P_prev_X = [Xs[0]] + [P_hats[i - 1] @ Xs[i] for i in range(1, K)]
    # In U0, P_obs_i^* = P_obs_hat_i + dP_i, fit M_i^* = P_obs_i^* X_i (P_hats[i-1] X_i)^+ -> wait: P_obs_hat_i @ X_i = Y_i (since n >= d), so M_i^* = (P_obs_hat_i + dP_i) X_i (P_prev_X_i)^+!
    # Wait: (Y_i + E_draw_i) X_i^+ X_i = P_obs_hat_i + dP_i on span(X_i^T); since X_i is full row rank,
    # Wait: ||E_draw_i X_i^+|| is the row noise; more precisely sample actual noise Y_i^* = P_obs_hat_i @ X_i + E^* OR draw dP_i directly!
    # Notice protocol: "sample all ancestor measurement P_i + G sigma with covariance row sigma^2 (XX^T)^-1, 128 draws per episode, recursive SVD".
    # Under P_i^* = P_obs_hat_i + dP_i:
    # For U0 (conditional fixed H_{i-1} = P_hats[i-1]): M_i^* = P_i^* @ inv(P_hats[i-1]) (since P_i^* approximates M_i P_{i-1}!)
    # Check: when X_i is square or full rank, Y_i (P_{i-1} X_i)^+ = (Y_i X_i^+) P_{i-1}^{-1} when P_{i-1} is invertible!!
    # Let's check: wait - for general n > d, Y_i X_i^+ projects orthogonal residuals in R^n onto C(X_i^T), whereas Y_i (P_{i-1} X_i)^+ ALSO projects onto C(X_i^T P_{i-1}^T) = P_{i-1} C(X_i^T) ONLY up to metric! Actually for any nonsingular square H, (H X)^+ = X^+ H^{-1}! Let's verify: (X^+ H^{-1})(H X) = X^+ X = I, and C((H X)^T) = H C(X^T)Wait: C((H X)^T) is row space in R^n, identical to C(X^T)!! Because rowspace(H X) == rowspace(X) whenever H is invertible d x d!!
    # Therefore (H X)^+ = X^+ H^{-1} IDENTICALLY for ALL n >= d when H is invertible!!
    # That means Y_i (H X_i)^+ = (Y_i X_i^+) H^{-1} = P_obs_i @ H^{-1} IDENTICALLY!! What a clean exact identity!
    H_invs = [np.eye(d)] + [np.linalg.inv(P_hats[i - 1]) for i in range(1, K)]

    u0_q95 = []
    u1_q95 = []
    u0_marginal_intervals = []
    u1_marginal_intervals = []
    # Propagate U1 recursively across stages 0..K-1 with explicit alive mask (avoids NaN SVD crashes)
    P_star_prev = np.broadcast_to(P_hats[0], (n_draws, d, d)).copy()
    u1_alive = np.ones(n_draws, dtype=bool)
    for i in range(K):
        P_obs_star = P_obs_hats[i][None, :, :] + dP_draws[i]  # (n_draws, d, d)
        # U0 conditional: H_{i-1} held fixed at P_hats[i-1] (H_0 = I)
        M_star_u0 = P_obs_star @ H_invs[i][None, :, :]
        diff_u0 = M_star_u0 - M_hats[i][None, :, :]
        norms_u0 = np.linalg.norm(diff_u0, ord=2, axis=(1, 2))
        u0_q95.append(float(np.quantile(norms_u0, 0.95)))
        # Predeclared marginal entry (0, 0) & (d-1, d-1) 95% interval
        u0_marginal_intervals.append({
            "00": [float(np.quantile(M_star_u0[:, 0, 0], 0.025)), float(np.quantile(M_star_u0[:, 0, 0], 0.975))],
            "dd": [float(np.quantile(M_star_u0[:, d - 1, d - 1], 0.025)), float(np.quantile(M_star_u0[:, d - 1, d - 1], 0.975))],
        })

        # U1 propagated: solve M_star_u1 = P_obs_star @ inv(P_star_prev)
        if i == 0:
            M_star_u1 = M_star_u0.copy()
            P_star_prev = M_star_u1.copy()
            u1_q95.append(u0_q95[-1])
            u1_marginal_intervals.append(dict(u0_marginal_intervals[-1]))
        else:
            if not np.any(u1_alive):
                u1_q95.append(None)
                u1_marginal_intervals.append(None)
                continue
            svals = np.linalg.svd(P_star_prev[u1_alive], compute_uv=False)
            local_valid = svals[:, -1] > RCOND_FIXED * svals[:, 0]
            alive_idx = np.flatnonzero(u1_alive)
            valid_idx = alive_idx[local_valid]
            u1_alive_next = np.zeros(n_draws, dtype=bool)
            u1_alive_next[valid_idx] = True
            u1_alive = u1_alive_next
            if not np.any(u1_alive):
                u1_q95.append(None)
                u1_marginal_intervals.append(None)
                continue
            M_sub = np.linalg.solve(
                np.transpose(P_star_prev[u1_alive], (0, 2, 1)),
                np.transpose(P_obs_star[u1_alive], (0, 2, 1)),
            ).transpose(0, 2, 1)
            norms_u1 = np.linalg.norm(M_sub - M_hats[i][None, :, :], ord=2, axis=(1, 2))
            u1_q95.append(float(np.quantile(norms_u1, 0.95)))
            u1_marginal_intervals.append({
                "00": [float(np.quantile(M_sub[:, 0, 0], 0.025)), float(np.quantile(M_sub[:, 0, 0], 0.975))],
                "dd": [float(np.quantile(M_sub[:, d - 1, d - 1], 0.025)), float(np.quantile(M_sub[:, d - 1, d - 1], 0.975))],
                "valid_frac": float(np.mean(u1_alive)),
            })
            P_star_prev[u1_alive] = M_sub @ P_star_prev[u1_alive]

    return {
        "available": True,
        "u0_q95_by_stage": u0_q95,
        "u1_q95_by_stage": u1_q95,
        "u0_marginal_intervals": u0_marginal_intervals,
        "u1_marginal_intervals": u1_marginal_intervals,
    }


def _run_c_cell(
    cell_id: str,
    kappa: float,
    sigma: float,
    d: int = 4,
    K: int = 4,
    n: int = 8,
    kx: float = 1.0,
    run_resampling: bool = True,
    misspec_mode: Optional[str] = None,
) -> Dict[str, Any]:
    alpha_j = 0.05 / float(4 + 3 * d)
    q_supp = chi2_ppf(1.0 - alpha_j, d * n)

    chain_issued_all = 0
    chain_valid_all = 0
    chain_conditional_viol = 0
    stage_issued = [0] * K
    stage_valid = [0] * K
    stage_viol = [0] * K
    stage_eps_vals: List[List[float]] = [[] for _ in range(K)]
    stage_true_err: List[List[float]] = [[] for _ in range(K)]
    u0_cov_hits = 0
    u1_cov_hits = 0
    u0_marg_hits = 0
    u1_marg_hits = 0
    u1_avail_cnt = 0

    for fam in FAMILIES:
        fseed = EVAL_FAMILY_SEEDS[fam]
        for ep_idx in range(24):
            ep = generate_chain_episode("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
            Ms, Ps, Xs, Ys = ep["Ms"], ep["Ps"], ep["Xs"], ep["Ys"]

            # Optional misspecification overrides (C7)
            if misspec_mode == "rank1_bias":
                rng_u = make_pcg64("EVAL", fam, fseed, ep_idx, "misspec_bias", f"bias_{d}")
                u_b = rng_u.standard_normal(d); u_b /= np.linalg.norm(u_b)
                v_b = rng_u.standard_normal(d); v_b /= np.linalg.norm(v_b)
                Ys = [Ps[i] @ Xs[i] + sample_noise_prefix("EVAL", fam, fseed, ep_idx, i, d, n, sigma) + 0.01 * np.outer(u_b, v_b) @ Xs[i] for i in range(K)]
            elif misspec_mode == "shared_source":
                G_comm = sample_noise_prefix("EVAL", fam, fseed, ep_idx, 99, d, n, 0.001)
                Ys = [Ps[i] @ Xs[i] + sample_noise_prefix("EVAL", fam, fseed, ep_idx, i, d, n, 0.001) + G_comm for i in range(K)]

            # Fit chain and compute stage certificates
            P_obs_hats: List[np.ndarray] = []
            M_hats: List[Optional[np.ndarray]] = []
            P_hats: List[Optional[np.ndarray]] = []
            eps_Ms: List[Optional[float]] = []
            eps_Ps: List[Optional[float]] = []

            # Stage 0
            P0_obs, ok0, _ = svd_solve_right(Xs[0], Ys[0])
            smin_X0 = float(np.linalg.svd(Xs[0], compute_uv=False)[-1])
            eta0 = float(sigma) * math.sqrt(q_supp) / smin_X0 if (sigma > 0.0 and smin_X0 > 0.0) else 0.0
            if ok0 and P0_obs is not None:
                P_obs_hats.append(P0_obs)
                M_hats.append(P0_obs)
                P_hats.append(P0_obs)
                eps_Ms.append(eta0)
                eps_Ps.append(eta0)
            else:
                P_obs_hats.append(np.zeros((d, d)))
                M_hats.append(None)
                P_hats.append(None)
                eps_Ms.append(None)
                eps_Ps.append(None)

            for i in range(1, K):
                P_obs_i, ok_obs_i, _ = svd_solve_right(Xs[i], Ys[i])
                P_obs_hats.append(P_obs_i if ok_obs_i and P_obs_i is not None else np.zeros((d, d)))
                smin_Xi = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
                eta_i = float(sigma) * math.sqrt(q_supp) / smin_Xi if (sigma > 0.0 and smin_Xi > 0.0) else 0.0
                P_prev = P_hats[i - 1]
                eps_P_prev = eps_Ps[i - 1]
                if P_prev is not None and ok_obs_i and P_obs_i is not None:
                    M_hat_i, ok_i, _ = svd_solve_right(P_prev @ Xs[i], Ys[i])
                    eps_M_i, _ = compute_stage_certificate(
                        P_prev, P_obs_i, M_hat_i if ok_i else None, eta_i, [], eps_P_prev, support_full_rank=True
                    )
                    P_hat_i = (M_hat_i @ P_prev) if (ok_i and M_hat_i is not None) else None
                    eps_P_i = propagate_composite_cert(M_hat_i, eps_M_i, P_prev, eps_P_prev)
                else:
                    M_hat_i, P_hat_i, eps_M_i, eps_P_i = None, None, None, None
                M_hats.append(M_hat_i)
                P_hats.append(P_hat_i)
                eps_Ms.append(eps_M_i)
                eps_Ps.append(eps_P_i)

            all_issued_ep = True
            all_valid_ep = True
            for i in range(K):
                true_err_i = float(np.linalg.norm(M_hats[i] - Ms[i], ord=2)) if M_hats[i] is not None else float("inf")
                stage_true_err[i].append(true_err_i)
                if eps_Ms[i] is not None:
                    stage_issued[i] += 1
                    stage_eps_vals[i].append(eps_Ms[i])
                    if true_err_i <= eps_Ms[i] + 1e-12:
                        stage_valid[i] += 1
                    else:
                        stage_viol[i] += 1
                        all_valid_ep = False
                else:
                    all_issued_ep = False
                    all_valid_ep = False
            if all_issued_ep:
                chain_issued_all += 1
                if all_valid_ep:
                    chain_valid_all += 1
                else:
                    chain_conditional_viol += 1

            # U0 vs U1 resampling (only on non-misspecified calibrated cells)
            if run_resampling and all(m is not None for m in M_hats):
                rng_res = make_pcg64("EVAL", fam, fseed, ep_idx, "stage_c_resamp", f"k{int(kappa)}_s{sigma}")
                res_u = _run_parametric_resampling_u0_u1(Xs, P_obs_hats, M_hats, P_hats, sigma, rng_res, n_draws=128)
                if res_u["available"]:
                    u1_avail_cnt += 1
                    # Check joint all-stage empirical 95% coverage and marginal (0,0) of last stage
                    ok_u0 = all(
                        float(np.linalg.norm(M_hats[i] - Ms[i], ord=2)) <= res_u["u0_q95_by_stage"][i]
                        for i in range(K)
                    )
                    if ok_u0:
                        u0_cov_hits += 1
                    if all(q is not None for q in res_u["u1_q95_by_stage"]):
                        ok_u1 = all(
                            float(np.linalg.norm(M_hats[i] - Ms[i], ord=2)) <= res_u["u1_q95_by_stage"][i]
                            for i in range(K)
                        )
                        if ok_u1:
                            u1_cov_hits += 1
                    iv0 = res_u["u0_marginal_intervals"][-1]["00"]
                    if iv0[0] <= Ms[-1][0, 0] <= iv0[1]:
                        u0_marg_hits += 1
                    if res_u["u1_marginal_intervals"][-1] is not None:
                        iv1 = res_u["u1_marginal_intervals"][-1]["00"]
                        if iv1[0] <= Ms[-1][0, 0] <= iv1[1]:
                            u1_marg_hits += 1

    uncond_rate, uncond_lo, uncond_hi = wilson_ci(chain_valid_all, 120)
    cond_valid_rate, _, _ = wilson_ci(chain_valid_all, max(chain_issued_all, 1))
    return {
        "cell_id": cell_id,
        "kappa": kappa,
        "sigma": sigma,
        "misspec_mode": misspec_mode,
        "n_episodes": 120,
        "chain_issued_count": chain_issued_all,
        "chain_issued_fraction": float(chain_issued_all) / 120.0,
        "chain_unconditional_valid_count": chain_valid_all,
        "chain_unconditional_valid_fraction": uncond_rate,
        "chain_unconditional_wilson95": [uncond_lo, uncond_hi],
        "chain_conditional_valid_given_issued": cond_valid_rate if chain_issued_all > 0 else None,
        "chain_conditional_violations": chain_conditional_viol,
        "per_stage_issued": stage_issued,
        "per_stage_valid": stage_valid,
        "per_stage_violations": stage_viol,
        "per_stage_eps_median": [quantile_summary(stage_eps_vals[i])["median"] for i in range(K)],
        "per_stage_true_err_median": [quantile_summary(stage_true_err[i])["median"] for i in range(K)],
        "resampling_u0_u1": {
            "episodes_evaluated": u1_avail_cnt,
            "u0_all_stage_q95_empirical_cov": float(u0_cov_hits) / float(max(u1_avail_cnt, 1)) if run_resampling else None,
            "u1_all_stage_q95_empirical_cov": float(u1_cov_hits) / float(max(u1_avail_cnt, 1)) if run_resampling else None,
            "u0_last_stage_00_marginal95_cov": float(u0_marg_hits) / float(max(u1_avail_cnt, 1)) if run_resampling else None,
            "u1_last_stage_00_marginal95_cov": float(u1_marg_hits) / float(max(u1_avail_cnt, 1)) if run_resampling else None,
        },
    }


def _run_c3_deterministic_lane() -> Dict[str, Any]:
    """Deterministic bounded perturbation lane (exact zero violations tol 1e-9)."""
    d = 4
    rows = []
    violations = 0
    for idx, kappa in enumerate((1.0, 10.0, 30.0, 100.0)):
        rng = make_pcg64("DET", "F1", 0, idx, "c3_det", f"k_{kappa}")
        Ms, Ps = sample_target_factors("DET", "F1", 0, idx, d, 2, kappa)
        X0 = np.hstack([np.eye(d), np.eye(d)])
        X1 = np.hstack([np.eye(d), np.eye(d)])
        # Deterministic norm-bounded noise matrices E0, E1 with exact ||E X^+||_2 = 0.001
        G0 = rng.standard_normal((d, 2 * d))
        G0 = G0 / np.linalg.norm(G0 @ np.linalg.pinv(X0), ord=2) * 0.001
        G1 = rng.standard_normal((d, 2 * d))
        G1 = G1 / np.linalg.norm(G1 @ np.linalg.pinv(X1), ord=2) * 0.001
        Y0 = Ps[0] @ X0 + G0
        Y1 = Ps[1] @ X1 + G1
        H0, _, _ = svd_solve_right(X0, Y0)
        P1_obs, _, _ = svd_solve_right(X1, Y1)
        M1_hat, ok1, _ = svd_solve_right(H0 @ X1, Y1)
        eps0 = float(np.linalg.norm(G0 @ np.linalg.pinv(X0), ord=2))
        eta1 = float(np.linalg.norm(G1 @ np.linalg.pinv(X1), ord=2))
        eps1, info = compute_stage_certificate(H0, P1_obs, M1_hat if ok1 else None, eta1, [], eps0, True)
        err1 = float(np.linalg.norm(M1_hat - Ms[1], ord=2)) if (ok1 and M1_hat is not None) else None
        ok_bound = (eps1 is not None and err1 is not None and err1 <= eps1 + 1e-9)
        if not ok_bound and eps1 is not None:
            violations += 1
        rows.append({"kappa": kappa, "eps1": eps1, "true_err1": err1, "ok": ok_bound or (eps1 is None)})
    return {"violations": violations, "rows": rows, "pass": (violations == 0)}


def _run_c5_shared_ancestry() -> Dict[str, Any]:
    """C5: 4 descendants sharing common noisy M0 draw vs independent redraw branch (500 Monte Carlo eps)."""
    d = 4
    n_mc = 500
    sigma = 0.001
    Ms, _ = sample_target_factors("EVAL", "F1", EVAL_FAMILY_SEEDS["F1"], 0, d, 5, kappa=30.0)
    M0 = Ms[0]
    B_list = Ms[1:5]
    rng = make_pcg64("EVAL", "F1", 87101, 0, "c5_ancestry", "mc")
    errs_shared = np.empty((n_mc, 4), dtype=np.float64)
    errs_indep = np.empty((n_mc, 4), dtype=np.float64)
    for t in range(n_mc):
        D_shared = sigma * rng.standard_normal((d, d))
        H0_shared = M0 + D_shared
        for m in range(4):
            E_m = sigma * rng.standard_normal((d, d))
            Bm_s = (B_list[m] @ M0 + E_m) @ np.linalg.inv(H0_shared)
            errs_shared[t, m] = float((Bm_s - B_list[m])[d - 1, d - 1])
            D_m = sigma * rng.standard_normal((d, d))
            H0_m = M0 + D_m
            Bm_i = (B_list[m] @ M0 + E_m) @ np.linalg.inv(H0_m)
            errs_indep[t, m] = float((Bm_i - B_list[m])[d - 1, d - 1])
    corr_shared = float(np.corrcoef(errs_shared[:, 0], errs_shared[:, 1])[0, 1])
    corr_indep = float(np.corrcoef(errs_indep[:, 0], errs_indep[:, 1])[0, 1])
    var_avg_shared = float(np.var(np.mean(errs_shared, axis=1)))
    var_avg_indep = float(np.var(np.mean(errs_indep, axis=1)))
    return {
        "n_mc": n_mc,
        "kappa": 30.0,
        "sigma": sigma,
        "shared_pairwise_corr_coord_dd": corr_shared,
        "indep_pairwise_corr_coord_dd": corr_indep,
        "var_mean4_shared": var_avg_shared,
        "var_mean4_indep": var_avg_indep,
        "shared_over_indep_mean_var_ratio": var_avg_shared / max(var_avg_indep, 1e-18),
    }


def run_stage_c(root_dir: pathlib.Path, monitor: Optional[ResourceLedgerMonitor] = None) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    c3_det = _run_c3_deterministic_lane()
    c5_anc = _run_c5_shared_ancestry()

    cells: Dict[str, Any] = {}
    for kappa in (1.0, 10.0, 30.0, 100.0):
        cid = f"C_k{int(kappa)}_s0.001"
        cells[cid] = _run_c_cell(cid, kappa=kappa, sigma=0.001, run_resampling=True)
    cells["C_k30_s0.01"] = _run_c_cell("C_k30_s0.01", kappa=30.0, sigma=0.01, run_resampling=True)
    cells["C_stress_rank1_bias"] = _run_c_cell("C_stress_rank1_bias", kappa=30.0, sigma=0.001, run_resampling=False, misspec_mode="rank1_bias")
    cells["C_stress_shared_source"] = _run_c_cell("C_stress_shared_source", kappa=30.0, sigma=0.001, run_resampling=False, misspec_mode="shared_source")

    # Pooled calibrated primary strata (the 5 nominal Gaussian cells = 600 chains)
    cal_keys = ["C_k1_s0.001", "C_k10_s0.001", "C_k30_s0.001", "C_k100_s0.001", "C_k30_s0.01"]
    tot_eps = 120 * len(cal_keys)
    tot_issued = sum(cells[k]["chain_issued_count"] for k in cal_keys)
    tot_valid = sum(cells[k]["chain_unconditional_valid_count"] for k in cal_keys)
    tot_cond_viol = sum(cells[k]["chain_conditional_violations"] for k in cal_keys)
    uncond_p, uncond_lo, uncond_hi = wilson_ci(tot_valid, tot_eps)
    cond_p, cond_lo, cond_hi = wilson_ci(tot_valid, max(tot_issued, 1))

    # C8 Uncertainty metadata bytes comparison (exact payload representation sizes for d=4)
    from ca02_common import canonical_json_bytes
    d4 = 4
    bytes_full = len(canonical_json_bytes({"cov_full_d4": np.zeros((d4, d4, d4, d4)).tolist()}))
    bytes_diag = len(canonical_json_bytes({"cov_diag_d2": np.zeros((d4, d4)).tolist()}))
    bytes_scalar = len(canonical_json_bytes({"eps_spectral": 0.0123456789}))

    cert_out = {
        "stage": "C",
        "c3_deterministic_lane": c3_det,
        "pooled_calibrated_gaussian_600": {
            "total_episodes": tot_eps,
            "issued_count": tot_issued,
            "issued_fraction": float(tot_issued) / float(tot_eps),
            "unconditional_valid_count": tot_valid,
            "unconditional_valid_fraction": uncond_p,
            "unconditional_wilson95": [uncond_lo, uncond_hi],
            "conditional_valid_given_issued": cond_p,
            "conditional_wilson95": [cond_lo, cond_hi],
            "conditional_violations": tot_cond_viol,
            "meets_calibration_claim_criteria": bool(
                (float(tot_issued) / float(tot_eps) >= 0.5) and (uncond_lo >= 0.90)
            ),
        },
        "cells": cells,
        "c8_uncertainty_bytes_d4": {
            "full_tensor_d4_bytes": bytes_full,
            "diag_d2_bytes": bytes_diag,
            "scalar_eps_bytes": bytes_scalar,
        },
    }
    write_json_checked(root_dir / "CERTIFIED-SPECTRAL-BOUNDS.json", cert_out)
    write_json_checked(root_dir / "UNCERTAINTY-COVERAGE-TABLES.json", {"cells": cells, "pooled": cert_out["pooled_calibrated_gaussian_600"]})
    write_json_checked(root_dir / "SHARED-ANCESTRY-CORRELATIONS.json", c5_anc)

    md_lines = [
        "# Uncertainty Calibration & Coverage Atlas (Stage C)",
        "",
        f"- **C3 Deterministic Lane Violations:** `{c3_det['violations']}` (`pass={c3_det['pass']}`).",
        f"- **Pooled Calibrated Gaussian (`600` chains):** Issued `{tot_issued}/{tot_eps}` (`{100*tot_issued/tot_eps:.1f}%`), Simultaneous Unconditional Valid `{tot_valid}/{tot_eps}` (`{100*uncond_p:.2f}%`, Wilson95 `[{100*uncond_lo:.2f}%, {100*uncond_hi:.2f}%]`), Conditional Violations given issued: `{tot_cond_viol}`.",
        f"- **Calibration Claim Check (`issued >= 0.50` & `uncond_lower_Wilson95 >= 0.90`):** `{cert_out['pooled_calibrated_gaussian_600']['meets_calibration_claim_criteria']}`.",
        "",
        "| Cell | Issued% | Uncond Valid% [Wilson95] | Cond Viol | U0 Joint95 | U1 Joint95 |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for k, cv in cells.items():
        lo, hi = cv["chain_unconditional_wilson95"]
        u0 = cv["resampling_u0_u1"]["u0_all_stage_q95_empirical_cov"]
        u1 = cv["resampling_u0_u1"]["u1_all_stage_q95_empirical_cov"]
        u0_s = f"{100*u0:.1f}%" if u0 is not None else "-"
        u1_s = f"{100*u1:.1f}%" if u1 is not None else "-"
        md_lines.append(
            f"| `{k}` | `{100*cv['chain_issued_fraction']:.1f}%` | `{100*cv['chain_unconditional_valid_fraction']:.1f}% [{100*lo:.1f}%,{100*hi:.1f}%]` | `{cv['chain_conditional_violations']}` | `{u0_s}` | `{u1_s}` |"
        )
    md_lines.extend([
        "",
        "## C5 · Shared vs Independent Ancestry (`500` trials, `kappa=30, sigma=0.001`)",
        "",
        f"- Shared ancestor pairwise error correlation `(d-1, d-1)`: `{c5_anc['shared_pairwise_corr_coord_dd']:.4f}` vs Independent redraw: `{c5_anc['indep_pairwise_corr_coord_dd']:.4f}`.",
        f"- Variance of 4-descendant mean: `{c5_anc['shared_over_indep_mean_var_ratio']:.3f}x` higher under shared ancestry.",
        "",
    ])
    (root_dir / "UNCERTAINTY-CALIBRATION-ATLAS.md").write_text("\n".join(md_lines), encoding="utf-8")

    wall_s = time.perf_counter() - t0_w
    cpu_s = time.process_time() - t0_c
    if monitor is not None:
        monitor.record_stage("stage_c", wall_s, cpu_s, {"pooled_valid_frac": uncond_p})
    return cert_out
