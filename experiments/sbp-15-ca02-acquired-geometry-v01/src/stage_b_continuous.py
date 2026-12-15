"""CA-2 Stage B: Continuous Reciprocal Acquisition Benchmarks, Comparators R0..R10 & DEV Calibration."""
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
    DEV_SEEDS,
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    RCOND_FIXED,
    ResourceLedgerMonitor,
    build_support_X,
    eval_map_metrics,
    norm_project_sqrt_d,
    quantile_summary,
    ridge_solve_right,
    sample_audit_slot_noise,
    sample_noise_prefix,
    sample_query_vectors,
    sample_sham_unitaries,
    sample_support_Q,
    sample_target_factors,
    stratified_bootstrap_paired,
    svd_solve_right,
    tsvd_solve_right,
    write_json_checked,
    write_jsonl_gz,
)

RIDGE_GRID = [0.0, 1e-6, 1e-4, 1e-2, 0.1]
TSVD_GRID = [1e-12, 1e-4, 0.001, 0.01, 0.05]


def generate_chain_episode(
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    d: int,
    K: int,
    n: int,
    kappa: float,
    kx: float,
    sigma: float,
    singular_last_zero: bool = False,
) -> Dict[str, Any]:
    Ms, Ps = sample_target_factors(
        split, family, family_seed, episode, d, K, kappa, singular_last_zero=singular_last_zero
    )
    m = n // d
    Xs: List[np.ndarray] = []
    Ys: List[np.ndarray] = []
    Zs: List[np.ndarray] = []
    for i in range(K):
        Q = sample_support_Q(split, family, family_seed, episode, i, d)
        X = build_support_X(Q, d, m, kx, family)
        E = sample_noise_prefix(split, family, family_seed, episode, i, d, n, sigma)
        Xs.append(X)
        Ys.append((Ps[i] @ X + E).astype(np.float64))
        Zs.append(sample_query_vectors(split, family, family_seed, episode, i, d, 64))
    return {"Ms": Ms, "Ps": Ps, "Xs": Xs, "Ys": Ys, "Zs": Zs}


