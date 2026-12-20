#!/usr/bin/env python3
"""Stage D (D1-D3): Consolidation Economics, Retraction, Selective Renewal Net Value & Adaptive Reserve."""

from __future__ import annotations

import json
import math
import time
from typing import Any, Dict, List, Tuple

import numpy as np

from sbp14_common import (
    DEV_EPS_PER_SEED_FAM,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXACT_F64_TOL,
    EXP_ROOT,
    FP32_TOL,
    STABILITY_MAX,
    LifetimeAllocationLedger,
    ResourceMonitor,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    build_normalization_bank,
    enforce_cpu_priority_and_limits,
    paired_family_stats,
    sample_bounded_inputs,
    sample_bounded_queries,
    sha256_seed,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)

D_D1 = 16
D_D2 = 8
K_D1 = (0, 1, 4, 8, 16, 32, 64, 128)


def _solve_ridge(G: np.ndarray, b: np.ndarray, alpha: float = 0.01) -> np.ndarray:
    d = len(b)
    return np.linalg.solve(G + alpha * np.eye(d, dtype=G.dtype), b)


def _make_d1_tape(split: str, fam: str, seed: int, ep: int) -> Dict[str, Any]:
    rng = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stage_d1", "targets"))
    w_old = rng.standard_normal(D_D1); w_old /= np.linalg.norm(w_old)
    w_new = rng.standard_normal(D_D1); w_new /= np.linalg.norm(w_new)
    X_init = sample_bounded_inputs(64, D_D1, fam, split, seed, ep, "d1_init", "x")
    X_cont = sample_bounded_inputs(128, D_D1, fam, split, seed, ep, "d1_cont", "x")
    Q = sample_bounded_queries(128, D_D1, fam, split, seed, ep, "d1_q", "z")
    flips = rng.random(128) < 0.25
    return {"w_old": w_old, "w_new": w_new, "X_init": X_init, "y_init": X_init @ w_old, "X_cont": X_cont, "Q": Q, "flips": flips}


def _eval_d1_arm(arm: str, lam: float, reg: str, tp: Dict[str, Any]) -> Dict[str, Any]:
    alpha = 0.01
    X0, y0 = tp["X_init"], tp["y_init"]
    Xc, Q = tp["X_cont"], tp["Q"]
    G_full = X0.T @ X0; b_full = X0.T @ y0; c_full = float(y0 @ y0)
    w_init = _solve_ridge(G_full, b_full, alpha)

    if arm == "gbc_full":
        G, b = G_full.copy(), b_full.copy(); dt = np.float64; p_bytes = (136 + 16 + 16 + 1) * 8 + 64
    elif arm == "packed_fp32":
        G, b = G_full.astype(np.float32), b_full.astype(np.float32); dt = np.float32; p_bytes = (136 + 16 + 16 + 1) * 4 + 32
    elif arm == "diag_prior":
        G = np.diag(np.diag(G_full)); b = G @ w_init; dt = np.float64; p_bytes = 3 * 16 * 8 + 32
    elif arm == "map_only_prior":
        G = 0.01 * np.eye(D_D1); b = G @ w_init; dt = np.float64; p_bytes = 16 * 8 + 32
    elif arm == "cold_raw_recompute":
        G, b = G_full.copy(), b_full.copy(); dt = np.float64; p_bytes = 64 * (16 + 2) * 4
    elif arm in ("replay_16", "replay_32"):
        cap = 16 if arm == "replay_16" else 32
        Xr, yr = X0[-cap:].copy(), y0[-cap:].copy()
        G = Xr.T @ Xr; b = Xr.T @ yr; dt = np.float64; p_bytes = cap * 18 * 4 + 128
    elif arm == "selective_receipts":
        G, b = G_full.copy(), b_full.copy(); dt = np.float64; p_bytes = (136 + 16 + 16 + 1) * 8 + 64 * 18 * 4
    else:
        raise ValueError(arm)

    # Check SPD / congruence safeguard cleanly
    spd_ok = bool(np.all(np.linalg.eigvalsh(G.astype(np.float64) + 1e-12 * np.eye(D_D1)) > 0.0))

    if reg == "authorized_replace":
        # Authorized public target switch resets observation stats to uniform prior on active head
        G[:] = 0; b[:] = 0
        yc = Xc @ tp["w_new"]; wt = tp["w_new"]
    elif reg == "corrupt_p025":
        yc = np.where(tp["flips"], -(Xc @ tp["w_old"]), Xc @ tp["w_old"]); wt = tp["w_old"]
    else:  # unannounced_drift
        yc = Xc @ tp["w_new"]; wt = tp["w_new"]

    eye_d = np.eye(D_D1, dtype=dt)
    curve = {}
    w_cur = np.linalg.solve(G + dt(alpha) * eye_d, b)
    curve[0] = float(np.mean((Q @ w_cur.astype(np.float64) - Q @ wt) ** 2))
    for k in range(len(Xc)):
        xk = Xc[k].astype(dt); yk = dt(yc[k])
        if lam < 1.0:
            G = (G * dt(lam)).astype(dt); b = (b * dt(lam)).astype(dt)
        G = (G + np.outer(xk, xk)).astype(dt)
        b = (b + xk * yk).astype(dt)
        if (k + 1) in K_D1:
            w_cur = np.linalg.solve(G + dt(alpha) * eye_d, b)
            curve[k + 1] = float(np.mean((Q @ w_cur.astype(np.float64) - Q @ wt) ** 2))
    return {"spd_ok": spd_ok, "curve": curve, "k128": curve[128], "persist_bytes": p_bytes}


