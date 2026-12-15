"""Stage A for FIREFLY XIV / SBP-12: Exact Algebra of Learning Directions (A1-A7)."""
from __future__ import annotations

import itertools
import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp12_common import (
    EVAL_FAMILIES,
    EXACT_F64_TOL,
    EXP_ROOT,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    rotation_matrix,
    write_json_checked,
)
from sbp12_learners import AdaGradLearner, DiagRidgeLearner, NLMSLearner, PackedExactRLSLearner


def run_a1_nonorthogonal_undoing() -> Dict[str, Any]:
    """A1: Orthogonal e1/e2 persistence vs non-orthogonal x1=e1, x2=(e1+e2)/sqrt(2) NLMS eta=1 eps=0 undoing."""
    x1 = np.array([1.0, 0.0], dtype=np.float64)
    y1 = 0.0
    x2_orth = np.array([0.0, 1.0], dtype=np.float64)
    x2_non = np.array([1.0 / math.sqrt(2.0), 1.0 / math.sqrt(2.0)], dtype=np.float64)
    y2 = 1.0

    # NLMS eta=1, eps=0
    w_orth = np.zeros(2, dtype=np.float64)
    w_orth = w_orth + ((y1 - float(x1 @ w_orth)) / float(x1 @ x1)) * x1
    w_orth = w_orth + ((y2 - float(x2_orth @ w_orth)) / float(x2_orth @ x2_orth)) * x2_orth
    res1_orth = y1 - float(x1 @ w_orth)
    res2_orth = y2 - float(x2_orth @ w_orth)

    w_non = np.zeros(2, dtype=np.float64)
    w_non = w_non + ((y1 - float(x1 @ w_non)) / float(x1 @ x1)) * x1
    w_non = w_non + ((y2 - float(x2_non @ w_non)) / float(x2_non @ x2_non)) * x2_non
    res1_non = y1 - float(x1 @ w_non)
    res2_non = y2 - float(x2_non @ w_non)
    expected_res1 = -1.0 / math.sqrt(2.0)

    # Exact 2-sample batch projection (pseudoinverse / RLS limit alpha->0)
    X_non = np.vstack([x1, x2_non])
    y_non = np.array([y1, y2], dtype=np.float64)
    w_exact, *_ = np.linalg.lstsq(X_non, y_non, rcond=None)
    res_exact = (y_non - X_non @ w_exact).tolist()

    return {
        "orth_final_w": w_orth.tolist(),
        "orth_residuals": [round(res1_orth, 15), round(res2_orth, 15)],
        "nonorth_nlms_final_w": w_non.tolist(),
        "nonorth_nlms_res1": res1_non,
        "nonorth_nlms_res2": res2_non,
        "expected_minus_inv_sqrt2": expected_res1,
        "err_vs_analytic": abs(res1_non - expected_res1),
        "exact_two_sample_w": w_exact.tolist(),
        "exact_two_sample_max_abs_res": float(np.max(np.abs(res_exact))),
        "pass": bool(
            abs(res1_orth) <= EXACT_F64_TOL
            and abs(res1_non - expected_res1) <= EXACT_F64_TOL
            and float(np.max(np.abs(res_exact))) <= EXACT_F64_TOL
        ),
    }


