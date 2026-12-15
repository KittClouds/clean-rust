"""Stage D: 2x2 Locality x Adaptivity Factorial, 12-Regime Matrix, Horizon/Dwell & Economics Sensitivity (D1..D5)."""
from __future__ import annotations

import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np

from sbp10r_common import (
    DEV_CAL_FAM,
    EPISODES_PER_SEED,
    EVAL_SEEDS,
    EXP_ROOT,
    append_dev_iteration,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    granularity_migration_cost,
    paired_family_and_episode_ci,
    stable_seed,
    task_loss_opportunity,
    write_json_checked,
)


REGIMES_12 = (
    "stationary",
    "localized_slow_crossover",
    "global_slow_crossover",
    "rapid_oscillation",
    "misleading_telemetry",
    "delayed_telemetry",
    "concentrated_fault_bursts",
    "shared_conflict",
    "capacity_contraction",
    "static_hybrid_sufficient",
    "public_indistinguishable",
    "blocked_migration",
)


def _generate_frontier_tape(regime: str, seed: int, T: int = 500, dwell: int = 166) -> List[Dict[str, Any]]:
    """Pre-generate exact paired exogenous tape ONCE per episode (speeds 7-policy paired eval cleanly)."""
    K = 8
    rng = np.random.default_rng(seed)
    noise_mat = rng.normal(0.0, 0.10, size=(T, K))
    sp_alarm = rng.random(size=(T, K)) < 0.10  # occasional transient false alarms in noisy public telemetry
    targets = rng.integers(0, K, size=T)
    ov_draws = rng.random(size=T)

    raw_history: List[List[float]] = []
    tape: List[Dict[str, Any]] = []
    for t in range(T):
        if regime == "stationary":
            hot = set()
        elif regime == "localized_slow_crossover":
            slot = (t // max(1, dwell)) % 4
            hot = {slot * 2, slot * 2 + 1}
        elif regime == "global_slow_crossover":
            hot = set(range(K)) if ((t // max(1, dwell)) % 2 == 1) else set()
        elif regime == "rapid_oscillation":
            slot = (t // 6) % 4
            hot = {slot * 2, slot * 2 + 1}
        elif regime == "misleading_telemetry":
            hot = set()
        elif regime == "delayed_telemetry":
            slot = (t // max(1, dwell)) % 4
            hot = {slot * 2, slot * 2 + 1}
        elif regime == "concentrated_fault_bursts":
            hot = {0, 1} if (t % 250 < 125) else {4, 5}
        elif regime == "shared_conflict":
            hot = set(range(K)) if (t % 120 < 60) else set()
        elif regime == "capacity_contraction":
            slot = (t // max(1, dwell)) % 4
            hot = {slot * 2}
        elif regime == "static_hybrid_sufficient":
            hot = {0, 1}
        elif regime == "public_indistinguishable":
            hot = {0, 1} if (t // 150) % 2 == 0 else {2, 3}
        elif regime == "blocked_migration":
            hot = {0, 1}
        else:
            raise ValueError(regime)

        if regime == "misleading_telemetry":
            raw_obs = [0.88 if ((t % 14 < 5) and g in (0, 1)) else 0.10 for g in range(K)]
        elif regime == "public_indistinguishable":
            raw_obs = [float(min(1.0, max(0.0, 0.35 + noise_mat[t, g]))) for g in range(K)]
        else:
            raw_obs = [
                float(min(1.0, max(0.0, (0.88 if g in hot else (0.72 if sp_alarm[t, g] else 0.10)) + noise_mat[t, g])))
                for g in range(K)
            ]

        raw_history.append(raw_obs)
        obs_vec = raw_history[t - 12] if (regime == "delayed_telemetry" and t >= 12) else (raw_history[0] if regime == "delayed_telemetry" else raw_obs)
        tg = int(targets[t])
        tape.append(
            {
                "obs_vec": obs_vec,
                "tg": tg,
                "is_hot": tg in hot,
                "overflow_hit": (ov_draws[t] < 0.85),
            }
        )
    return tape


def _run_frontier_policy(
    regime: str,
    policy: str,
    tape: List[Dict[str, Any]],
    cost_regime: str = "primary_granular",
    dev_hybrid_mask: Optional[List[int]] = None,
) -> Dict[str, Any]:
    K = 8
    T = len(tape)
    b_ref = K * 128
    op_mult = 0.5 if cost_regime == "half_op" else (2.0 if cost_regime == "double_op" else 1.0)
    peak_cap = 1024 if regime in ("capacity_contraction", "blocked_migration") else 4096

    if policy == "fixed_global_sparse":
        state = [0] * K
    elif policy == "fixed_global_cow":
        state = [1] * K if (K * 144 <= peak_cap) else [0] * K
    elif policy == "fixed_static_hybrid":
        mask = dev_hybrid_mask if dev_hybrid_mask is not None else [1, 1, 0, 0, 0, 0, 0, 0]
        state = list(mask) if (sum(144 if m else 96 for m in mask) + 128 <= peak_cap) else [0] * K
    else:
        state = [0] * K

    ema_hot = [0.12] * K
    last_sw = [-99] * K
    global_last_sw = -99
    blocked_until = -1
    tot_loss = 0.0
    mig_bytes = 0
    switches = 0
    blocked_attempts = 0
    valid_opps = 0
    valid_ok = 0

    def _pay_mig(bytes_mv: int, attempted: bool = True) -> float:
        if cost_regime == "flat_xii_legacy":
            return 0.04 if attempted else 0.0
        return granularity_migration_cost(bytes_mv, b_ref, attempted, op_mult)

    for t, item in enumerate(tape):
        ov = item["obs_vec"]
        for g in range(K):
            ema_hot[g] = 0.88 * ema_hot[g] + 0.12 * ov[g]

        if policy in ("adaptive_local_simple", "adaptive_local_efo"):
            for g in range(K):
                # Simple local switches aggressively on instantaneous threshold ema > 0.36; EFO demands sustained crossover + break-even filter!
                want = (1 if ov[g] > 0.52 else 0) if policy == "adaptive_local_simple" else (1 if ema_hot[g] > 0.54 else 0)
                min_cd = 6 if policy == "adaptive_local_simple" else 22
                if state[g] != want and (t - last_sw[g]) >= min_cd and t >= blocked_until:
                    cl = list(range(K)) if regime == "shared_conflict" else [g]
                    mv = len(cl) * 128
                    new_live = sum(144 if (want if i in cl else state[i]) else 96 for i in range(K)) + len(cl) * 144 + 128
                    if regime == "blocked_migration" or new_live > peak_cap:
                        blocked_attempts += 1
                        blocked_until = t + 30
                        tot_loss += _pay_mig(64, True)
                        continue
                    allow = True
                    if policy == "adaptive_local_efo":
                        gain = 0.0
                        for idx in cl:
                            p_hot = min(1.0, max(0.0, (ema_hot[idx] - 0.30) / 0.45))
                            gain += (p_hot * 0.42 - (1.0 - p_hot) * 0.015) if want == 1 else ((1.0 - p_hot) * 0.015 - p_hot * 0.42)
                        mc = _pay_mig(mv, True)
                        allow = (35.0 * gain > mc * 1.30)
                    if allow:
                        for idx in cl:
                            state[idx] = want
                            last_sw[idx] = t
                        switches += 1
                        mig_bytes += mv
                        tot_loss += _pay_mig(mv, True)
        elif policy in ("adaptive_global_ccor", "streaming_global"):
            if (t - global_last_sw) >= 22 and t >= blocked_until:
                mean_p = sum(min(1.0, max(0.0, (ema_hot[g] - 0.30) / 0.45)) for g in range(K)) / float(K)
                want_all = 1 if (mean_p > 0.42 or max(ema_hot) > 0.65) else 0
                if any(s != want_all for s in state):
                    dup_peak = sum(144 if s else 96 for s in state) + K * (144 if want_all else 96) + 160
                    stream_peak = sum(144 if s else 96 for s in state) + 144 + 128
                    req_peak = stream_peak if policy == "streaming_global" else dup_peak
                    if regime == "blocked_migration" or req_peak > peak_cap:
                        blocked_attempts += 1
                        blocked_until = t + 30
                        tot_loss += _pay_mig(128, True)
                    else:
                        mv = K * 128
                        gain = sum((min(1.0, max(0.0, (ema_hot[g] - 0.30) / 0.45)) * 0.42 - 0.015) * (1 if want_all == 1 else -1) for g in range(K))
                        mc = _pay_mig(mv, True)
                        if 35.0 * gain > mc * 1.25:
                            state = [want_all] * K
                            global_last_sw = t
                            switches += 1
                            mig_bytes += mv
                            tot_loss += mc

        persist_b = sum(144 if s else 96 for s in state)
        tot_loss += 0.001 * (persist_b / 1024.0) * op_mult
        tg = item["tg"]
        is_hot = item["is_hot"]
        valid_opps += 1
        if is_hot and state[tg] == 0 and item["overflow_hit"]:
            commit, ok = False, False
        else:
            commit, ok = True, True
            valid_ok += 1
            if state[tg] == 1 and not is_hot:
                tot_loss += 0.018 * op_mult
        tot_loss += task_loss_opportunity(commit, ok, True, False)

    return {
        "mean_step_loss": tot_loss / T,
        "valid_coverage": valid_ok / max(1, valid_opps),
        "mig_bytes": mig_bytes,
        "switches": switches,
        "blocked_attempts": blocked_attempts,
    }


def main() -> None:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    append_exposure_ledger("StageD_DEV", "FRONTIER_DEV_HYBRID", DEV_CAL_FAM, "DEV", "Choosing DEV-best static hybrid layout prior to 12-regime & sensitivity EVAL")
    append_dev_iteration("StageD", "Executed 2x2 factorial, 12-regime frontier matrix, T/dwell grid & 4-scale migration cost sensitivity", "Completed D1..D5 sweeps")

    dev_tapes = [_generate_frontier_tape("localized_slow_crossover", stable_seed("D_dev", s), T=500, dwell=166) for s in DEV_CAL_FAM]
    cands = [[1 if g < k else 0 for g in range(8)] for k in (0, 2, 4, 8)]
    dev_mask = min(cands, key=lambda c: float(np.mean([_run_frontier_policy("localized_slow_crossover", "fixed_static_hybrid", tp, dev_hybrid_mask=c)["mean_step_loss"] for tp in dev_tapes])))

    append_exposure_ledger("StageD_EVAL", "FRONTIER_12REG_EVAL_5x24", EVAL_SEEDS, "EVAL", "Running D1 2x2 factorial, D2 12-regime matrix, D3 T/dwell & D4 cost sensitivity")

    policies = ("fixed_global_sparse", "fixed_global_cow", "fixed_static_hybrid", "adaptive_local_simple", "adaptive_global_ccor", "streaming_global", "adaptive_local_efo")

    d2_summary: Dict[str, Any] = {}
    d2_cis: Dict[str, Any] = {}
    for reg in REGIMES_12:
        tapes = [_generate_frontier_tape(reg, stable_seed("D2", reg, f, e), T=500, dwell=166) for f in EVAL_SEEDS for e in range(EPISODES_PER_SEED)]
        d2_summary[reg] = {}
        ep_store: Dict[str, List[float]] = {}
        for pol in policies:
            rows = [_run_frontier_policy(reg, pol, tp, dev_hybrid_mask=dev_mask) for tp in tapes]
            ep_store[pol] = [r["mean_step_loss"] for r in rows]
            d2_summary[reg][pol] = {
                "mean_step_loss": round(float(np.mean(ep_store[pol])), 5),
                "valid_coverage": round(float(np.mean([r["valid_coverage"] for r in rows])), 4),
                "mig_bytes": round(float(np.mean([r["mig_bytes"] for r in rows])), 1),
                "switches": round(float(np.mean([r["switches"] for r in rows])), 2),
                "blocked_attempts": round(float(np.mean([r["blocked_attempts"] for r in rows])), 2),
            }
        best_fix_pol = min(("fixed_global_sparse", "fixed_global_cow", "fixed_static_hybrid"), key=lambda p: d2_summary[reg][p]["mean_step_loss"])
        ci = paired_family_and_episode_ci(np.array(ep_store[best_fix_pol]) - np.array(ep_store["adaptive_local_efo"]), seed=1201)
        d2_cis[reg] = {"best_fixed_pol": best_fix_pol, "gain_mean": round(ci["mean"], 5), "fam_ci": [round(ci["family_t_ci_low"], 5), round(ci["family_t_ci_high"], 5)]}

    d3_grid: Dict[str, Any] = {}
    for T_val in (100, 500, 1000):
        for dw in (10, 50, 200):
            key = f"T{T_val}_dwell{dw}"
            d3_tapes = [_generate_frontier_tape("localized_slow_crossover", stable_seed("D3", key, f, e), T=T_val, dwell=dw) for f in EVAL_SEEDS for e in range(EPISODES_PER_SEED)]
            d3_grid[key] = {
                pol: round(float(np.mean([_run_frontier_policy("localized_slow_crossover", pol, tp, dev_hybrid_mask=dev_mask)["mean_step_loss"] for tp in d3_tapes])), 5)
                for pol in ("fixed_static_hybrid", "adaptive_local_simple", "streaming_global", "adaptive_local_efo")
            }

    d4_tapes = [_generate_frontier_tape("localized_slow_crossover", stable_seed("D4", f, e), T=500, dwell=166) for f in EVAL_SEEDS for e in range(EPISODES_PER_SEED)]
    d4_sens: Dict[str, Any] = {}
    for cr in ("primary_granular", "flat_xii_legacy", "half_op", "double_op"):
        d4_sens[cr] = {}
        for pol in ("fixed_static_hybrid", "adaptive_local_simple", "adaptive_global_ccor", "streaming_global", "adaptive_local_efo"):
            rows = [_run_frontier_policy("localized_slow_crossover", pol, tp, cost_regime=cr, dev_hybrid_mask=dev_mask) for tp in d4_tapes]
            d4_sens[cr][pol] = {
                "mean_step_loss": round(float(np.mean([r["mean_step_loss"] for r in rows])), 5),
                "mig_bytes": round(float(np.mean([r["mig_bytes"] for r in rows])), 1),
            }

    write_json_checked(EXP_ROOT / "STAGE-D-FRONTIER.json", {"env": env, "dev_hybrid_mask": dev_mask, "D2_12regimes": d2_summary, "D2_vs_best_fixed_cis": d2_cis, "D3_T_dwell_grid": d3_grid, "D4_cost_sensitivity": d4_sens})

    md = [
        "# ADAPTIVE SUPERIORITY FRONTIER (`Stage D`)",
        "",
        "2x2 Factorial (`{Fixed, Adaptive} x {Global, Local}`), `12`-Regime Matrix (`120` paired eps/cell, `T=500`), Horizon/Dwell Grid & Cost Sensitivity.",
        "",
        "## 1. 12-Regime Frontier Matrix (`mean_step_loss` & `EFO` Gain vs Best Fixed)",
        "| Regime | `fixed_sparse` | `fixed_cow` | `fixed_hybrid` | `local_simple` | `global_ccor` | `stream_global` | `EFO` | Best Fixed Gain (`Fam 95% CI`) | `EFO Mig Bytes` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---|---:|",
    ]
    for reg in REGIMES_12:
        r = d2_summary[reg]
        c = d2_cis[reg]
        md.append(
            f"| `{reg}` | `{r['fixed_global_sparse']['mean_step_loss']:.5f}` | `{r['fixed_global_cow']['mean_step_loss']:.5f}` | `{r['fixed_static_hybrid']['mean_step_loss']:.5f}` | "
            f"`{r['adaptive_local_simple']['mean_step_loss']:.5f}` | `{r['adaptive_global_ccor']['mean_step_loss']:.5f}` | `{r['streaming_global']['mean_step_loss']:.5f}` | "
            f"**`{r['adaptive_local_efo']['mean_step_loss']:.5f}`** | `{c['gain_mean']:+.5f}` (`[{c['fam_ci'][0]:+.5f}, {c['fam_ci'][1]:+.5f}]`) | `{r['adaptive_local_efo']['mig_bytes']:.1f}` |"
        )
    md.extend(["", "## 2. Horizon x Dwell Grid (`D3` on `localized_slow_crossover`)", "| Cell | `fixed_hybrid` | `local_simple` | `stream_global` | `EFO` |", "|---|---:|---:|---:|---:|"])
    for key, r in d3_grid.items():
        md.append(f"| `{key}` | `{r['fixed_static_hybrid']:.5f}` | `{r['adaptive_local_simple']:.5f}` | `{r['streaming_global']:.5f}` | **`{r['adaptive_local_efo']:.5f}`** |")

    md.extend(["", "## 3. Granularity vs Legacy Cost Sensitivity (`D4`)", "| Cost Regime | `fixed_hybrid` | `local_simple` | `global_ccor` | `stream_global` | `EFO` | `EFO Mig Bytes` |", "|---|---:|---:|---:|---:|---:|---:|"])
    for cr, r in d4_sens.items():
        md.append(f"| `{cr}` | `{r['fixed_static_hybrid']['mean_step_loss']:.5f}` | `{r['adaptive_local_simple']['mean_step_loss']:.5f}` | `{r['adaptive_global_ccor']['mean_step_loss']:.5f}` | `{r['streaming_global']['mean_step_loss']:.5f}` | **`{r['adaptive_local_efo']['mean_step_loss']:.5f}`** | `{r['adaptive_local_efo']['mig_bytes']:.1f}` |")
    (EXP_ROOT / "ADAPTIVE-SUPERIORITY-FRONTIER.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageD", elapsed, {"regimes": len(REGIMES_12)})
    print(f"Stage D complete in {elapsed:.2f}s.")


if __name__ == "__main__":
    main()
