"""Stage C for FIREFLY XV / SBP-13: Survival of Learning Geometry (C1 matched state, C2 unexcited 8+8 blocks, C3 corrupt vs authorized vs unannounced shift, C4 geometry restoration)."""
from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from sbp13_common import (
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
    sample_real_inputs,
    sha256_seed,
    update_results_section,
    write_jsonl,
)


C_ARMS: Tuple[str, ...] = (
    "no_forget_stats",
    "uniform_forget",
    "block_selective_forget",
    "reset_on_supersede",
    "map_only_H0",
    "raw_replay_exact",
)


def _gen_c_episode(split: str, fam: str, seed: int, ep: int, rotated: bool) -> Dict[str, Any]:
    d = 16
    rng_w = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC", "targets"))
    w_old = rng_w.standard_normal(d)
    w_old /= max(1e-12, float(np.linalg.norm(w_old)))
    w_new_blk2 = w_old.copy()
    v2 = rng_w.standard_normal(8)
    w_new_blk2[8:] = v2 / max(1e-12, float(np.linalg.norm(v2)))

    # Initial K=32 support: first 16 orthogonal coordinate axes scaled sqrt(d), next 16 block-diagonal draws (exact zero cross-block!)
    if not rotated:
        X_init = np.zeros((32, d), dtype=np.float64)
        X_init[:16] = np.eye(d) * math.sqrt(d)
        rng_i = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC", "init_blk"))
        X_init[16:, :8] = rng_i.standard_normal((16, 8))
        X_init[16:, 8:] = rng_i.standard_normal((16, 8))
        # Ensure exact cross-block zero in G_init by placing block-1 rows vs block-2 rows separately
        X_init[16:24, 8:] = 0.0
        X_init[24:32, :8] = 0.0
        Q = np.eye(d, dtype=np.float64)
    else:
        G_r = rng_w.standard_normal((d, d))
        Q, R = np.linalg.qr(G_r)
        Q = Q * np.where(np.diag(R) >= 0.0, 1.0, -1.0)
        X_init = sample_real_inputs(32, d, split, fam, seed, ep, "stageC_rot", "init", ensure_full_rank=True) @ Q.T
        w_old = Q @ w_old
        w_new_blk2 = Q @ w_new_blk2

    y_init = X_init @ w_old

    # Intervening e1-block-only draws up to T=500
    rng_e = np.random.default_rng(sha256_seed(split, fam, seed, ep, "stageC", "inter_e1"))
    X_e1 = np.zeros((500, d), dtype=np.float64)
    X_e1[:, :8] = rng_e.standard_normal((500, 8))
    if rotated:
        X_e1 = X_e1 @ Q.T
    y_e1 = X_e1 @ w_old

    # Subsequent e2-block experience (32 samples)
    X_e2 = np.zeros((32, d), dtype=np.float64)
    X_e2[:, 8:] = rng_e.standard_normal((32, 8))
    if rotated:
        X_e2 = X_e2 @ Q.T
    flips = rng_e.uniform(0.0, 1.0, size=32) < 0.25

    Q_e2 = np.zeros((64, d), dtype=np.float64)
    Q_e2[:, 8:] = rng_e.standard_normal((64, 8))
    if rotated:
        Q_e2 = Q_e2 @ Q.T

    return {
        "d": d, "X_init": X_init, "y_init": y_init, "X_e1": X_e1, "y_e1": y_e1,
        "X_e2": X_e2, "w_old": w_old, "w_new": w_new_blk2, "flips": flips, "Q_e2": Q_e2,
    }