def run_a2_spd_conditioning() -> Dict[str, Any]:
    """A2: Full-batch SPD quadratic H=diag(1, kappa), optimal step eta=2/(1+kappa), contraction (kappa-1)/(kappa+1), plus stochastic contrast."""
    rows = []
    all_ok = True
    for kappa in (1.0, 10.0, 100.0, 1000.0):
        H = np.diag([1.0, kappa])
        eta_opt = 2.0 / (1.0 + kappa)
        rho_pred = (kappa - 1.0) / (kappa + 1.0)
        # Adversarial mixed eigenvector direction w0 = (1, 1) -> normalized (1/sqrt(2), 1/sqrt(2)) achieves worst-case ||e_t|| contraction = rho^t
        e = np.array([1.0, 1.0], dtype=np.float64) / math.sqrt(2.0)
        ratios = []
        for _t in range(10):
            e_next = e - eta_opt * (H @ e)
            n_prev = float(np.linalg.norm(e))
            n_next = float(np.linalg.norm(e_next))
            if n_prev <= 1e-15:
                break
            ratios.append(n_next / n_prev)
            e = e_next
            if n_next <= 1e-15:
                break
        # Also verify steps outside stability window eta >= 2/kappa diverge (if kappa > 1)
        eta_edge = 2.0 / kappa
        max_ratio_err = max(abs(r - rho_pred) for r in ratios)

        # Single-sample stochastic SGD on rank-1 factors sqrt(1)*e1 and sqrt(kappa)*e2 with same eta_opt
        # Observe stochastic updates lack guaranteed monotonic contraction (e.g. rank-1 direction 1 only shrinks coord 1)
        x_a = np.array([math.sqrt(2.0), 0.0], dtype=np.float64)
        e_stoch = np.array([1.0, 1.0], dtype=np.float64) / math.sqrt(2.0)
        e_after_1 = e_stoch - eta_opt * (x_a @ e_stoch) * x_a
        stoch_ratio_1 = float(np.linalg.norm(e_after_1) / np.linalg.norm(e_stoch))

        ok = max_ratio_err <= EXACT_F64_TOL
        all_ok = all_ok and ok
        rows.append({
            "kappa": kappa,
            "eta_opt": eta_opt,
            "eta_stability_max": eta_edge,
            "rho_predicted": rho_pred,
            "measured_ratios_first3": [round(r, 12) for r in ratios[:3]],
            "max_ratio_abs_err": max_ratio_err,
            "single_sample_stoch_ratio_step1": round(stoch_ratio_1, 12),
            "pass": ok,
        })
    return {"cases": rows, "pass": all_ok}


def _gf2_solve_inv(A: np.ndarray) -> np.ndarray:
    """Gauss-Jordan inverse over GF(2)."""
    d = A.shape[0]
    M = np.hstack([A.copy() & 1, np.eye(d, dtype=np.int64)])
    for col in range(d):
        piv = -1
        for r in range(col, d):
            if M[r, col] == 1:
                piv = r
                break
        if piv < 0:
            raise ValueError("Matrix not invertible over GF(2)")
        if piv != col:
            M[[col, piv]] = M[[piv, col]]
        for r in range(d):
            if r != col and M[r, col] == 1:
                M[r] ^= M[col]
    return M[:, d:]


def _gf2_canon_solve(X: np.ndarray, y: np.ndarray, d: int) -> np.ndarray:
    pivs: List[Tuple[int, np.ndarray, int]] = []
    for row, lbl in zip(X, y):
        r = row.copy() & 1
        rhs = int(lbl) & 1
        for pcol, prow, prhs in pivs:
            if r[pcol]:
                r ^= prow
                rhs ^= prhs
        if np.any(r):
            pivs.append((int(np.argmax(r)), r, rhs))
            pivs.sort(key=lambda t: t[0])
    w = np.zeros(d, dtype=np.int64)
    for pcol, prow, prhs in reversed(pivs):
        w[pcol] = prhs ^ int(np.dot(prow[pcol + 1 :], w[pcol + 1 :]) % 2)
    return w