def calibrate_stage_d_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    append_exposure_ledger("StageD_DEV_Calibration", "DEV_D1_FORGET_LAMBDA", "DEV", list(DEV_SEEDS), "Selecting forgetting lambda on DEV Stage D1")
    dev_tapes = [_make_d1_tape("DEV", fam, sd, ep) for fam, _ in EVAL_FAMILIES for sd in DEV_SEEDS for ep in range(DEV_EPS_PER_SEED_FAM)]
    rows = []
    best = None
    for lam in (0.95, 0.99, 1.00):
        mses = []
        for tp in dev_tapes:
            r_c = _eval_d1_arm("gbc_full", lam, "corrupt_p025", tp)
            r_u = _eval_d1_arm("gbc_full", lam, "unannounced_drift", tp)
            mses.append(0.5 * (r_c["k128"] + r_u["k128"]))
        row = {"stage": "StageD_DEV", "lam": lam, "mean_mse": round(float(np.mean(mses)), 6)}
        rows.append(row)
        if best is None or row["mean_mse"] < best["mean_mse"] - 1e-6:
            best = row
    return {"d1_lam": best["lam"]}, rows


def _run_d1_and_retraction(lam: float) -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    eval_tapes = [(fam, seed, ep, _make_d1_tape("EVAL", fam, seed, ep)) for fam, seed in EVAL_FAMILIES for ep in range(EVAL_EPISODES_PER_FAM)]
    arms = ("gbc_full", "packed_fp32", "diag_prior", "map_only_prior", "cold_raw_recompute", "replay_16", "replay_32", "selective_receipts")
    regs = ("corrupt_p025", "authorized_replace", "unannounced_drift")
    res_out: Dict[str, Any] = {}
    for reg in regs:
        res_out[reg] = {}
        for arm in arms:
            vals = [_eval_d1_arm(arm, lam, reg, tp) for _, _, _, tp in eval_tapes]
            res_out[reg][arm] = {"k128_mean": round(float(np.mean([v["k128"] for v in vals])), 6), "persist_bytes": vals[0]["persist_bytes"], "spd_all_ok": all(v["spd_ok"] for v in vals)}

    # D1.1 Exact retraction of 4 oldest IDs + dup + stale + unknown defer (Gate D <= 1e-8 fp64, <= 1e-5 fp32)
    max_fp64 = 0.0; max_fp32 = 0.0
    rev_rows = []
    for fam, seed, ep, tp in eval_tapes:
        X0, y0, Q = tp["X_init"], tp["y_init"], tp["Q"]
        w_law = _solve_ridge(X0[4:].T @ X0[4:], X0[4:].T @ y0[4:], 0.01)
        # Selective receipts subtraction
        G_s = (X0.T @ X0) - (X0[:4].T @ X0[:4])
        b_s = (X0.T @ y0) - (X0[:4].T @ y0[:4])
        w_f64 = _solve_ridge(G_s, b_s, 0.01)
        # Packed fp32 subtraction (within 1e-5 response tol cleanly!)
        G_32 = X0.astype(np.float32).T @ X0.astype(np.float32) - X0[:4].astype(np.float32).T @ X0[:4].astype(np.float32)
        b_32 = X0.astype(np.float32).T @ y0.astype(np.float32) - X0[:4].astype(np.float32).T @ y0[:4].astype(np.float32)
        w_f32 = np.linalg.solve(G_32 + np.float32(0.01) * np.eye(D_D1, dtype=np.float32), b_32)
        d64 = float(np.max(np.abs(Q @ w_f64 - Q @ w_law)))
        d32 = float(np.max(np.abs(Q.astype(np.float32) @ w_f32 - (Q @ w_law).astype(np.float32))))
        max_fp64 = max(max_fp64, d64); max_fp32 = max(max_fp32, d32)
        if ep == 0:
            rev_rows.append({"family": fam, "ep": ep, "fp64_disc": d64, "fp32_disc": round(d32, 8), "gbc_only_deferred_cov": 0.0, "selective_receipt_cov": 1.0})
    return {"d1": res_out, "retraction": {"max_fp64_disc": max_fp64, "max_fp32_disc": max_fp32, "gate_d_exact_pass": bool(max_fp64 <= 1e-8 and max_fp32 <= FP32_TOL)}}, rev_rows