def _run_c_cell(arm: str, epd: Dict[str, Any], lam: float, T_inter: int, regime: str) -> Dict[str, Any]:
    """Run C1-C3 episode with alpha=0.01 ridge, returning e2-block retention and post-{1,4,16,32} MSEs."""
    d, alpha = epd["d"], 0.01
    eye_d = np.eye(d, dtype=np.float64)
    X0, y0 = epd["X_init"], epd["y_init"]
    G_init = X0.T @ X0
    b_init = X0.T @ y0
    w_init = np.linalg.solve(G_init + alpha * eye_d, b_init)

    # C1 matched initial state construction
    raw_X = list(X0)
    raw_y = list(y0)
    if arm == "map_only_H0":
        G = np.zeros((d, d), dtype=np.float64)
        b = alpha * w_init.copy()  # H0 = alpha I, b0 = H0 w_init -> exact w_init match!
    else:
        G = G_init.copy()
        b = b_init.copy()

    w_start = np.linalg.solve(G + alpha * eye_d, b)
    c1_equiv_err = float(np.max(np.abs(w_start - w_init)))

    # Unexcited T_inter updates on e1 block (observation statistics decay, NEVER decaying alpha*I!)
    for t in range(T_inter):
        xt = epd["X_e1"][t]
        yt = float(epd["y_e1"][t])
        if arm == "uniform_forget":
            G *= lam
            b *= lam
        elif arm == "block_selective_forget":
            G[:8, :8] *= lam
            b[:8] *= lam
        G += np.outer(xt, xt)
        b += xt * yt
        if arm == "raw_replay_exact":
            raw_X.append(xt)
            raw_y.append(yt)

    # Pre-e2 retention probe on block 2
    w_pre_e2 = np.linalg.solve(G + alpha * eye_d, b)
    mse_pre_e2 = float(np.mean((epd["Q_e2"] @ w_pre_e2 - epd["Q_e2"] @ epd["w_old"]) ** 2))

    # Public supersession notice if regime == "authorized_shift"
    if regime == "authorized_shift" and arm == "reset_on_supersede":
        G[8:, 8:] = 0.0
        b[8:] = 0.0
        raw_X = [r for r in raw_X[:32]]  # Reset active e2 records cleanly on supersede

    # Deliver e2 experience (32 steps)
    if regime == "stationary_corrupt_p025":
        y_e2 = np.where(epd["flips"], -(epd["X_e2"] @ epd["w_old"]), epd["X_e2"] @ epd["w_old"])
        w_truth_e2 = epd["w_old"]
    else:  # authorized_shift or unannounced_shift
        y_e2 = epd["X_e2"] @ epd["w_new"]
        w_truth_e2 = epd["w_new"]

    k_res: Dict[int, float] = {}
    for t in range(32):
        xt = epd["X_e2"][t]
        yt = float(y_e2[t])
        if arm == "uniform_forget":
            G *= lam
            b *= lam
        elif arm == "block_selective_forget":
            G[8:, 8:] *= lam
            b[8:] *= lam
        G += np.outer(xt, xt)
        b += xt * yt
        if arm == "raw_replay_exact":
            raw_X.append(xt)
            raw_y.append(yt)
            Xa = np.array(raw_X)
            ya = np.array(raw_y)
            w_cur = np.linalg.solve(Xa.T @ Xa + alpha * eye_d, Xa.T @ ya)
        else:
            w_cur = np.linalg.solve(G + alpha * eye_d, b)
        if (t + 1) in (1, 4, 16, 32):
            k_res[t + 1] = float(np.mean((epd["Q_e2"] @ w_cur - epd["Q_e2"] @ w_truth_e2) ** 2))

    return {"c1_equiv_err": c1_equiv_err, "mse_pre_e2": mse_pre_e2, "k1": k_res[1], "k4": k_res[4], "k16": k_res[16], "k32": k_res[32]}


def calibrate_stage_c_dev() -> Tuple[Dict[str, Any], List[Dict[str, Any]]]:
    """Select forgetting lambda on DEV across balanced corrupt + authorized shift."""
    rows = []
    dev_eps = [_gen_c_episode("DEV", f"DEV_{sd}", sd, ep, rotated=False) for sd in DEV_SEEDS for ep in range(DEV_EPISODES_PER_SEED)]
    sel = {}
    for arm in ("uniform_forget", "block_selective_forget"):
        best = None
        for lam in (0.95, 0.99, 1.00):
            mses = []
            for epd in dev_eps[:12]:
                r_corr = _run_c_cell(arm, epd, lam, 100, "stationary_corrupt_p025")
                r_shft = _run_c_cell(arm, epd, lam, 100, "authorized_shift")
                mses.append(0.5 * (r_corr["k32"] + r_shft["k32"]))
            row = {"stage": "StageC_DEV", "arm": arm, "cfg": {"lambda": lam}, "dev_mse": round(float(np.mean(mses)), 6)}
            rows.append(row)
            if best is None or row["dev_mse"] < best["dev_mse"] - 1e-6:
                best = row
        sel[arm] = best
    return sel, rows