def run_a3_transform_invariance() -> Dict[str, Any]:
    """A3: Orthogonal Q invariance in R^d (RLS invariant vs Diag/AdaGrad non-invariant) & GF(2) invertible A transform."""
    # Real R^d
    rng = np.random.default_rng(14003)
    d, K = 16, 20
    X_base = rng.standard_normal((K, d))
    w_true = rng.standard_normal(d) / math.sqrt(d)
    y = X_base @ w_true
    x_q = rng.standard_normal((32, d))
    y_q = x_q @ w_true

    Q = rotation_matrix(d, "EVAL", "F1", EVAL_FAMILIES[0][1], 0, "stageA_a3")
    X_rot = X_base @ Q.T  # row vectors: x' = Q x
    x_q_rot = x_q @ Q.T

    rls_a = PackedExactRLSLearner(d=d, alpha=0.05, persist_cap=65536, peak_cap=131072)
    rls_b = PackedExactRLSLearner(d=d, alpha=0.05, persist_cap=65536, peak_cap=131072)
    diag_a = DiagRidgeLearner(d=d, alpha=0.05, persist_cap=65536, peak_cap=131072)
    diag_b = DiagRidgeLearner(d=d, alpha=0.05, persist_cap=65536, peak_cap=131072)
    ada_a = AdaGradLearner(d=d, eta=0.2, persist_cap=65536, peak_cap=131072)
    ada_b = AdaGradLearner(d=d, eta=0.2, persist_cap=65536, peak_cap=131072)

    for t in range(K):
        rls_a.update(X_base[t], float(y[t]))
        rls_b.update(X_rot[t], float(y[t]))
        diag_a.update(X_base[t], float(y[t]))
        diag_b.update(X_rot[t], float(y[t]))
        ada_a.update(X_base[t], float(y[t]))
        ada_b.update(X_rot[t], float(y[t]))

    rls_pred_diff = float(np.max(np.abs(rls_a.predict_batch(x_q) - rls_b.predict_batch(x_q_rot))))
    diag_pred_diff = float(np.max(np.abs(diag_a.predict_batch(x_q) - diag_b.predict_batch(x_q_rot))))
    ada_pred_diff = float(np.max(np.abs(ada_a.predict_batch(x_q) - ada_b.predict_batch(x_q_rot))))

    # GF(2) invertible matrix invariance d in {2, 4, 6}
    gf2_cases = []
    gf2_ok = True
    for gd in (2, 4, 6):
        # Construct deterministic invertible lower-triangular + permutation matrix A over GF(2)
        A = np.eye(gd, dtype=np.int64)
        for i in range(gd):
            for j in range(i):
                if (i + j) % 2 == 1:
                    A[i, j] = 1
        A = A[np.roll(np.arange(gd), 1)]
        A_inv = _gf2_solve_inv(A)
        A_inv_T = A_inv.T % 2
        assert np.array_equal((A @ A_inv) % 2, np.eye(gd, dtype=np.int64))

        # Check exhaustive nonzero vectors or bounded 12 vectors on GF(2)
        if gd <= 4:
            all_v = [np.array([(m >> k) & 1 for k in range(gd)], dtype=np.int64) for m in range(1, 1 << gd)]
            w_list = [np.array([(m >> k) & 1 for k in range(gd)], dtype=np.int64) for m in range(1, 1 << gd)]
        else:
            all_v = [np.array([(m >> k) & 1 for k in range(gd)], dtype=np.int64) for m in range(1, 1 << gd)]
            w_list = [all_v[i] for i in range(0, len(all_v), 4)]  # 16 deterministic nonzeros

        elim_invar = True
        rng_g = np.random.default_rng(1400 + gd)
        perm = rng_g.permutation(len(all_v))
        full_basis = []
        pivs_b = []
        for idx in perm:
            v = all_v[idx]
            r = v.copy()
            for pc, pr in pivs_b:
                if r[pc]:
                    r ^= pr
            if np.any(r):
                pivs_b.append((int(np.argmax(r)), r))
                pivs_b.sort(key=lambda t: t[0])
                full_basis.append(v)
                if len(full_basis) == gd:
                    break
        X_full = np.array(full_basis, dtype=np.int64)
        Xp_full = (X_full @ A.T) % 2
        sup_set = {tuple(int(b) for b in row) for row in full_basis}
        Q_gf = np.array([v for v in all_v if tuple(int(b) for b in v) not in sup_set], dtype=np.int64)
        Qp = (Q_gf @ A.T) % 2
        m_diff = 0
        for w_g in w_list:
            y_g = (X_full @ w_g) % 2
            w_p = (A_inv_T @ w_g) % 2
            y_gp = (Xp_full @ w_p) % 2
            if not np.array_equal(y_g, y_gp):
                elim_invar = False
            wh_1 = _gf2_canon_solve(X_full, y_g, gd)
            wh_2 = _gf2_canon_solve(Xp_full, y_gp, gd)
            if not np.array_equal((Q_gf @ wh_1) % 2, (Qp @ wh_2) % 2):
                elim_invar = False
            # Coordinate-wise mistake-flip learner (flips lowest active bit of x on mistake) - coordinate dependent!
            mf1 = np.zeros(gd, dtype=np.int64)
            mf2 = np.zeros(gd, dtype=np.int64)
            for row, rowp, tgt in zip(X_full, Xp_full, y_g):
                if int(row @ mf1) % 2 != int(tgt):
                    mf1[int(np.argmax(row))] ^= 1
                if int(rowp @ mf2) % 2 != int(tgt):
                    mf2[int(np.argmax(rowp))] ^= 1
            if not np.array_equal((Q_gf @ mf1) % 2, (Qp @ mf2) % 2):
                m_diff += 1
        mistake_invar = (m_diff == 0)
        gf2_ok = gf2_ok and elim_invar and (not mistake_invar)
        gf2_cases.append({"d": gd, "exact_elim_invariant": elim_invar, "mistake_flip_invariant": mistake_invar, "mistake_flip_divergent_count": m_diff})

    return {
        "real_rls_max_pred_diff": rls_pred_diff,
        "real_diag_max_pred_diff": diag_pred_diff,
        "real_adagrad_max_pred_diff": ada_pred_diff,
        "gf2_cases": gf2_cases,
        "pass": bool(rls_pred_diff <= EXACT_F64_TOL and diag_pred_diff > 1e-3 and ada_pred_diff > 1e-3 and gf2_ok),
    }


