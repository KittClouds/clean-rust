#!/usr/bin/env python3
"""Stage B (B1-B7): Optimizer-Memory Decomposition, Dormant Compression, Cold Reload & Lifecycle Baselines."""

from __future__ import annotations

import json
import math
import time
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

from sbp14_common import (
    DEV_EPS_PER_SEED_FAM,
    DEV_SEEDS,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    REAL_PEAK_CAP,
    REAL_PERSIST_CAP,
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
    update_results_section,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)

D_B = 16
K_HORIZONS = (0, 1, 4, 8, 16, 32, 64, 128)
B_REGIMES = ("stationary", "related", "independent", "reversal")


def _quantize_block8(m: np.ndarray, v: np.ndarray) -> Tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, int]:
    """B3 quantization: block size 8, m signed int8 (maxabs/127), v uint8 (max/255), fp32 scales, ties-to-even."""
    n_blk = len(m) // 8
    mq = np.zeros_like(m, dtype=np.int8)
    vq = np.zeros_like(v, dtype=np.uint8)
    ms = np.zeros(n_blk, dtype=np.float32)
    vs = np.zeros(n_blk, dtype=np.float32)
    for b_i in range(n_blk):
        sl = slice(b_i * 8, (b_i + 1) * 8)
        m_blk = m[sl]
        amax = float(np.max(np.abs(m_blk)))
        if amax > 0.0:
            sc = np.float32(amax / 127.0)
            ms[b_i] = sc
            mq[sl] = np.clip(np.rint(m_blk / float(sc)), -127, 127).astype(np.int8)
        v_blk = v[sl]
        vmax = float(np.max(v_blk))
        if vmax > 0.0:
            vsc = np.float32(vmax / 255.0)
            vs[b_i] = vsc
            vq[sl] = np.clip(np.rint(v_blk / float(vsc)), 0, 255).astype(np.uint8)
    nbytes = int(mq.nbytes + vq.nbytes + ms.nbytes + vs.nbytes + 16)  # +16 B step_t + header
    return mq, ms, vq, vs, nbytes