def solve_r9_joint_eiv(
    Xs: List[np.ndarray],
    Ys: List[np.ndarray],
    init_Ms: List[Optional[np.ndarray]],
    sigma: float,
    audit_Vs: Optional[List[Optional[np.ndarray]]] = None,
    audit_Ys: Optional[List[Optional[np.ndarray]]] = None,
    max_nfev: int = 80,
    tol: float = 1e-9,
) -> Tuple[List[np.ndarray], Dict[str, Any]]:
    """Trust-Region Levenberg-Marquardt nonlinear LS matching joint structured EIV objective.

    Minimizes sum_{j=0..K-1} ||Y_j - (M_j...M_0) X_j||_F^2 / w_j + audit residuals.
    scipy is absent in local environment; implemented directly in FP64 NumPy with exact analytic Jacobian.
    """
    k_cur = len(Xs)
    d = Xs[0].shape[0]
    inv_std = 1.0 / max(float(sigma), 1e-12) if sigma > 0.0 else 1.0
    M_cur = [
        (m.copy() if (m is not None and np.all(np.isfinite(m))) else np.eye(d, dtype=np.float64))
        for m in init_Ms
    ]
    n_params = k_cur * d * d

    def _eval_res_and_jac(M_list: List[np.ndarray]) -> Tuple[np.ndarray, np.ndarray]:
        P_list: List[np.ndarray] = []
        for idx in range(k_cur):
            P_list.append(M_list[idx] if idx == 0 else (M_list[idx] @ P_list[-1]))
        res_parts: List[np.ndarray] = []
        jac_rows: List[np.ndarray] = []
        # Composite support blocks j = 0..k_cur-1
        for j in range(k_cur):
            X_j = Xs[j]
            n_j = X_j.shape[1]
            r_j = ((P_list[j] @ X_j - Ys[j]) * inv_std).reshape(-1, order="F")
            res_parts.append(r_j)
            J_j = np.zeros((d * n_j, n_params), dtype=np.float64)
            # d vec(M_k..M_0 X_j) / d vec(M_m) for m <= j: (Right^T kron Left) * inv_std
            for m_idx in range(j + 1):
                left = np.eye(d, dtype=np.float64)
                for q in range(j, m_idx, -1):
                    left = left @ M_list[q]
                right = X_j if m_idx == 0 else (P_list[m_idx - 1] @ X_j)
                blk = np.kron(right.T, left) * inv_std
                c0 = m_idx * d * d
                J_j[:, c0 : c0 + d * d] = blk
            jac_rows.append(J_j)
        # Optional direct audits
        if audit_Vs is not None and audit_Ys is not None:
            for j in range(k_cur):
                V_j = audit_Vs[j]
                Ya_j = audit_Ys[j]
                if V_j is not None and Ya_j is not None and V_j.shape[1] > 0:
                    r_a = ((M_list[j] @ V_j - Ya_j) * inv_std).reshape(-1, order="F")
                    res_parts.append(r_a)
                    J_a = np.zeros((d * V_j.shape[1], n_params), dtype=np.float64)
                    c0 = j * d * d
                    J_a[:, c0 : c0 + d * d] = np.kron(V_j.T, np.eye(d)) * inv_std
                    jac_rows.append(J_a)
        return np.concatenate(res_parts), np.vstack(jac_rows)

    theta = np.concatenate([m.reshape(-1, order="F") for m in M_cur])
    r, J = _eval_res_and_jac(M_cur)
    cost = 0.5 * float(np.dot(r, r))
    lam = 1e-6
    nfev = 1
    converged = False
    reason = "max_nfev"

    while nfev < max_nfev:
        g = J.T @ r
        if float(np.linalg.norm(g, ord=np.inf)) <= tol:
            converged = True
            reason = "gtol"
            break
        H = J.T @ J
        diag_h = np.maximum(np.diag(H), 1e-6)
        accepted_step = False
        for _ in range(8):
            if nfev >= max_nfev:
                break
            A_lm = H + lam * np.diag(diag_h)
            try:
                step = -np.linalg.solve(A_lm, g)
            except np.linalg.LinAlgError:
                lam *= 10.0
                continue
            step_norm = float(np.linalg.norm(step))
            if step_norm <= tol * (tol + float(np.linalg.norm(theta))):
                converged = True
                reason = "xtol"
                break
            theta_cand = theta + step
            M_cand = [
                theta_cand[m_idx * d * d : (m_idx + 1) * d * d].reshape((d, d), order="F")
                for m_idx in range(k_cur)
            ]
            r_cand, J_cand = _eval_res_and_jac(M_cand)
            nfev += 1
            cost_cand = 0.5 * float(np.dot(r_cand, r_cand))
            if cost_cand < cost:
                rel_red = (cost - cost_cand) / max(cost, 1e-15)
                theta, M_cur, r, J, cost = theta_cand, M_cand, r_cand, J_cand, cost_cand
                lam = max(lam * 0.3, 1e-12)
                accepted_step = True
                if rel_red <= tol:
                    converged = True
                    reason = "ftol"
                break
            lam *= 5.0
        if converged or not accepted_step and lam > 1e12:
            if not converged:
                reason = "trust_region_stalled"
            break
    return M_cur, {"nfev": nfev, "converged": converged, "reason": reason, "final_cost": cost}


