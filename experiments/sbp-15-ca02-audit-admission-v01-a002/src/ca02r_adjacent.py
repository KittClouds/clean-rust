"""CA-2R Stage R1: Repaired Adjacent-Factor Acquisition (12 Primary + 11 Stress Cells),
Actual LearnerWorker Execution for Ordinary Acquisition, R9 Adjacent Joint EIV, and Partial Rank-3 Execution.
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

import json
import math
import pathlib
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from ca02r_common import (
    DEV_SEEDS,
    EVAL_FAMILY_SEEDS,
    FAMILIES,
    RCOND_FIXED,
    TOPOLOGY_ADJACENT,
    ResourceLedgerMonitor,
    append_exposure_event,
    eval_map_metrics,
    norm_project_sqrt_d,
    quantile_summary,
    ridge_solve_right,
    sample_sham_unitaries,
    svd_solve_right,
    tsvd_solve_right,
    write_json_checked,
    write_jsonl,
)
from ca02r_topology import generate_paired_world, independent_verify_tapes
from stage_p_worker_abi import LearnerWorker, encode_observation_wire

RIDGE_GRID = [0.0, 1e-6, 1e-4, 0.01, 0.1]
TSVD_GRID = [1e-12, 1e-4, 0.001, 0.01, 0.05]


def solve_r9_adjacent_joint_eiv(
    Xs: List[np.ndarray],
    Ys: List[np.ndarray],
    init_Ms: List[Optional[np.ndarray]],
    sigma: float,
    audit_Vs: Optional[List[Optional[np.ndarray]]] = None,
    audit_Ys: Optional[List[Optional[np.ndarray]]] = None,
    max_nfev: int = 80,
    tol: float = 1e-9,
) -> Tuple[List[np.ndarray], Dict[str, Any]]:
    """Pre-freeze NumPy damped analytic-Jacobian LM solver for ADJACENT_FACTOR joint EIV:
    P_0 = M_0, P_j = M_j @ M_{j-1} (j >= 1). Does NOT claim algorithmic equivalence to SciPy TRF.
    """
    k_cur = len(Xs)
    d = Xs[0].shape[0]
    inv_std = 1.0 / max(float(sigma), 1e-12) if sigma > 0.0 else 1.0
    M_cur = [
        (m.copy() if (m is not None and np.all(np.isfinite(m))) else np.eye(d, dtype=np.float64))
        for m in init_Ms
    ]
    n_params = k_cur * d * d

    def _eval(M_list: List[np.ndarray]) -> Tuple[np.ndarray, np.ndarray]:
        res_parts: List[np.ndarray] = []
        jac_rows: List[np.ndarray] = []
        for j in range(k_cur):
            X_j = Xs[j]
            n_j = X_j.shape[1]
            P_j = M_list[0] if j == 0 else (M_list[j] @ M_list[j - 1])
            r_j = ((P_j @ X_j - Ys[j]) * inv_std).reshape(-1, order="F")
            res_parts.append(r_j)
            J_j = np.zeros((d * n_j, n_params), dtype=np.float64)
            if j == 0:
                J_j[:, : d * d] = np.kron(X_j.T, np.eye(d)) * inv_std
            else:
                # P_j = M_j @ M_{j-1}: d vec(M_j M_{j-1} X_j) / d vec(M_{j-1}) = (X_j^T kron M_j)
                c_prev = (j - 1) * d * d
                c_cur = j * d * d
                J_j[:, c_prev : c_prev + d * d] = np.kron(X_j.T, M_list[j]) * inv_std
                J_j[:, c_cur : c_cur + d * d] = np.kron((M_list[j - 1] @ X_j).T, np.eye(d)) * inv_std
            jac_rows.append(J_j)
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
    r, J = _eval(M_cur)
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
        accepted = False
        for _ in range(8):
            if nfev >= max_nfev:
                break
            try:
                step = -np.linalg.solve(H + lam * np.diag(diag_h), g)
            except np.linalg.LinAlgError:
                lam *= 10.0
                continue
            if float(np.linalg.norm(step)) <= tol * (tol + float(np.linalg.norm(theta))):
                converged = True
                reason = "xtol"
                break
            theta_cand = theta + step
            M_cand = [theta_cand[m * d * d : (m + 1) * d * d].reshape((d, d), order="F") for m in range(k_cur)]
            r_cand, J_cand = _eval(M_cand)
            nfev += 1
            cost_cand = 0.5 * float(np.dot(r_cand, r_cand))
            if cost_cand < cost:
                rel_red = (cost - cost_cand) / max(cost, 1e-15)
                theta, M_cur, r, J, cost = theta_cand, M_cand, r_cand, J_cand, cost_cand
                lam = max(lam * 0.3, 1e-12)
                accepted = True
                if rel_red <= tol:
                    converged = True
                    reason = "ftol"
                break
            lam *= 5.0
        if converged or (not accepted and lam > 1e12):
            if not converged:
                reason = "trust_region_stalled"
            break
    return M_cur, {"nfev": nfev, "converged": converged, "reason": reason, "final_cost": cost}


def verify_r9_finite_diff_jacobian() -> Dict[str, Any]:
    """Preflight R0.12 check: verifies R9 analytic Jacobian against central finite differences & small exact fixture."""
    d, K, n = 2, 3, 4
    w = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, d, K, n, 10.0, 1.0, 0.001)
    Xs, Ys = w["Xs"], w["Ys_adj"]
    M_test = [m + 0.02 for m in w["Ms"]]
    inv_std = 1000.0

    def _eval_res(M_list: List[np.ndarray]) -> np.ndarray:
        parts = []
        for j in range(K):
            Pj = M_list[0] if j == 0 else (M_list[j] @ M_list[j - 1])
            parts.append(((Pj @ Xs[j] - Ys[j]) * inv_std).reshape(-1, order="F"))
        return np.concatenate(parts)

    # Analytic Jacobian built with exact same structure
    n_params = K * d * d
    jac_rows = []
    for j in range(K):
        J_j = np.zeros((d * n, n_params), dtype=np.float64)
        if j == 0:
            J_j[:, : d * d] = np.kron(Xs[j].T, np.eye(d)) * inv_std
        else:
            c0, c1 = (j - 1) * d * d, j * d * d
            J_j[:, c0 : c0 + d * d] = np.kron(Xs[j].T, M_test[j]) * inv_std
            J_j[:, c1 : c1 + d * d] = np.kron((M_test[j - 1] @ Xs[j]).T, np.eye(d)) * inv_std
        jac_rows.append(J_j)
    J_ana = np.vstack(jac_rows)
    theta = np.concatenate([m.reshape(-1, order="F") for m in M_test])
    J_fd = np.zeros_like(J_ana)
    eps = 1e-7
    for p in range(n_params):
        e = np.zeros_like(theta); e[p] = eps
        tp, tm = theta + e, theta - e
        Mp = [tp[m * d * d : (m + 1) * d * d].reshape((d, d), order="F") for m in range(K)]
        Mm = [tm[m * d * d : (m + 1) * d * d].reshape((d, d), order="F") for m in range(K)]
        J_fd[:, p] = (_eval_res(Mp) - _eval_res(Mm)) / (2.0 * eps)
    rel_jac_err = float(np.linalg.norm(J_ana - J_fd, ord="fro") / max(np.linalg.norm(J_fd, ord="fro"), 1e-15))

    # Small noiseless exact fixture
    w_clean = generate_paired_world("DEV", "F1", DEV_SEEDS[0], 0, d, K, n, 10.0, 1.0, 0.0)
    Ms_sol, r9_info = solve_r9_adjacent_joint_eiv(w_clean["Xs"], w_clean["Ys_adj"], [m + 0.05 for m in w_clean["Ms"]], sigma=0.0)
    max_fix_err = max(eval_map_metrics(Ms_sol[i], w_clean["Ms"][i])["relF"] for i in range(K))
    return {
        "jacobian_rel_fd_diff": rel_jac_err,
        "clean_fixture_max_relF": max_fix_err,
        "clean_fixture_info": r9_info,
        "pass": bool(rel_jac_err <= 1e-7 and max_fix_err <= 1e-7),
    }


def _run_worker_adjacent_chain(
    ep: Dict[str, Any],
    d: int,
    K: int,
    sigma: float,
    ep_tag: str,
) -> Dict[str, Any]:
    """Executes actual stateful LearnerWorker A<->B reciprocal chain in ADJACENT_FACTOR topology."""
    Ms, Xs, Ys_adj, Zs = ep["Ms"], ep["Xs"], ep["Ys_adj"], ep["Zs"]
    wA = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=0)
    wB = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=0)

    M_hats: List[Optional[np.ndarray]] = []
    stage_mets: List[Dict[str, Any]] = []
    bridge_receipts: List[Dict[str, Any]] = []
    retention_ok_all = True

    # Stage 0 (A acquires M0 directly)
    o0 = encode_observation_wire(f"obs0_{ep_tag}", "eval", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys_adj[0], 1.0, sigma)
    wA.ingest_observation_bytes(o0)
    sf0 = wA.shadow_fit_target("M0", solver_mode="svd")
    cm0 = wA.commit_shadow("M0", uncertainty_record={"sigma": sigma})
    H0 = wA.export_public_read_view("M0").get("coeff_matrix") if cm0["ok"] else None
    M_hats.append(H0)
    stage_mets.append(eval_map_metrics(H0, Ms[0], Zs[0], deferred=(not cm0["ok"])))
    if cm0["ok"] and not cm0["retention"]["ok"]:
        retention_ok_all = False

    for i in range(1, K):
        role_rec = "B" if i % 2 == 1 else "A"
        donor_w = wA if role_rec == "B" else wB
        rec_w = wB if role_rec == "B" else wA
        rec_w.advance_generation(i)
        prev_tid = f"M{i-1}"
        cur_tid = f"M{i}"
        if prev_tid not in donor_w.own_factors:
            stage_mets.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
            M_hats.append(None)
            continue
        br_bytes = donor_w.export_bridge_bytes(prev_tid, role_rec, version=i)
        adm = rec_w.admit_bridge_bytes(br_bytes, expected_predecessor_target=prev_tid)
        oi = encode_observation_wire(f"obs{i}_{ep_tag}", "eval", role_rec, cur_tid, TOPOLOGY_ADJACENT, i, i + 1, "composite", Xs[i], Ys_adj[i], float(i + 1), sigma)
        rec_w.ingest_observation_bytes(oi)
        sfi = rec_w.shadow_fit_target(cur_tid, solver_mode="svd", bridge_target_id=prev_tid)
        cmi = rec_w.commit_shadow(cur_tid, uncertainty_record={"sigma": sigma}) if sfi["ok"] else {"ok": False}
        Hi = rec_w.export_public_read_view(cur_tid).get("coeff_matrix") if cmi["ok"] else None
        M_hats.append(Hi)
        stage_mets.append(eval_map_metrics(Hi, Ms[i], Zs[i], deferred=(not cmi["ok"])))
        if cmi["ok"] and not cmi["retention"]["ok"]:
            retention_ok_all = False
        bridge_receipts.append({
            "stage": i,
            "bridge_bytes": len(br_bytes),
            "admitted": adm["accepted"],
            "bridge_used_id": sfi.get("bridge_used_id"),
            "admitted_id": adm.get("bridge_id"),
        })

    return {
        "M_hats": M_hats,
        "stage_metrics": stage_mets,
        "bridge_receipts": bridge_receipts,
        "retention_ok": retention_ok_all,
        "ext_bytes": wA.counters["external_obs_bytes_in"] + wB.counters["external_obs_bytes_in"],
        "bridge_bytes": wA.counters["bridge_bytes_in"] + wB.counters["bridge_bytes_in"],
    }


def calibrate_dev_adjacent(d: int, root_dir: pathlib.Path) -> Dict[str, Any]:
    """Calibrates Ridge & TSVD on fresh DEV seeds [10111, 10222, 10333] under ADJACENT_FACTOR."""
    kappas = [1.0, 10.0, 30.0, 100.0] if d == 4 else [1.0, 30.0]
    sigmas = [0.001, 0.01] if d == 4 else [0.001]
    K, n, kx = 4, 2 * d, 1.0
    ridge_scores: Dict[float, List[float]] = {a: [] for a in RIDGE_GRID}
    tsvd_scores: Dict[float, List[float]] = {c: [] for c in TSVD_GRID}
    ledger_rows: List[Dict[str, Any]] = []

    for kappa in kappas:
        for sigma in sigmas:
            append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "DEV", "R0_dev_cal", f"DEV_d{d}_k{int(kappa)}_s{sigma}", TOPOLOGY_ADJACENT, 60)
            for fam in FAMILIES:
                for fseed in DEV_SEEDS:
                    for ep_idx in range(4):
                        w = generate_paired_world("DEV", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma)
                        Ms, Xs, Ys = w["Ms"], w["Xs"], w["Ys_adj"]
                        for a in RIDGE_GRID:
                            H_prev, ok0, _ = ridge_solve_right(Xs[0], Ys[0], a)
                            losses = []
                            for i in range(1, K):
                                if H_prev is not None and ok0:
                                    Hi, oki, _ = ridge_solve_right(H_prev @ Xs[i], Ys[i], a)
                                    losses.append(eval_map_metrics(Hi, Ms[i], deferred=(not oki))["bounded_loss"])
                                    H_prev = Hi if oki else None
                                else:
                                    losses.append(1.0)
                            ridge_scores[a].append(float(np.mean(losses)))
                        for c in TSVD_GRID:
                            H_prev, rk0, _, _ = tsvd_solve_right(Xs[0], Ys[0], c)
                            if H_prev is None or rk0 < d:
                                H_prev = None
                            losses = []
                            for i in range(1, K):
                                if H_prev is not None:
                                    Hi, rki, _, _ = tsvd_solve_right(H_prev @ Xs[i], Ys[i], c)
                                    if Hi is not None and rki == d:
                                        losses.append(eval_map_metrics(Hi, Ms[i], deferred=False)["bounded_loss"])
                                        H_prev = Hi
                                    else:
                                        losses.append(1.0)
                                        H_prev = None
                                else:
                                    losses.append(1.0)
                            tsvd_scores[c].append(float(np.mean(losses)))

    r_means = {str(a): float(np.mean(v)) for a, v in ridge_scores.items()}
    t_means = {str(c): float(np.mean(v)) for c, v in tsvd_scores.items()}
    best_a = min(RIDGE_GRID, key=lambda a: (round(float(np.mean(ridge_scores[a])), 12), a))
    best_c = min(TSVD_GRID, key=lambda c: (round(float(np.mean(tsvd_scores[c])), 12), c))
    ledger_rows.append({"d": d, "ridge_means": r_means, "selected_ridge": best_a, "tsvd_means": t_means, "selected_tsvd": best_c})
    return {
        "d": d,
        "ridge_means": r_means,
        "selected_ridge_alpha_mult": best_a,
        "tsvd_means": t_means,
        "selected_tsvd_rel_cutoff": best_c,
        "ledger_rows": ledger_rows,
    }


def _aggregate_arm(ep_stage_lists: List[List[Dict[str, Any]]], K: int = 4) -> Dict[str, Any]:
    novel_bloss = []
    novel_relf = []
    novel_op = []
    novel_comp = []
    joint_comp = []
    for st in ep_stage_lists:
        nov = st[1:K]
        novel_bloss.append(float(np.mean([s["bounded_loss"] for s in nov])))
        for s in nov:
            if s["finite"] and not s["deferred"]:
                novel_relf.append(s["relF"])
                novel_op.append(s["op_err"])
            novel_comp.append(1.0 if s["full_competent"] else 0.0)
        joint_comp.append(1.0 if all(s["full_competent"] for s in st[:K]) else 0.0)
    return {
        "episodes": len(ep_stage_lists),
        "novel_bounded_loss_mean": float(np.mean(novel_bloss)),
        "novel_relF_summary": quantile_summary(novel_relf),
        "novel_op_summary": quantile_summary(novel_op),
        "novel_full_competent_fraction": float(np.mean(novel_comp)),
        "joint_4stage_competent_fraction": float(np.mean(joint_comp)),
    }


def run_stage_r1(
    root_dir: pathlib.Path,
    eval_seeds: Dict[str, int],
    frozen_tuning: Dict[str, Any],
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()

    cells_spec: List[Dict[str, Any]] = []
    for kappa in (1.0, 10.0, 30.0, 100.0):
        for sigma in (0.0, 0.001, 0.01):
            cells_spec.append({
                "cell_id": f"ADJ_P_d4_n8_kx1_k{int(kappa)}_s{sigma}",
                "tier": "primary", "d": 4, "K": 4, "n": 8, "kx": 1.0,
                "kappa": kappa, "sigma": sigma, "singular_rank": None,
                "run_r9": bool(sigma == 0.001 and kappa in (10.0, 30.0)),
            })
    for n in (4, 16):
        for kappa in (10.0, 30.0):
            cells_spec.append({
                "cell_id": f"ADJ_S_d4_n{n}_kx1_k{int(kappa)}_s0.001",
                "tier": "stress_n", "d": 4, "K": 4, "n": n, "kx": 1.0,
                "kappa": kappa, "sigma": 0.001, "singular_rank": None, "run_r9": False,
            })
    for kappa in (10.0, 30.0):
        cells_spec.append({
            "cell_id": f"ADJ_S_d4_n8_kx10_k{int(kappa)}_s0.001",
            "tier": "stress_kx", "d": 4, "K": 4, "n": 8, "kx": 10.0,
            "kappa": kappa, "sigma": 0.001, "singular_rank": None, "run_r9": False,
        })
    for kappa in (1.0, 30.0):
        for kx in (1.0, 10.0):
            cells_spec.append({
                "cell_id": f"ADJ_S_d8_n16_kx{int(kx)}_k{int(kappa)}_s0.001",
                "tier": "stress_d8", "d": 8, "K": 4, "n": 16, "kx": kx,
                "kappa": kappa, "sigma": 0.001, "singular_rank": None, "run_r9": False,
            })
    cells_spec.append({
        "cell_id": "ADJ_S_d4_n8_kx1_singular_rank3_s0",
        "tier": "stress_singular", "d": 4, "K": 4, "n": 8, "kx": 1.0,
        "kappa": 10.0, "sigma": 0.0, "singular_rank": 3, "run_r9": False,
    })

    cell_results: Dict[str, Any] = {}
    sample_trajs: List[Dict[str, Any]] = []
    partial_receipts: List[Dict[str, Any]] = []
    clean_failures: List[str] = []
    gen_verif_failures = 0

    for c_idx, cell in enumerate(cells_spec):
        d, K, n = cell["d"], cell["K"], cell["n"]
        sigma, kappa, kx = cell["sigma"], cell["kappa"], cell["kx"]
        tune = frozen_tuning[f"d{d}"]
        ridge_a = tune["selected_ridge_alpha_mult"]
        tsvd_c = tune["selected_tsvd_rel_cutoff"]

        append_exposure_event(root_dir / "EXPOSURE-LEDGER.jsonl", "EVAL", "R1_adjacent", cell["cell_id"], TOPOLOGY_ADJACENT, 120)
        if monitor:
            monitor.alloc_acquire(f"r1_cell_{c_idx}", "ca02r_adjacent", 120 * K * d * d * 8)

        arms = ["R0_isolated", "R1_one_way", "R2_reciprocal_worker", "R3_product_only", "R4b_central_seq", "R5_ridge", "R6_tsvd", "R7_sham", "R8_oracle_adjacent", "R10_norm_proj"]
        if cell["run_r9"]:
            arms.append("R9_joint_eiv")
        arm_ep_lists: Dict[str, List[List[Dict[str, Any]]]] = {a: [] for a in arms}
        max_r4_diff = 0.0
        retention_all_ok = True
        ext_bytes_list, br_bytes_list = [], []

        for fam in FAMILIES:
            fseed = eval_seeds[fam]
            for ep_idx in range(24):
                w = generate_paired_world("EVAL", fam, fseed, ep_idx, d, K, n, kappa, kx, sigma, singular_rank_m0=cell["singular_rank"])
                ok_g, _ = independent_verify_tapes(w["Ms"], w["Xs"], w["Es"], w["Ys_adj"], TOPOLOGY_ADJACENT)
                if not ok_g:
                    gen_verif_failures += 1
                Ms, Xs, Ys, Zs = w["Ms"], w["Xs"], w["Ys_adj"], w["Zs"]

                # R2 via actual LearnerWorker A/B state machine
                r2_w = _run_worker_adjacent_chain(w, d, K, sigma, f"{cell['cell_id']}_{fam}_{ep_idx}")
                arm_ep_lists["R2_reciprocal_worker"].append(r2_w["stage_metrics"])
                if not r2_w["retention_ok"]:
                    retention_all_ok = False
                ext_bytes_list.append(r2_w["ext_bytes"])
                br_bytes_list.append(r2_w["bridge_bytes"])
                M_hats_r2 = r2_w["M_hats"]

                if cell["tier"] == "primary" and sigma == 0.0:
                    for st_i, sm in enumerate(r2_w["stage_metrics"]):
                        if not sm["finite"] or sm["relF"] > 1e-7:
                            clean_failures.append(f"{cell['cell_id']}_{fam}_{ep_idx}_s{st_i}:relF={sm['relF']}")

                # Partial acquisition execution in singular rank-3 lane (M0 rank-3 full-domain commit; M1 partial rank-3 commit)
                if cell["tier"] == "stress_singular":
                    wA_p = LearnerWorker("A", d, TOPOLOGY_ADJACENT, max_generation=0)
                    wB_p = LearnerWorker("B", d, TOPOLOGY_ADJACENT, max_generation=1)
                    wA_p.ingest_observation_bytes(encode_observation_wire(f"sp0_{fam}_{ep_idx}", "eval", "A", "M0", TOPOLOGY_ADJACENT, 0, 1, "direct", Xs[0], Ys[0], 1.0, 0.0))
                    sf_m0 = wA_p.shadow_fit_target("M0", solver_mode="svd")
                    cm_m0 = wA_p.commit_shadow("M0")
                    H0_p = wA_p.export_public_read_view("M0")["coeff_matrix"]
                    sv_h0 = np.linalg.svd(H0_p, compute_uv=False)
                    _, _, Vt_h0 = np.linalg.svd(H0_p)
                    h0_rk = int(np.sum(sv_h0 > 1e-10 * sv_h0[0]))
                    h0_right_null_out = float(np.linalg.norm(H0_p @ Vt_h0[-1]))
                    m0_relf = eval_map_metrics(H0_p, Ms[0])["relF"]
                    br_m0 = wA_p.export_bridge_bytes("M0", "B", version=1)
                    adm_m0 = wB_p.admit_bridge_bytes(br_m0, expected_predecessor_target="M0")
                    wB_p.ingest_observation_bytes(encode_observation_wire(f"sp1_{fam}_{ep_idx}", "eval", "B", "M1", TOPOLOGY_ADJACENT, 1, 2, "composite", Xs[1], Ys[1], 2.0, 0.0))
                    Z1_mat = wB_p.admitted_bridges["M0"]["coeff_matrix"] @ Xs[1]
                    sv_z1 = np.linalg.svd(Z1_mat, compute_uv=False)
                    z1_rk = int(np.sum(sv_z1 > 1e-6 * sv_z1[0]))
                    sf_m1 = wB_p.shadow_fit_target("M1", solver_mode="tsvd", bridge_target_id="M0", extra_param=1e-6, materialize_partial=True)
                    cm_m1 = wB_p.commit_shadow("M1", allow_partial=True)
                    pc = wB_p.partial_commits["M1"]
                    P_sup = pc["projector"]
                    proj_sym = float(np.linalg.norm(P_sup - P_sup.T, ord="fro"))
                    proj_idem = float(np.linalg.norm(P_sup @ P_sup - P_sup, ord="fro"))
                    proj_rk = int(np.linalg.matrix_rank(P_sup, tol=1e-10))
                    proj_span_res = float(np.linalg.norm(P_sup @ Z1_mat - Z1_mat, ord="fro") / max(float(np.linalg.norm(Z1_mat, ord="fro")), 1e-15))
                    U_r = pc["U_kept"]
                    mix_sup = U_r[:, 0] + 0.5 * U_r[:, 1] - 0.3 * U_r[:, 2]
                    mix_sup = mix_sup / np.linalg.norm(mix_sup)
                    sup_probes = [U_r[:, 0], U_r[:, 1], U_r[:, 2], mix_sup, np.zeros(d)]
                    sup_errs = []
                    sup_ok = True
                    for qv in sup_probes:
                        qr = wB_p.execute_partial_query("M1", qv)
                        sup_ok = sup_ok and bool(qr["ok"])
                        ref_y = Ms[1] @ qv
                        rel_e = float(np.linalg.norm(np.asarray(qr["y"]) - ref_y) / max(float(np.linalg.norm(ref_y)), 1.0)) if qr["ok"] else 1.0
                        sup_errs.append(rel_e)
                    U_lnull, _, _ = np.linalg.svd(np.eye(d) - P_sup)
                    u_orth = U_lnull[:, 0]
                    mix_unsup = (U_r[:, 0] + 0.25 * u_orth); mix_unsup = mix_unsup / np.linalg.norm(mix_unsup)
                    q_out_orth = wB_p.execute_partial_query("M1", u_orth)
                    q_out_mix = wB_p.execute_partial_query("M1", mix_unsup)
                    unsup_rej = (not q_out_orth["ok"] and q_out_orth["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION") and (not q_out_mix["ok"] and q_out_mix["code"] == "UNSUPPORTED_SUBSPACE_DIRECTION")
                    try:
                        wB_p.export_bridge_bytes("M1", "A", version=2)
                        bridge_blocked = False
                    except KeyError:
                        bridge_blocked = True
                    m0_ret = wA_p.verify_retention()
                    if ep_idx == 0:
                        partial_receipts.append({
                            "cell_id": cell["cell_id"], "family": fam, "ep": ep_idx,
                            "M0_support_rank": int(np.linalg.matrix_rank(Xs[0], tol=1e-10)),
                            "M0_transform_rank": h0_rk,
                            "M0_identification_status": "Complete" if ("M0" in wA_p.own_factors and "M0" not in wA_p.partial_commits) else "Unexpected",
                            "M0_relF": m0_relf,
                            "M0_right_null_output_norm": h0_right_null_out,
                            "bridge_admitted": bool(adm_m0["accepted"]),
                            "M1_design_rank": z1_rk,
                            "M1_identification_status": "Partial" if ("M1" in wB_p.partial_commits and "M1" not in wB_p.own_factors) else "Unexpected",
                            "M1_identified_dim": pc["kept_rank"],
                            "M1_dimensional_coverage": pc["kept_rank"] / float(d),
                            "M1_unrestricted_competence": "Not established",
                            "tsvd_fixture_cutoff_rel": 1e-6,
                            "projector_sym_err": proj_sym, "projector_idem_err": proj_idem, "projector_rank": proj_rk, "projector_span_res": proj_span_res,
                            "supported_probes_all_ok": bool(sup_ok and max(sup_errs) <= 1e-10),
                            "supported_max_scaled_err": max(sup_errs),
                            "unsupported_probes_all_rejected": unsup_rej,
                            "downstream_bridge_blocked": bridge_blocked,
                            "M0_retention_max_diff": m0_ret["max_abs_diff"],
                            "in_domain_ok": bool(sup_ok and max(sup_errs) <= 1e-10),
                            "outside_rejected": unsup_rej,
                            "projector": P_sup.tolist(),
                            "coeff_matrix": pc["coeff_matrix"].tolist(),
                        })

                # Comparators R0, R1, R3, R4b, R5, R6, R7, R8, R10
                M0_hat = M_hats_r2[0]
                m0_met = r2_w["stage_metrics"][0]
                arm_ep_lists["R0_isolated"].append([m0_met] + [eval_map_metrics(None, Ms[i], Zs[i], deferred=True) for i in range(1, K)])

                m1_r1, ok1_r1, _ = svd_solve_right(M0_hat @ Xs[1], Ys[1]) if M0_hat is not None else (None, False, {})
                arm_ep_lists["R1_one_way"].append([m0_met, eval_map_metrics(m1_r1, Ms[1], Zs[1], deferred=(not ok1_r1))] + [eval_map_metrics(None, Ms[i], Zs[i], deferred=True) for i in range(2, K)])

                r3_l = [m0_met]
                for i in range(1, K):
                    r3_l.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
                arm_ep_lists["R3_product_only"].append(r3_l)

                # R4b central sequential
                M_c_prev, ok_c, _ = svd_solve_right(Xs[0], Ys[0])
                r4_l = [eval_map_metrics(M_c_prev, Ms[0], Zs[0], deferred=(not ok_c))]
                for i in range(1, K):
                    if M_c_prev is not None and ok_c:
                        Mi_c, ok_c, _ = svd_solve_right(M_c_prev @ Xs[i], Ys[i])
                        r4_l.append(eval_map_metrics(Mi_c, Ms[i], Zs[i], deferred=(not ok_c)))
                        if ok_c and Mi_c is not None and M_hats_r2[i] is not None:
                            max_r4_diff = max(max_r4_diff, float(np.max(np.abs(Mi_c - M_hats_r2[i]))))
                        M_c_prev = Mi_c if ok_c else None
                    else:
                        r4_l.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
                arm_ep_lists["R4b_central_seq"].append(r4_l)

                # R5 Ridge
                M_rp, ok_rp, _ = ridge_solve_right(Xs[0], Ys[0], ridge_a)
                r5_l = [eval_map_metrics(M_rp, Ms[0], Zs[0], deferred=(not ok_rp))]
                for i in range(1, K):
                    if M_rp is not None and ok_rp:
                        Mi_r, ok_rp, _ = ridge_solve_right(M_rp @ Xs[i], Ys[i], ridge_a)
                        r5_l.append(eval_map_metrics(Mi_r, Ms[i], Zs[i], deferred=(not ok_rp)))
                        M_rp = Mi_r if ok_rp else None
                    else:
                        r5_l.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
                arm_ep_lists["R5_ridge"].append(r5_l)

                # R6 TSVD
                M_tp, rk_t, _, _ = tsvd_solve_right(Xs[0], Ys[0], tsvd_c)
                ok_tp = (M_tp is not None and rk_t == d)
                r6_l = [eval_map_metrics(M_tp if ok_tp else None, Ms[0], Zs[0], deferred=(not ok_tp))]
                for i in range(1, K):
                    if ok_tp and M_tp is not None:
                        Mi_t, rk_t, _, _ = tsvd_solve_right(M_tp @ Xs[i], Ys[i], tsvd_c)
                        ok_tp = (Mi_t is not None and rk_t == d)
                        r6_l.append(eval_map_metrics(Mi_t if ok_tp else None, Ms[i], Zs[i], deferred=(not ok_tp)))
                        M_tp = Mi_t if ok_tp else None
                    else:
                        r6_l.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
                arm_ep_lists["R6_tsvd"].append(r6_l)

                # R7 Sham
                M_sp = M0_hat
                r7_l = [m0_met]
                for i in range(1, K):
                    if M_sp is not None:
                        sv_p = np.linalg.svd(M_sp, compute_uv=False)
                        Us, Vs = sample_sham_unitaries("EVAL", fam, fseed, ep_idx, i, d)
                        H_sh = (Us * sv_p[None, :]) @ Vs.T
                        Mi_s, ok_s, _ = svd_solve_right(H_sh @ Xs[i], Ys[i])
                        r7_l.append(eval_map_metrics(Mi_s, Ms[i], Zs[i], deferred=(not ok_s)))
                        M_sp = Mi_s if ok_s else None
                    else:
                        r7_l.append(eval_map_metrics(None, Ms[i], Zs[i], deferred=True))
                arm_ep_lists["R7_sham"].append(r7_l)

                # R8 Oracle TRUE ADJACENT M[i-1] (NOT cumulative C[i-1]!)
                r8_l = [m0_met]
                for i in range(1, K):
                    Mi_o, ok_o, _ = svd_solve_right(Ms[i - 1] @ Xs[i], Ys[i])
                    r8_l.append(eval_map_metrics(Mi_o, Ms[i], Zs[i], deferred=(not ok_o)))
                arm_ep_lists["R8_oracle_adjacent"].append(r8_l)

                # R10 NormProj
                arm_ep_lists["R10_norm_proj"].append([
                    eval_map_metrics(norm_project_sqrt_d(M_hats_r2[i]) if M_hats_r2[i] is not None else None, Ms[i], Zs[i], deferred=(M_hats_r2[i] is None))
                    for i in range(K)
                ])

                # R9 Joint EIV (adjacent objective P_j = M_j @ M_{j-1})
                if cell["run_r9"]:
                    r9_l = [m0_met]
                    for i in range(1, K):
                        Ms_r9, _ = solve_r9_adjacent_joint_eiv(Xs[: i + 1], Ys[: i + 1], M_hats_r2[: i + 1], sigma=sigma)
                        r9_l.append(eval_map_metrics(Ms_r9[i], Ms[i], Zs[i], deferred=False))
                    arm_ep_lists["R9_joint_eiv"].append(r9_l)

                if ep_idx == 0 and fam in ("F1", "F5"):
                    sample_trajs.append({
                        "cell_id": cell["cell_id"], "topology": TOPOLOGY_ADJACENT, "family": fam, "ep": ep_idx,
                        "R2_stage_relF": [s["relF"] for s in r2_w["stage_metrics"]],
                        "R8_oracle_adj_stage_relF": [s["relF"] for s in r8_l],
                        "R9_stage_relF": [s["relF"] for s in arm_ep_lists["R9_joint_eiv"][-1]] if cell["run_r9"] else None,
                    })

        if monitor:
            monitor.alloc_release(f"r1_cell_{c_idx}", "ca02r_adjacent")

        cell_results[cell["cell_id"]] = {
            "spec": cell,
            "R4_max_abs_diff_vs_R2": float(max_r4_diff),
            "retention_all_ok": retention_all_ok,
            "mean_external_bytes_R2": float(np.mean(ext_bytes_list)),
            "mean_bridge_bytes_R2": float(np.mean(br_bytes_list)),
            "arms": {a: _aggregate_arm(arm_ep_lists[a], K) for a in arms},
        }

    out = {
        "stage": "R1_ADJACENT_FACTOR",
        "primary_cells": sum(1 for c in cells_spec if c["tier"] == "primary"),
        "stress_cells": sum(1 for c in cells_spec if c["tier"] != "primary"),
        "generator_verif_failures": gen_verif_failures,
        "clean_480_all_exact_le_1e7": (len(clean_failures) == 0),
        "clean_failures_sample": clean_failures[:10],
        "cells": cell_results,
    }
    write_json_checked(root_dir / "ORDINARY-COMPARATOR-RESULTS.json", out)
    write_json_checked(root_dir / "CLEAN-ACQUISITION-VERIFIER.json", {
        "clean_480_all_exact": (len(clean_failures) == 0),
        "clean_failure_count": len(clean_failures),
        "generator_verif_failures": gen_verif_failures,
    })
    write_jsonl(root_dir / "ADJACENT-ACQUISITION-TRAJECTORIES.jsonl", sample_trajs)
    write_jsonl(root_dir / "PARTIAL-FUNCTION-EXECUTION-RECEIPTS.jsonl", partial_receipts)

    # Atlases
    lines = [
        "# Adjacent-Factor Acquisition Atlas (Stage R1)",
        "",
        f"- **Independent Generator Failures:** `{gen_verif_failures}` | **Clean `480` Chains (`relF <= 1e-7`):** `{len(clean_failures) == 0}`",
        "",
        "| Cell | `R2` Worker Comp% | `R2` Joint4% | `R2` Med `relF` | `R2` Loss | `R8` Adj Oracle Loss | `R5` Ridge Loss | `R7` Sham Loss |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for c in cells_spec:
        cid = c["cell_id"]
        ca = cell_results[cid]["arms"]
        r2, r8, r5, r7 = ca["R2_reciprocal_worker"], ca["R8_oracle_adjacent"], ca["R5_ridge"], ca["R7_sham"]
        med = f"{r2['novel_relF_summary']['median']:.5f}" if r2["novel_relF_summary"]["median"] is not None else "N/A"
        lines.append(
            f"| `{cid}` | `{100*r2['novel_full_competent_fraction']:.1f}%` | `{100*r2['joint_4stage_competent_fraction']:.1f}%` | `{med}` | `{r2['novel_bounded_loss_mean']:.5f}` | `{r8['novel_bounded_loss_mean']:.5f}` | `{r5['novel_bounded_loss_mean']:.5f}` | `{r7['novel_bounded_loss_mean']:.4f}` |"
        )
    (root_dir / "ADJACENT-FACTOR-ACQUISITION-ATLAS.md").write_text("\n".join(lines) + "\n", encoding="utf-8")

    (root_dir / "SUPPORT-AND-FUNCTION-GEOMETRY-ATLAS.md").write_text(
        "\n".join([
            "# Support & Function Geometry Atlas (Stage R1)",
            "",
            f"- **`n` Quantity Stress (`k=30, s=0.001`):** `n=4` (`R2` loss `{cell_results['ADJ_S_d4_n4_kx1_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`), `n=8` (`{cell_results['ADJ_P_d4_n8_kx1_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`), `n=16` (`{cell_results['ADJ_S_d4_n16_kx1_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`).",
            f"- **Support Conditioning (`kx=10, k=30, s=0.001`):** `{cell_results['ADJ_S_d4_n8_kx10_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`.",
            f"- **Dimensional `d=8` (`k=30, kx=1, s=0.001`):** comp `{100*cell_results['ADJ_S_d8_n16_kx1_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_full_competent_fraction']:.1f}%`, loss `{cell_results['ADJ_S_d8_n16_kx1_k30_s0.001']['arms']['R2_reciprocal_worker']['novel_bounded_loss_mean']:.5f}`.",
            f"- **Singular Rank-3 `M0` Partial Execution:** `{sum(1 for p in partial_receipts if p['in_domain_ok'] and p['outside_rejected'])}/{len(partial_receipts)}` verified valid-subspace execution & outside rejection (`UNSUPPORTED_SUBSPACE_DIRECTION`).",
            "",
        ]),
        encoding="utf-8",
    )

    if monitor:
        monitor.record_stage("stage_r1", time.perf_counter() - t0_w, time.process_time() - t0_c, {"cells": len(cells_spec)})
    return out
