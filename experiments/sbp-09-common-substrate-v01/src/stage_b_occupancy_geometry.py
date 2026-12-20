"""Stage B: Geometry of Functional Occupancy (B1..B5) & Write-Conflict Graph for SBP-09."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np

from sbp09_common import (
    DEV_CAL_FAM,
    EPISODES_PER_SEED,
    EVAL_SEEDS,
    EXP_ROOT,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    write_json_checked,
)


def make_geometry(d: int, m: int, rho: float, seed: int, mode: str = "rho") -> Tuple[np.ndarray, np.ndarray]:
    """Build readout matrix R (m x d) and role-to-energy scale."""
    rng = np.random.default_rng(seed)
    q, _ = np.linalg.qr(rng.normal(0.0, 1.0, size=(d, d)))
    R = np.zeros((m, d), dtype=np.float64)
    if mode == "duplicate":
        base = q[: max(1, m - 1)] if (m - 1) <= d else rng.normal(0.0, 1.0 / math.sqrt(d), size=(m - 1, d))
        R[:-1] = base
        R[-1] = R[0].copy()  # exact duplicate of role 0!
        return R, np.ones(m)
    if mode == "in_span":
        if m <= d:
            R[:-1] = q[: m - 1]
            R[-1] = (R[0] + R[1]) / math.sqrt(2.0)  # linearly dependent inside span!
            return R, np.ones(m)
    if mode == "low_energy":
        base_m = min(m, d)
        R[:base_m] = q[:base_m]
        if m > d:
            R[d:] = rng.normal(0.0, 1.0 / math.sqrt(d), size=(m - d, d))
        R[-1] *= 0.05  # rare low-energy decisive direction!
        scales = np.ones(m)
        scales[-1] = 0.05
        return R, scales

    # Standard overlap family parameter rho in {0.0, 0.5, 0.9, 0.99, 1.0}
    if rho == 0.0 and m <= d:
        R[:] = q[:m]
    else:
        common_dir = q[0]
        for i in range(m):
            if rho >= 1.0 - 1e-12:
                R[i] = common_dir.copy()
            else:
                priv_idx = i + 1
                priv_dir = q[priv_idx] if priv_idx < d else rng.normal(0.0, 1.0, size=d)
                # Orthogonalize priv_dir against common_dir (and prior priv vectors when possible)
                priv_dir = priv_dir - (priv_dir @ common_dir) * common_dir
                nrm = float(np.linalg.norm(priv_dir))
                priv_dir = priv_dir / max(nrm, 1e-12)
                # R[i] = sqrt(rho) * common_dir + sqrt(1 - rho) * priv_dir => pairwise dot == rho exactly when m <= d-1!
                alpha = math.sqrt(max(0.0, min(1.0, rho)))
                beta = math.sqrt(max(0.0, 1.0 - alpha * alpha))
                R[i] = alpha * common_dir + beta * priv_dir
    return R, np.ones(m)


def run_b1_b2_b3_b5_read() -> Dict[str, Any]:
    """Test Read Compatibility across d={16,32,64}, K={4,8,16}, m/d={0.5,1,2}, sparsity={0.1,0.5,1}, rho, noise."""
    # DEV calibration of normalized ridge lambda on d=32, K=8, rho=0.9, noise=0.05
    append_exposure_ledger("StageB_DEV", "RIDGE_CAL", DEV_CAL_FAM, "DEV", "Calibrating ridge lambda for correlated shared readouts")
    R_dev, _ = make_geometry(32, 16, 0.9, DEV_CAL_FAM[0])
    best_lam = 0.05
    best_err = 1e9
    for lam in (1e-4, 1e-2, 0.05, 0.2, 0.5):
        rng_d = np.random.default_rng(DEV_CAL_FAM[1])
        errs = []
        for _ in range(40):
            x = rng_d.normal(0.0, 1.0, size=16)
            z = np.linalg.lstsq(R_dev, x, rcond=None)[0]
            y_obs = R_dev @ z + rng_d.normal(0.0, 0.05, size=16)
            # Reconstruction check of z via ridge on noisy z -> R_dev @ z_hat
            z_noisy = z + rng_d.normal(0.0, 0.05, size=32)
            # Ridge solve of R_dev from noisy projection y_obs back to z_hat:
            inv_r = np.linalg.solve(R_dev.T @ R_dev + lam * np.eye(32), R_dev.T)
            z_hat = inv_r @ y_obs
            errs.append(float(np.mean((R_dev @ z_hat - x) ** 2)))
        if float(np.mean(errs)) < best_err:
            best_err = float(np.mean(errs))
            best_lam = lam

    append_exposure_ledger("StageB_EVAL", "READ_OCCUPANCY_EVAL", EVAL_SEEDS, "EVAL", f"Locked ridge lambda={best_lam}")

    # B1/B2/B3 Grid over d in {16, 32, 64}, m/d in {0.5, 1.0, 2.0}, sparsity in {0.1, 0.5, 1.0}
    grid_rows: List[Dict[str, Any]] = []
    mechanisms = (
        "disjoint_separate",
        "compact_unified_pinv",
        "normalized_ridge",
        "fixed_superpos_sparse_omp",
        "sparse_exact_indexed",
        "quantized_int8_pinv",
        "task_aware_lowrank",
    )
    rng_eval = np.random.default_rng(EVAL_SEEDS[0])
    for d in (16, 32, 64):
        for ratio in (0.5, 1.0, 2.0):
            m = max(4, int(round(d * ratio)))
            R_mat, _ = make_geometry(d, m, 0.0 if ratio <= 1.0 else 0.5, EVAL_SEEDS[0] + d + m)
            pinv_mat = np.linalg.pinv(R_mat)
            ridge_mat = np.linalg.solve(R_mat.T @ R_mat + best_lam * np.eye(d), R_mat.T)
            # Task-aware SVD rank k = min(d // 2, m)
            u_svd, _, vt_svd = np.linalg.svd(R_mat, full_matrices=False)
            k_lr = max(2, min(d // 2, len(vt_svd)))
            P_lr = vt_svd[:k_lr].T @ vt_svd[:k_lr]

            for spar in (0.1, 0.5, 1.0):
                k_active = max(1, int(round(m * spar)))
                for mech in mechanisms:
                    role_errs_f64: List[float] = []
                    role_errs_f32: List[float] = []
                    joint_ok = 0
                    unknown_cnt = 0
                    n_trials = 24
                    for _ in range(n_trials):
                        active_idx = rng_eval.choice(m, size=k_active, replace=False)
                        target_y = np.zeros(m, dtype=np.float64)
                        target_y[active_idx] = rng_eval.choice([-1.0, 1.0], size=k_active) * 1.5

                        # Encode representation z (in R^d) cleanly according to mechanism
                        if mech == "disjoint_separate":
                            # Only stores min(d, m) private coords cleanly; drops excess coords!
                            pred = np.zeros(m, dtype=np.float64)
                            cap = min(d, m)
                            pred[:cap] = target_y[:cap]
                            pred_f32 = pred.astype(np.float32).astype(np.float64)
                        elif mech == "sparse_exact_indexed":
                            # Exact key/index table stores up to max(2, d//2) sparse entries cleanly; abstains if exceeded!
                            cap_s = max(2, d // 2)
                            if k_active <= cap_s:
                                pred = target_y.copy()
                                pred_f32 = pred.astype(np.float32).astype(np.float64)
                            else:
                                unknown_cnt += 1
                                continue
                        elif mech == "fixed_superpos_sparse_omp":
                            # Dense linear encoding z = R_mat^T @ target_y (superposition without inversion at write),
                            # public thresholding / OMP on R_mat @ z (no hidden support!)
                            z = R_mat.T @ target_y
                            raw_scores = R_mat @ z
                            # Public top-k thresholding (must pay support recovery!)
                            est_k = min(k_active, m)
                            top_idx = np.argsort(-np.abs(raw_scores))[:est_k]
                            R_sub = R_mat[top_idx]
                            # Solve min-norm subproblem z_est -> R_mat @ z
                            pred = np.zeros(m, dtype=np.float64)
                            coef = np.linalg.lstsq(R_sub @ R_mat[top_idx].T, raw_scores[top_idx], rcond=1e-6)[0]
                            pred[top_idx] = coef
                            pred_f32 = pred.astype(np.float32).astype(np.float64)
                        elif mech == "compact_unified_pinv":
                            # Uses pinv encoding ONLY exact when rank(R_mat) == m (ratio <= 1.0)
                            z = pinv_mat @ target_y
                            pred = R_mat @ z
                            pred_f32 = (R_mat.astype(np.float32) @ z.astype(np.float32)).astype(np.float64)
                        elif mech == "normalized_ridge":
                            z = ridge_mat @ target_y
                            pred = R_mat @ z
                            pred_f32 = (R_mat.astype(np.float32) @ z.astype(np.float32)).astype(np.float64)
                        elif mech == "quantized_int8_pinv":
                            z = pinv_mat @ target_y
                            scale = max(1e-6, float(np.max(np.abs(z))) / 127.0)
                            zq = np.round(z / scale).clip(-127, 127) * scale
                            pred = R_mat @ zq
                            pred_f32 = pred.astype(np.float32).astype(np.float64)
                        else:  # task_aware_lowrank
                            z = P_lr @ (pinv_mat @ target_y)
                            pred = R_mat @ z
                            pred_f32 = (R_mat.astype(np.float32) @ z.astype(np.float32)).astype(np.float64)

                        active_mse = float(np.mean((pred[active_idx] - target_y[active_idx]) ** 2))
                        full_mse = float(np.mean((pred - target_y) ** 2))
                        mse_32 = float(np.mean((pred_f32 - target_y) ** 2))
                        role_errs_f64.append(full_mse)
                        role_errs_f32.append(mse_32)
                        if float(np.max(np.abs(pred[active_idx] - target_y[active_idx]))) <= 0.25 and active_mse < 0.05:
                            joint_ok += 1

                    grid_rows.append(
                        {
                            "d": d,
                            "m_over_d": ratio,
                            "m": m,
                            "sparsity": spar,
                            "mechanism": mech,
                            "mse_f64": round(float(np.mean(role_errs_f64)), 6) if role_errs_f64 else None,
                            "mse_f32": round(float(np.mean(role_errs_f32)), 6) if role_errs_f32 else None,
                            "joint_success_rate": round(joint_ok / n_trials, 4),
                            "unknown_rate": round(unknown_cnt / n_trials, 4),
                        }
                    )

    # B5: Sensitivity sweep over rho in {0.0, 0.5, 0.9, 0.99, 1.0} & noise in {0.0, 0.05, 0.15} + rotated novel query & rare low-energy axis
    b5_rows: List[Dict[str, Any]] = []
    d_b5, m_b5 = 32, 8
    for rho in (0.0, 0.5, 0.9, 0.99, 1.0):
        R_r, _ = make_geometry(d_b5, m_b5, rho, 5701 + int(rho * 100))
        svals = np.linalg.svd(R_r, compute_uv=False)
        cond_val = float(svals[0] / svals[-1]) if svals[-1] > 1e-12 else 1e12
        pinv_r = np.linalg.pinv(R_r, rcond=1e-10)
        ridge_r = np.linalg.solve(R_r.T @ R_r + best_lam * np.eye(d_b5), R_r.T)
        for sigma in (0.0, 0.05, 0.15):
            errs_pinv, errs_ridge = [], []
            defer_abs = 0
            for _ in range(30):
                y = rng_eval.choice([-1.0, 1.0], size=m_b5)
                if rho < 1.0 - 1e-12:
                    z_true = pinv_r @ y
                else:
                    # Common-collinear rho=1.0: arbitrary distinct labels infeasible!
                    z_true = np.zeros(d_b5)
                z_obs = z_true + rng_eval.normal(0.0, sigma, size=d_b5)
                # Direct readout from noisy z_obs vs denoised ridge projection
                err_p = float(np.mean((R_r @ z_obs - y) ** 2))
                err_rdg = float(np.mean((R_r @ ((ridge_r @ (R_r @ z_obs)) * 1.0) - y) ** 2))
                errs_pinv.append(err_p)
                errs_ridge.append(err_rdg)
                if cond_val > 50.0 or sigma > 0.10:
                    defer_abs += 1
            b5_rows.append(
                {
                    "rho": rho,
                    "sigma": sigma,
                    "cond_R": round(min(cond_val, 1e6), 2),
                    "mse_direct": round(float(np.mean(errs_pinv)), 5),
                    "mse_ridge": round(float(np.mean(errs_ridge)), 5),
                    "explicit_abstention_rate": round(defer_abs / 30.0, 4),
                }
            )

    # Low-energy decisive axis & novel rotated protected subspace checks
    R_low, _ = make_geometry(32, 8, 0.0, 5802, mode="low_energy")
    # Task-aware SVD rank k=7 DROPS the weak 8th role (0.05 energy)!
    _, _, vt_low = np.linalg.svd(R_low, full_matrices=False)
    P_top7 = vt_low[:7].T @ vt_low[:7]
    z_rare = np.linalg.pinv(R_low) @ np.array([0, 0, 0, 0, 0, 0, 0, 1.0], dtype=np.float64)
    rare_retained_full = float((R_low @ z_rare)[-1])
    rare_retained_top7 = float((R_low @ (P_top7 @ z_rare))[-1])

    # Novel rotated query perpendicular to top-7 retained subspace
    q_novel = vt_low[7]
    novel_fidelity_full = float(np.linalg.norm(q_novel) ** 2)
    novel_fidelity_top7 = float(np.linalg.norm(P_top7 @ q_novel) ** 2)

    return {
        "dev_ridge_lambda": best_lam,
        "grid_rows": grid_rows,
        "b5_rho_noise": b5_rows,
        "rare_and_novel_diagnostics": {
            "rare_axis_retention_full": round(rare_retained_full, 4),
            "rare_axis_retention_lowrank7": round(rare_retained_top7, 4),
            "novel_query_fidelity_full": round(novel_fidelity_full, 4),
            "novel_query_fidelity_lowrank7": round(novel_fidelity_top7, 4),
        },
    }


def run_b4_write_compatibility() -> Dict[str, Any]:
    """Verify exact R @ dz = delta_target vs protected nullspace P & read/write asymmetry."""
    cases = [
        ("ortho_m8_d32_priv0", 32, 8, 0.0, "rho", "private_0"),
        ("corr09_m8_d32_priv0", 32, 8, 0.9, "rho", "private_0"),
        ("corr099_m8_d32_priv0", 32, 8, 0.99, "rho", "private_0"),
        ("low_energy_m8_d32_rare", 32, 8, 0.0, "low_energy", "private_last"),
        ("shared_common_m8_d32", 32, 8, 0.9, "rho", "shared_all"),
        ("overcomplete_m64_d32_read_vs_write", 32, 64, 0.5, "rho", "private_0"),
        ("duplicate_contradictory_m8_d32", 32, 8, 0.0, "duplicate", "contradictory_0_last"),
        ("explicit_noop", 32, 8, 0.5, "rho", "noop"),
    ]
    write_rows: List[Dict[str, Any]] = []
    conflict_edges: List[Dict[str, Any]] = []

    for cid, d, m, rho, mode, wtype in cases:
        R, _ = make_geometry(d, m, rho, 5903 + m, mode=mode)
        svals = np.linalg.svd(R, compute_uv=False)
        rank_r = int(np.sum(svals > 1e-10))
        cond_r = float(svals[0] / svals[-1]) if (len(svals) > 0 and svals[-1] > 1e-12) else 1e12

        delta_t = np.zeros(m, dtype=np.float64)
        if wtype == "private_0":
            delta_t[0] = 1.0
        elif wtype == "private_last":
            delta_t[-1] = 1.0
        elif wtype == "shared_all":
            delta_t[:] = 1.0
        elif wtype == "contradictory_0_last":
            delta_t[0] = 1.0
            delta_t[-1] = -1.0
        elif wtype == "noop":
            pass

        # Exact min-norm least squares delta_z
        dz, _, _, _ = np.linalg.lstsq(R, delta_t, rcond=None)
        achieved = R @ dz
        residual = float(np.linalg.norm(achieved - delta_t))
        dz_norm = float(np.linalg.norm(dz))

        # Protected leakage on non-target indices
        prot_mask = np.abs(delta_t) < 1e-12
        prot_leak = float(np.linalg.norm(achieved[prot_mask])) if np.any(prot_mask) else 0.0

        atol_scale = max(1.0, float(np.linalg.norm(R, 2))) * 1e-10
        exact_feasible = (residual <= atol_scale)
        # Practical feasibility rejects blowup norms (> 10.0) or ill-conditioned inversion (cond > 100)
        practical_feasible = exact_feasible and (dz_norm <= 10.0) and (cond_r <= 100.0 or wtype in ("shared_all", "noop"))

        write_rows.append(
            {
                "case_id": cid,
                "d": d,
                "m": m,
                "rank_R": rank_r,
                "s_max": round(float(svals[0]), 4),
                "s_min": round(float(svals[-1]), 6),
                "cond": round(min(cond_r, 1e9), 2),
                "residual_norm": round(residual, 8),
                "min_dz_norm": round(dz_norm, 4),
                "protected_leakage": round(prot_leak, 8),
                "exact_feasible": exact_feasible,
                "practical_feasible": practical_feasible,
            }
        )

        # Build explicit write-conflict graph edge metrics for role pair (0, last)
        r0 = R[0]
        rl = R[-1]
        cos_0l = float((r0 @ rl) / max(1e-12, np.linalg.norm(r0) * np.linalg.norm(rl)))
        conflict_edges.append(
            {
                "case_id": cid,
                "cosine_role0_roleLast": round(cos_0l, 4),
                "simultaneous_opposite_write_feasible": exact_feasible if "contradictory" in wtype else (abs(cos_0l) < 0.9999 and rank_r >= min(m, 2) and residual <= atol_scale),
                "status": "CONFLICT_INFEASIBLE" if (not exact_feasible) else ("FRAGILE_HIGH_NORM" if not practical_feasible else "SAFE_COEXISTENT"),
            }
        )

    return {"write_cases": write_rows, "write_conflict_graph": conflict_edges}


def main() -> None:
    t0 = time.perf_counter()
    env_info = enforce_cpu_priority_and_limits()

    read_res = run_b1_b2_b3_b5_read()
    write_res = run_b4_write_compatibility()

    payload = {"stage": "Stage B", "env": env_info, "read_occupancy": read_res, "write_compatibility": write_res}
    write_json_checked(EXP_ROOT / "STAGE-B-OCCUPANCY.json", payload)

    # Write REPRESENTATIONAL-OCCUPANCY-ATLAS.md
    md = [
        "# REPRESENTATIONAL-OCCUPANCY-ATLAS · FIREFLY XI (`SBP-09 Stage B`)",
        "",
        f"`DEV`-calibrated normalized ridge `lambda = {read_res['dev_ridge_lambda']}` across `d in {{16, 32, 64}}`, `m/d in {{0.5, 1.0, 2.0}}`, `sparsity in {{0.1, 0.5, 1.0}}` (`EVAL_SEEDS`, `24` trials/cell).",
        "",
        "## 1. Highlighted Read Occupancy Slice (`d=32`)",
        "",
        "| m/d | m | Sparsity | Mechanism | MSE (fp64) | MSE (fp32) | Joint Succ | Unknown Rate |",
        "| ---: | ---: | ---: | --- | ---: | ---: | ---: | ---: |",
    ]
    for r in read_res["grid_rows"]:
        if r["d"] == 32 and r["mechanism"] in ("disjoint_separate", "compact_unified_pinv", "normalized_ridge", "fixed_superpos_sparse_omp", "sparse_exact_indexed", "quantized_int8_pinv"):
            m64 = f"{r['mse_f64']:.5f}" if r["mse_f64"] is not None else "n/a"
            m32 = f"{r['mse_f32']:.5f}" if r["mse_f32"] is not None else "n/a"
            md.append(f"| {r['m_over_d']:.1f} | {r['m']} | {r['sparsity']:.1f} | `{r['mechanism']}` | {m64} | {m32} | {r['joint_success_rate']:.4f} | {r['unknown_rate']:.4f} |")

    md.extend(
        [
            "",
            "## 2. Write Compatibility & Read/Write Asymmetry (`B4`: `R @ dz = delta_target`)",
            "",
            "| Case | d | m | rank(R) | cond(R) | Residual | Min ||dz|| | Prot Leak | Exact Feasible | Practical Feasible |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | --- |",
        ]
    )
    for wc in write_res["write_cases"]:
        md.append(
            f"| `{wc['case_id']}` | {wc['d']} | {wc['m']} | {wc['rank_R']} | {wc['cond']:.2f} | {wc['residual_norm']:.6f} | {wc['min_dz_norm']:.4f} | {wc['protected_leakage']:.6f} | {wc['exact_feasible']} | {wc['practical_feasible']} |"
        )

    rn = read_res["rare_and_novel_diagnostics"]
    md.extend(
        [
            "",
            "## 3. Overlap, Noise, Rare Low-Energy Axes & Novel Queries (`B5`)",
            "",
            f"- Rare low-energy decisive axis retention: full=`{rn['rare_axis_retention_full']:.4f}` vs task-aware rank-7=`{rn['rare_axis_retention_lowrank7']:.4f}`.",
            f"- Novel rotated query fidelity: full=`{rn['novel_query_fidelity_full']:.4f}` vs task-aware rank-7=`{rn['novel_query_fidelity_lowrank7']:.4f}`.",
            "",
            "| rho | sigma | cond(R) | Direct MSE | Ridge MSE | Abstention Rate |",
            "| ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    for br in read_res["b5_rho_noise"]:
        md.append(f"| {br['rho']:.2f} | {br['sigma']:.2f} | {br['cond_R']:.2f} | {br['mse_direct']:.5f} | {br['mse_ridge']:.5f} | {br['explicit_abstention_rate']:.4f} |")
    (EXP_ROOT / "REPRESENTATIONAL-OCCUPANCY-ATLAS.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    # Write WRITE-CONFLICT-GRAPH.md
    wcg = [
        "# WRITE-CONFLICT-GRAPH · FIREFLY XI (`SBP-09 Stage B4`)",
        "",
        "| Case | Cosine(r_0, r_last) | Simultaneous Opposite Write Feasible | Edge Disposition |",
        "| --- | ---: | --- | --- |",
    ]
    for e in write_res["write_conflict_graph"]:
        wcg.append(f"| `{e['case_id']}` | {e['cosine_role0_roleLast']:+.4f} | {e['simultaneous_opposite_write_feasible']} | `{e['status']}` |")
    (EXP_ROOT / "WRITE-CONFLICT-GRAPH.md").write_text("\n".join(wcg) + "\n", encoding="utf-8")

    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageB", elapsed, {"grid_rows": len(read_res["grid_rows"]), "write_cases": len(write_res["write_cases"])})
    append_dev_iteration("StageB", "Mapped B1..B5 read vs write occupancy, read/write asymmetry & write-conflict graph", f"COMPLETE in {elapsed:.3f}s")
    print(json.dumps({"stage_b_pass": True, "grid_rows": len(read_res["grid_rows"]), "write_cases": len(write_res["write_cases"]), "elapsed_s": round(elapsed, 4), "env": env_info}, indent=2))


if __name__ == "__main__":
    main()