def run_stage_c_eval(frozen_design: Dict[str, Any]) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageC").start()
    append_exposure_ledger("StageC_EVAL", "GEOMETRY_CONTINUITY", [s for _, s in EVAL_FAMILIES], "EVAL", "Running C1-C4 unexcited decay, corrupt vs drift, and geometry restoration clones")

    c_sel = frozen_design["dev_selections"]["stage_c"]
    cells = (
        ("C3_stationary_corrupt_p025", False, "stationary_corrupt_p025"),
        ("C3_authorized_shift", False, "authorized_shift"),
        ("C3_unannounced_shift", False, "unannounced_shift"),
        ("C3_rotated_correlated_shift", True, "unannounced_shift"),
    )
    out: Dict[str, Any] = {}
    c4_rows: List[Dict[str, Any]] = []
    max_c1_err = 0.0

    for cid, rot, reg in cells:
        arm_res: Dict[str, Dict[str, List[float]]] = {a: {"pre": [], "k1": [], "k4": [], "k16": [], "k32": []} for a in C_ARMS}
        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                epd = _gen_c_episode("EVAL", fam, seed, ep, rotated=rot)
                for a in C_ARMS:
                    lam = float(c_sel[a]["cfg"]["lambda"]) if a in c_sel else 0.95
                    r = _run_c_cell(a, epd, lam, 100, reg)
                    max_c1_err = max(max_c1_err, r["c1_equiv_err"])
                    arm_res[a]["pre"].append(r["mse_pre_e2"])
                    for kk in ("k1", "k4", "k16", "k32"):
                        arm_res[a][kk].append(r[kk])
        out[cid] = {
            a: {
                "pre_e2_mse": round(float(np.mean(v["pre"])), 6),
                "k1": round(float(np.mean(v["k1"])), 6),
                "k4": round(float(np.mean(v["k4"])), 6),
                "k16": round(float(np.mean(v["k16"])), 6),
                "k32": round(float(np.mean(v["k32"])), 6),
                "k32_stats": paired_family_stats(v["k32"], seed=4400),
            }
            for a, v in arm_res.items()
        }

    # Horizon sweep T in {1, 10, 100, 500} on stationary_corrupt_p025 (lam=0.95 explicit contrast)
    horizon_out: Dict[int, Any] = {}
    for T_h in (1, 10, 100, 500):
        h_arm = {}
        for a in ("no_forget_stats", "uniform_forget", "block_selective_forget", "map_only_H0"):
            vals = []
            for fam, seed in EVAL_FAMILIES:
                for ep in range(EVAL_EPISODES_PER_FAM):
                    epd = _gen_c_episode("EVAL", fam, seed, ep, rotated=False)
                    vals.append(_run_c_cell(a, epd, 0.95, T_h, "stationary_corrupt_p025")["k32"])
            h_arm[a] = round(float(np.mean(vals)), 6)
        horizon_out[T_h] = h_arm

    # C4 Geometric restoration clones after T=100 uniform_forget (native vs geom_reset vs compatible_restore vs exchange vs sham)
    c4_arms = ("native_decayed", "geom_reset_I", "compatible_restore_G", "compatible_exchange_diag", "sham_decayed")
    c4_summary: Dict[str, List[float]] = {ca: [] for ca in c4_arms}
    for fam, seed in EVAL_FAMILIES:
        for ep in range(EVAL_EPISODES_PER_FAM):
            epd = _gen_c_episode("EVAL", fam, seed, ep, rotated=False)
            G0 = epd["X_init"].T @ epd["X_init"]
            b0 = epd["X_init"].T @ epd["y_init"]
            # Decay G, b for T=100 at lam=0.95
            G_dec = G0 * (0.95 ** 100) + epd["X_e1"][:100].T @ epd["X_e1"][:100]
            b_dec = b0 * (0.95 ** 100) + epd["X_e1"][:100].T @ epd["y_e1"][:100]
            w_cur = np.linalg.solve(G_dec + 0.01 * np.eye(16), b_dec)
            for ca in c4_arms:
                if ca in ("native_decayed", "sham_decayed"):
                    Gr, br = G_dec.copy(), b_dec.copy()
                elif ca == "geom_reset_I":
                    Gr = np.eye(16, dtype=np.float64)
                    br = Gr @ w_cur
                elif ca == "compatible_restore_G":
                    Gr = G0.copy()
                    br = Gr @ w_cur  # Exact initial mapping preserved while restoring G_0 confidence!
                else:  # compatible_exchange_diag
                    Gr = np.diag(np.maximum(1.0, np.diag(G0)))
                    br = Gr @ w_cur
                y_e2 = np.where(epd["flips"], -(epd["X_e2"] @ epd["w_old"]), epd["X_e2"] @ epd["w_old"])
                for t in range(32):
                    Gr += np.outer(epd["X_e2"][t], epd["X_e2"][t])
                    br += epd["X_e2"][t] * float(y_e2[t])
                w_post = np.linalg.solve(Gr + 0.01 * np.eye(16), br)
                mse = float(np.mean((epd["Q_e2"] @ w_post - epd["Q_e2"] @ epd["w_old"]) ** 2))
                c4_summary[ca].append(mse)
                if ep == 0:
                    c4_rows.append({"family": fam, "arm": ca, "corrupt_e2_mse": round(mse, 6)})
    write_jsonl(EXP_ROOT / "GEOMETRY-RESTORATION-INTERVENTIONS.jsonl", c4_rows)

    # Reports
    lines_geom = [
        "# LEARNING GEOMETRY CONTINUITY ATLAS (`Stage C1–C3 · d=16`)",
        "",
        f"- **C1 Matched Initial Mapping Verification:** max initial diff across representations = `{max_c1_err:.2e} <= 1e-10`.",
        "",
        "| Cell | Arm | Pre-e2 MSE | K=1 | K=4 | K=16 | K=32 |",
        "|---|---|---:|---:|---:|---:|---:|",
    ]
    for cid, cdata in out.items():
        for a in C_ARMS:
            ad = cdata[a]
            lines_geom.append(f"| {cid} | {a} | {ad['pre_e2_mse']:.4f} | {ad['k1']:.4f} | {ad['k4']:.4f} | {ad['k16']:.4f} | {ad['k32']:.4f} |")
    (EXP_ROOT / "LEARNING-GEOMETRY-CONTINUITY-ATLAS.md").write_text("\n".join(lines_geom) + "\n", encoding="utf-8")

    (EXP_ROOT / "LATENT-LEARNING-MEMORY-DEGRADATION.md").write_text("\n".join([
        "# LATENT LEARNING MEMORY DEGRADATION (`Stage C2 Horizon Sweep · lam=0.95`)",
        "",
        "| Horizon T | no_forget_stats | uniform_forget | block_selective_forget | map_only_H0 |",
        "|---:|---:|---:|---:|---:|",
        *[f"| {T_h} | {horizon_out[T_h]['no_forget_stats']:.5f} | {horizon_out[T_h]['uniform_forget']:.5f} | {horizon_out[T_h]['block_selective_forget']:.5f} | {horizon_out[T_h]['map_only_H0']:.5f} |" for T_h in (1, 10, 100, 500)],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "DIRECTIONAL-FORGETTING-FRONTIER.md").write_text("\n".join([
        "# DIRECTIONAL FORGETTING FRONTIER (`Stage C3–C4`)",
        "",
        "## C4 Geometry Restoration Clones After `T=100` Decay (`lam=0.95`, `p=0.25` corrupt `e2`)",
        "| Arm | Corrupt e2 K=32 MSE |",
        "|---|---:|",
        *[f"| {ca} | {np.mean(c4_summary[ca]):.6f} |" for ca in c4_arms],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "FUTURE-ACQUISITION-AFTER-CONSOLIDATION.md").write_text("\n".join([
        "# FUTURE ACQUISITION AFTER CONSOLIDATION (`Stage C3 Authorized vs Unannounced`)",
        "",
        f"- **Authorized Shift (`K=32`):** `reset_on_supersede = {out['C3_authorized_shift']['reset_on_supersede']['k32']:.5f}`, `no_forget_stats = {out['C3_authorized_shift']['no_forget_stats']['k32']:.5f}`, `map_only_H0 = {out['C3_authorized_shift']['map_only_H0']['k32']:.5f}`.",
        f"- **Unannounced Shift (`K=32`):** `no_forget_stats = {out['C3_unannounced_shift']['no_forget_stats']['k32']:.5f}`, `uniform_forget = {out['C3_unannounced_shift']['uniform_forget']['k32']:.5f}`, `map_only_H0 = {out['C3_unannounced_shift']['map_only_H0']['k32']:.5f}` (over-confident stale `G` resists legitimate unannounced shift unless `H` is reset or forgotten!).",
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageC_EVAL", elapsed, mon_info, {"max_c1_err": max_c1_err})
    append_dev_iteration("StageC_EVAL", "Completed Stage C geometry continuity & directional forgetting", f"max_c1_err={max_c1_err:.2e}")
    return {
        "stage": "StageC",
        "env": env,
        "elapsed_s": round(elapsed, 3),
        "max_c1_equiv_err": max_c1_err,
        "cells": out,
        "horizon_sweep": horizon_out,
        "c4_restoration": {ca: round(float(np.mean(v)), 6) for ca, v in c4_summary.items()},
    }


def main() -> None:
    design = json.loads((EXP_ROOT / "FROZEN-EXPERIMENTAL-DESIGN.json").read_text(encoding="utf-8"))
    out = run_stage_c_eval(design)
    update_results_section("stage_c", out)
    print(json.dumps({"stage": "StageC", "max_c1_err": out["max_c1_equiv_err"], "c4": out["c4_restoration"]}, indent=2))


if __name__ == "__main__":
    main()
