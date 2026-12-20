"""C02-00 Mandatory Seam Closures & Hard Gate Runner (attempt a006).

Budget ceiling: <= 0.100 CPU core-hours (360s).
Hard gate: must PASS before C02-01..C02-05 may run.
"""

from __future__ import annotations

import json
import sys
import time
from itertools import product
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from sim.binary_world import BlindWorldInterface, WorldSpec
from acquirers.c02_00_seams import (
    compute_lag_disagreement_spectrum,
    multi_lag_temporal_triage,
    run_r3_scintilla_r2,
)
from eval.run_c01_01a_pilot import make_world_spec
from eval.run_c01_01a_r1 import score_trial_r1


def run_scintilla_seam_regression(ledger: ResourceLedger) -> Dict[str, Any]:
    """Replay frozen affected seeds (including d4096 t=4!) + sparse/dense regression controls."""
    DELTA = 0.01
    MIN_M = 0.11
    N_CAL = 4096
    LOOKS = (128, 256, 512, 1024, 3072, 4096)

    tests = [
        # Affected frozen d=4096 k=4 seeds from a003 (especially t=4!)
        ("d4096_parity_k4_eta015", 4096, "parity", 4, 0.15, [0, 1, 2, 3, 4], 1700000, 13000000, 19000000, 384, ["cost_aware"]),
        # Sparse k=8 & k=16 controls at d=1024 (previously falsely triggered depth-3!)
        ("d1024_parity_k8_eta015", 1024, "parity", 8, 0.15, [0, 1, 2, 3, 4], 1700000, 13000000, 19000000, 256, ["cost_aware"]),
        ("d1024_parity_k16_eta015", 1024, "parity", 16, 0.15, [0, 1, 2], 2700000, 23000000, 29000000, 384, ["cost_aware"]),
        # Dense controls comparing all 3 distinguishable switching variants!
        ("d64_dense_k38_eta015", 64, "parity", 38, 0.15, [0, 1, 2, 3, 4], 700000, 3000000, 9000000, 64, ["original_fallback", "depth_scaled_occupancy", "cost_aware"]),
        ("d256_dense_k153_eta015", 256, "parity", 153, 0.15, [0, 1, 2], 700000, 3000000, 9000000, 128, ["original_fallback", "depth_scaled_occupancy", "cost_aware"]),
    ]

    records: List[Dict[str, Any]] = []
    for cond_id, dim, wtype, k, eta, tids, bseed, qbase, ebase, mv, variants in tests:
        ledger.check_guards(f"seam_{cond_id}")
        track_h = dim < 1024
        for tid in tids:
            spec = make_world_spec(cond_id, tid, dim, wtype, k, eta, base_seed=bseed)
            for v_idx, var in enumerate(variants):
                w = BlindWorldInterface(
                    spec=spec,
                    regime="R3",
                    noise_tag="R3_IND_NOISE",
                    query_seed=qbase + tid * 100 + v_idx,
                    track_seen_hashes=track_h,
                )
                res = run_r3_scintilla_r2(
                    w,
                    delta=DELTA,
                    min_excess_m=MIN_M,
                    look_schedule=LOOKS,
                    n_cal=N_CAL,
                    max_node_visits=mv,
                    switching_policy=var,
                    scout_seed=850000 + tid * 37 + dim,
                )
                row = score_trial_r1(spec, res, w, eval_seed=ebase + tid, declared_floor_m=MIN_M)
                row["condition_id"] = cond_id
                row["trial_idx"] = tid
                row["variant"] = var
                records.append(row)

    # Check key regression invariants:
    d4096_rows = [r for r in records if r["condition_id"] == "d4096_parity_k4_eta015"]
    d4096_t4 = [r for r in d4096_rows if r["trial_idx"] == 4][0]
    k8_rows = [r for r in records if r["condition_id"] == "d1024_parity_k8_eta015"]
    k16_rows = [r for r in records if r["condition_id"] == "d1024_parity_k16_eta015"]
    d256_dense = [r for r in records if r["condition_id"] == "d256_dense_k153_eta015"]

    d256_by_var = {}
    for var in ("original_fallback", "depth_scaled_occupancy", "cost_aware"):
        sub = [r for r in d256_dense if r["variant"] == var]
        d256_by_var[var] = {
            "exact": sum(1 for r in sub if r["exact_support"]),
            "n": len(sub),
            "med_calls": int(np.median([r["cost"]["oracle_calls"] for r in sub])),
        }

    checks = {
        "d4096_k4_5of5_exact_no_false_switch": all(r["exact_support"] and not r["metadata"]["switched_to_coord"] for r in d4096_rows),
        "d4096_t4_calls_repaired_below_350k": d4096_t4["cost"]["oracle_calls"] < 350000,
        "d1024_k8_no_false_dense_switch": all(r["exact_support"] and not r["metadata"]["switched_to_coord"] for r in k8_rows),
        "d1024_k16_no_false_dense_switch": all(r["exact_support"] and not r["metadata"]["switched_to_coord"] for r in k16_rows),
        "d256_dense_distinguishable_variants_pass": (
            d256_by_var["original_fallback"]["exact"] == 3
            and d256_by_var["depth_scaled_occupancy"]["exact"] == 3
            and d256_by_var["cost_aware"]["exact"] == 3
            and d256_by_var["cost_aware"]["med_calls"] < d256_by_var["original_fallback"]["med_calls"]
        ),
    }

    return {
        "checks": checks,
        "d4096_t4_repaired_calls": d4096_t4["cost"]["oracle_calls"],
        "d4096_k4_calls": [r["cost"]["oracle_calls"] for r in d4096_rows],
        "d1024_k8_calls": [r["cost"]["oracle_calls"] for r in k8_rows],
        "d1024_k16_calls": [r["cost"]["oracle_calls"] for r in k16_rows],
        "d256_dense_variants": d256_by_var,
        "records": records,
    }