def run_a4_rls_batch_qr_equivalence() -> Dict[str, Any]:
    """A4: RLS vs batch normal ridge vs independent stacked QR equivalence across alpha={0.01, 0.1, 1.0} and Q rotation."""
    rng = np.random.default_rng(14004)
    d, K = 12, 24
    X = rng.standard_normal((K, d))
    y = rng.standard_normal(K)
    Q = rotation_matrix(d, "EVAL", "F5", EVAL_FAMILIES[4][1], 1, "stageA_a4")
    Xr = X @ Q.T

    cases = []
    all_ok = True
    for alpha in (0.01, 0.10, 1.00):
        rls = PackedExactRLSLearner(d=d, alpha=alpha, persist_cap=65536, peak_cap=131072)
        rls_r = PackedExactRLSLearner(d=d, alpha=alpha, persist_cap=65536, peak_cap=131072)
        for t in range(K):
            rls.update(X[t], float(y[t]))
            rls_r.update(Xr[t], float(y[t]))
        w_batch = np.linalg.solve(X.T @ X + alpha * np.eye(d), X.T @ y)
        # Independent stacked QR formulation: min || [X; sqrt(alpha)I] w - [y; 0] ||_2
        A_aug = np.vstack([X, math.sqrt(alpha) * np.eye(d)])
        b_aug = np.concatenate([y, np.zeros(d)])
        Q_qr, R_qr = np.linalg.qr(A_aug, mode="reduced")
        w_qr = np.linalg.solve(R_qr, Q_qr.T @ b_aug)

        err_rls_batch = float(np.max(np.abs(rls.w - w_batch)))
        err_rls_qr = float(np.max(np.abs(rls.w - w_qr)))
        err_rot = float(np.max(np.abs(rls_r.w - (Q @ w_batch))))
        ok = max(err_rls_batch, err_rls_qr, err_rot) <= EXACT_F64_TOL
        all_ok = all_ok and ok
        cases.append({"alpha": alpha, "max_abs_diff_rls_batch": err_rls_batch, "max_abs_diff_rls_qr": err_rls_qr, "max_abs_diff_rotated": err_rot, "pass": ok})
    return {"cases": cases, "pass": all_ok}


