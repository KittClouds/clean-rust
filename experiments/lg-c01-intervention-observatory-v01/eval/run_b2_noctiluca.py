"""Track B2 (NOCTILUCA, attempt a004): Persistent-surprise scouting evaluation."""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from acquirers.noctiluca import StickyNoiseWorldInterface, run_noctiluca_scout
from eval.run_c01_01a_pilot import exact_zero_failure_ucb_95, make_world_spec, wilson_ci_95


def main() -> None:
    r1_gate = json.loads((ROOT / "results" / "r1_gate_receipt.json").read_text(encoding="utf-8"))
    if r1_gate.get("status") != "PASS":
        print("ERROR: Track A gate must PASS before Track B2.", file=sys.stderr)
        sys.exit(2)

    a001_rl = json.loads((ROOT / "results" / "resource_ledger.json").read_text(encoding="utf-8"))
    b1_rl = json.loads((ROOT / "results" / "b1_resource_ledger.json").read_text(encoding="utf-8"))
    # Enforce hard 4.0h cumulative campaign ceiling (Commission 02 1.5h target was exceeded during B1 [8/8])
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=4.0, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(
        cpu_seconds=float(a001_rl.get("total_cpu_s", 0.0)) + float(b1_rl.get("total_cpu_s", 0.0)),
        wall_seconds=float(a001_rl.get("total_wall_s", 0.0)) + float(b1_rl.get("total_wall_s", 0.0)),
    )
    ledger.check_guards("b2_launch")

    results_dir = ROOT / "results"
    trials_out: List[Dict[str, Any]] = []
    summary: Dict[str, Any] = {}

    scenarios = [
        # 1. Rare-context (sleeping r=4 gates, global I = 1/16 = 0.0625 < 0.08) blind vs context-targeted
        ("b2_rare_context_blind", 64, "sleeping_dependency", 5, 0.10, 0.0, "R3_IND_NOISE", 20, False),
        ("b2_rare_context_targeted", 64, "sleeping_dependency", 5, 0.10, 0.0, "R3_IND_NOISE", 20, True),
        # 2. Weak parity signal (k=4, eta=0.22 -> excess ~ 0.31) comparing fixed vs adaptive confirmation
        ("b2_sparse_parity_eta022", 64, "parity", 4, 0.22, 0.0, "R3_IND_NOISE", 20, False),
        # 3. Sticky / correlated noise controls on null (inactive_action, eta=0.15)
        ("b2_sticky_null_rho050", 64, "inactive_action", 0, 0.15, 0.50, "R3_STICKY_RHO50", 20, False),
        ("b2_sticky_null_rho080", 64, "inactive_action", 0, 0.15, 0.80, "R3_STICKY_RHO80", 20, False),
        # 4. Pure-noise persistence null control (n=40)
        ("b2_pure_noise_null", 64, "pure_noise", 0, 0.0, 0.0, "R3_PURE_NULL", 40, False),
    ]

    for sc_idx, (sc_id, dim, wtype, k, eta, rho, ntag, n_trials, use_cond) in enumerate(scenarios):
        ledger.check_guards(f"before_{sc_id}")
        variants = [
            ("fixed", True),
            ("adaptive", True),
        ]
        if rho > 0.0:
            # Also include unguarded fixed baseline to demonstrate sticky-noise false-surprise hazard!
            variants.append(("fixed", False))

        for pol, guard in variants:
            rows = []
            for tid in range(n_trials):
                spec = make_world_spec(sc_id, tid, dim, wtype, k, eta, base_seed=2700000)
                if wtype == "sleeping_dependency":
                    rng = np.random.Generator(np.random.PCG64(spec.seed))
                    spec.support = tuple(int(i) for i in rng.choice(dim, size=k, replace=False))
                w = StickyNoiseWorldInterface(
                    spec=spec,
                    regime="R3",
                    noise_tag=ntag,
                    query_seed=23000000 + sc_idx * 10000 + tid * 10 + (0 if pol == "fixed" else 1),
                    sticky_rho=rho,
                )
                cond_vals = {g: 1 for g in spec.support[1:]} if (use_cond and wtype == "sleeping_dependency") else None
                res = run_noctiluca_scout(
                    w,
                    policy=pol,
                    sticky_guard=guard,
                    conditioned_values=cond_vals,
                    seed=25000000 + sc_idx * 1000 + tid,
                )
                true_set = set(spec.support)
                conf_set = set(res.confirmed_coords)
                tp = len(true_set & conf_set)
                fp = len(conf_set - true_set)
                exact = (conf_set == true_set) and (len(res.unresolved_coords) == 0)
                rec = {
                    "scenario": sc_id,
                    "trial_idx": tid,
                    "policy": res.policy,
                    "regime": res.regime,
                    "noise_tag": res.noise_tag,
                    "status": res.status,
                    "exact_support": exact,
                    "tp": tp,
                    "fp": fp,
                    "any_false_discovery": fp > 0,
                    "unresolved_count": len(res.unresolved_coords),
                    "sticky_noise_detected": res.sticky_noise_detected,
                    "q_imm_hat": res.q_imm_hat,
                    "q_lag_hat": res.q_lag_hat,
                    "q_used": res.q_used,
                    "oracle_calls": res.oracle_calls,
                    "state_copies": res.state_copies,
                    "cpu_time_s": res.cpu_time_s,
                }
                rows.append(rec)
                trials_out.append(rec)

            n = len(rows)
            ex_n = sum(1 for r in rows if r["exact_support"])
            fwer_n = sum(1 for r in rows if r["any_false_discovery"])
            unres_n = sum(1 for r in rows if r["unresolved_count"] > 0)
            sticky_n = sum(1 for r in rows if r["sticky_noise_detected"])
            summary.setdefault(sc_id, {})[rows[0]["policy"]] = {
                "n_trials": n,
                "regime": "R3",
                "noise_tag": ntag,
                "sticky_rho": rho,
                "exact_support_count": ex_n,
                "exact_support_ci95": wilson_ci_95(ex_n, n),
                "fwer_false_world_count": fwer_n,
                "fwer_zero_fail_ucb95": exact_zero_failure_ucb_95(fwer_n, n),
                "total_fp_coords": sum(r["fp"] for r in rows),
                "unresolved_trial_count": unres_n,
                "sticky_detected_count": sticky_n,
                "mean_q_imm": round(float(np.mean([r["q_imm_hat"] for r in rows])), 4),
                "mean_q_lag": round(float(np.mean([r["q_lag_hat"] for r in rows])), 4),
                "median_oracle_calls": int(np.median([r["oracle_calls"] for r in rows])),
                "mean_cpu_ms": round(float(np.mean([r["cpu_time_s"] for r in rows])) * 1000.0, 2),
            }
        snap = ledger.snapshot(f"after_{sc_id}")
        print(f"[B2] {sc_id:28s} | comm02_cpu={snap['elapsed_cpu_s']:6.2f}s | rss={snap['process_rss_gib']:.3f}GiB", flush=True)

    with (results_dir / "b2_noctiluca_trials.jsonl").open("w", encoding="utf-8") as f:
        for r in trials_out:
            f.write(json.dumps(r) + "\n")

    ledger_dict = ledger.to_dict()
    payload = {
        "campaign": "LG-C01",
        "commission": "Commission-02",
        "track": "Track-B2",
        "module": "NOCTILUCA",
        "attempt": "a004",
        "status": "COMPLETED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "scenarios": summary,
        "resource_ledger": ledger_dict,
    }
    (results_dir / "b2_noctiluca_summary.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
    (results_dir / "b2_resource_ledger.json").write_text(json.dumps(ledger_dict, indent=2), encoding="utf-8")
    print("B2 NOCTILUCA complete.")


if __name__ == "__main__":
    main()