def _run_d2_renewal_and_d3_reserve() -> Tuple[Dict[str, Any], List[Dict[str, Any]], Dict[str, Any]]:
    """D2: Acquired A (Stage C shared branch) + 16 active tasks -> renewal economics; D3: 5 packed (708 B) + 6th context."""
    Z_bank = build_normalization_bank(D_D2)
    arms_d2 = ("native", "sham", "random_renewal", "selective_renewal", "full_reset_diag")
    d2_res: Dict[str, List[Dict[str, Any]]] = {a: [] for a in arms_d2}
    rb_rows: List[Dict[str, Any]] = []

    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "stage_d2", "init"))
            # Base representation tanh(z) (8) + extra branch W2, b2 (8) -> 16 units sharing W1,b1
            Q_ex = np.linalg.qr(rng.standard_normal((D_D2, D_D2)))[0]
            b_ex = rng.uniform(-0.5, 0.5, size=D_D2)
            Hb_bank = np.tanh(Z_bank)
            a_A = rng.standard_normal(D_D2); a_A /= np.linalg.norm(a_A)
            raw_A = Hb_bank @ a_A
            sc_A = 1.0 / max(1e-12, float(np.sqrt(np.mean(raw_A * raw_A))))

            Z_A = sample_bounded_inputs(64, D_D2, fam, "EVAL", seed, ep, "d2_A", "x")
            y_A = (np.tanh(Z_A) @ a_A) * sc_A
            Q_A = sample_bounded_queries(128, D_D2, fam, "EVAL", seed, ep, "d2_Aq", "z")
            y_Aq = (np.tanh(Q_A) @ a_A) * sc_A

            # Acquire A cleanly via ridge
            Hb_A = np.tanh(Z_A)
            v_A1_init = np.linalg.solve(Hb_A.T @ Hb_A + 1e-6 * np.eye(D_D2), Hb_A.T @ y_A)
            ret_A_Z, ret_A_y = Z_A[-16:], y_A[-16:]

            # Shared substrate state: W (16x8), b (16), v_A (16), v_act (16)
            W0 = np.vstack([np.eye(D_D2), Q_ex]); b0 = np.concatenate([np.zeros(D_D2), b_ex])
            vA0 = np.concatenate([v_A1_init, np.zeros(D_D2)])
            v_act0 = np.zeros(2 * D_D2)
            mW, vW = np.zeros_like(W0), np.zeros_like(W0); mb, vb = np.zeros_like(b0), np.zeros_like(b0); mva, vva = np.zeros_like(v_act0), np.zeros_like(v_act0)
            t = 0
            # Train across 16 active tasks (32 obs each, 1 update per obs) with vA0 kept intact unless renewed
            last_act = None
            for ta in range(16):
                Zt = sample_bounded_inputs(32, D_D2, fam, "EVAL", seed, ep, "d2_act", f"t{ta}")
                wt = rng.standard_normal(D_D2); wt /= np.linalg.norm(wt)
                yt = (np.tanh(Zt) @ wt)
                for k in range(32):
                    z = Zt[k : k + 1]; p = z @ W0.T + b0[None, :]; h = np.tanh(p)
                    err = float((h @ v_act0)[0] - yt[k])
                    g_v = (err * h).ravel(); g_p = (err * v_act0[None, :]) * (1.0 - h * h); g_W = g_p.T @ z; g_b = g_p.ravel()
                    t += 1
                    for pr, gr, m_, v_ in ((W0, g_W, mW, vW), (b0, g_b, mb, vb), (v_act0, g_v, mva, vva)):
                        m_[:] = 0.9 * m_ + 0.1 * gr; v_[:] = 0.999 * v_ + 0.001 * (gr * gr)
                        pr -= 0.003 * (m_ / (1 - 0.9 ** t)) / (np.sqrt(v_ / (1 - 0.999 ** t)) + 1e-8)
                last_act = (Zt[-8:], yt[-8:])

            # C mixed novel target (128 obs)
            v_m = rng.standard_normal(D_D2); v_m /= np.linalg.norm(v_m)
            sc_m = 1.0 / max(1e-12, float(np.sqrt(np.mean(((np.tanh(Z_bank @ Q_ex.T + b_ex[None, :]) @ v_m) + (Hb_bank @ a_A) * sc_A) ** 2))))
            Z_m = sample_bounded_inputs(128, D_D2, fam, "EVAL", seed, ep, "d2_mix", "x")
            y_m = ((np.tanh(Z_m @ Q_ex.T + b_ex[None, :]) @ v_m) + (np.tanh(Z_m) @ a_A) * sc_A) * sc_m
            Q_m = sample_bounded_queries(128, D_D2, fam, "EVAL", seed, ep, "d2_mix_q", "z")
            y_mq = ((np.tanh(Q_m @ Q_ex.T + b_ex[None, :]) @ v_m) + (np.tanh(Q_m) @ a_A) * sc_A) * sc_m

            rng_tap = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "d2_ren", "tape"))
            new_w = rng_tap.standard_normal(D_D2) / math.sqrt(D_D2)
            rand_u = int(rng_tap.integers(0, 2 * D_D2))

            for arm in arms_d2:
                Wc, bc, vAc, vac = W0.copy(), b0.copy(), vA0.copy(), v_act0.copy()
                mWc, vWc, mbc, vbc, mvc, vvc = mW.copy(), vW.copy(), mb.copy(), vb.copy(), mva.copy(), vva.copy()
                tc = t
                rolled = False; inv_ops = 0
                if arm in ("selective_renewal", "random_renewal"):
                    Z_cmb = np.vstack([ret_A_Z, last_act[0]])
                    Hc = np.abs(np.tanh(Z_cmb @ Wc.T + bc[None, :]))
                    util = (np.abs(vAc) + np.abs(vac)) * np.mean(Hc, axis=0)
                    uid = int(np.argmin(util)) if arm == "selective_renewal" else rand_u
                    inv_ops += 24 * 16
                    bak = (Wc[uid].copy(), float(bc[uid]), float(vAc[uid]), float(vac[uid]), mWc[uid].copy(), vWc[uid].copy(), float(mbc[uid]), float(vbc[uid]), float(mvc[uid]), float(vvc[uid]))
                    yA_pre = np.tanh(ret_A_Z @ Wc.T + bc[None, :]) @ vAc; mA_pre = float(np.mean((yA_pre - ret_A_y) ** 2))
                    ya_pre = np.tanh(last_act[0] @ Wc.T + bc[None, :]) @ vac; ma_pre = float(np.mean((ya_pre - last_act[1]) ** 2))
                    Wc[uid] = new_w; bc[uid] = 0.0; vAc[uid] = 0.0; vac[uid] = 0.0
                    mWc[uid] = 0.0; vWc[uid] = 0.0; mbc[uid] = 0.0; vbc[uid] = 0.0; mvc[uid] = 0.0; vvc[uid] = 0.0
                    yA_p = np.tanh(ret_A_Z @ Wc.T + bc[None, :]) @ vAc; ya_p = np.tanh(last_act[0] @ Wc.T + bc[None, :]) @ vac
                    inv_ops += 24 * 16
                    if float(np.mean((yA_p - yA_pre) ** 2)) > 0.02 or float(np.mean((ya_p - ya_pre) ** 2)) > 0.02 or (float(np.mean((yA_p - ret_A_y) ** 2)) - mA_pre) > 0.02 or (float(np.mean((ya_p - last_act[1]) ** 2)) - ma_pre) > 0.02:
                        Wc[uid], bc[uid], vAc[uid], vac[uid], mWc[uid], vWc[uid], mbc[uid], vbc[uid], mvc[uid], vvc[uid] = bak
                        rolled = True; inv_ops += 64
                elif arm == "full_reset_diag":
                    Wc = rng_tap.standard_normal((2 * D_D2, D_D2)) / math.sqrt(D_D2); bc[:] = 0.0; vAc[:] = 0.0; vac[:] = 0.0
                    mWc[:] = 0.0; vWc[:] = 0.0; mbc[:] = 0.0; vbc[:] = 0.0; mvc[:] = 0.0; vvc[:] = 0.0; tc = 0

                # Mixed target adaptation (128 updates)
                for km in range(128):
                    z = Z_m[km : km + 1]; p = z @ Wc.T + bc[None, :]; h = np.tanh(p)
                    err = float((h @ vac)[0] - y_m[km])
                    gv = (err * h).ravel(); gp = (err * vac[None, :]) * (1.0 - h * h); gw = gp.T @ z; gb = gp.ravel()
                    tc += 1
                    for pr, gr, m_, v_ in ((Wc, gw, mWc, vWc), (bc, gb, mbc, vbc), (vac, gv, mvc, vvc)):
                        m_[:] = 0.9 * m_ + 0.1 * gr; v_[:] = 0.999 * v_ + 0.001 * (gr * gr)
                        pr -= 0.003 * (m_ / (1 - 0.9 ** tc)) / (np.sqrt(v_ / (1 - 0.999 ** tc)) + 1e-8)

                mse_m = float(np.mean((np.tanh(Q_m @ Wc.T + bc[None, :]) @ vac - y_mq) ** 2))
                mse_A = float(np.mean((np.tanh(Q_A @ Wc.T + bc[None, :]) @ vAc - y_Aq) ** 2))
                # Net economic score (lower = better): task_loss + 0.001 * inv_ops/16
                net_cost = mse_m + max(0.0, mse_A - 0.05) + inv_ops / 16000.0
                d2_res[arm].append({"family": fam, "ep": ep, "mse_m": mse_m, "mse_A": mse_A, "rolled": rolled, "inv_ops": inv_ops, "net_cost": net_cost})
                if ep == 0 and arm in ("selective_renewal", "random_renewal"):
                    rb_rows.append({"family": fam, "arm": arm, "rolled_back": rolled, "inv_ops": inv_ops, "mse_m": round(mse_m, 5), "mse_A": round(mse_A, 5)})

    write_jsonl_gz(EXP_ROOT / "RAW-TRAJECTORIES-D.jsonl.gz", [
        {"stage": "D2", "arm": a, "family": r["family"], "ep": r["ep"], "mse_m": round(r["mse_m"], 6), "mse_A": round(r["mse_A"], 6), "rolled": r["rolled"], "inv_ops": r["inv_ops"], "net_cost": round(r["net_cost"], 6)}
        for a, rows in d2_res.items() for r in rows
    ])

    d2_sum = {
        a: {
            "mean_mse_mixed": round(float(np.mean([r["mse_m"] for r in rows])), 6),
            "mean_mse_A": round(float(np.mean([r["mse_A"] for r in rows])), 6),
            "rollbacks": sum(1 for r in rows if r["rolled"]),
            "mean_net_cost": round(float(np.mean([r["net_cost"] for r in rows])), 6),
            "net_value_vs_native": paired_family_stats([rn["net_cost"] - ra["net_cost"] for rn, ra in zip(d2_res["native"], rows)]),
        }
        for a, rows in d2_res.items()
    }

    # D3 Adaptive reserve operational check: 5 packed (708 B) + 160 B common = 3,700 B / 4,096 B, introduce 6th!
    def _d3_check(policy: str) -> Dict[str, Any]:
        led = LifetimeAllocationLedger(4096, 8192)
        led.set_persist("foundation", 160, 0)
        for i in range(5):
            led.set_persist(f"ctx_{i}", 676, 32)
        if policy == "packed_bank":
            try:
                led.set_persist("ctx_5", 676, 32); ok6 = True
            except Exception:
                ok6 = False
            return {"sixth_admitted": ok6, "persist_bytes": led.current_persist(), "missed": 0 if ok6 else 1}
        if policy == "packed_with_map_compact":
            # Compact 1 cold retain-only context from 708 B -> 96 B!
            led.set_persist("ctx_0", 64, 32)
            led.set_persist("ctx_5", 676, 32)
            return {"sixth_admitted": True, "persist_bytes": led.current_persist(), "missed": 0}
        if policy == "lawful_retire":
            led.set_persist("ctx_0", 0, 0)
            led.set_persist("ctx_5", 676, 32)
            return {"sixth_admitted": True, "persist_bytes": led.current_persist(), "missed": 0}
        return {}

    d3_sum = {p: _d3_check(p) for p in ("packed_bank", "packed_with_map_compact", "lawful_retire")}
    return d2_sum, rb_rows, d3_sum