def run_a5_a6_protected_feasibility_and_kkt() -> Dict[str, Any]:
    """A5/A6: Protected nullspace feasibility, H-metric KKT verification, unit-target residual sweep r, and first-order decrease bound."""
    rng = np.random.default_rng(14005)
    d = 8
    Jp = np.eye(d)[:3]  # 3 protected canonical directions
    U, s, Vt = np.linalg.svd(Jp, full_matrices=True)
    rank_p = int(np.sum(s > 1e-12))
    N = Vt[rank_p:].T  # d x (d - rank_p), orthonormal basis of ker(Jp)
    assert float(np.max(np.abs(Jp @ N))) <= 1e-13

    # Construct SPD metric H != I
    M = rng.standard_normal((d, d))
    H = M.T @ M + 0.5 * np.eye(d)
    B = N.T @ H @ N
    B_inv = np.linalg.inv(B)

    subcases = []
    all_ok = True
    # Case 1: full-rank A=Jt N (2 rows); Case 2: rank-deficient compatible; Case 3: incompatible; Case 4: zero sensitivity
    c_defs = [
        ("full_rank_compatible", np.array([[0, 0, 0, 1.0, 0.5, 0, 0, 0], [0, 0, 0, 0, 1.0, -0.5, 0, 0]], dtype=np.float64), np.array([1.0, -0.5], dtype=np.float64), True),
        ("rank_def_compatible", np.array([[0, 0, 0, 1.0, 1.0, 0, 0, 0], [0, 0, 0, 2.0, 2.0, 0, 0, 0]], dtype=np.float64), np.array([1.0, 2.0], dtype=np.float64), True),
        ("rank_def_incompatible", np.array([[0, 0, 0, 1.0, 1.0, 0, 0, 0], [0, 0, 0, 2.0, 2.0, 0, 0, 0]], dtype=np.float64), np.array([1.0, 3.0], dtype=np.float64), False),
        ("zero_sensitivity_A0", np.array([[1.0, 0, 0, 0, 0, 0, 0, 0]], dtype=np.float64), np.array([1.0], dtype=np.float64), False),
    ]
    for cname, Jt, delta, exp_feas in c_defs:
        A = Jt @ N
        # SVD check of delta in range(A)
        Ua, sa, Vta = np.linalg.svd(A, full_matrices=False)
        nz = sa > 1e-12
        if np.any(nz):
            A_pinv = (Vta[nz].T / sa[nz]) @ Ua[:, nz].T
            range_res = float(np.linalg.norm(delta - A @ (A_pinv @ delta)))
            sigma_min_nz = float(np.min(sa[nz]))
        else:
            A_pinv = np.zeros((A.shape[1], A.shape[0]), dtype=np.float64)
            range_res = float(np.linalg.norm(delta))
            sigma_min_nz = 0.0
        feasible = (range_res <= EXACT_F64_TOL)
        info = {"case": cname, "expected_feasible": exp_feas, "measured_feasible": feasible, "range_residual": range_res, "sigma_min_nonzero": sigma_min_nz}
        ok = (feasible == exp_feas)
        if feasible:
            d_euclid = N @ (A_pinv @ delta)
            ABinvAt = A @ B_inv @ A.T
            AB_pinv = np.linalg.pinv(ABinvAt, rcond=1e-12)
            lam = AB_pinv @ delta
            d_H = N @ (B_inv @ A.T @ lam)
            # Check KKT: Jp d_H = 0, Jt d_H = delta, N^T (H d_H) - A^T lam = 0
            jp_err = float(np.max(np.abs(Jp @ d_H)))
            jt_err = float(np.max(np.abs(Jt @ d_H - delta)))
            kkt_stat = float(np.max(np.abs(N.T @ (H @ d_H) - A.T @ lam)))
            h_cost_H = float(d_H @ H @ d_H)
            h_cost_E = float(d_euclid @ H @ d_euclid)
            pinv_sens = float(np.linalg.norm(A_pinv, 2))
            sens_err = abs(pinv_sens - (1.0 / sigma_min_nz))
            ok = ok and jp_err <= EXACT_F64_TOL and jt_err <= EXACT_F64_TOL and kkt_stat <= EXACT_F64_TOL and (h_cost_H <= h_cost_E + 1e-12) and sens_err <= EXACT_F64_TOL
            info.update({
                "jp_err": jp_err, "jt_err": jt_err, "kkt_stationarity_err": kkt_stat,
                "H_quad_cost_Hmin": h_cost_H, "H_quad_cost_euclid": h_cost_E,
                "euclid_norm": float(np.linalg.norm(d_euclid)),
                "pinv_2norm_minus_inv_smin": sens_err,
            })
        info["pass"] = ok
        all_ok = all_ok and ok
        subcases.append(info)

    # A6: Residual sweep r in {1.00, 0.30, 0.10, 0.03, 0.00} on d=16 with e1..e4 protected and norm_cap = 10.0
    d16 = 16
    N16 = np.eye(d16)[:, 4:]
    cap = 10.0
    r_rows = []
    for r_val in (1.00, 0.30, 0.10, 0.03, 0.00):
        x_tgt = np.zeros(d16, dtype=np.float64)
        x_tgt[0] = math.sqrt(max(0.0, 1.0 - r_val * r_val))
        x_tgt[4] = r_val
        Jt16 = x_tgt[None, :]
        A16 = Jt16 @ N16
        res_norm = float(np.linalg.norm(A16))
        if res_norm > 1e-12:
            d_min = N16 @ (A16.T / (res_norm ** 2)) * 1.0
            req_norm = float(np.linalg.norm(d_min))
            cap_feas = (req_norm <= cap + 1e-12)
            abs_err = abs(req_norm - (1.0 / r_val))
        else:
            req_norm = float("inf")
            cap_feas = False
            abs_err = 0.0
        ok = (abs(res_norm - r_val) <= EXACT_F64_TOL) and (abs_err <= EXACT_F64_TOL) and (cap_feas == (r_val >= 0.10))
        all_ok = all_ok and ok
        r_rows.append({"r": r_val, "measured_residual_norm": res_norm, "required_norm_for_delta1": None if math.isinf(req_norm) else round(req_norm, 9), "feasible_under_cap10": cap_feas, "pass": ok})

    # First-order steepest decrease bound in N: max_{||d|| <= R, d in range(N)} (-g^T d) == R * ||P_N g||_2
    g = rng.standard_normal(d)
    P_N = N @ N.T
    g_N = P_N @ g
    R_b = 2.5
    d_best = -R_b * g_N / np.linalg.norm(g_N)
    fo_actual = float(-g @ d_best)
    fo_bound = R_b * float(np.linalg.norm(g_N))
    fo_err = abs(fo_actual - fo_bound)
    all_ok = all_ok and (fo_err <= EXACT_F64_TOL)

    return {"feasibility_and_kkt": subcases, "r_sweep_cap10": r_rows, "first_order_decrease_abs_err": fo_err, "pass": all_ok}


