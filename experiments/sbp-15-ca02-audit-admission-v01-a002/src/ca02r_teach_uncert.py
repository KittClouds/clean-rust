"""CA-2R Stage R3: Corrected Donor Execution Contingency, Topology-Specific Uncertainty,
Deterministic Bounds, U0/U1 128-Draw Resampling & Misspecification Controls.
"""
from __future__ import annotations

import os
import sys

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
for _env_k in (
    "OMP_NUM_THREADS",
    "OPENBLAS_NUM_THREADS",
    "MKL_NUM_THREADS",
    "NUMEXPR_NUM_THREADS",
    "VECLIB_MAXIMUM_THREADS",
):
    os.environ[_env_k] = "1"
sys.dont_write_bytecode = True

import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02r_common import (
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    RCOND_FIXED,
    TOPOLOGY_ADJACENT,
    TOPOLOGY_CUMULATIVE,
    ResourceLedgerMonitor,
    append_exposure_event,
    chi2_ppf,
    eval_map_metrics,
    make_pcg64,
    quantile_summary,
    sample_factors_M,
    sample_noise_prefix,
    svd_solve_right,
    wilson_ci,
    write_json_checked,
    write_jsonl,
)
from ca02r_topology import generate_paired_world


def compute_adj_certificate(
    D_hat: np.ndarray,
    Y_red: np.ndarray,
    H_hat: Optional[np.ndarray],
    eta_support: float,
    eta_audits: List[float],
    eps_prev: Optional[float],
    support_full_rank: bool = True,
) -> Tuple[Optional[float], Dict[str, Any]]:
    """Conservative spectral radius certificate attached to standalone factor H_hat."""
    if not support_full_rank or H_hat is None or eps_prev is None or not np.all(np.isfinite(H_hat)):
        return None, {"issued": False, "reason": "missing_parent_or_rank"}
    eta_tot = math.sqrt(float(eta_support) ** 2 + sum(float(e) ** 2 for e in eta_audits))
    r = float(np.linalg.norm(Y_red - H_hat @ D_hat, ord=2))
    s = float(np.linalg.svd(D_hat, compute_uv=False)[-1])
    if not math.isfinite(s) or float(eps_prev) >= s or s <= 1e-15:
        return None, {"issued": False, "reason": "eps_prev_ge_smin", "s": s, "eps_prev": float(eps_prev)}
    h_norm2 = float(np.linalg.norm(H_hat, ord=2))
    eps_i = (eta_tot + r + h_norm2 * float(eps_prev)) / (s - float(eps_prev))
    if not math.isfinite(eps_i):
        return None, {"issued": False, "reason": "nonfinite_eps"}
    return float(eps_i), {"issued": True, "epsilon_i": float(eps_i), "s": s, "r": r, "eta_tot": eta_tot}


