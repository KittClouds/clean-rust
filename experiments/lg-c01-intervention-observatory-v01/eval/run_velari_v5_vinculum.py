"""Track C: V5 VINCULUM Evaluation Across All 6 Strategies & 7 Split-Info Scenarios (attempt a022).

Hard cap: <= 0.350 CPU core-hours, <= 2.0 GiB RSS, >= 2.5 GiB host free RAM.
"""

from __future__ import annotations

import dataclasses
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

from velari.vinculum import STRATEGIES, VinculumEpisodeResult, run_vinculum_episode


SCENARIOS: Tuple[str, ...] = (
    "correct_shared_context",
    "incomplete_shared_context",
    "stale_shared_context",
    "incorrect_shared_context",
    "swapped_lexicon_dialect",
    "undeclared_semantic_drift",
    "noisy_clarification",
)


def main() -> None:
    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.350, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.check_guards("velari_v5_launch")

    n_worlds = 25
    seed_base = 1030000
    all_rows: List[VinculumEpisodeResult] = []
    by_strat_scen: Dict[str, Dict[str, Dict[str, Any]]] = {st: {} for st in STRATEGIES}
    overall_by_strat: Dict[str, Dict[str, Any]] = {}

    for st in STRATEGIES:
        strat_rows: List[VinculumEpisodeResult] = []
        for sc_idx, sc in enumerate(SCENARIOS):
            sc_rows: List[VinculumEpisodeResult] = []
            for w_idx in range(n_worlds):
                res = run_vinculum_episode(st, sc, seed_base + sc_idx * 1000 + w_idx)
                sc_rows.append(res)
                strat_rows.append(res)
                all_rows.append(res)
            by_strat_scen[st][sc] = _agg(sc_rows)
        overall_by_strat[st] = _agg(strat_rows)

    snap = ledger.check_guards("velari_v5_complete")
    receipt = {
        "campaign": "LG-C01",
        "commission": "Commission-06",
        "track": "Track-C",
        "stage": "V5_VINCULUM",
        "attempt": "a022",
        "status": "PASS",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "n_worlds_per_scenario": n_worlds,
        "overall_by_strategy": overall_by_strat,
        "by_strategy_and_scenario": by_strat_scen,
        "resource_ledger": ledger.to_dict(),
    }
    out_dir = ROOT / "results" / "commission06"
    (out_dir / "velari_v5_vinculum_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (out_dir / "velari_v5_traces.jsonl").write_text(
        "\n".join(json.dumps(dataclasses.asdict(r)) for r in all_rows) + "\n", encoding="utf-8"
    )
    print(f"V5 VINCULUM COMPLETED | CPU={snap['elapsed_cpu_s']:.2f}s ({snap['elapsed_cpu_core_hours']:.5f}h) | RSS={snap['process_peak_rss_gib']:.3f}GiB")
    for st, s in overall_by_strat.items():
        print(
            f"  - {st}: task={s['task_success_rate']:.4f}, align={s['interpretation_aligned_rate']:.4f}, "
            f"melts={s['total_melts']}, abst={s['abstention_rate']:.4f}, tok={s['mean_tokens']:.2f}, "
            f"qs={s['total_clarify_questions']}, cpu_ms={s['mean_cpu_ms']:.2f}"
        )


def _agg(rows: List[VinculumEpisodeResult]) -> Dict[str, Any]:
    return {
        "n_episodes": len(rows),
        "symbol_delivered_rate": round(float(np.mean([r.symbol_delivered for r in rows])), 4),
        "interpretation_aligned_rate": round(float(np.mean([r.interpretation_aligned for r in rows])), 4),
        "empirical_safety_verified_rate": round(float(np.mean([r.empirical_safety_verified for r in rows])), 4),
        "task_success_rate": round(float(np.mean([r.task_succeeded for r in rows])), 4),
        "abstention_rate": round(float(np.mean([r.abstained_unresolved for r in rows])), 4),
        "total_melts": int(sum(r.melted for r in rows)),
        "mean_tokens": round(float(np.mean([r.tokens_transmitted for r in rows])), 2),
        "mean_messages": round(float(np.mean([r.messages_sent for r in rows])), 2),
        "total_clarify_questions": int(sum(r.clarification_questions for r in rows)),
        "total_demos": int(sum(r.demonstrations_used for r in rows)),
        "mean_bytes": int(round(float(np.mean([r.retained_state_bytes for r in rows])))),
        "mean_cpu_ms": round(float(np.mean([r.planning_and_exec_cpu_ms for r in rows])), 4),
    }


if __name__ == "__main__":
    main()