def run_lag_spectrum_and_triage_controls() -> Dict[str, Any]:
    """Verify multi-lag analytical parity + complete disposition histograms across 4 control regimes."""
    rng = np.random.default_rng(10142)

    # 1. Analytical lag spectrum check for stationary sticky noise (eta=0.15, rho=0.80, N=100,000)
    eta = 0.15
    rho = 0.80
    n_stream = 100000
    flips = np.zeros(n_stream, dtype=bool)
    cur = bool(rng.random() < eta)
    for t in range(n_stream):
        if rng.random() >= rho:
            cur = bool(rng.random() < eta)
        flips[t] = cur
    obs_sticky = np.where(flips, -1, 1).astype(np.int8)
    spec_100k = compute_lag_disagreement_spectrum(obs_sticky, lags=(1, 2, 4, 8, 16, 32))
    ana_lag1 = 2 * eta * (1 - eta) * (1 - rho ** 1)
    ana_lag32 = 2 * eta * (1 - eta) * (1 - rho ** 32)
    analytical_match = abs(spec_100k["q_lag1"] - ana_lag1) < 0.005 and abs(spec_100k["q_far"] - ana_lag32) < 0.01

    # 2. Complete disposition histograms (200 trials each) across 4 regimes
    X = np.array(list(product([-1, 1], repeat=6)), dtype=np.int8)
    old_law = X[:, 0]
    inv_law = -X[:, 0]
    novel_law = X[:, 1] * X[:, 2]
    archive = [("LAW_INV_X0", inv_law)]

    n_trials = 200
    n_cal_stream = 512
    reps = 21

    def gen_calib_and_panel(regime_kind: str) -> Tuple[np.ndarray, np.ndarray]:
        if regime_kind == "1_iid_stable":
            cal_noise = rng.choice(np.array([-1, 1], dtype=np.int8), size=n_cal_stream, p=[eta, 1 - eta])
            p_noise = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
            return cal_noise, old_law[None, :] * p_noise

        if regime_kind == "2_stationary_sticky_rho80":
            c_flips = np.zeros(n_cal_stream, dtype=bool)
            c_cur = bool(rng.random() < eta)
            for i in range(n_cal_stream):
                if rng.random() >= 0.80:
                    c_cur = bool(rng.random() < eta)
                c_flips[i] = c_cur
            cal_obs = np.where(c_flips, -1, 1).astype(np.int8)

            p_flips = np.zeros((reps, len(X)), dtype=bool)
            p_cur = bool(rng.random() < eta)
            for r in range(reps):
                for s in range(len(X)):
                    if rng.random() >= 0.80:
                        p_cur = bool(rng.random() < eta)
                    p_flips[r, s] = p_cur
            return cal_obs, old_law[None, :] * np.where(p_flips, -1, 1).astype(np.int8)

        if regime_kind == "3_finite_correlated_burst":
            # Block bursts of length 8 occur w.p. 0.25 with flip rate 0.40 inside burst
            cal_flips = np.zeros(n_cal_stream, dtype=bool)
            for b in range(0, n_cal_stream, 8):
                if rng.random() < 0.25:
                    cal_flips[b : b + 8] = rng.random(8) < 0.45
                else:
                    cal_flips[b : b + 8] = rng.random(8) < 0.05
            cal_obs = np.where(cal_flips, -1, 1).astype(np.int8)

            p_flips = np.zeros((reps, len(X)), dtype=bool)
            for r in range(reps):
                if rng.random() < 0.70:
                    p_flips[r, :] = bool(rng.random() < 0.35)
                else:
                    p_flips[r, :] = rng.random(len(X)) < eta
            return cal_obs, old_law[None, :] * np.where(p_flips, -1, 1).astype(np.int8)

        if regime_kind == "4_genuine_world_change_novel":
            # Calib stream steps at midpoint from +1 to -1 (world change!) with IID noise
            cal_true = np.ones(n_cal_stream, dtype=np.int8)
            cal_true[n_cal_stream // 2 :] = -1
            cal_noise = rng.choice(np.array([-1, 1], dtype=np.int8), size=n_cal_stream, p=[eta, 1 - eta])
            p_noise = rng.choice(np.array([-1, 1], dtype=np.int8), size=(reps, len(X)), p=[eta, 1 - eta])
            return cal_true * cal_noise, novel_law[None, :] * p_noise

        raise ValueError(regime_kind)

    histograms: Dict[str, Any] = {}
    for reg_kind in (
        "1_iid_stable",
        "2_stationary_sticky_rho80",
        "3_finite_correlated_burst",
        "4_genuine_world_change_novel",
    ):
        disp_hist: Dict[str, int] = {}
        prop_hist: Dict[str, int] = {}
        comm_hist: Dict[str, int] = {}
        for _ in range(n_trials):
            cal_s, pan_s = gen_calib_and_panel(reg_kind)
            out = multi_lag_temporal_triage(cal_s, pan_s, old_law, archive, eta_nominal=eta)
            d_k = out["disposition"]
            p_k = out["proposed_mutation"]
            c_k = out["committed_mutation"]
            disp_hist[d_k] = disp_hist.get(d_k, 0) + 1
            prop_hist[p_k] = prop_hist.get(p_k, 0) + 1
            comm_hist[c_k] = comm_hist.get(c_k, 0) + 1
        histograms[reg_kind] = {
            "trials": n_trials,
            "dispositions": disp_hist,
            "proposed_mutations": prop_hist,
            "committed_mutations": comm_hist,
        }

    triage_checks = {
        "analytical_lag_spectrum_100k_match": analytical_match,
        "iid_stable_retains_ge_195": histograms["1_iid_stable"]["dispositions"].get("RETAIN", 0) >= 195,
        "stationary_sticky_blocks_false_commit": (
            histograms["2_stationary_sticky_rho80"]["dispositions"].get("INSTRUMENT_OR_WORLD_UNRESOLVED_CORR_NOISE", 0) >= 190
            and histograms["2_stationary_sticky_rho80"]["committed_mutations"].get("NONE_BLOCKED_BY_CORR_GUARD", 0) >= 190
        ),
        "finite_burst_blocks_false_commit": (
            histograms["3_finite_correlated_burst"]["dispositions"].get("INSTRUMENT_OR_WORLD_UNRESOLVED_CORR_NOISE", 0) >= 190
        ),
        "genuine_world_change_suspends": (
            histograms["4_genuine_world_change_novel"]["dispositions"].get("SUSPEND_CANDIDATE", 0) >= 198
        ),
    }

    return {
        "checks": triage_checks,
        "sticky_100k_spectrum": spec_100k,
        "analytical_lag1": round(ana_lag1, 5),
        "analytical_lag32": round(ana_lag32, 5),
        "histograms": histograms,
    }


def main() -> None:
    out_dir = ROOT / "results" / "commission03"
    out_dir.mkdir(parents=True, exist_ok=True)
    ckpt_dir = ROOT / "checkpoints"

    # C02-00 strict allocation <= 0.100 CPU core-hours (360s), charging prior failed runs (218.11s)
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.100, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=218.11, wall_seconds=224.0)
    ledger.check_guards("c02_00_launch")

    seam_res = run_scintilla_seam_regression(ledger)
    ledger.check_guards("c02_00_after_scintilla_seams")

    triage_res = run_lag_spectrum_and_triage_controls()
    snap = ledger.check_guards("c02_00_complete")

    all_checks = {**seam_res["checks"], **triage_res["checks"]}
    gate_pass = all(all_checks.values())

    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-03",
        "branch": "C02-00",
        "attempt": "a006",
        "status": "PASS" if gate_pass else "HOLD_FAILED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "checks": all_checks,
        "scintilla_seam_summary": {k: v for k, v in seam_res.items() if k != "records"},
        "lag_triage_summary": triage_res,
        "resource_ledger": ledger.to_dict(),
    }
    (out_dir / "c02_00_gate_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (out_dir / "c02_00_seam_trials.jsonl").write_text(
        "\n".join(json.dumps(r) for r in seam_res["records"]) + "\n", encoding="utf-8"
    )
    (ckpt_dir / "c02_00_state.json").write_text(json.dumps({"status": receipt["status"], "snap": snap}, indent=2), encoding="utf-8")

    print(f"C02-00 Hard Gate: {receipt['status']} | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h <= 0.100h) | RSS={snap['process_rss_gib']:.3f}GiB")
    for k, v in all_checks.items():
        print(f"  [{'PASS' if v else 'FAIL'}] {k}")
    print("  d4096_k4 calls (t=0..4):", seam_res["d4096_k4_calls"])
    print("  d1024_k8 calls:", seam_res["d1024_k8_calls"])
    print("  d1024_k16 calls:", seam_res["d1024_k16_calls"])
    print("  d256_dense variants:", seam_res["d256_dense_variants"])
    if not gate_pass:
        sys.exit(1)


if __name__ == "__main__":
    main()