def run_stage_b_episode(
    ep_data: Dict[str, Any],
    split: str,
    family: str,
    family_seed: int,
    episode: int,
    d: int,
    K: int,
    sigma: float,
    ridge_alpha_mult: float,
    tsvd_rel_cutoff: float,
    run_r9: bool = False,
) -> Dict[str, Any]:
    Ms, Ps, Xs, Ys, Zs = ep_data["Ms"], ep_data["Ps"], ep_data["Xs"], ep_data["Ys"], ep_data["Zs"]
    out: Dict[str, Any] = {}

    # Stage 0 shared SVD fit
    M0_hat, ok0, _ = svd_solve_right(Xs[0], Ys[0])

    # R0: Isolated (M0 only, stages 1..K-1 deferred)
    r0_stages = [eval_map_metrics(M0_hat, Ms[0], Zs[0], deferred=(not ok0))]
    for i in range(1, K):
        r0_stages.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
    out["R0_isolated"] = r0_stages

    # R1: One-way A->B only (fits M0 and M1 via H0; defers stages >=2)
    r1_stages = [r0_stages[0]]
    if K > 1:
        if ok0 and M0_hat is not None:
            M1_r1, ok1_r1, _ = svd_solve_right(M0_hat @ Xs[1], Ys[1])
            r1_stages.append(eval_map_metrics(M1_r1, Ms[1], Zs[1], deferred=(not ok1_r1)))
        else:
            r1_stages.append(eval_map_metrics(None, Ms[1], Zs[1], deferred=True))
    for i in range(2, K):
        r1_stages.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
    out["R1_one_way"] = r1_stages

    # R2: Actual Reciprocal SVD chain (and R4 equivalence tracking, R10 norm-projected)
    r2_Ms: List[Optional[np.ndarray]] = [M0_hat if ok0 else None]
    r2_stages = [r0_stages[0]]
    r10_stages = [eval_map_metrics(norm_project_sqrt_d(M0_hat) if ok0 else None, Ms[0], Zs[0], deferred=(not ok0))]
    P_prev = M0_hat if ok0 else None
    r2_P_hats: List[Optional[np.ndarray]] = [P_prev]
    for i in range(1, K):
        if P_prev is not None:
            M_hat_i, ok_i, _ = svd_solve_right(P_prev @ Xs[i], Ys[i])
        else:
            M_hat_i, ok_i = None, False
        r2_Ms.append(M_hat_i if ok_i else None)
        r2_stages.append(eval_map_metrics(M_hat_i, Ms[i], Zs[i], deferred=(not ok_i)))
        if ok_i and M_hat_i is not None and P_prev is not None:
            P_prev = M_hat_i @ P_prev
            r10_M = norm_project_sqrt_d(M_hat_i)
            r10_stages.append(eval_map_metrics(r10_M, Ms[i], Zs[i], deferred=(r10_M is None)))
        else:
            P_prev = None
            r10_stages.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
        r2_P_hats.append(P_prev)
    out["R2_reciprocal_svd"] = r2_stages
    out["R10_norm_projected"] = r10_stages
    # Joint product error P_hat_{K-1} vs P_{K-1}
    out["R2_joint_prod"] = eval_map_metrics(P_prev, Ps[K - 1], Zs[K - 1], deferred=(P_prev is None))

    # R3: Product-only (fits P_hat_i = Y_i X_i^+; standalone M_i deferred for i >= 1)
    r3_stages = [r0_stages[0]]
    P_prod_last = None
    for i in range(1, K):
        P_prod_i, ok_p, _ = svd_solve_right(Xs[i], Ys[i])
        m_entry = eval_map_metrics(None, Ms[i], Zs[i], deferred=True)
        if ok_p and P_prod_i is not None:
            true_q = Ps[i] @ Zs[i]
            pred_q = P_prod_i @ Zs[i]
            m_entry["composite_relF"] = eval_map_metrics(P_prod_i, Ps[i])["relF"]
            m_entry["composite_query_rel_rms"] = float(
                np.linalg.norm(pred_q - true_q, ord="fro") / max(float(np.linalg.norm(true_q, ord="fro")), 1e-15)
            )
            P_prod_last = P_prod_i
        else:
            m_entry["composite_relF"] = None
        r3_stages.append(m_entry)
    out["R3_product_only"] = r3_stages
    out["R3_joint_prod"] = eval_map_metrics(P_prod_last, Ps[K - 1], Zs[K - 1], deferred=(P_prod_last is None))

    # R4: Centralized pooled sequential SVD (same math as R2; track max abs diff + byte overhead separately)
    max_r4_diff = 0.0
    P_prev_4 = M0_hat.copy() if (ok0 and M0_hat is not None) else None
    for i in range(1, K):
        if P_prev_4 is not None:
            M4_i, ok4_i, _ = svd_solve_right(P_prev_4 @ Xs[i], Ys[i])
            if ok4_i and M4_i is not None and r2_Ms[i] is not None:
                max_r4_diff = max(max_r4_diff, float(np.max(np.abs(M4_i - r2_Ms[i]))))
            P_prev_4 = (M4_i @ P_prev_4) if (ok4_i and M4_i is not None) else None
    out["R4_max_abs_diff_vs_R2"] = max_r4_diff

    # R5: Ridge sequential fit using DEV alpha_mult
    M0_r5, ok0_r5, _ = ridge_solve_right(Xs[0], Ys[0], ridge_alpha_mult)
    r5_stages = [eval_map_metrics(M0_r5, Ms[0], Zs[0], deferred=(not ok0_r5))]
    P_r5 = M0_r5 if ok0_r5 else None
    for i in range(1, K):
        if P_r5 is not None:
            M_i, ok_i, _ = ridge_solve_right(P_r5 @ Xs[i], Ys[i], ridge_alpha_mult)
        else:
            M_i, ok_i = None, False
        r5_stages.append(eval_map_metrics(M_i, Ms[i], Zs[i], deferred=(not ok_i)))
        P_r5 = (M_i @ P_r5) if (ok_i and M_i is not None and P_r5 is not None) else None
    out["R5_ridge"] = r5_stages

    # R6: TSVD sequential fit using DEV tsvd_rel_cutoff (marks partial scope when kept_rank < d)
    M0_r6, rk0, _, _ = tsvd_solve_right(Xs[0], Ys[0], tsvd_rel_cutoff)
    r6_stages = []
    if M0_r6 is not None and rk0 == d:
        r6_stages.append(eval_map_metrics(M0_r6, Ms[0], Zs[0], deferred=False))
        P_r6 = M0_r6
    else:
        r6_stages.append(eval_map_metrics(None, Ms[0], Zs[0], deferred=True))
        r6_stages[0]["partial_rank"] = rk0
        P_r6 = None
    for i in range(1, K):
        if P_r6 is not None:
            M_i, rki, U_r, _ = tsvd_solve_right(P_r6 @ Xs[i], Ys[i], tsvd_rel_cutoff)
            if M_i is not None and rki == d:
                r6_stages.append(eval_map_metrics(M_i, Ms[i], Zs[i], deferred=False))
                P_r6 = M_i @ P_r6
            else:
                st = eval_map_metrics(None, Ms[i], Zs[i], deferred=True)
                st["partial_rank"] = rki
                st["subspace_coverage"] = float(rki) / float(d)
                r6_stages.append(st)
                P_r6 = None
        else:
            st = eval_map_metrics(None, Ms[i], Zs[i], deferred=True)
            st["partial_rank"] = 0
            r6_stages.append(st)
    out["R6_tsvd"] = r6_stages

    # R7: Spectrum-matched sham bridge (public random Us, Vs + acquired sv(P_prev))
    r7_stages = [r0_stages[0]]
    P_r7 = M0_hat if ok0 else None
    for i in range(1, K):
        if P_r7 is not None and np.all(np.isfinite(P_r7)):
            sv_prev = np.linalg.svd(P_r7, compute_uv=False)
            Us, Vs = sample_sham_unitaries(split, family, family_seed, episode, i, d)
            H_sham = (Us * sv_prev[None, :]) @ Vs.T
            M_i, ok_i, _ = svd_solve_right(H_sham @ Xs[i], Ys[i])
            r7_stages.append(eval_map_metrics(M_i, Ms[i], Zs[i], deferred=(not ok_i)))
            P_r7 = (M_i @ H_sham) if (ok_i and M_i is not None) else None
        else:
            r7_stages.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
            P_r7 = None
    out["R7_sham"] = r7_stages

    # R8: Oracle predecessor (Evaluator-only reference bound: true P_{i-1})
    r8_stages = [r0_stages[0]]
    for i in range(1, K):
        M_i, ok_i, _ = svd_solve_right(Ps[i - 1] @ Xs[i], Ys[i])
        r8_stages.append(eval_map_metrics(M_i, Ms[i], Zs[i], deferred=(not ok_i)))
    out["R8_oracle_pred"] = r8_stages

    # R_direct_d_audit: standalone d canonical direct audits per novel stage (separate budget)
    r_dir_stages = [r0_stages[0]]
    V_eye = np.eye(d, dtype=np.float64)
    for i in range(1, K):
        E_dir = np.column_stack([
            sample_audit_slot_noise(split, family, family_seed, episode, i, slot, d, sigma)
            for slot in range(d)
        ])
        Y_dir = Ms[i] @ V_eye + E_dir
        M_i, ok_i, _ = svd_solve_right(V_eye, Y_dir)
        r_dir_stages.append(eval_map_metrics(M_i, Ms[i], Zs[i], deferred=(not ok_i)))
    out["D_direct_only_d"] = r_dir_stages

    # Optional R9: Joint Structured EIV nonlinear least squares (run incrementally for i=0..K-1)
    if run_r9:
        r9_stages = [r0_stages[0]]
        for i in range(1, K):
            Ms_sol, r9_info = solve_r9_joint_eiv(Xs[: i + 1], Ys[: i + 1], r2_Ms[: i + 1], sigma=sigma, max_nfev=80, tol=1e-9)
            m_entry = eval_map_metrics(Ms_sol[i], Ms[i], Zs[i], deferred=False)
            m_entry["r9_nfev"] = r9_info["nfev"]
            m_entry["r9_converged"] = r9_info["converged"]
            r9_stages.append(m_entry)
        out["R9_joint_eiv"] = r9_stages

    return out