def _run_u0_u1_resampling(
    Xs: List[np.ndarray],
    Q_hats: List[np.ndarray],
    H_hats: List[np.ndarray],
    sigma: float,
    topology: str,
    rng: np.random.Generator,
    n_draws: int = 128,
) -> Dict[str, Any]:
    """U0 (fixed bridge) vs U1 (joint propagated) with NO survival filtering."""
    K = len(Xs)
    d = Xs[0].shape[0]
    if sigma <= 0.0 or any(h is None or q is None for h, q in zip(H_hats, Q_hats)):
        return {"available": False}
    Ls = [np.linalg.cholesky(np.linalg.inv(X @ X.T) * (sigma * sigma)) for X in Xs]
    Z_all = rng.standard_normal((K, n_draws, d, d))
    dQ_draws = [Z_all[i] @ Ls[i].T for i in range(K)]

    # Bridge inversions for U0 fixed conditional
    if topology == TOPOLOGY_ADJACENT:
        B_invs_u0 = [np.eye(d)] + [np.linalg.inv(H_hats[i - 1]) for i in range(1, K)]
    else:
        C_hats = [H_hats[0].copy()]
        for i in range(1, K):
            C_hats.append(H_hats[i] @ C_hats[-1])
        B_invs_u0 = [np.eye(d)] + [np.linalg.inv(C_hats[i - 1]) for i in range(1, K)]

    u0_q95, u1_q95 = [], []
    u0_marg, u1_marg = [], []
    u1_any_nonfinite_stage = [False] * K
    Q_prev_draws = np.broadcast_to(Q_hats[0], (n_draws, d, d)).copy()
    H_prev_draws = Q_prev_draws.copy()
    u1_alive = True

    for i in range(K):
        Q_star = Q_hats[i][None, :, :] + dQ_draws[i]
        H_star_u0 = Q_star @ B_invs_u0[i][None, :, :]
        norms_u0 = np.linalg.norm(H_star_u0 - H_hats[i][None, :, :], ord=2, axis=(1, 2))
        u0_q95.append(float(np.quantile(norms_u0, 0.95)))
        u0_marg.append([float(np.quantile(H_star_u0[:, 0, 0], 0.025)), float(np.quantile(H_star_u0[:, 0, 0], 0.975))])

        if not u1_alive:
            u1_q95.append(None)
            u1_marg.append(None)
            u1_any_nonfinite_stage[i] = True
            continue
        if i == 0:
            H_star_u1 = H_star_u0.copy()
            Q_prev_draws = Q_star.copy()
            H_prev_draws = H_star_u1.copy()
        else:
            B_star = H_prev_draws if topology == TOPOLOGY_ADJACENT else Q_prev_draws
            sv = np.linalg.svd(B_star, compute_uv=False)
            if not np.all(sv[:, -1] > RCOND_FIXED * sv[:, 0]):
                # NO survival filtering: any failed draw renders plug-in U1 unavailable!
                u1_alive = False
                u1_any_nonfinite_stage[i] = True
                u1_q95.append(None)
                u1_marg.append(None)
                continue
            H_star_u1 = np.linalg.solve(
                np.transpose(B_star, (0, 2, 1)),
                np.transpose(Q_star, (0, 2, 1)),
            ).transpose(0, 2, 1)
            H_prev_draws = H_star_u1
            Q_prev_draws = Q_star if topology == TOPOLOGY_CUMULATIVE else Q_prev_draws
        norms_u1 = np.linalg.norm(H_star_u1 - H_hats[i][None, :, :], ord=2, axis=(1, 2))
        if not np.all(np.isfinite(norms_u1)):
            u1_alive = False
            u1_any_nonfinite_stage[i] = True
            u1_q95.append(None)
            u1_marg.append(None)
        else:
            u1_q95.append(float(np.quantile(norms_u1, 0.95)))
            u1_marg.append([float(np.quantile(H_star_u1[:, 0, 0], 0.025)), float(np.quantile(H_star_u1[:, 0, 0], 0.975))])

    return {
        "available": True,
        "u0_q95": u0_q95, "u1_q95": u1_q95,
        "u0_marg00": u0_marg, "u1_marg00": u1_marg,
        "u1_failed": (not u1_alive),
    }


def _deterministic_bound_suite() -> Dict[str, Any]:
    """R3.6: Deterministic verification zero violations (tol 1e-9) across small amp, near-singularity, adj & cum cancellation."""
    d = 4
    rows = []
    violations = 0
    for idx, kappa in enumerate((1.0, 10.0, 30.0, 100.0)):
        rng = make_pcg64("DET_R3", "F1", 0, idx, "ca2r_det", f"k_{kappa}")
        Ms = sample_factors_M("DET_R3", "F1", 0, idx, d, 3, kappa)
        X = np.hstack([np.eye(d), np.eye(d)])
        G0 = rng.standard_normal((d, 2 * d)); G0 = G0 / np.linalg.norm(G0 @ np.linalg.pinv(X), ord=2) * 0.001
        G1 = rng.standard_normal((d, 2 * d)); G1 = G1 / np.linalg.norm(G1 @ np.linalg.pinv(X), ord=2) * 0.001
        eta = 0.001
        # Adjacent test (M0 -> M1)
        Y0 = Ms[0] @ X + G0
        Y1 = (Ms[1] @ Ms[0]) @ X + G1
        H0, _, _ = svd_solve_right(X, Y0)
        Q1, _, _ = svd_solve_right(X, Y1)
        H1, ok1, _ = svd_solve_right(H0 @ X, Y1)
        eps1, info = compute_adj_certificate(H0, Q1, H1 if ok1 else None, eta, [], eta, True)
        err1 = float(np.linalg.norm(H1 - Ms[1], ord=2)) if (ok1 and H1 is not None) else None
        ok_det = True if eps1 is None else bool(err1 is not None and err1 <= eps1 + 1e-9)
        if not ok_det:
            violations += 1
        # Cumulative direct cancellation bound eta + ||Chat - Q||_2
        C_hat_1 = H1 @ H0
        eps_chat = eta + float(np.linalg.norm(C_hat_1 - Q1, ord=2))
        err_chat = float(np.linalg.norm(C_hat_1 - (Ms[1] @ Ms[0]), ord=2))
        ok_cum = bool(err_chat <= eps_chat + 1e-9)
        if not ok_cum:
            violations += 1
        rows.append({"kappa": kappa, "adj_eps1": eps1, "adj_err1": err1, "adj_ok": ok_det, "cum_eps": eps_chat, "cum_err": err_chat, "cum_ok": ok_cum})
    return {"violations": violations, "rows": rows, "pass": (violations == 0)}


