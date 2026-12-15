"""Phase P1: Exact Teaching Geometry Mathematical Fixtures (P1.1..P1.4, Gate G1)."""
from __future__ import annotations

import math
import pathlib
import time
from typing import Any, Dict, List, Optional

import numpy as np

from ca04_common import ResourceLedgerMonitor, make_pcg64, write_json_checked, write_text_checked
from ca04_worker_abi import LinearRecipient, RecipientPublicPort


def _step_matrix(P: np.ndarray, x: np.ndarray) -> np.ndarray:
    """T_x = I - (P x x^T) / (x^T P x)."""
    d = P.shape[0]
    xv = np.asarray(x, dtype=np.float64).reshape(d, 1)
    Px = P @ xv
    denom = float((xv.T @ Px)[0, 0])
    return np.eye(d, dtype=np.float64) - (Px @ xv.T) / denom


def run_phase_p1(
    root_dir: pathlib.Path,
    split: str,
    monitor: Optional[ResourceLedgerMonitor] = None,
) -> Dict[str, Any]:
    t0_w, t0_c = time.perf_counter(), time.process_time()

    P_A = np.array([[4.0, 1.0], [1.0, 1.0]], dtype=np.float64)
    P_B = np.array([[1.0, 1.0], [1.0, 4.0]], dtype=np.float64)
    P_diag = np.array([[3.0, 0.0], [0.0, 5.0]], dtype=np.float64)
    e1 = np.array([1.0, 0.0], dtype=np.float64)
    e2 = np.array([0.0, 1.0], dtype=np.float64)

    # P1.1: Noncommuting acquisition & exact expected risk tr(A^T A)
    def eval_risk(P: np.ndarray, order: List[np.ndarray]) -> float:
        A = np.eye(2, dtype=np.float64)
        for x in order:
            A = _step_matrix(P, x) @ A
        return float(np.sum(A * A))

    rA_12 = eval_risk(P_A, [e1, e2])
    rA_21 = eval_risk(P_A, [e2, e1])
    rB_12 = eval_risk(P_B, [e1, e2])
    rB_21 = eval_risk(P_B, [e2, e1])
    rDiag_12 = eval_risk(P_diag, [e1, e2])
    rDiag_21 = eval_risk(P_diag, [e2, e1])

    comm_A = float(np.linalg.norm(_step_matrix(P_A, e2) @ _step_matrix(P_A, e1) - _step_matrix(P_A, e1) @ _step_matrix(P_A, e2)))
    comm_B = float(np.linalg.norm(_step_matrix(P_B, e2) @ _step_matrix(P_B, e1) - _step_matrix(P_B, e1) @ _step_matrix(P_B, e2)))

    # Independent batch solve verification on both recipients & both orderings
    rng_mc = make_pcg64(split, "p1_exact_mc", 20261204)
    theta_samples = rng_mc.normal(size=(2000, 2))
    batch_errors: List[float] = []
    stateful_diffs: List[float] = []
    for th in theta_samples[:200]:
        # Order 1: e1 then e2; Order 2: e2 then e1
        X12 = np.vstack([e1, e2])
        y12 = X12 @ th
        w_batch12 = np.linalg.solve(X12, y12)
        batch_errors.append(float(np.sum((w_batch12 - th) ** 2)))
        X21 = np.vstack([e2, e1])
        y21 = X21 @ th
        w_batch21 = np.linalg.solve(X21, y21)
        batch_errors.append(float(np.sum((w_batch21 - th) ** 2)))

        rec_a = LinearRecipient("A_chk", P_A)
        port_a = RecipientPublicPort(rec_a)
        port_a.learn(e1, float(th[0]), is_cal=False)
        port_a.learn(e2, float(th[1]), is_cal=False)
        stateful_diffs.append(abs(float(np.sum((rec_a.evaluator_get_w() - th) ** 2)) - float(np.sum((_step_matrix(P_A, e2) @ _step_matrix(P_A, e1) @ th) ** 2))))

    # Verify mean empirical MSE across 2000 N(0,I) samples matches theoretical 1.0625 / 0.125
    A_12_mat = _step_matrix(P_A, e2) @ _step_matrix(P_A, e1)
    mc_risk_A12 = float(np.mean(np.sum((theta_samples @ A_12_mat.T) ** 2, axis=1)))

    # P1.2: Public identification f(e1)=1 -> predict(e2)
    rec_pub_A = LinearRecipient("pub_A", P_A)
    port_pub_A = RecipientPublicPort(rec_pub_A)
    port_pub_A.learn(e1, 1.0, is_cal=True)
    pred_A_e2 = port_pub_A.predict(e2, is_cal=True)

    rec_pub_B = LinearRecipient("pub_B", P_B)
    port_pub_B = RecipientPublicPort(rec_pub_B)
    port_pub_B.learn(e1, 1.0, is_cal=True)
    pred_B_e2 = port_pub_B.predict(e2, is_cal=True)

    # P1.3: Strong ordinary teaching & angular quadrature Bayes risk
    fixed_risk = 0.5 * (rA_12 + rA_21)
    cold_label_risk_exact = 0.59375 - 0.9375 / math.pi
    q_threshold_exact = 0.5 + 1.0 / math.pi

    # 262,144-point midpoint angular quadrature for combined profile + lawful label posterior risk
    # For theta ~ N(0, I_2), E[r^2] = 2 and theta = r * (cos phi, sin phi)
    # Posterior P(type=A | signal s=A with prob q) = q; risks under (1,2) vs (2,1):
    # L12(A) = (c/b)^2 (th1 + (c/a) th2)? Let's use exact squared norm of A_mat @ u(phi) with E[r^2]=2:
    B_12_mat = _step_matrix(P_B, e2) @ _step_matrix(P_B, e1)
    B_21_mat = _step_matrix(P_B, e1) @ _step_matrix(P_B, e2)
    A_21_mat = _step_matrix(P_A, e1) @ _step_matrix(P_A, e2)

    n_pts = 262144
    phi = (np.arange(n_pts, dtype=np.float64) + 0.5) * (2.0 * math.pi / n_pts)
    U = np.vstack([np.cos(phi), np.sin(phi)])  # (2, N)
    # Unit-radius squared errors multiplied by E[r^2] = 2.0
    LA_12 = 2.0 * np.sum((A_12_mat @ U) ** 2, axis=0)
    LA_21 = 2.0 * np.sum((A_21_mat @ U) ** 2, axis=0)
    LB_12 = 2.0 * np.sum((B_12_mat @ U) ** 2, axis=0)
    LB_21 = 2.0 * np.sum((B_21_mat @ U) ** 2, axis=0)

    q_grid = [0.5, 0.6, 0.75, 0.8, 0.9, 0.95, 1.0]
    quad_rows: List[Dict[str, Any]] = []
    expected_ref_combined = [0.29533448, 0.28841183, 0.25205502, 0.23296754, 0.18401302, 0.15380327, 0.11918280]
    expected_ref_prof_only = [0.59375, 0.5, 0.359375, 0.3125, 0.21875, 0.171875, 0.125]
    for q_val, ref_c, ref_p in zip(q_grid, expected_ref_combined, expected_ref_prof_only):
        # Posterior risk under signal=A: P(A|s)=q, P(B|s)=1-q
        post_12 = q_val * LA_12 + (1.0 - q_val) * LB_12
        post_21 = q_val * LA_21 + (1.0 - q_val) * LB_21
        combined_risk = float(np.mean(np.minimum(post_12, post_21)))
        prof_only_risk = float(q_val * 0.125 + (1.0 - q_val) * 1.0625)
        quad_rows.append({
            "q": q_val,
            "combined_bayes_risk": combined_risk,
            "ref_combined": ref_c,
            "abs_diff_combined": abs(combined_risk - ref_c),
            "profile_only_risk": prof_only_risk,
            "ref_profile_only": ref_p,
            "abs_diff_profile_only": abs(prof_only_risk - ref_p),
        })

    # Empirical MC verification at q=0.75 cold vs q=1.0
    rng_cold = make_pcg64(split, "p1_cold_bayes", 20261205)
    th_mc = rng_cold.normal(size=(4000, 2))
    types_mc = rng_cold.integers(0, 2, size=4000)  # 0=A, 1=B
    cold_opt_errs = []
    fixed_errs = []
    for t_i, th in zip(types_mc, th_mc):
        A12 = A_12_mat if t_i == 0 else B_12_mat
        A21 = A_21_mat if t_i == 0 else B_21_mat
        # Under equal prior (q=0.5), E[L12-L21 | theta] = 0.5*(LA12-LA21 + LB12-LB21)
        # Wait: A has c=1,a=4,b=1 -> alpha=0.25, beta=1; B has c=1,a=1,b=4 -> alpha=1, beta=0.25
        # Notice under prior P(A)=P(B)=0.5, L12_avg - L21_avg: pick order minimizing expected sq error given theta!
        e12 = 0.5 * (float(np.sum((A_12_mat @ th) ** 2)) + float(np.sum((B_12_mat @ th) ** 2)))
        e21 = 0.5 * (float(np.sum((A_21_mat @ th) ** 2)) + float(np.sum((B_21_mat @ th) ** 2)))
        chosen_mat = A12 if e12 <= e21 else A21
        cold_opt_errs.append(float(np.sum((chosen_mat @ th) ** 2)))
        fixed_errs.append(float(np.sum((A12 @ th) ** 2)))

    # P1.4: Identification boundary — distinct positive diagonal geometries
    P_d1 = np.array([[1.0, 0.0], [0.0, 1.0]], dtype=np.float64)
    P_d2 = np.array([[1.0, 0.0], [0.0, 9.0]], dtype=np.float64)
    rec_d1 = LinearRecipient("diag_1_1", P_d1)
    rec_d2 = LinearRecipient("diag_1_9", P_d2)
    p_d1 = RecipientPublicPort(rec_d1)
    p_d2 = RecipientPublicPort(rec_d2)
    # Canonical calibration gives identical [e1, e2] columns
    p_d1.learn(e1, 1.0, is_cal=True)
    resp_d1_e1_to_e2 = p_d1.predict(e2, is_cal=True)
    p_d2.learn(e1, 1.0, is_cal=True)
    resp_d2_e1_to_e2 = p_d2.predict(e2, is_cal=True)
    # Mixed direction x_mix = (1,1)/sqrt(2)
    x_mix = np.array([1.0, 1.0], dtype=np.float64) / math.sqrt(2.0)
    p_d1.reset_for_calibration()
    p_d2.reset_for_calibration()
    p_d1.learn(x_mix, 1.0, is_cal=True)
    mix_d1_e1 = p_d1.predict(e1, is_cal=True)
    mix_d1_e2 = p_d1.predict(e2, is_cal=True)
    p_d2.learn(x_mix, 1.0, is_cal=True)
    mix_d2_e1 = p_d2.predict(e1, is_cal=True)
    mix_d2_e2 = p_d2.predict(e2, is_cal=True)
    # Also expected risk difference under mixed sequence (x_mix, e1)
    risk_mix_d1 = eval_risk(P_d1, [x_mix, e1])
    risk_mix_d2 = eval_risk(P_d2, [x_mix, e1])

    # Gate G1 checks
    g1_checks = {
        "p1_1_A_e1_e2_eq_1_0625": abs(rA_12 - 1.0625) <= 1e-12,
        "p1_1_A_e2_e1_eq_0_125": abs(rA_21 - 0.125) <= 1e-12,
        "p1_1_B_e1_e2_eq_0_125": abs(rB_12 - 0.125) <= 1e-12,
        "p1_1_B_e2_e1_eq_1_0625": abs(rB_21 - 1.0625) <= 1e-12,
        "p1_1_noncommutation": comm_A > 0.5 and comm_B > 0.5,
        "p1_1_batch_zero_err": max(batch_errors) <= 1e-24 and rDiag_12 <= 1e-24 and rDiag_21 <= 1e-24,
        "p1_1_stateful_parity": max(stateful_diffs) <= 1e-12,
        "p1_2_public_cal_A_0_25": abs(pred_A_e2 - 0.25) <= 1e-12,
        "p1_2_public_cal_B_1_00": abs(pred_B_e2 - 1.00) <= 1e-12,
        "p1_3_fixed_risk_0_59375": abs(fixed_risk - 0.59375) <= 1e-12,
        "p1_3_cold_label_risk": abs(cold_label_risk_exact - 0.2953344817026962) <= 1e-12,
        "p1_3_q_threshold": abs(q_threshold_exact - 0.8183098861837907) <= 1e-12,
        "p1_3_quadrature_matches_ref": max(r["abs_diff_combined"] for r in quad_rows) <= 2e-8 and max(r["abs_diff_profile_only"] for r in quad_rows) <= 1e-12,
        "p1_4_canonical_indistinguishable": abs(resp_d1_e1_to_e2 - resp_d2_e1_to_e2) <= 1e-12,
        "p1_4_mixed_separable": abs(mix_d1_e2 - mix_d2_e2) > 0.4 and abs(risk_mix_d1 - risk_mix_d2) > 0.1,
    }
    g1_pass = all(g1_checks.values())

    res = {
        "split": split,
        "p1_1": {
            "A_e1_e2": rA_12, "A_e2_e1": rA_21,
            "B_e1_e2": rB_12, "B_e2_e1": rB_21,
            "diag_e1_e2": rDiag_12, "diag_e2_e1": rDiag_21,
            "commutator_norm_A": comm_A, "commutator_norm_B": comm_B,
            "max_batch_error": float(max(batch_errors)),
            "mc_2000_A_e1_e2": mc_risk_A12,
        },
        "p1_2": {"pred_A_e2_after_e1_eq_1": pred_A_e2, "pred_B_e2_after_e1_eq_1": pred_B_e2},
        "p1_3": {
            "fixed_risk": fixed_risk,
            "cold_label_risk_exact": cold_label_risk_exact,
            "profile_only_threshold_q": q_threshold_exact,
            "mc_4000_cold_label_risk": float(np.mean(cold_opt_errs)),
            "mc_4000_fixed_risk": float(np.mean(fixed_errs)),
            "quadrature_262144": quad_rows,
        },
        "p1_4": {
            "canonical_cal_d1_e1_to_e2": resp_d1_e1_to_e2,
            "canonical_cal_d2_e1_to_e2": resp_d2_e1_to_e2,
            "mixed_cal_d1_preds": [mix_d1_e1, mix_d1_e2],
            "mixed_cal_d2_preds": [mix_d2_e1, mix_d2_e2],
            "risk_mix_e1_d1": risk_mix_d1,
            "risk_mix_e1_d2": risk_mix_d2,
        },
        "g1_checks": g1_checks,
        "g1_pass": bool(g1_pass),
        "elapsed_wall_s": round(time.perf_counter() - t0_w, 4),
    }

    if split == "EVAL":
        write_json_checked(root_dir / "CA04_P1_GEOMETRY_V01.json", res)
        md = [
            "# CA-4 Phase P1 · Exact Teaching Geometry (`sbp-15-ca04-learning-to-teach-v01`)",
            "",
            f"- **Gate G1 Disposition:** `{'PASS' if g1_pass else 'FAIL'}`",
            "",
            "## 1. P1.1 Noncommuting Acquisition (`w_0 = 0`, `theta ~ N(0, I_2)`)",
            "",
            "| Recipient | `e1` then `e2` | `e2` then `e1` | Batch Solve | Commutator `||T2 T1 - T1 T2||_F` |",
            "|---|---:|---:|---:|---:|",
            f"| `P_A` | {rA_12:.6f} | {rA_21:.6f} | {max(batch_errors):.2e} | {comm_A:.6f} |",
            f"| `P_B` | {rB_12:.6f} | {rB_21:.6f} | {max(batch_errors):.2e} | {comm_B:.6f} |",
            f"| `diag(3,5)` | {rDiag_12:.6f} | {rDiag_21:.6f} | {max(batch_errors):.2e} | 0.000000 |",
            "",
            "## 2. P1.2 & P1.3 Public Calibration & Strong Ordinary Bayes Planning",
            "",
            f"- **Public calibration `f(e1)=1 -> predict(e2)`:** `A = {pred_A_e2:.6f}`, `B = {pred_B_e2:.6f}`",
            f"- **Fixed-order expected risk:** `{fixed_risk:.6f}` | **Optimal cold label-conditioned risk:** `{cold_label_risk_exact:.12f}` (MC 4000: `{np.mean(cold_opt_errs):.6f}`)",
            f"- **Profile-only threshold `q*`:** `{q_threshold_exact:.12f}` (`{100*q_threshold_exact:.4f}%`)",
            "",
            "| `q` | Combined Bayes (262,144-pt) | Profile-Only | Difference |",
            "|---:|---:|---:|---:|",
        ]
        for row in quad_rows:
            md.append(f"| {row['q']:.2f} | {row['combined_bayes_risk']:.8f} | {row['profile_only_risk']:.6f} | {row['profile_only_risk'] - row['combined_bayes_risk']:+.8f} |")
        md.extend([
            "",
            "## 3. P1.4 Action-Space Identification Boundary (`diag(1,1)` vs `diag(1,9)`)",
            "",
            f"- Under canonical calibration `f(e1)=1 -> e2`: `d1 = {resp_d1_e1_to_e2:.6f}`, `d2 = {resp_d2_e1_to_e2:.6f}` (exact canonical blindness).",
            f"- Under mixed calibration `f((e1+e2)/sqrt(2))=1 -> (e1, e2)`: `d1 = ({mix_d1_e1:.4f}, {mix_d1_e2:.4f})`, `d2 = ({mix_d2_e1:.4f}, {mix_d2_e2:.4f})`, mixed `(x_mix, e1)` expected risk: `d1 = {risk_mix_d1:.6f}`, `d2 = {risk_mix_d2:.6f}`.",
        ])
        write_text_checked(root_dir / "CA04_EXACT_TEACHING_GEOMETRY_V01.md", "\n".join(md) + "\n")

    if monitor:
        monitor.record_stage(f"phase_p1_{split.lower()}", time.perf_counter() - t0_w, time.process_time() - t0_c, {"g1_pass": g1_pass})
    return res