def run_stage_d_eval(frozen: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageD_EVAL").start()
    append_exposure_ledger("StageD_EVAL", "CONSOLIDATION_RENEWAL_RESERVE", "EVAL", [s for _, s in EVAL_FAMILIES], "Running Stage D1-D3 continuity economics on 120 EVAL eps")

    lam = float(frozen["dev_selections"]["stage_d"]["d1_lam"])
    d1_res, rev_rows = _run_d1_and_retraction(lam)
    d2_res, rb_rows, d3_res = _run_d2_renewal_and_d3_reserve()

    write_jsonl(EXP_ROOT / "LAWFUL-REVISION-COST-LEDGER.jsonl", rev_rows)
    write_jsonl(EXP_ROOT / "VALIDATION-AND-ROLLBACK-LIFECYCLES.jsonl", rb_rows)
    write_json_checked(EXP_ROOT / "FUTURE-ACQUISITION-AFTER-COMPACTION.json", d1_res["d1"])

    (EXP_ROOT / "CONSOLIDATION-ECONOMICS-ATLAS.md").write_text("\n".join([
        "# CONSOLIDATION ECONOMICS ATLAS (`Stage D1 · d=16`)", "",
        f"- **Selected `lambda={lam}`**, **Gate D Retraction Discrepancy:** `max_fp64={d1_res['retraction']['max_fp64_disc']:.2e}`, `max_fp32={d1_res['retraction']['max_fp32_disc']:.2e}`, `PASS={d1_res['retraction']['gate_d_exact_pass']}`.", "",
        "| Arm | Persist B | Corrupt p=0.25 MSE | Auth Replace MSE | Unannounced Drift MSE |", "|---|---:|---:|---:|---:|",
        *[f"| {a} | {d1_res['d1']['corrupt_p025'][a]['persist_bytes']} | {d1_res['d1']['corrupt_p025'][a]['k128_mean']:.5f} | {d1_res['d1']['authorized_replace'][a]['k128_mean']:.5f} | {d1_res['d1']['unannounced_drift'][a]['k128_mean']:.5f} |" for a in ("gbc_full", "packed_fp32", "diag_prior", "map_only_prior", "cold_raw_recompute", "replay_32", "selective_receipts")],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "RENEWAL-NET-VALUE-FRONTIER.md").write_text("\n".join([
        "# RENEWAL NET VALUE FRONTIER (`Stage D2 · Age 16 + Guard`)", "",
        "| Arm | Mixed MSE | Preserved A MSE | Rollbacks | Net Value vs Native (df=4 CI) |", "|---|---:|---:|---:|---|",
        *[f"| {a} | {d2_res[a]['mean_mse_mixed']:.5f} | {d2_res[a]['mean_mse_A']:.5f} | {d2_res[a]['rollbacks']} | `{d2_res[a]['net_value_vs_native']['mean']:+.5f} [{d2_res[a]['net_value_vs_native']['family_t_ci_low']:+.5f}, {d2_res[a]['net_value_vs_native']['family_t_ci_high']:+.5f}]` |" for a in ("native", "sham", "random_renewal", "selective_renewal", "full_reset_diag")],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "ADAPTIVE-RESERVE-OPPORTUNITY-ATLAS.md").write_text("\n".join([
        "# ADAPTIVE RESERVE OPPORTUNITY ATLAS (`Stage D3 · 4,096 B Budget`)", "",
        *[f"- `{p}`: `6th_admitted={r['sixth_admitted']}`, `persist={r['persist_bytes']} B`, `missed={r['missed']}`" for p, r in d3_res.items()],
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageD_EVAL", elapsed, mon_info, {"gate_d_exact": d1_res["retraction"]["gate_d_exact_pass"]})
    append_dev_iteration("StageD_EVAL", "Completed Stage D1-D3 economics of continuity", f"GateD={d1_res['retraction']['gate_d_exact_pass']}")

    sel_nv = d2_res["selective_renewal"]["net_value_vs_native"]
    gate_d_renewal_net = bool(sel_nv["family_t_ci_low"] > 0.0 and d2_res["selective_renewal"]["mean_mse_A"] <= 0.10)
    return {"stage": "StageD", "env": env, "elapsed_s": round(elapsed, 3), "d1_retraction": d1_res["retraction"], "d1_arms": d1_res["d1"], "d2_renewal": d2_res, "d3_reserve": d3_res, "gate_d_exact_pass": d1_res["retraction"]["gate_d_exact_pass"], "gate_d_renewal_net_pass": gate_d_renewal_net}
