"""CA-2 Stage A: Exact Mathematical Witnesses A1..A9 (Deterministic, tol <= 1e-10)."""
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
from typing import Any, Dict, List, Optional

import numpy as np

from ca02_common import (
    RCOND_FIXED,
    ResourceLedgerMonitor,
    eval_map_metrics,
    make_pcg64,
    ridge_solve_right,
    sign_corrected_qr,
    svd_solve_right,
    write_json_checked,
)


def run_stage_a(root_dir: pathlib.Path, monitor: Optional[ResourceLedgerMonitor] = None) -> Dict[str, Any]:
    t0_w = time.perf_counter()
    t0_c = time.process_time()
    tol = 1e-10
    witnesses: Dict[str, Any] = {}

    # A1: Conditioning amplification A = diag(1, delta), H = diag(1, 2*delta), B = I
    a1_rows = []
    expected_a1_relF = 0.5 / math.sqrt(2.0)  # 0.35355339059327373
    for delta in (1e-1, 1e-3, 1e-6):
        A = np.diag([1.0, delta])
        H = np.diag([1.0, 2.0 * delta])
        B = np.eye(2)
        P = B @ A
        B_hat, ok, _ = svd_solve_right(H, P)
        assert ok and B_hat is not None
        res_scaled = float(np.linalg.norm(B_hat @ H - P, ord="fro") / max(np.linalg.norm(P, ord="fro"), 1e-15))
        relF_B = eval_map_metrics(B_hat, B)["relF"]
        a1_rows.append({
            "delta": delta,
            "B_hat_diag": [float(B_hat[0, 0]), float(B_hat[1, 1])],
            "relF_B": relF_B,
            "expected_relF_B": expected_a1_relF,
            "abs_diff_expected": abs(relF_B - expected_a1_relF),
            "composite_residual_scaled": res_scaled,
            "pass": bool(abs(relF_B - expected_a1_relF) <= tol and res_scaled <= tol),
        })
    witnesses["A1_conditioning_amplification"] = {
        "rows": a1_rows,
        "pass": all(r["pass"] for r in a1_rows),
    }

    # A2: Equal-size error orientation (strong vs weak) + exact singular cancellation
    s1, s2 = 1.0, 0.01
    U = np.eye(2)
    V = np.eye(2)
    A_2 = np.diag([s1, s2])
    B_2 = np.eye(2)
    P_2 = B_2 @ A_2
    eps_2 = 0.005
    H_strong = A_2 + eps_2 * np.outer(U[:, 0], V[:, 0])
    H_weak = A_2 + eps_2 * np.outer(U[:, 1], V[:, 1])
    H_cancel = A_2 - s2 * np.outer(U[:, 1], V[:, 1])  # rank 1 singular cancellation!
    B_strong, ok_s, _ = svd_solve_right(H_strong, P_2)
    B_weak, ok_w, _ = svd_solve_right(H_weak, P_2)
    B_cancel, ok_c, cancel_info = svd_solve_right(H_cancel, P_2)
    relF_strong = eval_map_metrics(B_strong, B_2)["relF"]
    relF_weak = eval_map_metrics(B_weak, B_2)["relF"]
    witnesses["A2_orientation_and_cancellation"] = {
        "eps": eps_2,
        "s1": s1,
        "s2": s2,
        "relF_strong_perturbation": relF_strong,
        "expected_strong": (eps_2 / (s1 + eps_2)) / math.sqrt(2.0),
        "relF_weak_perturbation": relF_weak,
        "expected_weak": (eps_2 / (s2 + eps_2)) / math.sqrt(2.0),
        "weak_over_strong_ratio": relF_weak / relF_strong,
        "cancellation_H_rejected_singular": (not ok_c and cancel_info["reason"] == "rank_deficient"),
        "pass": bool(
            abs(relF_strong - (eps_2 / (s1 + eps_2)) / math.sqrt(2.0)) <= tol
            and abs(relF_weak - (eps_2 / (s2 + eps_2)) / math.sqrt(2.0)) <= tol
            and (not ok_c)
        ),
    }

    # A3: Well-conditioned wrong orthogonal bridge (A=I, H=Rot90, B=I)
    A_3 = np.eye(2)
    H_3 = np.array([[0.0, -1.0], [1.0, 0.0]], dtype=np.float64)
    B_3 = np.eye(2)
    P_3 = B_3 @ A_3
    B_hat_3, ok_3, info_3 = svd_solve_right(H_3, P_3)
    assert ok_3 and B_hat_3 is not None
    comp_res_3 = float(np.linalg.norm(B_hat_3 @ H_3 - P_3, ord="fro"))
    relF_3 = eval_map_metrics(B_hat_3, B_3)["relF"]
    witnesses["A3_wrong_orthogonal_bridge"] = {
        "kappa_H": info_3["cond"],
        "composite_residual": comp_res_3,
        "relF_B": relF_3,
        "expected_relF_B": math.sqrt(2.0),
        "pass": bool(abs(info_3["cond"] - 1.0) <= tol and comp_res_3 <= tol and abs(relF_3 - math.sqrt(2.0)) <= tol),
    }

    # A4: Scalar attenuation bias a=1, h=1.1, b=2 -> 2/1.1 invariant across n in [1, 8, 128]
    a4_rows = []
    expected_b4 = 2.0 / 1.1
    for n_s in (1, 8, 128):
        rng4 = make_pcg64("MATH", "A4", 0, 0, "witness", f"n_{n_s}")
        X4 = rng4.standard_normal((1, n_s))
        Y4 = (2.0 * 1.0) * X4
        Z4 = 1.1 * X4
        B4_hat, ok4, _ = svd_solve_right(Z4, Y4)
        assert ok4 and B4_hat is not None
        val4 = float(B4_hat[0, 0])
        a4_rows.append({"n": n_s, "b_hat": val4, "expected": expected_b4, "abs_err": abs(val4 - expected_b4)})
    witnesses["A4_scalar_attenuation_invariance"] = {
        "rows": a4_rows,
        "pass": all(r["abs_err"] <= tol for r in a4_rows),
    }

    # A5: Full real GL(d, R) continuous gauge ambiguity + direct anchor elimination
    d5 = 4
    rng5 = make_pcg64("MATH", "A5", 0, 0, "witness", "gl4")
    M0 = rng5.standard_normal((d5, d5))
    M1 = rng5.standard_normal((d5, d5))
    # Arbitrary GL(d, R) with negative det and condition > 1
    G = np.array([
        [2.0, 0.3, -0.1, 0.4],
        [0.0, -1.5, 0.2, 0.0],
        [0.1, 0.0, 0.8, -0.3],
        [0.2, -0.1, 0.0, 1.2],
    ], dtype=np.float64)
    G_inv = np.linalg.inv(G)
    M0_g = G @ M0
    M1_g = M1 @ G_inv
    comp_diff = float(np.linalg.norm(M1_g @ M0_g - M1 @ M0, ord="fro"))
    anchor_res = float(np.linalg.norm((M0 @ np.linalg.inv(M0_g)) @ M0_g - M0, ord="fro"))
    witnesses["A5_gl_gauge_ambiguity"] = {
        "det_G": float(np.linalg.det(G)),
        "kappa_G": float(np.linalg.cond(G)),
        "gauge_relF_M0_change": eval_map_metrics(M0_g, M0)["relF"],
        "composite_product_diff": comp_diff,
        "anchor_recovery_residual": anchor_res,
        "pass": bool(comp_diff <= tol and anchor_res <= tol and eval_map_metrics(M0_g, M0)["relF"] > 0.1),
    }

    # A6: Exact singular A = diag(1, 0) partial identifiability & null perturbation
    A_6 = np.diag([1.0, 0.0])
    B_6a = np.eye(2)
    B_6b = np.diag([1.0, 2.0])
    P_6a = B_6a @ A_6
    P_6b = B_6b @ A_6
    _, ok6, info6 = svd_solve_right(A_6, P_6a)
    null_diff_P = float(np.linalg.norm(P_6a - P_6b, ord="fro"))
    # Projector onto image(A_6) = e1 e1^T
    Proj = np.diag([1.0, 0.0])
    proj_agreement = float(np.linalg.norm((B_6a - B_6b) @ Proj, ord="fro"))
    witnesses["A6_singular_partial_identifiability"] = {
        "full_solve_rejected": (not ok6 and info6["reason"] == "rank_deficient"),
        "composite_output_diff_for_B_vs_Bp": null_diff_P,
        "identified_subspace_diff": proj_agreement,
        "full_B_diff": eval_map_metrics(B_6b, B_6a)["relF"],
        "pass": bool((not ok6) and null_diff_P <= tol and proj_agreement <= tol),
    }

    # A7: SVD/QR vs normal equations precision loss + whitening invariance vs ridge distortion
    d7 = 4
    rng7 = make_pcg64("MATH", "A7", 0, 0, "witness", "prec")
    U7 = sign_corrected_qr(rng7.standard_normal((d7, d7)))
    V7 = sign_corrected_qr(rng7.standard_normal((d7, d7)))
    sv7 = np.array([1.0, 1e-2, 1e-4, 1e-7], dtype=np.float64)
    A7 = (U7 * sv7[None, :]) @ V7.T
    B7_true = sign_corrected_qr(rng7.standard_normal((d7, d7)))
    P7 = B7_true @ A7
    B7_svd, ok7_svd, _ = svd_solve_right(A7, P7)
    B7_norm = np.linalg.solve(A7 @ A7.T, A7 @ P7.T).T
    err_svd = eval_map_metrics(B7_svd, B7_true)["relF"]
    err_norm = eval_map_metrics(B7_norm, B7_true)["relF"]

    # Whitening invariance for unregularized LS vs Ridge metric distortion (clean kappa=1e4 matrix)
    sv7_w = np.array([1.0, 1e-1, 1e-2, 1e-4], dtype=np.float64)
    A7_w = (U7 * sv7_w[None, :]) @ V7.T
    P7_w = B7_true @ A7_w
    B7_w_svd, ok7_w_svd, _ = svd_solve_right(A7_w, P7_w)
    T_pre = (U7 * (1.0 / sv7_w)[None, :]) @ U7.T  # exact left whitener -> kappa(T_pre @ A7_w) = 1
    A7_pre = T_pre @ A7_w
    B7_pre_w, ok7_pre, _ = svd_solve_right(A7_pre, P7_w)
    assert ok7_w_svd and ok7_pre and B7_w_svd is not None and B7_pre_w is not None
    B7_mapped_back = B7_pre_w @ T_pre
    unreg_whitening_diff = float(np.linalg.norm(B7_mapped_back - B7_w_svd, ord="fro"))
    # Ridge transforms metric: canonical ridge alpha ||B||_F^2 vs whitened penalty alpha ||B_w||_F^2 mapped back
    B7_ridge_canon, _, _ = ridge_solve_right(A7_w, P7_w, alpha_mult=1e-4)
    B7_ridge_pre, _, _ = ridge_solve_right(A7_pre, P7_w, alpha_mult=1e-4)
    assert B7_ridge_canon is not None and B7_ridge_pre is not None
    B7_ridge_mapped = B7_ridge_pre @ T_pre
    ridge_metric_change = float(np.linalg.norm(B7_ridge_mapped - B7_ridge_canon, ord="fro"))
    witnesses["A7_stability_and_preconditioning"] = {
        "kappa_A": float(sv7[0] / sv7[-1]),
        "kappa_ATA": float((sv7[0] / sv7[-1]) ** 2),
        "svd_relF": err_svd,
        "normal_eq_relF": err_norm,
        "svd_superior_to_normal_eq": bool(err_svd < 1e-7 and err_norm > err_svd * 100.0),
        "unreg_whitening_mapped_diff": unreg_whitening_diff,
        "ridge_metric_non_invariant_diff": ridge_metric_change,
        "pass": bool(ok7_svd and err_svd < 1e-7 and err_norm > err_svd * 100.0 and unreg_whitening_diff <= 1e-7 and ridge_metric_change > 1e-3),
    }

    # A8: Exact identity B_hat - B = (E - B D) H^-1 + 4-descendant shared vs independent error variance factor 4
    d8 = 4
    rng8 = make_pcg64("MATH", "A8", 0, 0, "witness", "err_ident")
    A8 = rng8.standard_normal((d8, d8))
    D8 = 0.01 * rng8.standard_normal((d8, d8))
    H8 = A8 + D8
    B8 = rng8.standard_normal((d8, d8))
    E8 = 0.005 * rng8.standard_normal((d8, d8))
    P8_obs = B8 @ A8 + E8
    B8_hat, _, _ = svd_solve_right(H8, P8_obs)
    lhs = B8_hat - B8
    rhs = (E8 - B8 @ D8) @ np.linalg.inv(H8)
    ident_diff = float(np.linalg.norm(lhs - rhs, ord="fro"))

    # 4-descendant scalar shared vs independent variance factor 4
    trials_a8 = 10000
    e_shared = rng8.normal(0.0, 0.01, size=trials_a8)
    e_indep = rng8.normal(0.0, 0.01, size=(trials_a8, 4))
    var_shared_avg = float(np.var(e_shared))  # mean of 4 copies of e_shared equals e_shared
    var_indep_avg = float(np.var(np.mean(e_indep, axis=1)))
    ratio_shared_over_indep = var_shared_avg / var_indep_avg
    witnesses["A8_exact_error_identity_and_shared_ancestry"] = {
        "identity_frob_diff": ident_diff,
        "var_4desc_shared": var_shared_avg,
        "var_4desc_indep": var_indep_avg,
        "empirical_variance_ratio": ratio_shared_over_indep,
        "theoretical_variance_ratio": 4.0,
        "pass": bool(ident_diff <= tol and abs(ratio_shared_over_indep - 4.0) < 0.25),
    }

    # A9: Exact rank-one E-optimal eigenvalue theorem: lambda_min(G + v v^T) = min(lambda_1 + 1, lambda_2)
    a9_rows = []
    for d9 in (2, 4, 8):
        eigs = np.geomspace(0.01, 1.0, d9)  # ascending: lambda_1 = 0.01, lambda_2 = next smallest
        rng9 = make_pcg64("MATH", "A9", 0, 0, "witness", f"eopt_{d9}")
        U9 = sign_corrected_qr(rng9.standard_normal((d9, d9)))
        G9 = (U9 * eigs[None, :]) @ U9.T
        v_weak = U9[:, 0]
        v_strong = U9[:, -1]
        v_rand = rng9.standard_normal(d9)
        v_rand /= np.linalg.norm(v_rand)
        lmin_weak = float(np.linalg.eigvalsh(G9 + np.outer(v_weak, v_weak))[0])
        lmin_strong = float(np.linalg.eigvalsh(G9 + np.outer(v_strong, v_strong))[0])
        lmin_rand = float(np.linalg.eigvalsh(G9 + np.outer(v_rand, v_rand))[0])
        theory = min(float(eigs[0] + 1.0), float(eigs[1]))
        a9_rows.append({
            "d": d9,
            "lambda_1": float(eigs[0]),
            "lambda_2": float(eigs[1]),
            "theoretical_max": theory,
            "weak_attained": lmin_weak,
            "strong_attained": lmin_strong,
            "rand_attained": lmin_rand,
            "abs_err_weak_vs_theory": abs(lmin_weak - theory),
            "weak_ge_strong_and_rand": bool(lmin_weak >= lmin_strong - 1e-12 and lmin_weak >= lmin_rand - 1e-12),
        })
    witnesses["A9_rank_one_eopt_theorem"] = {
        "rows": a9_rows,
        "pass": all(r["abs_err_weak_vs_theory"] <= tol and r["weak_ge_strong_and_rand"] for r in a9_rows),
    }

    overall_pass = all(bool(w["pass"]) for w in witnesses.values())
    stage_a_summary = {
        "stage": "A",
        "tolerance": tol,
        "overall_pass": overall_pass,
        "witnesses": witnesses,
    }
    write_json_checked(root_dir / "STAGE-A-WITNESS-VERIFICATION.json", stage_a_summary)

    # Emit the 4 Stage A thematic markdown atlases directly from computed values
    (root_dir / "EXACT-INHERITED-GEOMETRY-ATLAS.md").write_text(
        "\n".join([
            "# Exact Inherited Geometry Atlas (Stage A)",
            "",
            f"- **Overall Stage A Verification:** `{'PASS' if overall_pass else 'FAIL'}` (tolerance `{tol}`)",
            "",
            "## A1 · Conditioning Amplification (`A = diag(1, delta)`, `H = diag(1, 2 delta)`, `B = I`)",
            "",
            "| `delta` | `relF(B_hat, B)` | Expected `0.5/sqrt(2)` | Scaled Composite Residual |",
            "|---:|---:|---:|---:|",
            *[
                f"| `{r['delta']}` | `{r['relF_B']:.10f}` | `{r['expected_relF_B']:.10f}` | `{r['composite_residual_scaled']:.2e}` |"
                for r in witnesses["A1_conditioning_amplification"]["rows"]
            ],
            "",
            "## A2 · Perturbation Orientation & Exact Singular Cancellation",
            "",
            f"- Same Frobenius perturbation (`eps = {witnesses['A2_orientation_and_cancellation']['eps']}`): weak-direction error `{witnesses['A2_orientation_and_cancellation']['relF_weak_perturbation']:.8f}` vs strong-direction `{witnesses['A2_orientation_and_cancellation']['relF_strong_perturbation']:.8f}` (amplification ratio `{witnesses['A2_orientation_and_cancellation']['weak_over_strong_ratio']:.2f}x`).",
            f"- Exact weak cancellation singularity rejected as rank-deficient: `{witnesses['A2_orientation_and_cancellation']['cancellation_H_rejected_singular']}`.",
            "",
            "## A8 & A9 · Error Decomposition & Rank-One E-Optimal Bound",
            "",
            f"- Exact error identity `||(B_hat - B) - (E - B D) H^-1||_F = {witnesses['A8_exact_error_identity_and_shared_ancestry']['identity_frob_diff']:.2e}`.",
            f"- E-optimal rank-one update `lambda_min(G + v v^T) = min(lambda_1 + 1, lambda_2)` attained by weak eigenvector for `d in {{2,4,8}}` (max diff `{max(r['abs_err_weak_vs_theory'] for r in witnesses['A9_rank_one_eopt_theorem']['rows']):.2e}`).",
            "",
        ]),
        encoding="utf-8",
    )

    (root_dir / "IDENTIFIABILITY-AND-GAUGE-BOUNDARIES.md").write_text(
        "\n".join([
            "# Identifiability and Gauge Boundaries (Stage A)",
            "",
            f"- **A3 Well-Conditioned Wrong Orthogonal Bridge:** `kappa(H) = {witnesses['A3_wrong_orthogonal_bridge']['kappa_H']:.6f}`, composite residual `{witnesses['A3_wrong_orthogonal_bridge']['composite_residual']:.2e}`, yet standalone `relF(B_hat, B) = {witnesses['A3_wrong_orthogonal_bridge']['relF_B']:.8f}` (`sqrt(2)`).",
            f"- **A4 Scalar Attenuation Bias (`a=1, h=1.1, b=2`):** `b_hat = {witnesses['A4_scalar_attenuation_invariance']['rows'][0]['b_hat']:.10f}` for `n in {{1, 8, 128}}`; noiseless additional samples do NOT remove bridge scale error.",
            f"- **A5 Continuous `GL(d, R)` Gauge (`d=4`):** Transforming `M0 -> G M0`, `M1 -> M1 G^-1` leaves composite output unchanged (`diff = {witnesses['A5_gl_gauge_ambiguity']['composite_product_diff']:.2e}`) while changing `M0` by `relF = {witnesses['A5_gl_gauge_ambiguity']['gauge_relF_M0_change']:.6f}` until independent anchor recovery (`res = {witnesses['A5_gl_gauge_ambiguity']['anchor_recovery_residual']:.2e}`).",
            f"- **A6 Exact Singular Rank Deficiency (`A = diag(1,0)`):** Composite outputs match identically (`diff = {witnesses['A6_singular_partial_identifiability']['composite_output_diff_for_B_vs_Bp']:.2e}`) for `B=I` vs `B'=diag(1,2)` (`full relF = {witnesses['A6_singular_partial_identifiability']['full_B_diff']:.6f}`), proving identifiability holds ONLY on `im(A)`.",
            "",
        ]),
        encoding="utf-8",
    )

    (root_dir / "NUMERIC-STABILITY-AND-PRECONDITIONING.md").write_text(
        "\n".join([
            "# Numerical Stability and Preconditioning (Stage A)",
            "",
            f"- **A7 SVD vs Normal Equations (`kappa(A) = {witnesses['A7_stability_and_preconditioning']['kappa_A']:.1e}`, `kappa(A^T A) = {witnesses['A7_stability_and_preconditioning']['kappa_ATA']:.1e}`):**",
            f"  - Stable SVD `relF = {witnesses['A7_stability_and_preconditioning']['svd_relF']:.3e}` vs Normal equations `relF = {witnesses['A7_stability_and_preconditioning']['normal_eq_relF']:.3e}`.",
            f"- **Whitening Invariance (Unregularized vs Ridge):**",
            f"  - Exact unregularized left-preconditioned fit mapped back agrees with direct SVD (`diff = {witnesses['A7_stability_and_preconditioning']['unreg_whitening_mapped_diff']:.3e}`).",
            f"  - Canonical Ridge penalty `||B||_F^2` vs whitened penalty `||B_w||_F^2` differs significantly (`diff = {witnesses['A7_stability_and_preconditioning']['ridge_metric_non_invariant_diff']:.6f}`), confirming preconditioning cannot be treated as invariant under regularization.",
            "",
        ]),
        encoding="utf-8",
    )

    (root_dir / "COMMON-ANCESTRY-COVARIANCE-NOTES.md").write_text(
        "\n".join([
            "# Common Ancestry Covariance Notes (Stage A)",
            "",
            "- **Shared vs Independent Error Variance across `m=4` Descendants (`A8`):**",
            f"  - Shared ancestor error (`10,000` trials): `Var(mean_4) = {witnesses['A8_exact_error_identity_and_shared_ancestry']['var_4desc_shared']:.6e}`.",
            f"  - Independent errors (`10,000` trials): `Var(mean_4) = {witnesses['A8_exact_error_identity_and_shared_ancestry']['var_4desc_indep']:.6e}`.",
            f"  - Empirical ratio: `{witnesses['A8_exact_error_identity_and_shared_ancestry']['empirical_variance_ratio']:.4f}` (theoretical `4.0000`), confirming shared ancestral errors do NOT average out across descendants.",
            "",
        ]),
        encoding="utf-8",
    )

    wall_s = time.perf_counter() - t0_w
    cpu_s = time.process_time() - t0_c
    if monitor is not None:
        monitor.record_stage("stage_a", wall_s, cpu_s, {"overall_pass": overall_pass})
    return stage_a_summary
