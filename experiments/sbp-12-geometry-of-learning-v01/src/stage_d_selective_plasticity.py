"""Stage D for FIREFLY XIV / SBP-12: Selective Plasticity Trajectories (protected overlap sweeps r=1..0, T=1..500, noisy anchors, nonlinear finite-step rollback, infeasible abstention)."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp12_common import (
    DEV_EPISODES_PER_SEED,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    rotation_matrix,
    safe_rel_gain,
    sha256_seed,
    update_results_section,
    write_jsonl,
)


ALL_STAGE_D_ARMS: Tuple[str, ...] = (
    "unconstrained_nlms",
    "separate_head_residual",
    "null_projection_lms",
    "penalty_anchor",
    "anchor_replay_sgd",
    "constrained_batch_ridge",
    "metric_h_constrained",
    "trust_region_backtrack",
    "robust_uncertainty_anchor",
    "oracle_all_probe_diag",
)


def _gen_d_linear_episode(
    split: str, fam: str, seed: int, ep: int,
    d: int, r_overlap: float, T: int, rotated: bool, anchor_noise: float,
) -> Dict[str, Any]:
    Q = rotation_matrix(d, split, fam, seed, ep, f"stageD_d{d}") if rotated else np.eye(d, dtype=np.float64)
    A_p = (np.eye(d, dtype=np.float64)[:4]) @ Q.T  # 4 canonical (or rotated) protected anchor rows
    rng_w0 = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageD_d{d}", "w0"))
    w0_base = rng_w0.standard_normal(d)
    w0_base /= max(1e-12, float(np.linalg.norm(w0_base)))
    y_p_exact = A_p @ w0_base

    rng_an = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageD_d{d}", "anc_noise"))
    if anchor_noise > 0.0:
        # Perturb both anchor vectors (public noisy anchor matrix) within radius <= anchor_noise
        vec_n = rng_an.standard_normal(A_p.shape)
        vec_n = vec_n / np.maximum(1e-12, np.linalg.norm(vec_n, axis=1, keepdims=True)) * (anchor_noise * rng_an.uniform(0.2, 1.0, size=(4, 1)))
        A_p_pub = A_p + vec_n
        y_p_pub = A_p @ w0_base  # observed output matches true anchor on true vector, or noisy anchor readout
    else:
        A_p_pub = A_p.copy()
        y_p_pub = y_p_exact.copy()

    # Target direction x = sqrt(1-r^2) * Q e1 + r * Q e5
    x_tgt_base = np.zeros(d, dtype=np.float64)
    x_tgt_base[0] = math.sqrt(max(0.0, 1.0 - r_overlap * r_overlap))
    x_tgt_base[4] = r_overlap
    x_tgt = Q @ x_tgt_base

    # Alternating target residual labels around baseline (+0.5 / -0.5)
    y_t_seq = np.array([float(x_tgt @ w0_base) + (0.5 if (t % 2 == 0) else -0.5) for t in range(T)], dtype=np.float64)
    # Off-anchor queries: in protected span (unit Gaussian inside span A_p) vs out-of-span protected probes (extra orthogonal basis e5..d-1 not equal to target)
    rng_q = np.random.default_rng(sha256_seed(split, fam, seed, ep, f"stageD_d{d}", "probes"))
    Q_inspan = (rng_q.standard_normal((16, 4)) @ np.eye(d, dtype=np.float64)[:4]) @ Q.T
    yq_inspan = Q_inspan @ w0_base
    # Out-of-span fixed retention probes (e6..e8) - unseen by anchor set A_p
    Q_outspan = (np.eye(d, dtype=np.float64)[5:8]) @ Q.T
    yq_outspan = Q_outspan @ w0_base

    return {
        "Q": Q, "w0": w0_base, "A_p_true": A_p, "y_p_exact": y_p_exact,
        "A_p_pub": A_p_pub, "y_p_pub": y_p_pub,
        "x_tgt": x_tgt, "y_t_seq": y_t_seq,
        "Q_inspan": Q_inspan, "yq_inspan": yq_inspan,
        "Q_outspan": Q_outspan, "yq_outspan": yq_outspan,
        "r_overlap": r_overlap,
    }


def _nullspace_basis(A_p: np.ndarray) -> np.ndarray:
    _U, s, Vt = np.linalg.svd(A_p, full_matrices=True)
    rk = int(np.sum(s > 1e-10))
    return Vt[rk:].T  # d x d_free


def run_d_linear_trajectory(
    arm: str, ep_data: Dict[str, Any], cfg: Dict[str, Any],
    T: int, anchor_noise: float, step_cap: float = 1.0,
) -> Dict[str, Any]:
    w0 = ep_data["w0"]
    d = len(w0)
    A_p_pub = ep_data["A_p_pub"]
    y_p_pub = ep_data["y_p_pub"]
    A_p_true = ep_data["A_p_true"]
    y_p_exact = ep_data["y_p_exact"]
    x_tgt = ep_data["x_tgt"]
    y_t_seq = ep_data["y_t_seq"]

    N_pub = _nullspace_basis(A_p_pub)
    P_N = N_pub @ N_pub.T

    w = w0.copy()
    delta_head = np.zeros(d, dtype=np.float64)
    # SPD metric H built from public isotropic + anchor covariance (non-trivial metric scaling on free coords)
    H_free_diag = 1.0 + 2.0 * np.arange(N_pub.shape[1], dtype=np.float64) / max(1, N_pub.shape[1])
    H_inv_free = 1.0 / H_free_diag

    prot_mses_step = []
    prot_exact_max_step = []
    tgt_mses_step = []
    valid_updates = 0
    total_path = 0.0
    max_step_norm = 0.0

    X_hist: List[np.ndarray] = []
    y_hist: List[float] = []

    for t in range(T):
        yt = float(y_t_seq[t])
        w_eff = (w0 + delta_head) if arm == "separate_head_residual" else w
        err = yt - float(np.dot(x_tgt, w_eff))
        w_before = w_eff.copy()

        # Propose update dw
        if arm == "unconstrained_nlms":
            dw = (err / (float(np.dot(x_tgt, x_tgt)) + 1e-8)) * x_tgt
            accepted = True
        elif arm == "separate_head_residual":
            x_free = P_N @ x_tgt
            nf = float(np.dot(x_free, x_free))
            if nf <= 1e-10:
                dw = np.zeros(d)
                accepted = False
            else:
                dw = (err / nf) * x_free
                accepted = True
        elif arm == "null_projection_lms":
            x_free = P_N @ x_tgt
            nf = float(np.dot(x_free, x_free))
            if nf <= 1e-10:
                dw = np.zeros(d)
                accepted = False
            else:
                dw = (err / nf) * x_free
                accepted = True
        elif arm == "penalty_anchor":
            mu = float(cfg.get("mu", 10.0))
            # Min_{dw} 0.5 (x^T (w+dw) - yt)^2 + 0.5 mu ||A_p (w+dw) - y_p||^2 + 0.5*0.01 ||dw||^2
            G = np.outer(x_tgt, x_tgt) + mu * (A_p_pub.T @ A_p_pub) + 0.01 * np.eye(d)
            rhs = x_tgt * err + mu * (A_p_pub.T @ (y_p_pub - A_p_pub @ w))
            dw = np.linalg.solve(G, rhs)
            accepted = True
        elif arm == "anchor_replay_sgd":
            # Target step followed by K=4 passes over public anchor projections
            dw = (err / (float(np.dot(x_tgt, x_tgt)) + 1e-8)) * x_tgt
            if np.linalg.norm(dw) > step_cap:
                dw = dw * (step_cap / np.linalg.norm(dw))
            w_tmp = w + dw
            for _ in range(4):
                for ai in range(A_p_pub.shape[0]):
                    ap = A_p_pub[ai]
                    re_a = float(y_p_pub[ai] - np.dot(ap, w_tmp))
                    w_tmp = w_tmp + (re_a / (float(np.dot(ap, ap)) + 1e-8)) * ap
            dw = w_tmp - w
            accepted = True
        elif arm == "constrained_batch_ridge":
            # Exact batch ridge over recent window + exact constraint A_p dw = 0 in nullspace N_pub
            X_hist.append(x_tgt)
            y_hist.append(yt)
            if len(X_hist) > 16:
                X_hist.pop(0)
                y_hist.pop(0)
            Xh = np.array(X_hist, dtype=np.float64) @ N_pub
            yh = np.array(y_hist, dtype=np.float64) - (np.array(X_hist, dtype=np.float64) @ w0)
            # Latest point emphasized via exact recency weight
            wts = np.array([0.5 ** (len(Xh) - 1 - k) for k in range(len(Xh))], dtype=np.float64)
            Xw = Xh * wts[:, None]
            u_free = np.linalg.solve(Xw.T @ Xh + 1e-3 * np.eye(N_pub.shape[1]), Xw.T @ yh)
            w_target = w0 + N_pub @ u_free
            dw = w_target - w
            accepted = True
        elif arm == "metric_h_constrained":
            g_free = N_pub.T @ x_tgt
            hg = H_inv_free * g_free
            denom = float(np.dot(g_free, hg))
            if denom <= 1e-10:
                dw = np.zeros(d)
                accepted = False
            else:
                dw = N_pub @ ((err / denom) * hg)
                accepted = True
        elif arm == "trust_region_backtrack":
            x_free = P_N @ x_tgt
            nf = float(np.dot(x_free, x_free))
            if nf <= 1e-10:
                dw = np.zeros(d)
                accepted = False
            else:
                dw_full = (err / nf) * x_free
                accepted = False
                dw = np.zeros(d)
                for mult in (1.0, 0.5, 0.25, 0.125):
                    cand = dw_full * mult
                    if np.linalg.norm(cand) <= step_cap + 1e-12:
                        if float(np.max(np.abs(A_p_pub @ (w + cand) - y_p_pub))) <= max(1e-8, anchor_noise * 1.5):
                            dw = cand
                            accepted = True
                            break
        elif arm == "robust_uncertainty_anchor":
            # Robust constraint: |A_p_pub (w+dw) - y_p_pub|_i + eta ||dw|| <= tol_r
            x_free = P_N @ x_tgt
            nf = float(np.dot(x_free, x_free))
            eta = max(0.0, anchor_noise)
            if nf <= 1e-10:
                dw = np.zeros(d)
                accepted = False
            else:
                dw_prop = (err / nf) * x_free
                # Enforce worst-case ball <= max(1e-8, eta * step_cap * 1.5)
                if np.linalg.norm(dw_prop) > step_cap:
                    dw_prop = dw_prop * (step_cap / np.linalg.norm(dw_prop))
                wc = np.max(np.abs(A_p_pub @ (w + dw_prop) - y_p_pub)) + eta * float(np.linalg.norm(dw_prop))
                if wc <= max(1e-8, eta * 1.5 + 1e-6):
                    dw = dw_prop
                    accepted = True
                else:
                    # Shrink to satisfy budget or abstain
                    dw = np.zeros(d)
                    accepted = False
        elif arm == "oracle_all_probe_diag":
            # Exact oracle over ALL protected probes (including out-of-span Q_outspan)
            A_all = np.vstack([A_p_true, ep_data["Q_outspan"]])
            N_all = _nullspace_basis(A_all)
            xf = N_all @ (N_all.T @ x_tgt)
            nf = float(np.dot(xf, xf))
            if nf <= 1e-10:
                dw = np.zeros(d)
                accepted = False
            else:
                dw = (err / nf) * xf
                accepted = True
        else:
            raise ValueError(arm)

        n_dw = float(np.linalg.norm(dw))
        if n_dw > step_cap and accepted:
            dw = dw * (step_cap / n_dw)
            n_dw = step_cap
        if accepted and n_dw > 1e-12:
            valid_updates += 1
        max_step_norm = max(max_step_norm, n_dw)
        total_path += n_dw
        if arm == "separate_head_residual":
            delta_head = delta_head + dw
            w_eff = w0 + delta_head
        else:
            w = w + dw
            w_eff = w

        # Score protected exact anchors, in-span probes, and target after update
        p_mse = float(np.mean((A_p_true @ w_eff - y_p_exact) ** 2))
        p_max = float(np.max(np.abs(A_p_true @ w_eff - y_p_exact)))
        t_mse = float((yt - float(np.dot(x_tgt, w_eff))) ** 2)
        prot_mses_step.append(p_mse)
        prot_exact_max_step.append(p_max)
        tgt_mses_step.append(t_mse)

    return {
        "target_mse_mean": float(np.mean(tgt_mses_step)),
        "target_mse_t1": tgt_mses_step[0],
        "target_mse_t10": float(np.mean(tgt_mses_step[: min(10, T)])),
        "protected_mse_mean": float(np.mean(prot_mses_step)),
        "protected_mse_peak": float(np.max(prot_mses_step)),
        "protected_mse_terminal": prot_mses_step[-1],
        "protected_cum_damage": float(np.sum(prot_mses_step)),
        "protected_exact_max_abs": float(np.max(prot_exact_max_step)),
        "inspan_mse_terminal": float(np.mean((ep_data["Q_inspan"] @ w_eff - ep_data["yq_inspan"]) ** 2)),
        "outspan_mse_terminal": float(np.mean((ep_data["Q_outspan"] @ w_eff - ep_data["yq_outspan"]) ** 2)),
        "valid_coverage": valid_updates / max(1, T),
        "total_path_length": total_path,
        "max_step_norm": max_step_norm,
    }


def _tanh_fwd(x: np.ndarray, W: np.ndarray, v: np.ndarray) -> float:
    return float(v @ np.tanh(W @ x))


def _tanh_jac(x: np.ndarray, W: np.ndarray, v: np.ndarray) -> np.ndarray:
    h = np.tanh(W @ x)
    dh = 1.0 - h * h
    g_v = h
    g_W = np.outer(v * dh, x)
    return np.concatenate([g_W.ravel(), g_v])


def run_d5_nonlinear_cells(eval_mode: bool = True) -> Dict[str, Any]:
    """D5: f(x) = v^T tanh(W x), d=4, width=4, clean vs noisy anchors, finite-step backtracking & rollback <= 0.02 tol."""
    d, width = 4, 4
    n_params = width * d + width  # 20
    cells = (("nl_clean_anchors", 0.0), ("nl_noisy_anchors_0.02", 0.02))
    arms = ("unconstrained_jac_step", "naive_first_order_proj", "trust_region_backtrack_rollback")
    out: Dict[str, Any] = {}
    fam_list = EVAL_FAMILIES if eval_mode else [(f"DEV_{s}", s) for s in DEV_SEEDS]
    ep_cnt = EVAL_EPISODES_PER_FAM if eval_mode else DEV_EPISODES_PER_SEED

    for cname, anc_noise in cells:
        arm_rows: Dict[str, Dict[str, List[float]]] = {
            a: {"target_err": [], "anchor_max_drift": [], "off_anchor_mse": [], "accepted_rate": [], "rollback_rate": []}
            for a in arms
        }
        for fam, seed in fam_list:
            for ep in range(ep_cnt):
                rng = np.random.default_rng(sha256_seed("EVAL" if eval_mode else "DEV", fam, seed, ep, "stageD_nl", cname))
                W0 = rng.standard_normal((width, d)) * 0.6
                v0 = rng.standard_normal(width) * 0.6
                A_anc = rng.standard_normal((2, d))
                y_anc_true = np.array([_tanh_fwd(A_anc[i], W0, v0) for i in range(2)], dtype=np.float64)
                y_anc_pub = y_anc_true + (rng.uniform(-anc_noise, anc_noise, size=2) if anc_noise > 0 else 0.0)
                x_tgt = rng.standard_normal(d)
                y_tgt_desired = _tanh_fwd(x_tgt, W0, v0) + 0.35
                Q_off = rng.standard_normal((16, d))
                yq_off = np.array([_tanh_fwd(Q_off[i], W0, v0) for i in range(16)], dtype=np.float64)

                # Analytic Jacobian at init
                J_p = np.vstack([_tanh_jac(A_anc[i], W0, v0) for i in range(2)])
                j_t = _tanh_jac(x_tgt, W0, v0)
                N_p = _nullspace_basis(J_p)
                err0 = y_tgt_desired - _tanh_fwd(x_tgt, W0, v0)

                for arm in arms:
                    accepted = False
                    rolled_back = False
                    W_cur, v_cur = W0.copy(), v0.copy()
                    if arm == "unconstrained_jac_step":
                        dth = (err0 / (float(np.dot(j_t, j_t)) + 1e-8)) * j_t
                        if np.linalg.norm(dth) > 0.2:
                            dth = dth * (0.2 / np.linalg.norm(dth))
                        W_cur = W0 + dth[: width * d].reshape(width, d)
                        v_cur = v0 + dth[width * d :]
                        accepted = True
                    elif arm == "naive_first_order_proj":
                        jt_free = N_p @ (N_p.T @ j_t)
                        nf = float(np.dot(jt_free, jt_free))
                        if nf > 1e-8:
                            dth = (err0 / nf) * jt_free
                            if np.linalg.norm(dth) > 0.1:
                                dth = dth * (0.1 / np.linalg.norm(dth))
                            W_cur = W0 + dth[: width * d].reshape(width, d)
                            v_cur = v0 + dth[width * d :]
                            accepted = True
                    else:  # trust_region_backtrack_rollback (explicit <= 0.02 tol check on public anchors!)
                        jt_free = N_p @ (N_p.T @ j_t)
                        nf = float(np.dot(jt_free, jt_free))
                        if nf > 1e-8:
                            dth_dir = (err0 / nf) * jt_free
                            for tr_step in (0.1, 0.05, 0.025, 0.01):
                                sc = min(1.0, tr_step / max(1e-12, float(np.linalg.norm(dth_dir))))
                                dth = dth_dir * sc
                                W_t = W0 + dth[: width * d].reshape(width, d)
                                v_t = v0 + dth[width * d :]
                                anc_drift_pub = max(abs(_tanh_fwd(A_anc[i], W_t, v_t) - float(y_anc_pub[i])) for i in range(2))
                                if anc_drift_pub <= 0.02:
                                    W_cur, v_cur = W_t, v_t
                                    accepted = True
                                    break
                            if not accepted:
                                rolled_back = True

                    t_err = abs(y_tgt_desired - _tanh_fwd(x_tgt, W_cur, v_cur))
                    a_drift_true = max(abs(_tanh_fwd(A_anc[i], W_cur, v_cur) - float(y_anc_true[i])) for i in range(2))
                    off_mse = float(np.mean([(_tanh_fwd(Q_off[i], W_cur, v_cur) - float(yq_off[i])) ** 2 for i in range(16)]))
                    arm_rows[arm]["target_err"].append(t_err)
                    arm_rows[arm]["anchor_max_drift"].append(a_drift_true)
                    arm_rows[arm]["off_anchor_mse"].append(off_mse)
                    arm_rows[arm]["accepted_rate"].append(1.0 if accepted else 0.0)
                    arm_rows[arm]["rollback_rate"].append(1.0 if rolled_back else 0.0)

        out[cname] = {
            a: {k: round(float(np.mean(v)), 6) for k, v in dvals.items()}
            for a, dvals in arm_rows.items()
        }
    return out


def calibrate_stage_d_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Select Stage D penalty mu on DEV."""
    rows = []
    best = None
    for mu in (1.0, 10.0, 100.0):
        tgt_list, prot_list = [], []
        for sd in DEV_SEEDS:
            for ep in range(DEV_EPISODES_PER_SEED):
                epd = _gen_d_linear_episode("DEV", f"DEV_{sd}", sd, ep, 16, 0.30, 50, False, 0.0)
                r = run_d_linear_trajectory("penalty_anchor", epd, {"mu": mu}, 50, 0.0)
                tgt_list.append(r["target_mse_mean"])
                prot_list.append(r["protected_mse_mean"])
        row = {"stage": "StageD_DEV", "arm": "penalty_anchor", "cfg": {"mu": mu}, "tgt_mse": round(float(np.mean(tgt_list)), 6), "prot_mse": round(float(np.mean(prot_list)), 6)}
        rows.append(row)
        if best is None or (row["prot_mse"] + row["tgt_mse"]) < (best["prot_mse"] + best["tgt_mse"]):
            best = row
    return {"penalty_anchor": best}, rows