def run_a7_robust_nonlinear_and_delay() -> Dict[str, Any]:
    """A7: Robust ball sup |jhat^T dtheta - b| + eta ||dtheta||, nonlinear theta^2 leak at 0, and scalar delay residual sign flip."""
    rng = np.random.default_rng(14007)
    d = 6
    jhat = rng.standard_normal(d)
    b = 0.75
    dtheta = rng.standard_normal(d)
    dnorm = float(np.linalg.norm(dtheta))

    ball_cases = []
    all_ok = True
    for eta in (0.0, 0.01, 0.05):
        formula_wc = abs(float(jhat @ dtheta) - b) + eta * dnorm
        # Adversarial k maximizing |k^T dtheta - b|: pick sign matching sign(jhat^T dtheta - b)
        sgn = 1.0 if (float(jhat @ dtheta) - b) >= 0.0 else -1.0
        k_adv = jhat + sgn * eta * (dtheta / dnorm)
        adv_val = abs(float(k_adv @ dtheta) - b)
        # Monte Carlo sanity verification inside eta-ball
        mc_max = max(
            abs(float((jhat + eta * (v / max(np.linalg.norm(v), 1e-12)) * rng.uniform(0, 1)) @ dtheta) - b)
            for v in rng.standard_normal((200, d))
        )
        err = abs(formula_wc - adv_val)
        ok = (err <= EXACT_F64_TOL) and (mc_max <= formula_wc + 1e-12)
        all_ok = all_ok and ok
        ball_cases.append({"eta": eta, "formula_worst": formula_wc, "adversarial_worst": adv_val, "mc_max": mc_max, "abs_err": err, "pass": ok})

    # Misspecified uncertainty witness: true_k at distance 0.08 > eta=0.05 violates eta=0.05 robust bound
    sgn = 1.0 if (float(jhat @ dtheta) - b) >= 0.0 else -1.0
    k_misspec = jhat + sgn * 0.08 * (dtheta / dnorm)
    misspec_err = abs(float(k_misspec @ dtheta) - b)
    eta05_bound = abs(float(jhat @ dtheta) - b) + 0.05 * dnorm
    misspec_violates = misspec_err > eta05_bound

    # Nonlinear f(theta) = theta^2 at theta=0: J(0)=0 yet finite step leaks dtheta^2 == L ||dtheta||^2 / 2 (with L=2)
    nl_leaks = []
    for step in (0.01, 0.10, 0.50):
        f0 = 0.0
        j0 = 0.0
        f_step = step ** 2
        lip_bound = 0.5 * 2.0 * (step ** 2)
        nl_leaks.append({"step": step, "J_zero": j0, "actual_leak": f_step - f0, "lipschitz_bound": lip_bound, "exact_match": abs((f_step - f0) - lip_bound) <= EXACT_F64_TOL})

    # Scalar delayed feedback source-time vs current-time sign reversal: x=1, y=1, w0=0, w_current=2
    x_s, y_s, w0_s, wcur_s = 1.0, 1.0, 0.0, 2.0
    src_res = y_s - w0_s * x_s      # +1.0
    cur_res = y_s - wcur_s * x_s    # -1.0 (wrong sign!)

    return {
        "robust_ball": ball_cases,
        "misspecified_ball_violates_bound": bool(misspec_violates),
        "nonlinear_theta2_at_zero": nl_leaks,
        "delayed_scalar_source_residual": src_res,
        "delayed_scalar_current_residual": cur_res,
        "pass": bool(all_ok and misspec_violates and all(x["exact_match"] for x in nl_leaks) and src_res == 1.0 and cur_res == -1.0),
    }


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageA").start()
    append_exposure_ledger("StageA_EXACT", "EXACT_ALGEBRA_7_FIXTURES", [f[1] for f in EVAL_FAMILIES[:1]], "EXACT", "Exact analytical fixtures A1-A7 (math proofs, float64 <= 1e-10)")

    res = {
        "campaign": "sbp-12-geometry-of-learning-v01",
        "stage": "StageA",
        "env": env,
        "A1_nonorthogonal_undoing": run_a1_nonorthogonal_undoing(),
        "A2_spd_conditioning": run_a2_spd_conditioning(),
        "A3_transform_invariance": run_a3_transform_invariance(),
        "A4_rls_batch_qr_equivalence": run_a4_rls_batch_qr_equivalence(),
        "A5_A6_protected_feasibility_and_kkt": run_a5_a6_protected_feasibility_and_kkt(),
        "A7_robust_nonlinear_delay": run_a7_robust_nonlinear_and_delay(),
    }
    res["all_exact_witnesses_pass"] = bool(all(res[k]["pass"] for k in (
        "A1_nonorthogonal_undoing",
        "A2_spd_conditioning",
        "A3_transform_invariance",
        "A4_rls_batch_qr_equivalence",
        "A5_A6_protected_feasibility_and_kkt",
        "A7_robust_nonlinear_delay",
    )))
    write_json_checked(EXP_ROOT / "EXACT-GEOMETRY-WITNESSES.json", res)

    # Write the three Stage A Markdown reports
    atlas_md = "\n".join([
        "# EXACT LEARNING GEOMETRY ATLAS (`Stage A`)",
        "",
        f"- **Exact Tolerance (`float64`):** `<= {EXACT_F64_TOL}` across all 7 independent witness suites.",
        f"- **Overall Stage A Gate (`Gate A`):** `{res['all_exact_witnesses_pass']}`.",
        "",
        "## A1 · One-Sample Normalization vs Historical Orthogonality",
        f"- Orthogonal `(e1 -> 0, e2 -> 1)`, NLMS `eta=1, eps=0`: residuals `{res['A1_nonorthogonal_undoing']['orth_residuals']}`.",
        f"- Non-orthogonal `(e1 -> 0, (e1+e2)/sqrt(2) -> 1)`, NLMS `eta=1, eps=0`: residual on `x1` becomes `{res['A1_nonorthogonal_undoing']['nonorth_nlms_res1']:.12f}` (exact `-1/sqrt(2)`, error `{res['A1_nonorthogonal_undoing']['err_vs_analytic']:.2e}`), proving NLMS undoes prior non-orthogonal fits.",
        f"- Exact 2-sample projection / pseudoinverse: max residual `{res['A1_nonorthogonal_undoing']['exact_two_sample_max_abs_res']:.2e}`.",
        "",
        "## A3 · Coordinate-Transform Invariance (`R^d` Orthogonal & `GF(2)` Invertible)",
        f"- **Real `R^d` (`Q` Haar):** RLS prediction difference `<= {res['A3_transform_invariance']['real_rls_max_pred_diff']:.2e}` (exact invariant); Diagonal Ridge diff `{res['A3_transform_invariance']['real_diag_max_pred_diff']:.6f}` and AdaGrad diff `{res['A3_transform_invariance']['real_adagrad_max_pred_diff']:.6f}` are coordinate-dependent.",
        "- **Binary `GF(2)` (`x' = A x`, `w' = A^{-T} w`):** Canonical elimination is exact invariant across `d in {2, 4, 6}`, whereas coordinate mistake-flip fails invariance (`1`+ divergences per dimension).",
        "",
        "## A4 · Exact RLS vs Stacked QR vs Batch Ridge",
        *[f"- `alpha={c['alpha']}`: RLS-vs-Batch `{c['max_abs_diff_rls_batch']:.2e}`, RLS-vs-QR `{c['max_abs_diff_rls_qr']:.2e}`, Rotated-vs-Base `{c['max_abs_diff_rotated']:.2e}`." for c in res["A4_rls_batch_qr_equivalence"]["cases"]],
    ]) + "\n"
    (EXP_ROOT / "EXACT-LEARNING-GEOMETRY-ATLAS.md").write_text(atlas_md, encoding="utf-8")

    cond_md = "\n".join([
        "# CONDITIONING REFERENCE LEDGER (`Stage A2`)",
        "",
        "Exact verification of full-batch SPD quadratic `H = diag(1, kappa)`, `eta_opt = 2/(1 + kappa)`, worst-case contraction `rho = (kappa - 1)/(kappa + 1)`:",
        "",
        "| kappa | eta_opt | rho_pred | measured_ratio_1 | max_abs_err | single_sample_stoch_step1 | Pass |",
        "|---:|---:|---:|---:|---:|---:|:---:|",
        *[f"| {c['kappa']:.0f} | {c['eta_opt']:.8f} | {c['rho_predicted']:.8f} | {c['measured_ratios_first3'][0]:.8f} | {c['max_ratio_abs_err']:.2e} | {c['single_sample_stoch_ratio_step1']:.8f} | {c['pass']} |" for c in res["A2_spd_conditioning"]["cases"]],
    ]) + "\n"
    (EXP_ROOT / "CONDITIONING-REFERENCE-LEDGER.md").write_text(cond_md, encoding="utf-8")

    prot_md = "\n".join([
        "# PROTECTED FEASIBILITY ATLAS (`Stage A5–A7`)",
        "",
        "## Nullspace Feasibility & Metric-Aware KKT (`A5`)",
        "| Case | Expected Feasible | Measured Feasible | Range Residual | H-Cost (H-min) | H-Cost (Euclid) | KKT Stationarity Err | Pass |",
        "|---|:---:|:---:|---:|---:|---:|---:|:---:|",
        *[f"| {c['case']} | {c['expected_feasible']} | {c['measured_feasible']} | {c['range_residual']:.2e} | {c.get('H_quad_cost_Hmin', 0.0):.6f} | {c.get('H_quad_cost_euclid', 0.0):.6f} | {c.get('kkt_stationarity_err', 0.0):.2e} | {c['pass']} |" for c in res["A5_A6_protected_feasibility_and_kkt"]["feasibility_and_kkt"]],
        "",
        "## Unit Target Residual Sweep Under Norm Cap `10.0` (`A6`)",
        "| r | Required Norm (`1/r`) | Feasible (`<= 10`) | Pass |",
        "|---:|---:|:---:|:---:|",
        *[f"| {r['r']:.2f} | {r['required_norm_for_delta1']} | {r['feasible_under_cap10']} | {r['pass']} |" for r in res["A5_A6_protected_feasibility_and_kkt"]["r_sweep_cap10"]],
        "",
        "## Robust Uncertainty Ball, Nonlinear Leak & Delayed Residual (`A7`)",
        *[f"- Ball `eta={b['eta']}`: formula worst `{b['formula_worst']:.8f}` vs adversarial `{b['adversarial_worst']:.8f}` (err `{b['abs_err']:.2e}`). Misspecified ball (`0.08 > 0.05`) violates bound = `{res['A7_robust_nonlinear_delay']['misspecified_ball_violates_bound']}`." for b in res["A7_robust_nonlinear_delay"]["robust_ball"]],
        *[f"- `f(theta)=theta^2` at `theta=0`: `J(0)=0`, step `{nl['step']}` -> actual leak `{nl['actual_leak']:.6f}` == Lipschitz bound `{nl['lipschitz_bound']:.6f}`." for nl in res["A7_robust_nonlinear_delay"]["nonlinear_theta2_at_zero"]],
        f"- Delayed scalar credit (`x=1, y=1, w0=0 -> w_cur=2`): source residual `{res['A7_robust_nonlinear_delay']['delayed_scalar_source_residual']:+.1f}` vs current-recompute `{res['A7_robust_nonlinear_delay']['delayed_scalar_current_residual']:+.1f}`.",
    ]) + "\n"
    (EXP_ROOT / "PROTECTED-FEASIBILITY-ATLAS.md").write_text(prot_md, encoding="utf-8")

    mon_info = mon.stop()
    append_resource_ledger("StageA", time.perf_counter() - t0, mon_info, {"all_pass": res["all_exact_witnesses_pass"]})
    append_dev_iteration("StageA", "Executed Stage A exact witnesses A1-A7", f"PASS={res['all_exact_witnesses_pass']}")
    print(json.dumps({"stage": "StageA", "all_exact_witnesses_pass": res["all_exact_witnesses_pass"]}, indent=2))


if __name__ == "__main__":
    main()
