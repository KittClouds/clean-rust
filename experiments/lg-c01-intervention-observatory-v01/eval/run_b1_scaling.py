"""Track B1 (C01-01b, attempt a003): High-dimensional scaling (d=1024, d=4096),
empirical crossover measurement, and 300-trial pure-noise confirmation.

Strictly checks Track A Gate PASS before execution and enforces Commission 02 resource caps.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import (
    ResourceEnvelope,
    ResourceGuardError,
    ResourceLedger,
    configure_single_thread_blas,
)

configure_single_thread_blas()

from sim.binary_world import BlindWorldInterface
from acquirers.learners import (
    run_r0_gf2_passive,
    run_r0_passive_sparse_reg,
    run_r0_uniform_random_search,
    run_r3_oracle_support_ceiling,
)
from acquirers.learners_r1 import run_r3_coord_adaptive_r1, run_r3_scintilla_r1
from eval.run_c01_01a_pilot import make_world_spec
from eval.run_c01_01a_r1 import aggregate_r1, score_trial_r1


def main() -> None:
    r1_gate = json.loads((ROOT / "results" / "r1_gate_receipt.json").read_text(encoding="utf-8"))
    if r1_gate.get("status") != "PASS":
        print(f"ERROR: Track A gate status is {r1_gate.get('status')}. Track B1 HELD.", file=sys.stderr)
        sys.exit(2)

    # Track cumulative Commission 02 CPU against 1.5h target (including Track A + cancelled task-160 + task-172 bench)
    r1_rl = json.loads((ROOT / "results" / "r1_resource_ledger.json").read_text(encoding="utf-8"))
    prior_b1_prep_cpu_s = 500.0 + 428.0  # task-160 aborted (~500s) + task-172 benchmark (428s)
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=1.5, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(
        cpu_seconds=float(r1_rl.get("total_cpu_s", 0.0)) + prior_b1_prep_cpu_s,
        wall_seconds=float(r1_rl.get("total_wall_s", 0.0)) + 510.0 + 428.0,
    )
    ledger.check_guards("b1_launch")

    DELTA = 0.01
    MIN_EXCESS_M = 0.11
    N_CAL = 4096
    LOOK_SCHEDULE = (128, 256, 512, 1024, 3072)
    COORD_LOOKS = (128, 256, 512, 1024, 2048, 4096)

    def m_gf2(dim: int, nt: Optional[int] = None):
        return ("R0", "R0_PASSIVE", nt, lambda w, sp, tid: run_r0_gf2_passive(w, n_samples=dim + 48))

    def m_sparse_reg(n_s: int, nt: Optional[int] = None):
        return ("R0", "R0_PASSIVE", nt, lambda w, sp, tid: run_r0_passive_sparse_reg(w, n_samples=n_s, delta=DELTA))

    def m_rand_search(n_s: int, order: int, nt: Optional[int] = None):
        return (
            "R0",
            "R0_PASSIVE",
            nt,
            lambda w, sp, tid: run_r0_uniform_random_search(
                w, n_samples=n_s, n_candidates=2048, order=order, delta=DELTA, seed=60000 + tid
            ),
        )

    def m_coord(nt: Optional[int] = None):
        return (
            "R3",
            "R3_IND_NOISE",
            nt,
            lambda w, sp, tid: run_r3_coord_adaptive_r1(
                w, look_schedule=COORD_LOOKS, n_cal=N_CAL, delta=DELTA, min_excess_m=MIN_EXCESS_M
            ),
        )

    def m_scintilla(max_visits: int, switching: str = "cost_aware", nt: Optional[int] = None):
        return (
            "R3",
            "R3_IND_NOISE",
            nt,
            lambda w, sp, tid: run_r3_scintilla_r1(
                w,
                delta=DELTA,
                min_excess_m=MIN_EXCESS_M,
                look_schedule=LOOK_SCHEDULE,
                n_cal=N_CAL,
                max_node_visits=max_visits,
                mask_mode="randomized",
                switching_policy=switching,
                scout_seed=850000 + tid * 37 + sp.dim,
            ),
        )

    def m_oracle(nt: Optional[int] = None):
        return (
            "R3",
            "CEILING_ONLY",
            nt,
            lambda w, sp, tid: run_r3_oracle_support_ceiling(w, sp.support, stage2_samples=256, delta=DELTA),
        )

    schedule: List[Tuple[str, int, str, int, float, int, List[Any]]] = [
        ("d1024_parity_k4_eta000", 1024, "parity", 4, 0.0, 10, [
            m_gf2(1024), m_coord(nt=5), m_scintilla(256), m_oracle(),
        ]),
        ("d1024_parity_k4_eta015", 1024, "parity", 4, 0.15, 10, [
            m_gf2(1024), m_sparse_reg(2048), m_rand_search(2048, 4), m_coord(nt=5), m_scintilla(256), m_oracle(),
        ]),
        ("d1024_parity_k8_eta015", 1024, "parity", 8, 0.15, 10, [
            m_scintilla(256),
        ]),
        ("d1024_dense_k614_eta015", 1024, "parity", 614, 0.15, 3, [
            m_coord(nt=3), m_scintilla(256, "cost_aware"), m_scintilla(256, "abstain"),
        ]),
        # Frozen 300-trial pure-noise confirmation population at d=1024
        ("d1024_null_pure_noise_300confirm", 1024, "pure_noise", 0, 0.0, 300, [
            m_scintilla(256, "cost_aware"),
        ]),
        ("d4096_parity_k4_eta000", 4096, "parity", 4, 0.0, 5, [
            m_gf2(4096), m_coord(nt=1), m_scintilla(384),
        ]),
        ("d4096_parity_k4_eta015", 4096, "parity", 4, 0.15, 5, [
            m_gf2(4096), m_coord(nt=2), m_scintilla(384), m_oracle(),
        ]),
        ("d4096_parity_k16_eta015", 4096, "parity", 16, 0.15, 5, [
            m_scintilla(384),
        ]),
    ]

    results_dir = ROOT / "results"
    ckpt_dir = ROOT / "checkpoints"
    jsonl_path = results_dir / "b1_c01_01b_trials.jsonl"
    ckpt_path = ckpt_dir / "b1_c01_01b_state.json"

    all_rows: List[Dict[str, Any]] = []
    completed: List[str] = []
    incomplete: List[str] = []
    aborted_reason: Optional[str] = None

    with jsonl_path.open("w", encoding="utf-8") as fout:
        for idx, (cond_id, dim, wtype, k, eta, default_trials, methods) in enumerate(schedule):
            try:
                ledger.check_guards(f"before_{cond_id}")
            except ResourceGuardError as exc:
                aborted_reason = str(exc)
                incomplete.extend(item[0] for item in schedule[idx:])
                print(f"[GUARD PAUSE] {aborted_reason}", flush=True)
                break

            t_c = time.perf_counter()
            cond_rows: List[Dict[str, Any]] = []
            # At d >= 1024, random collisions occur with prob <= 2^-1024; skip 200k Python blake2b hashes
            track_hashes = dim < 1024
            for tid in range(default_trials):
                spec = make_world_spec(cond_id, tid, dim, wtype, k, eta, "independent_symmetric", base_seed=1700000)
                eval_seed = 19000000 + idx * 10000 + tid
                for m_idx, (regime, noise_tag, nt_override, m_fn) in enumerate(methods):
                    max_t = nt_override if nt_override is not None else default_trials
                    if tid >= max_t:
                        continue
                    q_seed = 13000000 + idx * 100000 + tid * 100 + m_idx
                    world = BlindWorldInterface(
                        spec=spec,
                        regime=regime,
                        noise_tag=noise_tag,
                        query_seed=q_seed,
                        track_seen_hashes=track_hashes,
                    )
                    res = m_fn(world, spec, tid)
                    row = score_trial_r1(spec, res, world, eval_seed, declared_floor_m=MIN_EXCESS_M)
                    row["condition_id"] = cond_id
                    row["tier"] = "b1_scaling"
                    row["trial_idx"] = tid
                    cond_rows.append(row)
                    all_rows.append(row)
                    fout.write(json.dumps(row) + "\n")

            fout.flush()
            completed.append(cond_id)
            snap = ledger.snapshot(f"after_{cond_id}")
            print(
                f"[{idx+1}/{len(schedule)}] {cond_id:34s} | rows={len(cond_rows):3d} | "
                f"dt={time.perf_counter()-t_c:5.2f}s | comm02_cpu={snap['elapsed_cpu_s']:6.2f}s | "
                f"rss={snap['process_rss_gib']:.3f}GiB | host_free={snap['host_avail_ram_gib']:.2f}GiB",
                flush=True,
            )
            ckpt_path.write_text(
                json.dumps(
                    {
                        "campaign": "LG-C01",
                        "track": "Track-B1",
                        "attempt": "a003",
                        "completed": completed,
                        "incomplete": incomplete,
                        "total_records": len(all_rows),
                        "last_snapshot": snap,
                    },
                    indent=2,
                ),
                encoding="utf-8",
            )

    summary_table = aggregate_r1(all_rows)

    r1_sum = json.loads((results_dir / "r1_c01_01a_summary.json").read_text(encoding="utf-8"))
    crossover: List[Dict[str, Any]] = []
    for d_val, cond_name, src in [
        (64, "d64_parity_k4_eta015", r1_sum),
        (256, "d256_parity_k4_eta015", r1_sum),
        (1024, "d1024_parity_k4_eta015", {"conditions": summary_table}),
        (4096, "d4096_parity_k4_eta015", {"conditions": summary_table}),
    ]:
        c_dict = src["conditions"].get(cond_name, {})
        coord_m = c_dict.get("R3_COORD_ADAPTIVE_R1 [R3_IND_NOISE]", {})
        scint_m = (
            c_dict.get("R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]")
            or c_dict.get("R3_SCINTILLA_R1_RAND_SMALL [R3_IND_NOISE]")
            or {}
        )
        c_calls = coord_m.get("median_oracle_calls")
        s_calls = scint_m.get("median_oracle_calls")
        c_cpu = coord_m.get("mean_cpu_ms")
        s_cpu = scint_m.get("mean_cpu_ms")
        crossover.append(
            {
                "dim": d_val,
                "coord_med_calls": c_calls,
                "scintilla_med_calls": s_calls,
                "call_ratio_coord_over_scintilla": round(c_calls / s_calls, 3) if (c_calls and s_calls) else None,
                "coord_mean_cpu_ms": c_cpu,
                "scintilla_mean_cpu_ms": s_cpu,
                "cpu_ratio_coord_over_scintilla": round(c_cpu / s_cpu, 3) if (c_cpu and s_cpu) else None,
                "coord_exact_support": f"{coord_m.get('exact_support_count')}/{coord_m.get('n_trials')}",
                "scintilla_exact_support": f"{scint_m.get('exact_support_count')}/{scint_m.get('n_trials')}",
            }
        )

    null_300 = summary_table.get("d1024_null_pure_noise_300confirm", {}).get(
        "R3_SCINTILLA_R1_COST_AWARE [R3_IND_NOISE]", {}
    )
    confirm_300_summary = {
        "dim": 1024,
        "n_trials": null_300.get("n_trials"),
        "fwer_false_world_count": null_300.get("fwer_false_world_count"),
        "accepted_law_count": null_300.get("accepted_law_count"),
        "total_false_positive_coords": null_300.get("total_false_positive_coords"),
        "exact_onesided_95_ucb": null_300.get("fwer_zero_fail_ucb95"),
        "below_1pct_bound": (
            null_300.get("fwer_zero_fail_ucb95") is not None
            and null_300["fwer_zero_fail_ucb95"] < 0.01
        ),
    }

    ledger_dict = ledger.to_dict()
    b1_payload = {
        "campaign": "LG-C01",
        "commission": "Commission-02",
        "track": "Track-B1",
        "camp": "C01-01b",
        "attempt": "a003",
        "status": "COMPLETED" if not incomplete else "PARTIAL_RESOURCE_GUARD",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "prior_aborted_run_note": "Includes 500s CPU from cancelled task-160 (blake2b hash bottleneck) and 428s CPU from task-172 benchmark.",
        "completed_conditions": completed,
        "incomplete_conditions": incomplete,
        "aborted_reason": aborted_reason,
        "total_trial_records": len(all_rows),
        "empirical_crossover_k4_eta015": crossover,
        "null_300_confirmation": confirm_300_summary,
        "conditions": summary_table,
        "resource_ledger": ledger_dict,
    }
    (results_dir / "b1_c01_01b_summary.json").write_text(json.dumps(b1_payload, indent=2), encoding="utf-8")
    (results_dir / "b1_resource_ledger.json").write_text(json.dumps(ledger_dict, indent=2), encoding="utf-8")

    print("\n--- Empirical Crossover (k=4, eta=0.15) ---")
    for row in crossover:
        print(" ", row)
    print("\n--- 300-Trial Pure-Noise Confirmation (d=1024) ---")
    print(" ", confirm_300_summary)


if __name__ == "__main__":
    main()