def _shared_ancestral_covariance_r3() -> Dict[str, Any]:
    """Evaluates signed cross-descendant correlation across 4 children sharing H0 under ADJACENT_FACTOR."""
    d, n_mc, sigma = 4, 500, 0.001
    Ms = sample_factors_M("EVAL", "F1", 97101, 0, d, 5, 30.0)
    M0 = Ms[0]
    B_list = Ms[1:5]
    rng = make_pcg64("EVAL", "F1", 97101, 0, "r3_ancestry", "mc")
    e_shared = np.empty((n_mc, 4), dtype=np.float64)
    e_indep = np.empty((n_mc, 4), dtype=np.float64)
    for t in range(n_mc):
        D_s = sigma * rng.standard_normal((d, d))
        H0_s = M0 + D_s
        for m in range(4):
            E_m = sigma * rng.standard_normal((d, d))
            Bm_s = (B_list[m] @ M0 + E_m) @ np.linalg.inv(H0_s)
            e_shared[t, m] = float((Bm_s - B_list[m])[d - 1, d - 1])
            D_i = sigma * rng.standard_normal((d, d))
            Bm_i = (B_list[m] @ M0 + E_m) @ np.linalg.inv(M0 + D_i)
            e_indep[t, m] = float((Bm_i - B_list[m])[d - 1, d - 1])
    return {
        "n_mc": n_mc,
        "shared_corr_dd": float(np.corrcoef(e_shared[:, 0], e_shared[:, 1])[0, 1]),
        "indep_corr_dd": float(np.corrcoef(e_indep[:, 0], e_indep[:, 1])[0, 1]),
        "var_mean4_shared": float(np.var(np.mean(e_shared, axis=1))),
        "var_mean4_indep": float(np.var(np.mean(e_indep, axis=1))),
        "var_ratio_shared_over_indep": float(np.var(np.mean(e_shared, axis=1)) / max(np.var(np.mean(e_indep, axis=1)), 1e-18)),
    }