def calibrate_dev_hyperparams(d: int) -> Dict[str, Any]:
    """Selects Ridge alpha_mult and TSVD rel_cutoff per dimension d strictly on DEV seeds."""
    kappa_list = [1.0, 10.0, 30.0, 100.0] if d == 4 else [1.0, 30.0]
    sigma_list = [0.001, 0.01] if d == 4 else [0.001]
    K = 4
    n = 2 * d
    kx = 1.0

    dev_episodes = []
    for fam in FAMILIES:
        for fseed in DEV_SEEDS:
            for ep_idx in range(4):
                dev_episodes.append((fam, fseed, ep_idx))

    ridge_scores: Dict[float, List[float]] = {a: [] for a in RIDGE_GRID}
    tsvd_scores: Dict[float, List[float]] = {c: [] for c in TSVD_GRID}

    for kappa in kappa_list:
        for sigma in sigma_list:
            for fam, fseed, ep_idx in dev_episodes:
                ep = generate_chain_episode("DEV", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
                Ms, Xs, Ys = ep["Ms"], ep["Xs"], ep["Ys"]
                for a in RIDGE_GRID:
                    M0, ok0, _ = ridge_solve_right(Xs[0], Ys[0], a)
                    P_p = M0 if ok0 else None
                    losses = []
                    for i in range(1, K):
                        if P_p is not None:
                            Mi, oki, _ = ridge_solve_right(P_p @ Xs[i], Ys[i], a)
                            losses.append(eval_map_metrics(Mi, Ms[i], deferred=(not oki))["bounded_loss"])
                            P_p = (Mi @ P_p) if (oki and Mi is not None) else None
                        else:
                            losses.append(1.0)
                    ridge_scores[a].append(float(np.mean(losses)))
                for c in TSVD_GRID:
                    M0, rk0, _, _ = tsvd_solve_right(Xs[0], Ys[0], c)
                    P_p = M0 if (M0 is not None and rk0 == d) else None
                    losses = []
                    for i in range(1, K):
                        if P_p is not None:
                            Mi, rki, _, _ = tsvd_solve_right(P_p @ Xs[i], Ys[i], c)
                            if Mi is not None and rki == d:
                                losses.append(eval_map_metrics(Mi, Ms[i], deferred=False)["bounded_loss"])
                                P_p = Mi @ P_p
                            else:
                                losses.append(1.0)
                                P_p = None
                        else:
                            losses.append(1.0)
                    tsvd_scores[c].append(float(np.mean(losses)))

    ridge_means = {str(a): float(np.mean(v)) for a, v in ridge_scores.items()}
    tsvd_means = {str(c): float(np.mean(v)) for c, v in tsvd_scores.items()}
    best_alpha = min(RIDGE_GRID, key=lambda a: (round(float(np.mean(ridge_scores[a])), 12), a))
    best_tsvd = min(TSVD_GRID, key=lambda c: (round(float(np.mean(tsvd_scores[c])), 12), c))
    return {
        "d": d,
        "dev_episodes_per_cell": len(dev_episodes),
        "dev_cells": [{"kappa": k, "sigma": s} for k in kappa_list for s in sigma_list],
        "ridge_grid_mean_bounded_loss": ridge_means,
        "selected_ridge_alpha_mult": best_alpha,
        "tsvd_grid_mean_bounded_loss": tsvd_means,
        "selected_tsvd_rel_cutoff": best_tsvd,
    }


def _aggregate_arm(records: List[List[Dict[str, Any]]], by_fam: Dict[str, List[float]], K: int = 4) -> Dict[str, Any]:
    """Aggregates per-episode novel-stage (stages 1..K-1) mean bounded loss, relF, competence."""
    novel_bloss = []
    novel_relf = []
    novel_op = []
    novel_exec_ok = []
    novel_comp_ok = []
    finite_cnt = 0
    total_cnt = 0
    for st_list in records:
        st_novel = st_list[1:K]
        ep_bloss = [s["bounded_loss"] for s in st_novel]
        novel_bloss.append(float(np.mean(ep_bloss)))
        for s in st_novel:
            total_cnt += 1
            if s["finite"] and not s["deferred"]:
                finite_cnt += 1
                novel_relf.append(s["relF"])
                novel_op.append(s["op_err"])
                novel_exec_ok.append(1.0 if s["exec_qualified"] else 0.0)
                novel_comp_ok.append(1.0 if s["full_competent"] else 0.0)
            else:
                novel_exec_ok.append(0.0)
                novel_comp_ok.append(0.0)
    return {
        "episodes": len(records),
        "novel_bounded_loss_summary": quantile_summary(novel_bloss),
        "novel_finite_relF_summary": quantile_summary(novel_relf),
        "novel_finite_op_summary": quantile_summary(novel_op),
        "novel_finite_fraction": float(finite_cnt) / float(max(total_cnt, 1)),
        "novel_exec_qualified_fraction": float(np.mean(novel_exec_ok)) if novel_exec_ok else 0.0,
        "novel_full_competent_fraction": float(np.mean(novel_comp_ok)) if novel_comp_ok else 0.0,
    }


def run_stage_b(
    root_dir: pathlib.Path,
    frozen_tuning: Dict[str, Any],
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    cells_spec: List[Dict[str, Any]] = []
    # 12 primary cells
    for kappa in (1.0, 10.0, 30.0, 100.0):
        for sigma in (0.0, 0.001, 0.01):
            cells_spec.append({
                "cell_id": f"P_d4_n8_kx1_k{int(kappa)}_s{sigma}",
                "tier": "primary",
                "d": 4,
                "K": 4,
                "n": 8,
                "kx": 1.0,
                "kappa": kappa,
                "sigma": sigma,
                "singular_last_zero": False,
                "run_r9": bool(sigma == 0.001 and kappa in (10.0, 30.0)),
            })
    # 11 stress cells
    for n in (4, 16):
        for kappa in (10.0, 30.0):
            cells_spec.append({
                "cell_id": f"S_d4_n{n}_kx1_k{int(kappa)}_s0.001",
                "tier": "stress_n",
                "d": 4, "K": 4, "n": n, "kx": 1.0, "kappa": kappa, "sigma": 0.001,
                "singular_last_zero": False, "run_r9": False,
            })
    for kappa in (10.0, 30.0):
        cells_spec.append({
            "cell_id": f"S_d4_n8_kx10_k{int(kappa)}_s0.001",
            "tier": "stress_kx",
            "d": 4, "K": 4, "n": 8, "kx": 10.0, "kappa": kappa, "sigma": 0.001,
            "singular_last_zero": False, "run_r9": False,
        })
    for kappa in (1.0, 30.0):
        for kx in (1.0, 10.0):
            cells_spec.append({
                "cell_id": f"S_d8_n16_kx{int(kx)}_k{int(kappa)}_s0.001",
                "tier": "stress_d8",
                "d": 8, "K": 4, "n": 16, "kx": kx, "kappa": kappa, "sigma": 0.001,
                "singular_last_zero": False, "run_r9": False,
            })
    cells_spec.append({
        "cell_id": "S_d4_n8_kx1_singular_rank_dm1_s0",
        "tier": "stress_singular",
        "d": 4, "K": 4, "n": 8, "kx": 1.0, "kappa": 10.0, "sigma": 0.0,
        "singular_last_zero": True, "run_r9": False,
    })

    cell_results: Dict[str, Any] = {}
    paired_contrasts: Dict[str, Any] = {}
    sample_rows: List[Dict[str, Any]] = []

    for cell in cells_spec:
        d = cell["d"]
        K = cell["K"]
        n = cell["n"]
        tune = frozen_tuning[f"d{d}"]
        ridge_a = tune["selected_ridge_alpha_mult"]
        tsvd_c = tune["selected_tsvd_rel_cutoff"]

        arm_names = [
            "R0_isolated", "R1_one_way", "R2_reciprocal_svd", "R3_product_only",
            "R5_ridge", "R6_tsvd", "R7_sham", "R8_oracle_pred",
            "R10_norm_projected", "D_direct_only_d",
        ]
        if cell["run_r9"]:
            arm_names.append("R9_joint_eiv")

        arm_records: Dict[str, List[List[Dict[str, Any]]]] = {a: [] for a in arm_names}
        fam_bloss: Dict[str, Dict[str, List[float]]] = {a: {f: [] for f in FAMILIES} for a in arm_names}
        r4_max_diffs: List[float] = []
        r2_joint_bloss: List[float] = []
        r3_joint_bloss: List[float] = []

        for fam in FAMILIES:
            fseed = EVAL_FAMILY_SEEDS[fam]
            for ep_idx in range(24):
                ep = generate_chain_episode(
                    "EVAL", fam, fseed, ep_idx, d, K, n,
                    cell["kappa"], cell["kx"], cell["sigma"],
                    singular_last_zero=cell["singular_last_zero"],
                )
                ep_res = run_stage_b_episode(
                    ep, "EVAL", fam, fseed, ep_idx, d, K, cell["sigma"],
                    ridge_a, tsvd_c, run_r9=cell["run_r9"],
                )
                for a in arm_names:
                    arm_records[a].append(ep_res[a])
                    fam_bloss[a][fam].append(float(np.mean([s["bounded_loss"] for s in ep_res[a][1:K]])))
                r4_max_diffs.append(ep_res["R4_max_abs_diff_vs_R2"])
                r2_joint_bloss.append(ep_res["R2_joint_prod"]["bounded_loss"])
                r3_joint_bloss.append(ep_res["R3_joint_prod"]["bounded_loss"])
                if ep_idx == 0 and fam in ("F1", "F5"):
                    sample_rows.append({
                        "cell_id": cell["cell_id"],
                        "family": fam,
                        "episode": ep_idx,
                        "R2_novel_relF": [s["relF"] for s in ep_res["R2_reciprocal_svd"][1:K]],
                        "R8_oracle_novel_relF": [s["relF"] for s in ep_res["R8_oracle_pred"][1:K]],
                        "R5_ridge_novel_relF": [s["relF"] for s in ep_res["R5_ridge"][1:K]],
                        "R9_novel_relF": [s["relF"] for s in ep_res.get("R9_joint_eiv", [{}] * K)[1:K]] if cell["run_r9"] else None,
                    })

        cell_summary = {
            "spec": cell,
            "arms": {a: _aggregate_arm(arm_records[a], fam_bloss[a], K) for a in arm_names},
            "R4_max_abs_diff_vs_R2": float(max(r4_max_diffs)),
            "R2_joint_prod_bounded_loss_mean": float(np.mean(r2_joint_bloss)),
            "R3_joint_prod_bounded_loss_mean": float(np.mean(r3_joint_bloss)),
        }
        # Clean check on sigma == 0 primary cells
        if cell["tier"] == "primary" and cell["sigma"] == 0.0:
            r2_relf_max = cell_summary["arms"]["R2_reciprocal_svd"]["novel_finite_relF_summary"]["max"]
            cell_summary["clean_r2_max_relF_le_1e7"] = bool(r2_relf_max is not None and r2_relf_max <= 1e-7)

        if cell["tier"] == "primary" and cell["sigma"] > 0.0:
            cid = cell["cell_id"]
            paired_contrasts[f"{cid}__R2_vs_R0"] = stratified_bootstrap_paired(
                fam_bloss["R2_reciprocal_svd"], fam_bloss["R0_isolated"], f"B_{cid}_R2_vs_R0"
            )
            paired_contrasts[f"{cid}__R2_vs_R8_oracle"] = stratified_bootstrap_paired(
                fam_bloss["R2_reciprocal_svd"], fam_bloss["R8_oracle_pred"], f"B_{cid}_R2_vs_R8"
            )
            paired_contrasts[f"{cid}__R2_vs_R7_sham"] = stratified_bootstrap_paired(
                fam_bloss["R2_reciprocal_svd"], fam_bloss["R7_sham"], f"B_{cid}_R2_vs_R7"
            )

        cell_results[cell["cell_id"]] = cell_summary

    bench_out = {
        "stage": "B",
        "primary_cell_count": sum(1 for c in cells_spec if c["tier"] == "primary"),
        "stress_cell_count": sum(1 for c in cells_spec if c["tier"] != "primary"),
        "cells": cell_results,
        "paired_contrasts": paired_contrasts,
    }
    write_json_checked(root_dir / "CONTINUOUS-ACQUISITION-BENCHMARKS.json", bench_out)
    write_jsonl_gz(root_dir / "STAGE-B-TRAJECTORY-SAMPLES.jsonl.gz", sample_rows)

    # Markdown summaries
    lines_rec = [
        "# Reciprocal vs Isolated Continuous Acquisition Analysis (Stage B)",
        "",
        "| Cell | `R2` Comp% | `R2` Med `relF` | `R0` Loss | `R2` Loss | `R7` Sham Loss | `R8` Oracle Loss | `R5` Ridge Loss | `D` Direct-d Comp% |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    lines_loc = [
        "# Inherited vs Local Error Breakdown (Stage B)",
        "",
        "| Cell | `R2` Mean `L` | `R8` Oracle Mean `L` | Excess (`R2 - R8`) [95% CI] | `R9` Joint EIV `L` | `R10` NormProj `L` |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for c in cells_spec:
        cid = c["cell_id"]
        cr = cell_results[cid]["arms"]
        r2 = cr["R2_reciprocal_svd"]
        r0 = cr["R0_isolated"]
        r7 = cr["R7_sham"]
        r8 = cr["R8_oracle_pred"]
        r5 = cr["R5_ridge"]
        dd = cr["D_direct_only_d"]
        med_r2 = f"{r2['novel_finite_relF_summary']['median']:.5f}" if r2['novel_finite_relF_summary']['median'] is not None else "N/A"
        lines_rec.append(
            f"| `{cid}` | `{100*r2['novel_full_competent_fraction']:.1f}%` | `{med_r2}` | `{r0['novel_bounded_loss_summary']['mean']:.4f}` | `{r2['novel_bounded_loss_summary']['mean']:.5f}` | `{r7['novel_bounded_loss_summary']['mean']:.4f}` | `{r8['novel_bounded_loss_summary']['mean']:.5f}` | `{r5['novel_bounded_loss_summary']['mean']:.5f}` | `{100*dd['novel_full_competent_fraction']:.1f}%` |"
        )
        r9_str = f"{cr['R9_joint_eiv']['novel_bounded_loss_summary']['mean']:.5f}" if "R9_joint_eiv" in cr else "-"
        r10_str = f"{cr['R10_norm_projected']['novel_bounded_loss_summary']['mean']:.5f}"
        pc_key = f"{cid}__R2_vs_R8_oracle"
        if pc_key in paired_contrasts:
            pc = paired_contrasts[pc_key]
            ex_str = f"{pc['mean_diff_A_minus_B']:.5f} [{pc['ci95_low']:.5f}, {pc['ci95_high']:.5f}]"
        else:
            diff_val = r2["novel_bounded_loss_summary"]["mean"] - r8["novel_bounded_loss_summary"]["mean"]
            ex_str = f"{diff_val:.5f}"
        lines_loc.append(
            f"| `{cid}` | `{r2['novel_bounded_loss_summary']['mean']:.5f}` | `{r8['novel_bounded_loss_summary']['mean']:.5f}` | `{ex_str}` | `{r9_str}` | `{r10_str}` |"
        )
    (root_dir / "RECIPROCAL-VS-ISOLATED-ANALYSIS.md").write_text("\n".join(lines_rec) + "\n", encoding="utf-8")
    (root_dir / "INHERITED-VS-LOCAL-ERROR-BREAKDOWN.md").write_text("\n".join(lines_loc) + "\n", encoding="utf-8")

    wall_s = time.perf_counter() - t0_w
    cpu_s = time.process_time() - t0_c
    if monitor is not None:
        monitor.record_stage("stage_b", wall_s, cpu_s, {"primary_cells": 12, "stress_cells": 11})
    return bench_out