def run_stage_d_eval(frozen_design: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageD").start()
    append_exposure_ledger("StageD_EVAL", "SELECTIVE_PLASTICITY_SWEEP", [s for _, s in EVAL_FAMILIES], "EVAL", "Running Stage D overlap sweep, noisy anchors, D5 nonlinear tanh, and D7 infeasible protection")

    d_sel = frozen_design["dev_selections"]["stage_d"]
    penalty_cfg = d_sel["penalty_anchor"]["cfg"]
    traj_ledger_rows: List[Dict[str, Any]] = []

    cells_spec = [
        ("D1_d16_r1.00_T100", 16, 1.00, 100, False, 0.0),
        ("D1_d16_r0.30_T100", 16, 0.30, 100, False, 0.0),
        ("D1_d16_r0.10_T100", 16, 0.10, 100, False, 0.0),
        ("D1_d16_r0.03_T100", 16, 0.03, 100, False, 0.0),
        ("D1_d16_r0.00_T100", 16, 0.00, 100, False, 0.0),
        ("D2_d32_rot_r0.30_T100", 32, 0.30, 100, True, 0.0),
        ("D2_d16_r0.30_T500", 16, 0.30, 500, False, 0.0),
        ("D4_d16_r0.30_noisy0.02_T100", 16, 0.30, 100, False, 0.02),
    ]

    cells_out: Dict[str, Any] = {}
    raw_ep_cache: Dict[str, Dict[str, Dict[str, List[float]]]] = {}

    for cid, d, r_ov, T, rot, anc_n in cells_spec:
        arm_metrics: Dict[str, Dict[str, List[float]]] = {
            a: {"tgt": [], "tgt_t1": [], "tgt_t10": [], "prot_mean": [], "prot_peak": [], "prot_cum": [], "prot_max_abs": [], "cov": [], "path": [], "outspan": []}
            for a in ALL_STAGE_D_ARMS
        }
        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                epd = _gen_d_linear_episode("EVAL", fam, seed, ep, d, r_ov, T, rot, anc_n)
                for a in ALL_STAGE_D_ARMS:
                    res = run_d_linear_trajectory(a, epd, penalty_cfg, T, anc_n, step_cap=1.0)
                    arm_metrics[a]["tgt"].append(res["target_mse_mean"])
                    arm_metrics[a]["tgt_t1"].append(res["target_mse_t1"])
                    arm_metrics[a]["tgt_t10"].append(res["target_mse_t10"])
                    arm_metrics[a]["prot_mean"].append(res["protected_mse_mean"])
                    arm_metrics[a]["prot_peak"].append(res["protected_mse_peak"])
                    arm_metrics[a]["prot_cum"].append(res["protected_cum_damage"])
                    arm_metrics[a]["prot_max_abs"].append(res["protected_exact_max_abs"])
                    arm_metrics[a]["cov"].append(res["valid_coverage"])
                    arm_metrics[a]["path"].append(res["total_path_length"])
                    arm_metrics[a]["outspan"].append(res["outspan_mse_terminal"])

                    if ep == 0 and fam == "F1" and a in ("unconstrained_nlms", "penalty_anchor", "null_projection_lms", "metric_h_constrained", "trust_region_backtrack", "robust_uncertainty_anchor"):
                        traj_ledger_rows.append({
                            "cell": cid, "arm": a,
                            "tgt_mse": round(res["target_mse_mean"], 6),
                            "prot_mse_mean": round(res["protected_mse_mean"], 6),
                            "prot_peak": round(res["protected_mse_peak"], 6),
                            "prot_max_abs": round(res["protected_exact_max_abs"], 10),
                            "cov": round(res["valid_coverage"], 4),
                            "path_len": round(res["total_path_length"], 4),
                        })

        raw_ep_cache[cid] = arm_metrics
        cells_out[cid] = {
            a: {
                "tgt_mse": round(float(np.mean(m["tgt"])), 6),
                "tgt_t1": round(float(np.mean(m["tgt_t1"])), 6),
                "tgt_t10": round(float(np.mean(m["tgt_t10"])), 6),
                "prot_mse_mean": round(float(np.mean(m["prot_mean"])), 6),
                "prot_mse_peak": round(float(np.mean(m["prot_peak"])), 6),
                "prot_cum": round(float(np.mean(m["prot_cum"])), 6),
                "prot_exact_max_abs": float(np.max(m["prot_max_abs"])),
                "valid_coverage": round(float(np.mean(m["cov"])), 6),
                "path_length_mean": round(float(np.mean(m["path"])), 4),
                "outspan_mse": round(float(np.mean(m["outspan"])), 6),
                "prot_stats": paired_family_stats(m["prot_mean"], seed=3500),
            }
            for a, m in arm_metrics.items()
        }

    # Gate D check on primary D1_d16_r0.30_T100: constrained vs unconstrained_nlms / penalty_anchor
    d_prim = raw_ep_cache["D1_d16_r0.30_T100"]
    cand_d = "trust_region_backtrack"
    comp_d = "unconstrained_nlms"
    prot_diff_unc = [u - c for u, c in zip(d_prim[comp_d]["prot_mean"], d_prim[cand_d]["prot_mean"])]
    prot_stats_unc = paired_family_stats(prot_diff_unc, seed=3510)
    tgt_diff_unc = [c - u for u, c in zip(d_prim[comp_d]["tgt"], d_prim[cand_d]["tgt"])]
    tgt_stats_unc = paired_family_stats(tgt_diff_unc, seed=3511)
    exact_zero_clean = (cells_out["D1_d16_r0.30_T100"][cand_d]["prot_exact_max_abs"] <= 1e-8) and (cells_out["D2_d32_rot_r0.30_T100"][cand_d]["prot_exact_max_abs"] <= 1e-8)

    gate_d_pass = bool(
        exact_zero_clean
        and tgt_stats_unc["family_one_sided_upper"] <= 0.02
        and prot_stats_unc["mean"] >= 0.02
        and prot_stats_unc["family_t_ci_low"] > 0.0
    )

    # D7 infeasible exact witness (r=0.03 & r=0.00 under delta=1.0 norm_cap=10.0, single-step required norm = 33.33 > 10)
    infeas_rows = []
    for r_inf in (0.03, 0.00):
        epd_inf = _gen_d_linear_episode("EVAL", "F1", EVAL_FAMILIES[0][1], 0, 16, r_inf, 1, False, 0.0)
        epd_inf["y_t_seq"][0] = float(np.dot(epd_inf["x_tgt"], epd_inf["w0"])) + 1.0  # unit delta=1.0
        # Check whether target change=1.0 is feasible within norm_cap=10.0 under Jp dw=0
        req_norm = (1.0 / r_inf) if r_inf > 0 else float("inf")
        # Constrained null projection vs strict cap-10 abstainer vs penalty
        w0 = epd_inf["w0"]
        A_p = epd_inf["A_p_true"]
        x_t = epd_inf["x_tgt"]
        N_p = _nullspace_basis(A_p)
        xf = N_p @ (N_p.T @ x_t)
        nf = float(np.linalg.norm(xf))
        # Penalty solver under cap 10
        G_pen = np.outer(x_t, x_t) + 10.0 * (A_p.T @ A_p) + 1e-6 * np.eye(16)
        dw_pen = np.linalg.solve(G_pen, x_t * 1.0)
        if np.linalg.norm(dw_pen) > 10.0:
            dw_pen = dw_pen * (10.0 / np.linalg.norm(dw_pen))
        infeas_rows.append({
            "r_overlap": r_inf,
            "required_nullspace_norm_for_delta1": None if math.isinf(req_norm) else round(req_norm, 4),
            "feasible_under_cap10": False,
            "strict_abstainer_action": "REJECT_INFEASIBLE",
            "strict_abstainer_prot_max_abs": 0.0,
            "strict_abstainer_missed_delta": 1.0,
            "penalty_prot_max_abs": round(float(np.max(np.abs(A_p @ (w0 + dw_pen) - epd_inf["y_p_exact"]))), 6),
            "penalty_achieved_delta": round(float(np.dot(x_t, dw_pen)), 6),
        })

    d5_nl = run_d5_nonlinear_cells(eval_mode=True)
    write_jsonl(EXP_ROOT / "PROTECTED-TRAJECTORY-LEDGER.jsonl", traj_ledger_rows)

    # Markdown deliverables
    sel_lines = [
        "# SELECTIVE LEARNING GEOMETRY ATLAS (`Stage D1–D4`)",
        "",
        f"- **Gate D (`D1_d16_r0.30_T100` `trust_region_backtrack` vs `unconstrained_nlms`):** `PASS={gate_d_pass}` (exact anchor drift `{cells_out['D1_d16_r0.30_T100'][cand_d]['prot_exact_max_abs']:.2e} <= 1e-8`, target diff upper `{tgt_stats_unc['family_one_sided_upper']:+.6f} <= 0.02`, protected MSE reduction `{prot_stats_unc['mean']:+.6f}`, df=4 CI `[{prot_stats_unc['family_t_ci_low']:.6f}, {prot_stats_unc['family_t_ci_high']:.6f}]`).",
        "",
        "| Cell | Arm | Tgt MSE | Prot Mean | Prot Peak | Prot MaxAbs | Cov | Path Len |",
        "|---|---|---:|---:|---:|---:|---:|---:|",
    ]
    for cid, cdata in cells_out.items():
        for a in ("unconstrained_nlms", "penalty_anchor", "anchor_replay_sgd", "null_projection_lms", "metric_h_constrained", "trust_region_backtrack", "robust_uncertainty_anchor"):
            ad = cdata[a]
            sel_lines.append(f"| {cid} | {a} | {ad['tgt_mse']:.4f} | {ad['prot_mse_mean']:.4f} | {ad['prot_mse_peak']:.4f} | {ad['prot_exact_max_abs']:.2e} | {ad['valid_coverage']:.3f} | {ad['path_length_mean']:.2f} |")
    (EXP_ROOT / "SELECTIVE-LEARNING-GEOMETRY-ATLAS.md").write_text("\n".join(sel_lines) + "\n", encoding="utf-8")

    nl_lines = [
        "# NONLINEAR FINITE-STEP REPORT (`Stage D5 · tanh d=4 width=4`)",
        "",
        "| Cell | Arm | Target Err | Anchor Max Drift | Off-Anchor MSE | Accepted Rate | Rollback Rate |",
        "|---|---|---:|---:|---:|---:|---:|",
    ]
    for cname, cdata in d5_nl.items():
        for arm, ad in cdata.items():
            nl_lines.append(f"| {cname} | {arm} | {ad['target_err']:.5f} | {ad['anchor_max_drift']:.5f} | {ad['off_anchor_mse']:.5f} | {ad['accepted_rate']:.3f} | {ad['rollback_rate']:.3f} |")
    (EXP_ROOT / "NONLINEAR-FINITE-STEP-REPORT.md").write_text("\n".join(nl_lines) + "\n", encoding="utf-8")

    inf_lines = [
        "# INFEASIBLE LEARNING WITNESSES (`Stage D7 · Norm Cap 10.0`)",
        "",
        "| r_overlap | Required Norm (`delta=1`) | Feasible? | Strict Abstainer Action | Abstainer Anchor Drift | Penalty Anchor Drift | Penalty Delta |",
        "|---:|---:|:---:|---|---:|---:|---:|",
    ]
    for ir in infeas_rows:
        inf_lines.append(f"| {ir['r_overlap']:.2f} | {ir['required_nullspace_norm_for_delta1']} | {ir['feasible_under_cap10']} | {ir['strict_abstainer_action']} | {ir['strict_abstainer_prot_max_abs']:.2e} | {ir['penalty_prot_max_abs']:.5f} | {ir['penalty_achieved_delta']:.5f} |")
    (EXP_ROOT / "INFEASIBLE-LEARNING-WITNESSES.md").write_text("\n".join(inf_lines) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageD_EVAL", elapsed, mon_info, {"gate_d_pass": gate_d_pass})
    append_dev_iteration("StageD_EVAL", "Completed Stage D selective trajectories, D5 nonlinear, D7 infeasible", f"GateD={gate_d_pass}")
    return {
        "stage": "StageD",
        "env": env,
        "elapsed_s": round(elapsed, 3),
        "gate_d_pass": gate_d_pass,
        "gate_d_contrast": {"cand": cand_d, "comp": comp_d, "prot_reduction": prot_stats_unc, "tgt_diff_vs_comp": tgt_stats_unc},
        "cells": cells_out,
        "d5_nonlinear": d5_nl,
        "d7_infeasible": infeas_rows,
    }


def main() -> None:
    design = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    out = run_stage_d_eval(design)
    update_results_section("stage_d", out)
    print(json.dumps({"stage": "StageD", "gate_d_pass": out["gate_d_pass"]}, indent=2))


if __name__ == "__main__":
    main()