def run_stage_r3(
    root_dir: pathlib.Path,
    eval_seeds: Dict[str, int],
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    d, K, n, kx = 4, 4, 8, 1.0
    det_res = _deterministic_bound_suite()
    anc_res = _shared_ancestral_covariance_r3()

    # 1. R3.2 Natural Teaching Contingency on all 8 noisy primary ADJACENT cells (2,880 enabling links)
    cont_tot = {"comp_comp": 0, "comp_incomp": 0, "incomp_comp": 0, "incomp_incomp": 0}
    cont_by_stage = {i: {"comp_comp": 0, "comp_incomp": 0, "incomp_comp": 0, "incomp_incomp": 0} for i in range(1, K)}
    cont_by_fam = {f: {"comp_comp": 0, "comp_incomp": 0, "incomp_comp": 0, "incomp_incomp": 0} for f in FAMILIES}
    oracle_also_failed_given_incomp = 0
    total_recip_incomp = 0

    for kappa in (1.0, 10.0, 30.0, 100.0):
        for sigma in (0.001, 0.01):
            for fam in FAMILIES:
                fseed = eval_seeds[fam]
                for ep_idx in range(24):
                    w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
                    Ms, Xs, Ys_adj, Zs = w["Ms"], w["Xs"], w["Ys_adj"], w["Zs"]
                    H0, ok0, _ = svd_solve_right(Xs[0], Ys_adj[0])
                    H_prev = H0 if ok0 else None
                    for i in range(1, K):
                        # Donor execution metric: H[i-1] vs M[i-1]
                        donor_ok = bool(H_prev is not None and eval_map_metrics(H_prev, Ms[i - 1], Zs[i - 1])["exec_qualified"])
                        Hi, oki, _ = svd_solve_right(H_prev @ Xs[i], Ys_adj[i]) if H_prev is not None else (None, False, {})
                        rec_ok = bool(oki and eval_map_metrics(Hi, Ms[i], Zs[i])["full_competent"])
                        Ho, oko, _ = svd_solve_right(Ms[i - 1] @ Xs[i], Ys_adj[i])
                        ora_ok = bool(oko and eval_map_metrics(Ho, Ms[i], Zs[i])["full_competent"])

                        cell_key = (
                            "comp_comp" if (donor_ok and rec_ok)
                            else "comp_incomp" if (donor_ok and not rec_ok)
                            else "incomp_comp" if ((not donor_ok) and rec_ok)
                            else "incomp_incomp"
                        )
                        cont_tot[cell_key] += 1
                        cont_by_stage[i][cell_key] += 1
                        cont_by_fam[fam][cell_key] += 1
                        if not rec_ok:
                            total_recip_incomp += 1
                            if not ora_ok:
                                oracle_also_failed_given_incomp += 1
                        H_prev = Hi if oki else None

    # 2. Calibration Population (600 paired episodes) + 2 Misspecification Stress Cells (240)
    alpha_j = 0.05 / float(4 + 3 * d)
    q_supp = chi2_ppf(1.0 - alpha_j, d * n)
    cal_cells: Dict[str, Any] = {}
    cal_ledger_rows: List[Dict[str, Any]] = []
    misspec_rows: List[Dict[str, Any]] = []
    cum_comp_rows: List[Dict[str, Any]] = []

    cal_specs = [
        ("CAL_k1_s0.001", 1.0, 0.001, None),
        ("CAL_k10_s0.001", 10.0, 0.001, None),
        ("CAL_k30_s0.001", 30.0, 0.001, None),
        ("CAL_k100_s0.001", 100.0, 0.001, None),
        ("CAL_k30_s0.01", 30.0, 0.01, None),
        ("MIS_rank1_bias", 30.0, 0.001, "rank1_bias"),
        ("MIS_shared_source", 30.0, 0.001, "shared_source"),
    ]

    for cname, kappa, sigma, misspec in cal_specs:
        append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "R3_calibration", cname, TOPOLOGY_ADJACENT, 120)
        issued_finite_all = 0
        issued_le01_all = 0
        valid_all = 0
        cond_viol = 0
        actual_comp_all = 0
        false_reject = 0
        false_accept = 0
        u0_joint_hits, u1_joint_hits, u1_unavail, u0_marg_hits, u1_marg_hits = 0, 0, 0, 0, 0
        scaled_valid_all, scaled_issued_all = 0, 0
        cum_direct_valid = 0
        cum_direct_med_eps, adj_med_eps = [], []

        for fam in FAMILIES:
            fseed = eval_seeds[fam]
            for ep_idx in range(24):
                w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
                Ms, Xs, Ys_adj, Ys_cum, Zs = w["Ms"], w["Xs"], w["Ys_adj"], w["Ys_cum"], w["Zs"]

                if misspec == "rank1_bias":
                    rng_b = make_pcg64("EVAL", fam, fseed, ep_idx, "misspec_ca2r", "rank1")
                    ub = rng_b.standard_normal(d); ub /= np.linalg.norm(ub)
                    vb = rng_b.standard_normal(d); vb /= np.linalg.norm(vb)
                    Ys_adj = [w["Ps_adj"][i] @ Xs[i] + sample_noise_prefix("EVAL", fam, fseed, ep_idx, i, d, n, sigma) + 0.01 * np.outer(ub, vb) @ Xs[i] for i in range(K)]
                elif misspec == "shared_source":
                    G_comm = sample_noise_prefix("EVAL", fam, fseed, ep_idx, 99, d, n, 0.001)
                    Ys_adj = [w["Ps_adj"][i] @ Xs[i] + sample_noise_prefix("EVAL", fam, fseed, ep_idx, i, d, n, 0.001) + G_comm for i in range(K)]

                def _eval_chain(sigma_cert: float) -> Tuple[bool, bool, bool, bool, List[Optional[float]], List[Optional[np.ndarray]], List[np.ndarray]]:
                    Q_list: List[np.ndarray] = []
                    H_list: List[Optional[np.ndarray]] = []
                    eps_list: List[Optional[float]] = []
                    for i in range(K):
                        Qi, oqi, _ = svd_solve_right(Xs[i], Ys_adj[i])
                        Q_list.append(Qi if oqi and Qi is not None else np.zeros((d, d)))
                        smin_X = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
                        eta_i = float(sigma_cert) * math.sqrt(q_supp) / smin_X
                        if i == 0:
                            H_list.append(Qi if oqi else None)
                            eps_list.append(eta_i if oqi else None)
                        else:
                            if H_list[-1] is not None and oqi and Qi is not None:
                                Hi, oki, _ = svd_solve_right(H_list[-1] @ Xs[i], Ys_adj[i])
                                epsi, _ = compute_adj_certificate(H_list[-1], Qi, Hi if oki else None, eta_i, [], eps_list[-1], True)
                                H_list.append(Hi if oki else None)
                                eps_list.append(epsi)
                            else:
                                H_list.append(None)
                                eps_list.append(None)
                    all_fin = all(e is not None for e in eps_list)
                    all_le01 = all_fin and all(e <= 0.10 for e in eps_list)
                    all_val = all_fin and all(H_list[i] is not None and float(np.linalg.norm(H_list[i] - Ms[i], ord=2)) <= eps_list[i] + 1e-12 for i in range(K))
                    act_comp = all(H_list[i] is not None and eval_map_metrics(H_list[i], Ms[i], Zs[i])["full_competent"] for i in range(K))
                    return all_fin, all_le01, all_val, act_comp, eps_list, H_list, Q_list

                all_fin, all_le01, all_val, act_comp, eps_list, H_list, Q_list = _eval_chain(sigma)
                if all_fin:
                    issued_finite_all += 1
                    adj_med_eps.append(eps_list[-1])
                    if all_val:
                        valid_all += 1
                    else:
                        cond_viol += 1
                if all_le01:
                    issued_le01_all += 1
                    if not act_comp:
                        false_accept += 1
                if act_comp:
                    actual_comp_all += 1
                    if not all_le01:
                        false_reject += 1

                # Paired cumulative direct bound check on nominal cells
                if misspec is None:
                    cum_ok_chain = True
                    C_prev = None
                    last_cum_eps = None
                    for i in range(K):
                        Qi_c, _, _ = svd_solve_right(Xs[i], Ys_cum[i])
                        smin_X = float(np.linalg.svd(Xs[i], compute_uv=False)[-1])
                        eta_i = float(sigma) * math.sqrt(q_supp) / smin_X
                        if i == 0:
                            C_prev = Qi_c
                            eps_ci = eta_i
                        else:
                            Hi_c, oki_c, _ = svd_solve_right(C_prev @ Xs[i], Ys_cum[i])
                            C_prev = (Hi_c @ C_prev) if (oki_c and Hi_c is not None) else None
                            eps_ci = eta_i + float(np.linalg.norm(C_prev - Qi_c, ord=2)) if (C_prev is not None and Qi_c is not None) else None
                        if eps_ci is None or C_prev is None or float(np.linalg.norm(C_prev - w["Cs_cum"][i], ord=2)) > eps_ci + 1e-12:
                            cum_ok_chain = False
                        if i == K - 1 and eps_ci is not None:
                            last_cum_eps = eps_ci
                    if cum_ok_chain:
                        cum_direct_valid += 1
                    if last_cum_eps is not None:
                        cum_direct_med_eps.append(last_cum_eps)

                    # U0/U1 128 draws (ADJACENT_FACTOR)
                    if all(h is not None for h in H_list):
                        rng_r = make_pcg64("EVAL", fam, fseed, ep_idx, "r3_resamp", f"k{int(kappa)}_s{sigma}")
                        ru = _run_u0_u1_resampling(Xs, Q_list, H_list, sigma, TOPOLOGY_ADJACENT, rng_r, n_draws=128)
                        if ru["available"]:
                            if all(float(np.linalg.norm(H_list[i] - Ms[i], ord=2)) <= ru["u0_q95"][i] for i in range(K)):
                                u0_joint_hits += 1
                            if ru["u0_marg00"][-1][0] <= Ms[-1][0, 0] <= ru["u0_marg00"][-1][1]:
                                u0_marg_hits += 1
                            if ru["u1_failed"]:
                                u1_unavail += 1
                            else:
                                if all(float(np.linalg.norm(H_list[i] - Ms[i], ord=2)) <= ru["u1_q95"][i] for i in range(K)):
                                    u1_joint_hits += 1
                                if ru["u1_marg00"][-1][0] <= Ms[-1][0, 0] <= ru["u1_marg00"][-1][1]:
                                    u1_marg_hits += 1
                elif misspec == "shared_source":
                    s_fin, _, s_val, _, _, _, _ = _eval_chain(math.sqrt(2.0) * 0.001)
                    if s_fin:
                        scaled_issued_all += 1
                        if s_val:
                            scaled_valid_all += 1

        p_val, w_lo, w_hi = wilson_ci(valid_all, 120)
        cal_cells[cname] = {
            "kappa": kappa, "sigma": sigma, "misspec": misspec, "episodes": 120,
            "issued_finite_frac": issued_finite_all / 120.0,
            "issued_le01_frac": issued_le01_all / 120.0,
            "unconditional_valid_frac": p_val,
            "wilson95": [w_lo, w_hi],
            "conditional_violations": cond_viol,
            "actual_chain_comp_frac": actual_comp_all / 120.0,
            "false_reject_count": false_reject,
            "false_accept_count": false_accept,
            "u0_joint_cov": u0_joint_hits / 120.0 if misspec is None else None,
            "u1_joint_cov": u1_joint_hits / max(120 - u1_unavail, 1) if misspec is None else None,
            "u1_unavail_count": u1_unavail if misspec is None else None,
            "u0_last_marg00_cov": u0_marg_hits / 120.0 if misspec is None else None,
            "u1_last_marg00_cov": u1_marg_hits / max(120 - u1_unavail, 1) if misspec is None else None,
            "cum_direct_valid_frac": cum_direct_valid / 120.0 if misspec is None else None,
            "adj_last_eps_median": quantile_summary(adj_med_eps)["median"],
            "cum_direct_last_eps_median": quantile_summary(cum_direct_med_eps)["median"],
            "scaled_marginal_sqrt2_issued_frac": scaled_issued_all / 120.0 if misspec == "shared_source" else None,
            "scaled_marginal_sqrt2_valid_frac": scaled_valid_all / 120.0 if misspec == "shared_source" else None,
        }
        cal_ledger_rows.append({"cell": cname, **cal_cells[cname]})
        if misspec is not None:
            misspec_rows.append({"cell": cname, **cal_cells[cname]})
        else:
            cum_comp_rows.append({"cell": cname, "adj_last_eps_med": cal_cells[cname]["adj_last_eps_median"], "cum_direct_last_eps_med": cal_cells[cname]["cum_direct_last_eps_median"], "cum_direct_valid_frac": cal_cells[cname]["cum_direct_valid_frac"]})

    write_json_checked(root_dir / "DONOR-FACTOR-COMPETENCE-CONTINGENCY.json", {
        "overall_2880": cont_tot,
        "by_stage": cont_by_stage,
        "by_family": cont_by_fam,
        "total_recipient_incomp": total_recip_incomp,
        "oracle_also_failed_count": oracle_also_failed_given_incomp,
    })
    write_json_checked(root_dir / "PROPAGATED-CERTIFICATE-VERIFIER.json", {"det_suite": det_res, "cells": cal_cells})
    write_json_checked(root_dir / "CUMULATIVE-DIRECT-UNCERTAINTY-COMPARISON.json", {"rows": cum_comp_rows})
    write_jsonl(root_dir / "CALIBRATION-AND-ISSUANCE-LEDGER.jsonl", cal_ledger_rows)
    write_jsonl(root_dir / "UNCERTAINTY-MISSPECIFICATION-LEDGER.jsonl", misspec_rows)

    (root_dir / "CORRECTED-TEACHING-COMPETENCE-ATLAS.md").write_text(
        "\n".join([
            "# Corrected Teaching Competence Atlas (Stage R3)",
            "",
            "- **Metric Repaired:** Donor execution competence evaluates standalone factor `H[i-1]` vs `M[i-1]` (`||H[i-1] - M[i-1]||_F / sqrt(d) <= 0.10`), across all `2,880` noisy adjacent links (`8` primary noisy cells x `120` x `3` stages).",
            "",
            f"- **Donor Exec OK & Recipient Full OK:** `{cont_tot['comp_comp']}`",
            f"- **Donor Exec OK & Recipient Full FAIL:** `{cont_tot['comp_incomp']}`",
            f"- **Donor Exec FAIL & Recipient Full OK:** `{cont_tot['incomp_comp']}`",
            f"- **Donor Exec FAIL & Recipient Full FAIL:** `{cont_tot['incomp_incomp']}`",
            f"- **Oracle Attribution (`R3.2`):** Of `{total_recip_incomp}` incompetent recipient acquisitions, `{oracle_also_failed_given_incomp}` (`{100*oracle_also_failed_given_incomp/max(total_recip_incomp,1):.1f}%`) already failed under the exact predecessor oracle `M[i-1]`.",
            "",
        ]),
        encoding="utf-8",
    )

    t_lines = [
        "# Topology-Specific Uncertainty Atlas (Stage R3)",
        "",
        f"- **R3.6 Deterministic Fixtures:** `violations = {det_res['violations']}` (`pass = {det_res['pass']}`)",
        "",
        "| Cell | Finite Issued% | `<=0.10` Issued% | Uncond Valid% [Wilson95] | Cond Viol | Actual Comp% | `U0` Joint | `U1` Joint (`unavail`) | `CUM` Direct Valid% |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for cname, cv in cal_cells.items():
        lo, hi = cv["wilson95"]
        u0s = f"{100*cv['u0_joint_cov']:.1f}%" if cv["u0_joint_cov"] is not None else "-"
        u1s = f"{100*cv['u1_joint_cov']:.1f}% ({cv['u1_unavail_count']})" if cv["u1_joint_cov"] is not None else "-"
        cdv = f"{100*cv['cum_direct_valid_frac']:.1f}%" if cv["cum_direct_valid_frac"] is not None else "-"
        t_lines.append(
            f"| `{cname}` | `{100*cv['issued_finite_frac']:.1f}%` | `{100*cv['issued_le01_frac']:.1f}%` | `{100*cv['unconditional_valid_frac']:.1f}% [{100*lo:.1f}%,{100*hi:.1f}%]` | `{cv['conditional_violations']}` | `{100*cv['actual_chain_comp_frac']:.1f}%` | `{u0s}` | `{u1s}` | `{cdv}` |"
        )
    (root_dir / "TOPOLOGY-SPECIFIC-UNCERTAINTY-ATLAS.md").write_text("\n".join(t_lines) + "\n", encoding="utf-8")

    (root_dir / "SHARED-ANCESTRAL-COVARIANCE-ATLAS.md").write_text(
        "\n".join([
            "# Shared Ancestral Covariance Atlas (Stage R3)",
            "",
            f"- **500-Trial Ancestor Monte Carlo (`k=30, s=0.001`):** Shared `H_0` induces pairwise descendant correlation `{anc_res['shared_corr_dd']:.4f}` vs independent `{anc_res['indep_corr_dd']:.4f}`; 4-descendant average variance ratio `{anc_res['var_ratio_shared_over_indep']:.3f}x`.",
            f"- **Shared-Source Misspecification (`0.001 G_comm + 0.001 G_i`):** Nominal `sigma=0.001` issued `{100*cal_cells['MIS_shared_source']['issued_finite_frac']:.1f}%` (`valid={100*cal_cells['MIS_shared_source']['unconditional_valid_frac']:.1f}%`); properly scaled marginal union bound (`sqrt(2)*0.001`) issued `{100*cal_cells['MIS_shared_source']['scaled_marginal_sqrt2_issued_frac']:.1f}%` (`valid={100*cal_cells['MIS_shared_source']['scaled_marginal_sqrt2_valid_frac']:.1f}%`).",
            "",
        ]),
        encoding="utf-8",
    )

    if monitor:
        monitor.record_stage("stage_r3", time.perf_counter() - t0_w, time.process_time() - t0_c, {"cal_cells": len(cal_cells)})
    return {
        "det_res": det_res,
        "anc_res": anc_res,
        "contingency_2880": cont_tot,
        "oracle_also_failed": oracle_also_failed_given_incomp,
        "cal_cells": cal_cells,
    }