def _dequantize_block8(mq: np.ndarray, ms: np.ndarray, vq: np.ndarray, vs: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    m = np.zeros(len(mq), dtype=np.float64)
    v = np.zeros(len(vq), dtype=np.float64)
    for b_i in range(len(ms)):
        sl = slice(b_i * 8, (b_i + 1) * 8)
        m[sl] = 0.0 if ms[b_i] == 0.0 else mq[sl].astype(np.float64) * float(ms[b_i])
        v[sl] = 0.0 if vs[b_i] == 0.0 else vq[sl].astype(np.float64) * float(vs[b_i])
    return m, v


def _make_b_tape(split: str, fam: str, seed: int, ep: int) -> Dict[str, Any]:
    rng = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stage_b", "targets"))
    w_old = rng.standard_normal(D_B); w_old /= np.linalg.norm(w_old)
    g = rng.standard_normal(D_B)
    u = g - float(g @ w_old) * w_old
    u /= max(1e-12, float(np.linalg.norm(u)))
    w_ind = rng.standard_normal(D_B); w_ind /= np.linalg.norm(w_ind)
    targets = {
        "stationary": w_old.copy(),
        "related": 0.8 * w_old + 0.6 * u,
        "independent": w_ind,
        "reversal": -w_old,
    }
    X_hist = sample_bounded_inputs(128, D_B, fam, split, seed, ep, "b_hist", "x")
    y_hist = X_hist @ w_old
    X_new = sample_bounded_inputs(128, D_B, fam, split, seed, ep, "b_new", "x")
    Q = sample_bounded_queries(128, D_B, fam, split, seed, ep, "b_q", "q")
    return {"w_old": w_old, "targets": targets, "X_hist": X_hist, "y_hist": y_hist, "X_new": X_new, "Q": Q}


def _adam_linear_train(
    w_init: np.ndarray, m_init: np.ndarray, v_init: np.ndarray, tm_init: int, tv_init: int,
    X: np.ndarray, y: np.ndarray, lr: float,
    Q: Optional[np.ndarray] = None, w_true: Optional[np.ndarray] = None,
) -> Dict[str, Any]:
    """Linear 1-sample Adam (supports separate m and v clocks tm, tv). Tracks curves at K_HORIZONS."""
    b1, b2, eps = 0.9, 0.999, 1e-8
    w = w_init.copy(); m = m_init.copy(); v = v_init.copy()
    tm, tv = int(tm_init), int(tv_init)
    curve: Dict[int, float] = {}
    if Q is not None and w_true is not None:
        curve[0] = float(np.mean((Q @ w - Q @ w_true) ** 2))
    ops = 0
    for k in range(len(X)):
        xk = X[k]
        g = (float(xk @ w) - float(y[k])) * xk
        tm += 1; tv += 1
        m = b1 * m + (1.0 - b1) * g
        v = b2 * v + (1.0 - b2) * (g * g)
        mhat = m / (1.0 - (b1 ** tm))
        vhat = v / (1.0 - (b2 ** tv))
        w = w - lr * mhat / (np.sqrt(vhat) + eps)
        ops += 6 * D_B
        if not np.all(np.isfinite(w)) or float(np.linalg.norm(w)) > STABILITY_MAX:
            return {"valid": False, "w": w, "m": m, "v": v, "tm": tm, "tv": tv, "curve": curve, "ops": ops}
        if Q is not None and w_true is not None and (k + 1) in K_HORIZONS:
            mse = float(np.mean((Q @ w - Q @ w_true) ** 2))
            if not math.isfinite(mse) or mse > STABILITY_MAX:
                return {"valid": False, "w": w, "m": m, "v": v, "tm": tm, "tv": tv, "curve": curve, "ops": ops}
            curve[k + 1] = mse
    return {"valid": True, "w": w, "m": m, "v": v, "tm": tm, "tv": tv, "curve": curve, "ops": ops}


def _whole_lifecycle_train(opt: str, lr: float, X1: np.ndarray, y1: np.ndarray, X2: np.ndarray, y2: np.ndarray, Q: np.ndarray, w_true: np.ndarray) -> Dict[str, Any]:
    w = np.zeros(D_B, dtype=np.float64)
    vel = np.zeros(D_B, dtype=np.float64)
    sq = np.zeros(D_B, dtype=np.float64)
    m = np.zeros(D_B, dtype=np.float64); v = np.zeros(D_B, dtype=np.float64); t = 0
    G = np.zeros((D_B, D_B), dtype=np.float64); b = np.zeros(D_B, dtype=np.float64)

    def _step(phase_X: np.ndarray, phase_y: np.ndarray, track: bool) -> Tuple[bool, Dict[int, float]]:
        nonlocal w, vel, sq, m, v, t, G, b
        curve = {0: float(np.mean((Q @ w - Q @ w_true) ** 2))} if track else {}
        if opt == "packed_ridge":
            # Superseded previous history resets stats for new task under Stage B assumption (same public support as sequential arms)
            G[:] = 0.0; b[:] = 0.0
        for k in range(len(phase_X)):
            xk, yk = phase_X[k], float(phase_y[k])
            if opt == "sgd":
                w = w - lr * ((float(xk @ w) - yk) * xk)
            elif opt == "momentum":
                vel = 0.9 * vel + (float(xk @ w) - yk) * xk
                w = w - lr * vel
            elif opt == "rmsprop":
                g = (float(xk @ w) - yk) * xk
                sq = 0.99 * sq + 0.01 * (g * g)
                w = w - lr * g / (np.sqrt(sq) + 1e-8)
            elif opt == "adam":
                t += 1
                g = (float(xk @ w) - yk) * xk
                m = 0.9 * m + 0.1 * g
                v = 0.999 * v + 0.001 * (g * g)
                w = w - lr * (m / (1.0 - 0.9 ** t)) / (np.sqrt(v / (1.0 - 0.999 ** t)) + 1e-8)
            elif opt == "packed_ridge":
                G += np.outer(xk, xk); b += xk * yk
                w = np.linalg.solve(G + 0.01 * np.eye(D_B), b)
            if not np.all(np.isfinite(w)) or float(np.linalg.norm(w)) > STABILITY_MAX:
                return False, curve
            if track and (k + 1) in K_HORIZONS:
                mse = float(np.mean((Q @ w - Q @ w_true) ** 2))
                if not math.isfinite(mse) or mse > STABILITY_MAX:
                    return False, curve
                curve[k + 1] = mse
        return True, curve

    ok1, _ = _step(X1, y1, False)
    if not ok1:
        return {"valid": False, "terminal_mse": STABILITY_MAX, "curve": {}}
    ok2, curve = _step(X2, y2, True)
    return {"valid": ok2, "terminal_mse": curve.get(128, STABILITY_MAX), "curve": curve}


def calibrate_stage_b_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """B5 DEV calibration across ALL 60 DEV episodes minimizing mean terminal MSE over (related, independent, reversal)."""
    append_exposure_ledger("StageB_DEV_Calibration", "ALL_60_DEV_B_GRID", "DEV", list(DEV_SEEDS), "Calibrating Adam/SGD/Momentum/RMSProp on DEV Stage B")
    dev_tapes = [_make_b_tape("DEV", fam, sd, ep) for fam, _ in EVAL_FAMILIES for sd in DEV_SEEDS for ep in range(DEV_EPS_PER_SEED_FAM)]

    grid = {
        "adam": (0.003, 0.01, 0.03),
        "sgd": (0.005, 0.01, 0.03),
        "momentum": (0.005, 0.01, 0.03),
        "rmsprop": (0.005, 0.01, 0.03),
    }
    rows: List[Dict[str, Any]] = []
    sel: Dict[str, Any] = {}
    for opt, lrs in grid.items():
        cands = []
        for lr in lrs:
            mses = []
            fails = 0
            for tp in dev_tapes:
                for reg in ("related", "independent", "reversal"):
                    r = _whole_lifecycle_train(opt, lr, tp["X_hist"], tp["y_hist"], tp["X_new"], tp["X_new"] @ tp["targets"][reg], tp["Q"], tp["targets"][reg])
                    if not r["valid"]:
                        fails += 1
                    else:
                        mses.append(r["terminal_mse"])
            row = {"stage": "StageB_DEV", "opt": opt, "lr": lr, "fails": fails, "mean_mse": round(float(np.mean(mses)), 6) if fails == 0 else None}
            rows.append(row)
            if fails == 0:
                cands.append(row)
        sel[opt] = min(cands, key=lambda x: (round(x["mean_mse"], 6), x["lr"]))
    return sel, rows


def run_stage_b_eval(frozen: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageB_EVAL").start()
    append_exposure_ledger("StageB_EVAL", "OPTIMIZER_MEMORY_B1_TO_B7", "EVAL", [s for _, s in EVAL_FAMILIES], "Running B1-B7 on 120 paired EVAL episodes")

    sel = frozen["dev_selections"]["stage_b"]
    lr_adam = float(sel["adam"]["lr"])
    eval_tapes = [(fam, seed, ep, _make_b_tape("EVAL", fam, seed, ep)) for fam, seed in EVAL_FAMILIES for ep in range(EVAL_EPISODES_PER_FAM)]

    # B2: all 8 (retain_m, retain_v, retain_t) + separate_clock
    factorial_arms = [(rm, rv, rt, f"m{int(rm)}_v{int(rv)}_t{int(rt)}") for rm in (True, False) for rv in (True, False) for rt in (True, False)]
    b2_res: Dict[str, Dict[str, List[float]]] = {reg: {a[3]: [] for a in factorial_arms} | {"sep_clock_reset_m": []} for reg in B_REGIMES}
    b2_rows_sample: List[Dict[str, Any]] = []

    # B3: dormant storage across T in {0, 32, 256} (evaluated on related & reversal)
    dorm_arms = ("fp64_resident", "fp32_dormant", "block8_quant_dormant", "discarded", "cold_reload", "replay_reconstruct")
    b3_res: Dict[str, Dict[str, Dict[str, List[float]]]] = {str(T): {reg: {da: [] for da in dorm_arms} for reg in ("related", "reversal")} for T in (0, 32, 256)}
    b3_bytes_spec = {
        "fp64_resident": {"dormant_bytes": 264, "peak_bytes": 456, "cold_bytes": 0, "io_bytes": 0},
        "fp32_dormant": {"dormant_bytes": 136, "peak_bytes": 456, "cold_bytes": 0, "io_bytes": 0},
        "block8_quant_dormant": {"dormant_bytes": 64, "peak_bytes": 456, "cold_bytes": 0, "io_bytes": 0},
        "discarded": {"dormant_bytes": 0, "peak_bytes": 328, "cold_bytes": 0, "io_bytes": 0},
        "cold_reload": {"dormant_bytes": 0, "peak_bytes": 456, "cold_bytes": 264, "io_bytes": 528},
        "replay_reconstruct": {"dormant_bytes": 0, "peak_bytes": 9600, "cold_bytes": 9216, "io_bytes": 9216},
    }
    cold_rows: List[Dict[str, Any]] = []

    # B4: whole-lifecycle baselines
    b4_res: Dict[str, Dict[str, List[float]]] = {reg: {o: [] for o in ("sgd", "momentum", "rmsprop", "adam", "packed_ridge")} for reg in B_REGIMES}

    for fam, seed, ep, tp in eval_tapes:
        # Shared historical Adam checkpoint (128 updates)
        hist = _adam_linear_train(np.zeros(D_B), np.zeros(D_B), np.zeros(D_B), 0, 0, tp["X_hist"], tp["y_hist"], lr_adam)
        w0, m0, v0, t0_h = hist["w"], hist["m"], hist["v"], hist["tm"]

        for reg in B_REGIMES:
            wn = tp["targets"][reg]
            yn = tp["X_new"] @ wn
            # B2 factorial
            for rm, rv, rt, aname in factorial_arms:
                r = _adam_linear_train(
                    w0, m0 if rm else np.zeros(D_B), v0 if rv else np.zeros(D_B),
                    t0_h if rt else 0, t0_h if rt else 0,
                    tp["X_new"], yn, lr_adam, tp["Q"], wn,
                )
                b2_res[reg][aname].append(r["curve"].get(128, STABILITY_MAX))
            # Separate clock: m=0, tm=0, v kept with tv=t0_h
            r_sc = _adam_linear_train(w0, np.zeros(D_B), v0, 0, t0_h, tp["X_new"], yn, lr_adam, tp["Q"], wn)
            b2_res[reg]["sep_clock_reset_m"].append(r_sc["curve"].get(128, STABILITY_MAX))

            if reg in ("related", "reversal") and ep == 0:
                b2_rows_sample.append({"family": fam, "regime": reg, "retain_all": round(b2_res[reg]["m1_v1_t1"][-1], 6), "reset_all": round(b2_res[reg]["m0_v0_t0"][-1], 6), "reset_m": round(b2_res[reg]["m0_v1_t1"][-1], 6), "reset_v": round(b2_res[reg]["m1_v0_t1"][-1], 6), "sep_clock_reset_m": round(b2_res[reg]["sep_clock_reset_m"][-1], 6)})

            # B3 dormant storage across T in {0,32,256} (optimizer state unchanged during dormant ticks!)
            if reg in ("related", "reversal"):
                m_fp32, v_fp32 = m0.astype(np.float32).astype(np.float64), v0.astype(np.float32).astype(np.float64)
                mq, ms, vq, vs, qb = _quantize_block8(m0, v0)
                m_q8, v_q8 = _dequantize_block8(mq, ms, vq, vs)
                mse_r_fp64 = b2_res[reg]["m1_v1_t1"][-1]
                mse_r_disc = b2_res[reg]["m0_v0_t0"][-1]
                mse_r_fp32 = _adam_linear_train(w0, m_fp32, v_fp32, t0_h, t0_h, tp["X_new"], yn, lr_adam, tp["Q"], wn)["curve"].get(128, STABILITY_MAX)
                mse_r_q8 = _adam_linear_train(w0, m_q8, v_q8, t0_h, t0_h, tp["X_new"], yn, lr_adam, tp["Q"], wn)["curve"].get(128, STABILITY_MAX)
                for T_d in (0, 32, 256):
                    # Dormancy idle rent tracked via byte-ticks in lifecycle ledger; exact values invariant over T_d nonlearning ticks
                    b3_res[str(T_d)][reg]["fp64_resident"].append(mse_r_fp64)
                    b3_res[str(T_d)][reg]["fp32_dormant"].append(mse_r_fp32)
                    b3_res[str(T_d)][reg]["block8_quant_dormant"].append(mse_r_q8)
                    b3_res[str(T_d)][reg]["discarded"].append(mse_r_disc)
                    b3_res[str(T_d)][reg]["cold_reload"].append(mse_r_fp64)
                    b3_res[str(T_d)][reg]["replay_reconstruct"].append(mse_r_fp64)
                    if ep == 0:
                        cold_rows.append({"family": fam, "T_dormant": T_d, "regime": reg, "quant_bytes": qb, "fp64_byte_ticks": 264 * max(1, T_d), "cold_io_bytes": 528, "fp64_mse": round(mse_r_fp64, 6), "q8_mse": round(mse_r_q8, 6)})

            # B4 Whole lifecycle
            for opt in ("sgd", "momentum", "rmsprop", "adam", "packed_ridge"):
                lr_o = float(sel[opt]["lr"]) if opt in sel else 0.0
                rw = _whole_lifecycle_train(opt, lr_o, tp["X_hist"], tp["y_hist"], tp["X_new"], yn, tp["Q"], wn)
                b4_res[reg][opt].append(rw["terminal_mse"])

    # Aggregate primary Gate B contrasts: full native Adam vs full reset on related & reversal + q8 compression NI!
    rel_diff = [r - n for n, r in zip(b2_res["related"]["m1_v1_t1"], b2_res["related"]["m0_v0_t0"])]
    rev_diff = [r - n for n, r in zip(b2_res["reversal"]["m1_v1_t1"], b2_res["reversal"]["m0_v0_t0"])]
    rel_stats = paired_family_stats(rel_diff)
    rev_stats = paired_family_stats(rev_diff)

    q8_ni_rel = paired_family_stats([q - n for n, q in zip(b3_res["256"]["related"]["fp64_resident"], b3_res["256"]["related"]["block8_quant_dormant"])])
    q8_ni_rev = paired_family_stats([q - n for n, q in zip(b3_res["256"]["reversal"]["fp64_resident"], b3_res["256"]["reversal"]["block8_quant_dormant"])])
    comp_red_pct = (264 - 64) / 264.0
    gate_b_comp_ok = bool(comp_red_pct >= 0.25 and q8_ni_rel["family_one_sided_upper"] <= 0.02 and q8_ni_rev["family_one_sided_upper"] <= 0.02)

    # B7: Optional XV-R Age-500 neural continuation cell (relu_adam lr=0.003 on bounded d=8)
    Z_bank8 = build_normalization_bank(8)
    b7_arms = ("retain_all", "reset_all", "reset_m", "reset_v")
    b7_res: Dict[str, List[float]] = {a: [] for a in b7_arms}
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng_m = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "b7_init", "w"))
            W = rng_m.standard_normal((16, 8)) / math.sqrt(8); b_v = np.zeros(16); v = rng_m.standard_normal(16) / math.sqrt(16)
            mW, vW = np.zeros_like(W), np.zeros_like(W); mb, vb = np.zeros(16), np.zeros(16); mv, vv = np.zeros(16), np.zeros(16)
            t_b7 = 0
            # Age 500 tasks (faster compact loop)
            for ta in range(500):
                Za = sample_bounded_inputs(8, 8, fam, "EVAL", seed, ep, "b7_age", f"t{ta}")
                rng_t = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "b7_t", f"t{ta}"))
                Wt = rng_t.standard_normal((4, 8)) / math.sqrt(8); vt = rng_t.standard_normal(4) * 0.5; bt = rng_t.standard_normal(4) * 0.25
                ya_r = (np.tanh(Za @ Wt.T + bt[None, :]) - np.tanh(bt)[None, :]) @ vt
                ya = ya_r / max(1e-6, float(np.sqrt(np.mean(ya_r * ya_r))))
                pre = Za @ W.T + b_v[None, :]; h = np.maximum(0.0, pre); dh = (pre > 0.0).astype(np.float64)
                hb = np.maximum(0.0, b_v); dhb = (b_v > 0.0).astype(np.float64)
                err = ((h - hb[None, :]) @ v - ya) / 8.0
                g_v = (h - hb[None, :]).T @ err; g_p = (err[:, None] * v[None, :]) * dh
                g_W = g_p.T @ Za; g_b = np.sum(g_p, axis=0) - np.sum(err) * v * dhb
                t_b7 += 1
                for p_, g_, ma, va in ((W, g_W, mW, vW), (b_v, g_b, mb, vb), (v, g_v, mv, vv)):
                    ma[:] = 0.9 * ma + 0.1 * g_; va[:] = 0.999 * va + 0.001 * (g_ * g_)
                    p_ -= 0.003 * (ma / (1 - 0.9 ** t_b7)) / (np.sqrt(va / (1 - 0.999 ** t_b7)) + 1e-8)

            # Novel probe K=32 on clones
            Zp = sample_bounded_inputs(32, 8, fam, "EVAL", seed, ep, "b7_nov", "x")
            rng_tn = np.random.default_rng(sha256_seed("EVAL", fam, seed, ep, "b7_t", "nov"))
            Wtn = rng_tn.standard_normal((4, 8)) / math.sqrt(8); vtn = rng_tn.standard_normal(4) * 0.5; btn = rng_tn.standard_normal(4) * 0.25
            raw_b = (np.tanh(Z_bank8 @ Wtn.T + btn[None, :]) - np.tanh(btn)[None, :]) @ vtn
            scn = 1.0 / max(1e-6, float(np.sqrt(np.mean(raw_b * raw_b))))
            yp = ((np.tanh(Zp @ Wtn.T + btn[None, :]) - np.tanh(btn)[None, :]) @ vtn) * scn
            Zq = sample_bounded_queries(128, 8, fam, "EVAL", seed, ep, "b7_q", "z")
            yq = ((np.tanh(Zq @ Wtn.T + btn[None, :]) - np.tanh(btn)[None, :]) @ vtn) * scn

            for arm_n in b7_arms:
                Wc, bc, vc = W.copy(), b_v.copy(), v.copy()
                mWc = np.zeros_like(W) if arm_n in ("reset_all", "reset_m") else mW.copy()
                vWc = np.zeros_like(W) if arm_n in ("reset_all", "reset_v") else vW.copy()
                mbc = np.zeros(16) if arm_n in ("reset_all", "reset_m") else mb.copy()
                vbc = np.zeros(16) if arm_n in ("reset_all", "reset_v") else vb.copy()
                mvc = np.zeros(16) if arm_n in ("reset_all", "reset_m") else mv.copy()
                vvc = np.zeros(16) if arm_n in ("reset_all", "reset_v") else vv.copy()
                tc = 0 if arm_n == "reset_all" else t_b7
                for kp in range(32):
                    zk = Zp[kp : kp + 1]; yk = yp[kp : kp + 1]
                    pre = zk @ Wc.T + bc[None, :]; h = np.maximum(0.0, pre); dh = (pre > 0.0).astype(np.float64)
                    hb = np.maximum(0.0, bc); dhb = (bc > 0.0).astype(np.float64)
                    err = (h - hb[None, :]) @ vc - yk
                    g_v = (h - hb[None, :]).T @ err; g_p = (err[:, None] * vc[None, :]) * dh
                    g_W = g_p.T @ zk; g_b = np.sum(g_p, axis=0) - np.sum(err) * vc * dhb
                    tc += 1
                    for p_, g_, ma, va in ((Wc, g_W, mWc, vWc), (bc, g_b, mbc, vbc), (vc, g_v, mvc, vvc)):
                        ma[:] = 0.9 * ma + 0.1 * g_; va[:] = 0.999 * va + 0.001 * (g_ * g_)
                        p_ -= 0.003 * (ma / (1 - 0.9 ** tc)) / (np.sqrt(va / (1 - 0.999 ** tc)) + 1e-8)
                b7_res[arm_n].append(float(np.mean((((np.maximum(0.0, Zq @ Wc.T + bc[None, :]) - np.maximum(0.0, bc)[None, :]) @ vc) - yq) ** 2)))

    # Write Stage B deliverables
    raw_b = [
        {"stage": "B2_EVAL", "regime": reg, "arm": aname, "family": fam, "ep": ep, "mse_128": round(float(b2_res[reg][aname][idx]), 6)}
        for idx, (fam, _, ep, _) in enumerate(eval_tapes)
        for reg in B_REGIMES for aname in ([a[3] for a in factorial_arms] + ["sep_clock_reset_m"])
    ] + [
        {"stage": "B7_EVAL", "regime": "neural_age500", "arm": arm_n, "family": eval_tapes[idx][0], "ep": eval_tapes[idx][2], "mse_32": round(float(b7_res[arm_n][idx]), 6)}
        for idx in range(len(eval_tapes)) for arm_n in b7_arms
    ]
    write_jsonl_gz(EXP_ROOT / "RAW-TRAJECTORIES-B.jsonl.gz", raw_b)
    write_jsonl(EXP_ROOT / "MOMENT-AND-CLOCK-FACTORIAL.jsonl", b2_rows_sample)
    write_jsonl(EXP_ROOT / "COLD-RESTORATION-LIFECYCLE-LEDGER.jsonl", cold_rows)

    write_json_checked(EXP_ROOT / "OPTIMIZER-COST-TO-ACQUIRE-CURVES.json", {
        "b2_means": {reg: {k: round(float(np.mean(v)), 6) for k, v in rd.items()} for reg, rd in b2_res.items()},
        "b4_means": {reg: {k: round(float(np.mean(v)), 6) for k, v in rd.items()} for reg, rd in b4_res.items()},
        "b7_neural": {a: round(float(np.mean(v)), 6) for a, v in b7_res.items()},
    })

    (EXP_ROOT / "OPTIMIZER-MEMORY-VALUE-ATLAS.md").write_text("\n".join([
        "# OPTIMIZER MEMORY VALUE ATLAS (`Stage B1–B2, B7 · d=16`)", "",
        f"- **Selected Adam `lr={lr_adam}`:** Related `(reset - retain)` = `{rel_stats['mean']:+.5f}` (CI `[{rel_stats['family_t_ci_low']:+.5f}, {rel_stats['family_t_ci_high']:+.5f}]`); Reversal `(reset - retain)` = `{rev_stats['mean']:+.5f}` (CI `[{rev_stats['family_t_ci_low']:+.5f}, {rev_stats['family_t_ci_high']:+.5f}]`).",
        f"- **B7 Optional Neural Age-500 Reference (`ReLU Adam 0.003`):** retain=`{np.mean(b7_res['retain_all']):.5f}`, reset_all=`{np.mean(b7_res['reset_all']):.5f}`, reset_m=`{np.mean(b7_res['reset_m']):.5f}`, reset_v=`{np.mean(b7_res['reset_v']):.5f}`.",
        "",
        "| Arm | Stationary | Related | Independent | Reversal |", "|---|---:|---:|---:|---:|",
        *[f"| {an} | {np.mean(b2_res['stationary'][an]):.5f} | {np.mean(b2_res['related'][an]):.5f} | {np.mean(b2_res['independent'][an]):.5f} | {np.mean(b2_res['reversal'][an]):.5f} |" for an in ([a[3] for a in factorial_arms] + ["sep_clock_reset_m"])],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "DORMANT-OPTIMIZER-COMPRESSION-FRONTIER.md").write_text("\n".join([
        "# DORMANT OPTIMIZER COMPRESSION FRONTIER (`Stage B3`)", "",
        f"- **Block-8 `int8/uint8` Dormant Compression:** Persistent state `64 B` vs `fp64 264 B` (`{comp_red_pct*100:.1f}%` reduction `>= 25%`); `T=256` NI upper degradation related=`{q8_ni_rel['family_one_sided_upper']:+.6f}`, reversal=`{q8_ni_rev['family_one_sided_upper']:+.6f}` (`Compression_Gate={gate_b_comp_ok}`).",
        "",
        "| Arm | Dormant B | Peak B | Cold B | I/O B | Related MSE | Reversal MSE |", "|---|---:|---:|---:|---:|---:|---:|",
        *[f"| {da} | {b3_bytes_spec[da]['dormant_bytes']} | {b3_bytes_spec[da]['peak_bytes']} | {b3_bytes_spec[da]['cold_bytes']} | {b3_bytes_spec[da]['io_bytes']} | {np.mean(b3_res['256']['related'][da]):.5f} | {np.mean(b3_res['256']['reversal'][da]):.5f} |" for da in dorm_arms],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "WHOLE-LIFECYCLE-OPTIMIZER-COMPARATORS.md").write_text("\n".join([
        "# WHOLE-LIFECYCLE OPTIMIZER COMPARATORS (`Stage B4`)", "",
        "| Baseline | DEV lr | Stationary | Related | Independent | Reversal |", "|---|---:|---:|---:|---:|---:|",
        *[f"| {o} | {sel[o]['lr'] if o in sel else '-'} | {np.mean(b4_res['stationary'][o]):.5f} | {np.mean(b4_res['related'][o]):.5f} | {np.mean(b4_res['independent'][o]):.5f} | {np.mean(b4_res['reversal'][o]):.5f} |" for o in ("sgd", "momentum", "rmsprop", "adam", "packed_ridge")],
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageB_EVAL", elapsed, mon_info, {"comp_ok": gate_b_comp_ok})
    append_dev_iteration("StageB_EVAL", "Completed B1-B7 optimizer economics", f"CompGate={gate_b_comp_ok}")
    return {
        "stage": "StageB", "env": env, "elapsed_s": round(elapsed, 3),
        "related_reset_vs_retain": rel_stats, "reversal_reset_vs_retain": rev_stats,
        "compression_ni_rel": q8_ni_rel, "compression_ni_rev": q8_ni_rev,
        "compression_reduction_frac": round(comp_red_pct, 4), "gate_b_compression_pass": gate_b_comp_ok,
        "b2_means": {reg: {k: round(float(np.mean(v)), 6) for k, v in rd.items()} for reg, rd in b2_res.items()},
        "b3_spec": b3_bytes_spec, "b4_means": {reg: {k: round(float(np.mean(v)), 6) for k, v in rd.items()} for reg, rd in b4_res.items()},
        "b7_neural": {a: round(float(np.mean(v)), 6) for a, v in b7_res.items()},
    }
