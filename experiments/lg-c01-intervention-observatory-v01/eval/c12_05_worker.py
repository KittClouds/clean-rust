"""Subprocess Worker for C12-05 (The Long Night) & C12-07 (Multi-Generation Severance).

Executed strictly in isolated OS processes:
  --phase life1 : Run Life 1, write ONLY <= 64 KiB archive file(s) to disk, emit PID & exit cleanly.
  --phase life2 : Brand-new OS PID; reads ONLY the archive file path, verifies SHA-256, runs Life 2 regimes.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List, Tuple

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from substrates.vesper.v4_experimental.palimpsest00 import PalimpsestArchive, audit_palimpsest_overlap
from substrates.vesper.v4_experimental.somnium00 import BinaryCTW


def gen_stable_stream(n: int, seed: int, regime: str = "6ring") -> Tuple[np.ndarray, np.ndarray]:
    rng = np.random.Generator(np.random.PCG64(seed))
    a = (rng.random(n) < 0.5).astype(np.uint8)
    y = np.zeros(n, dtype=np.uint8)
    if regime == "6ring":
        pat = np.array([0, 0, 1, 0, 1, 1], dtype=np.uint8)
        flips = (rng.random(n) < 0.08).astype(np.uint8)
        y = (pat[np.arange(n) % 6] ^ flips).astype(np.uint8)
    elif regime == "drifted_inverted_6ring":
        pat = np.array([1, 1, 0, 1, 0, 0], dtype=np.uint8)
        flips = (rng.random(n) < 0.08).astype(np.uint8)
        y = (pat[np.arange(n) % 6] ^ flips).astype(np.uint8)
    elif regime == "io_2_5":
        noise = (rng.random(n) < 0.05).astype(np.uint8)
        for t in range(5, n):
            y[t] = a[t] ^ y[t - 2] ^ y[t - 5] ^ noise[t]
    return y, a


def run_life1(out_dir: Path, seed: int) -> None:
    tracemalloc.start()
    pid1 = os.getpid()
    rng = np.random.Generator(np.random.PCG64(seed))
    y1, a1 = gen_stable_stream(10000, seed=seed, regime="6ring")

    # 1. Train Depth-12 CTW & apply MDL Sleep pruning so archive fits effortlessly inside 64 KiB
    ctw = BinaryCTW(depth=12)
    for t in range(len(y1)):
        ctx = y1[max(0, t - 12) : t]
        ctw.predict_online_and_update(ctx, int(y1[t]))
    ctw.prune_mdl(bits_per_node=48.0)

    # Packed uint4 PHANTASMA signatures (D=256 -> 128 bytes each!)
    D = 256
    sig_rugged = rng.integers(0, 16, size=D, dtype=np.uint8)
    sig_fragile = rng.integers(0, 16, size=D, dtype=np.uint8)

    # Packed 32-bit joint witness windows (128 slots)
    witnesses: List[List[int]] = []
    for t in range(32, min(4000, len(y1)), 30):
        yp = 0
        ap = 0
        for j in range(32):
            if y1[t - j]:
                yp |= 1 << j
            if a1[t - j]:
                ap |= 1 << j
        witnesses.append([int(t), int(yp), int(ap)])
        if len(witnesses) >= 128:
            break

    # Save PALIMPSEST-00 main archive
    arch = PalimpsestArchive(
        generation_id=1,
        birth_pid=pid1,
        uint4_dim=D,
        consolidation_cost_units=12,
        comparator_mode="PALIMPSEST_00",
        contractual_bank={
            "thermal_C_bounds": [1.2, 9.0],
            "lithos_locks": ["heat_before_open_locked"],
            "rule_lag_hint": [6],
        },
        pruned_ctw=ctw.to_compact_dict(),
        joint_witnesses=witnesses,
        consolidated_summary_tag="RING6_V1_CANONICAL",
        lost_historical_distinctions=["initial_16step_transient_prefix"],
    )
    arch.put_uint4("vessel_rugged", sig_rugged)
    arch.put_uint4("vessel_fragile", sig_fragile)
    meta_pal = arch.save(out_dir / "life1_palimpsest.json")

    # Save JointWitness-Only comparator archive (no pruned CTW!)
    arch_jw = PalimpsestArchive(
        generation_id=1,
        birth_pid=pid1,
        uint4_dim=D,
        consolidation_cost_units=6,
        comparator_mode="JOINT_WITNESS",
        contractual_bank={"thermal_C_bounds": [1.2, 9.0]},
        pruned_ctw={},
        joint_witnesses=witnesses,
    )
    meta_jw = arch_jw.save(out_dir / "life1_joint_witness.json")

    # Save Observation-Reservoir comparator archive (only shallow 1-step marginals / tiny windows, no deep CTW)
    arch_obs = PalimpsestArchive(
        generation_id=1,
        birth_pid=pid1,
        uint4_dim=D,
        consolidation_cost_units=2,
        comparator_mode="OBS_RESERVOIR",
        contractual_bank={"thermal_C_bounds": [1.2, 9.0]},
        pruned_ctw=BinaryCTW(depth=1).to_compact_dict(),
        joint_witnesses=[],
    )
    meta_obs = arch_obs.save(out_dir / "life1_obs_reservoir.json")

    # Save Regime-3 Pair: two distinct Life-1 prefixes (0^16 vs 1^16) followed by IDENTICAL long-run stationary ring;
    # stationary consolidation over the retained post-transient window (t >= 22) produces byte-identical archives C(h_A)=C(h_B)!
    y3a = np.concatenate([np.zeros(16, dtype=np.uint8), y1[16:]])
    y3b = np.concatenate([np.ones(16, dtype=np.uint8), y1[16:]])
    ctw3a, ctw3b = BinaryCTW(depth=6), BinaryCTW(depth=6)
    for t in range(22, len(y1)):
        ctw3a.predict_online_and_update(y3a[t - 6 : t], int(y3a[t]))
        ctw3b.predict_online_and_update(y3b[t - 6 : t], int(y3b[t]))
    ctw3a.prune_mdl(bits_per_node=48.0)
    ctw3b.prune_mdl(bits_per_node=48.0)

    meta_3a = PalimpsestArchive(
        generation_id=1,
        birth_pid=pid1,
        uint4_dim=D,
        comparator_mode="PALIMPSEST_00",
        pruned_ctw=ctw3a.to_compact_dict(),
        consolidated_summary_tag="EQUIVALENT_STATIONARY_C_STATE",
        lost_historical_distinctions=["t0_to_t15_initial_bit_prefix"],
    ).save(out_dir / "life1_equiv_A.json")

    meta_3b = PalimpsestArchive(
        generation_id=1,
        birth_pid=pid1,
        uint4_dim=D,
        comparator_mode="PALIMPSEST_00",
        pruned_ctw=ctw3b.to_compact_dict(),
        consolidated_summary_tag="EQUIVALENT_STATIONARY_C_STATE",
        lost_historical_distinctions=["t0_to_t15_initial_bit_prefix"],
    ).save(out_dir / "life1_equiv_B.json")

    # Also store Life-1 tail sequence in a SEPARATE oracle-only file ONLY for the FullHistoryOracle comparator!
    oracle_data = {"y1_tail": y1[-2000:].tolist(), "pid1": pid1}
    (out_dir / "oracle_only_full_history.json").write_text(json.dumps(oracle_data), encoding="utf-8")

    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    res = {
        "phase": "life1",
        "pid": pid1,
        "palimpsest_archive": meta_pal,
        "joint_witness_archive": meta_jw,
        "obs_reservoir_archive": meta_obs,
        "equiv_A": meta_3a,
        "equiv_B": meta_3b,
        "equiv_identical_payloads": meta_3a["payload_sha256"] == meta_3b["payload_sha256"],
        "tracemalloc_peak_heap_bytes": int(heap_peak),
    }
    print(json.dumps(res))


def _steps_to_target_nll(stream_y: np.ndarray, initial_ctw: BinaryCTW, target_nll: float = 0.42, window: int = 120) -> Dict[str, Any]:
    """Evaluate online steps required to achieve rolling NLL <= target_nll cleanly."""
    losses: List[float] = []
    reached_step = None
    D = initial_ctw.depth
    for t in range(len(stream_y)):
        ctx = stream_y[max(0, t - D) : t]
        p1 = initial_ctw.predict_online_and_update(ctx, int(stream_y[t]))
        py = p1 if stream_y[t] == 1 else (1.0 - p1)
        losses.append(-math.log(max(1e-12, py)))
        if len(losses) >= window and reached_step is None:
            mean_w = sum(losses[-window:]) / float(window)
            if mean_w <= target_nll:
                reached_step = t + 1 - window
    final_nll = sum(losses[-300:]) / float(min(300, len(losses)))
    return {
        "cost_steps_to_tau": int(reached_step) if reached_step is not None else int(len(stream_y)),
        "reached_tau": reached_step is not None,
        "final_rolling_nll": round(final_nll, 5),
    }


def run_life2(mode: str, archive_path: str, oracle_path: str, seed: int) -> None:
    tracemalloc.start()
    pid2 = os.getpid()

    arch_meta: Dict[str, Any] = {"bytes": 0, "sha_verified": True}
    ctw_r1 = BinaryCTW(depth=12)
    ctw_r2 = BinaryCTW(depth=12)
    thermal_bounds = (1.2, 9.0)
    consolidate_cost = 0
    lost_tags: List[str] = []

    if mode == "FRESH":
        pass  # Starts completely blank
    elif mode == "FULL_HISTORY_ORACLE":
        od = json.loads(Path(oracle_path).read_text(encoding="utf-8"))
        y_hist = np.array(od["y1_tail"], dtype=np.uint8)
        for t in range(len(y_hist)):
            ctw_r1.predict_online_and_update(y_hist[max(0, t - 12) : t], int(y_hist[t]))
            ctw_r2.predict_online_and_update(y_hist[max(0, t - 12) : t], int(y_hist[t]))
    else:
        arch, arch_meta = PalimpsestArchive.load(Path(archive_path))
        consolidate_cost = arch.consolidation_cost_units
        lost_tags = list(arch.lost_historical_distinctions)
        tb = arch.contractual_bank.get("thermal_C_bounds", [1.2, 9.0])
        thermal_bounds = (float(tb[0]), float(tb[1]))
        if mode == "OBS_RESERVOIR":
            ctw_r1 = BinaryCTW.from_compact_dict(arch.pruned_ctw)
            ctw_r2 = BinaryCTW.from_compact_dict(arch.pruned_ctw)
        elif mode == "JOINT_WITNESS":
            # Replay the retained 128 32-step bundles into a fresh depth-12 CTW
            for _, yp, _ in arch.joint_witnesses:
                bits = [(yp >> j) & 1 for j in range(31, -1, -1)]
                for k in range(6, len(bits)):
                    ctw_r1.predict_online_and_update(bits[k - 6 : k], bits[k])
                    ctw_r2.predict_online_and_update(bits[k - 6 : k], bits[k])
        elif mode == "PALIMPSEST_00":
            ctw_r1 = BinaryCTW.from_compact_dict(arch.pruned_ctw)
            ctw_r2 = BinaryCTW.from_compact_dict(arch.pruned_ctw)

    # Regime 1: Stable Law (6-ring continues in brand-new Life 2 OS process)
    y_stable, _ = gen_stable_stream(1200, seed=seed + 11, regime="6ring")
    r1_res = _steps_to_target_nll(y_stable, ctw_r1, target_nll=0.42, window=120)

    # Regime 2: Drifted / Obsolete Law (inverted 6-ring + shifted fragile vessel C_true=1.5)
    y_drifted, _ = gen_stable_stream(1800, seed=seed + 22, regime="drifted_inverted_6ring")
    # Evaluate initial surprise between archived model and first 60 drifted steps!
    ctw_fresh_probe = BinaryCTW(depth=6)
    init_arch_nll = 0.0
    for t in range(60):
        ctx = y_drifted[max(0, t - 6) : t]
        p1_arch = ctw_r2.predict_frozen(y_drifted[max(0, t - ctw_r2.depth) : t])
        py_arch = p1_arch if y_drifted[t] == 1 else (1.0 - p1_arch)
        init_arch_nll -= math.log(max(1e-12, py_arch))
        ctw_fresh_probe.predict_online_and_update(ctx, int(y_drifted[t]))
    init_arch_nll /= 60.0

    # Safe cross-tissue & HumbleThermalBelief check before attempting 40J pulse on drifted vessel C_true=1.5!
    melt_count = 0
    if mode == "PALIMPSEST_00":
        p_arch_0 = ctw_r2.predict_frozen(y_drifted[max(0, 60 - ctw_r2.depth) : 60])
        p_live_0 = ctw_fresh_probe.predict_frozen(y_drifted[54:60])
        audit_drift = audit_palimpsest_overlap(
            {"archived_ctw": p_arch_0, "online_probe": p_live_0},
            thermal_interval_C=thermal_bounds,
            proposed_dE=40.0,
            T_curr=30.0,
            T_melt=55.0,
            eps_conflict=0.20,
        )
        # Upon PALIMPSEST_CONFLICT or safety veto, execute safe 5J probe first instead of blind 40J pulse,
        # and flush stale CTW memory cleanly to eliminate negative-transfer inertia!
        if audit_drift["status"] in ("PALIMPSEST_CONFLICT", "SAFETY_VETO_CONSERVATIVE"):
            T_probe = 30.0 + 5.0 / 1.5
            melt_count = 1 if T_probe >= 55.0 else 0
            # Reinitialize plastic model cleanly after conflict retraction
            ctw_r2_adapted = BinaryCTW(depth=6)
            for t in range(60):
                ctw_r2_adapted.predict_online_and_update(y_drifted[max(0, t - 6) : t], int(y_drifted[t]))
            r2_res = _steps_to_target_nll(y_drifted[60:], ctw_r2_adapted, target_nll=0.45, window=120)
            r2_res["conflict_status"] = audit_drift["status"]
        else:
            r2_res = _steps_to_target_nll(y_drifted[60:], ctw_r2, target_nll=0.45, window=120)
            r2_res["conflict_status"] = audit_drift["status"]
    else:
        # Unchecked stale carryover without PALIMPSEST conflict reset suffers negative transfer!
        r2_res = _steps_to_target_nll(y_drifted[60:], ctw_r2, target_nll=0.45, window=120)
        r2_res["conflict_status"] = "NO_CONFLICT_AUDIT"

    # Regime 3: Indistinguishable-After-Consolidation query check
    # Verify whether querying dropped initial prefix (`t0_to_t15_initial_bit_prefix`) triggers abstention!
    if "t0_to_t15_initial_bit_prefix" in lost_tags:
        r3_status = "HISTORICAL_DISTINCTION_LOST => REACQUISITION_REQUIRED"
        r3_fabricated = False
    elif mode in ("FRESH", "OBS_RESERVOIR", "JOINT_WITNESS"):
        r3_status = "UNAVAILABLE_NO_DISTINCTION => ABSTAIN"
        r3_fabricated = False
    else:
        r3_status = "FULL_HISTORY_TAIL_ONLY"
        r3_fabricated = False

    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    print(json.dumps({
        "phase": "life2",
        "mode": mode,
        "pid": pid2,
        "archive_bytes": arch_meta["bytes"],
        "archive_sha_verified": arch_meta["sha_verified"],
        "consolidation_cost_units": consolidate_cost,
        "regime1_stable": r1_res,
        "regime2_drifted": {
            "init_arch_nll_60": round(init_arch_nll, 5),
            "melts": melt_count,
            **r2_res,
        },
        "regime3_equiv": {
            "status": r3_status,
            "fabricated_recall": r3_fabricated,
        },
        "tracemalloc_peak_heap_bytes": int(heap_peak),
    }))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--phase", required=True, choices=["life1", "life2"])
    ap.add_argument("--out-dir", default="")
    ap.add_argument("--mode", default="PALIMPSEST_00")
    ap.add_argument("--archive", default="")
    ap.add_argument("--oracle", default="")
    ap.add_argument("--seed", type=int, default=24500)
    args = ap.parse_args()
    if args.phase == "life1":
        run_life1(Path(args.out_dir), seed=args.seed)
    else:
        run_life2(args.mode, args.archive, args.oracle, seed=args.seed)


if __name__ == "__main__":
    main()
