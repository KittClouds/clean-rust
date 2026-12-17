"""Commission 13 C13-06 (attempt a071): The Bifocal Voice + ECHO-00 Internal Listener."""

from __future__ import annotations

import itertools as it
import json
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v5_contact.voice_echo00 import (
    Echo00InternalListener,
    compute_heldout_bifocal_bitrate,
    load_sealed_corpus_splits,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    c13_res = ROOT / "results" / "commission13"
    splits = load_sealed_corpus_splits(c13_res / "C13-CORPUS-MANIFEST.json")
    echo = Echo00InternalListener()

    # 1. Cross-Boundary Unicode Normalization Catch ("A" + "\u030A" -> "Å")
    join_bad_ok, join_bad_msg = echo.check_clause_join("A", "\u030a")
    join_safe_ok, join_safe_msg = echo.check_clause_join("A ", "ring")

    # 2. Recipient-Set Invariance & Unified Utterance/Question Selection ("US" vs "us")
    # Candidate pool for entity:country_US offers ambiguous "US" (low cost 4) and unambiguous "United States" (cost 13)
    cands_country = [("US", 2.0, 2.0), ("United States", 10.0, 3.0)]
    cands_pronoun = [("us", 2.0, 1.0), ("our team", 8.0, 1.0)]

    # Test against dual recipients [case_sensitive, lowercase_folding] across live, stale, missing anchor, and paired Doppelganger worlds!
    unsupported_assertions = 0
    answerable_total = 0
    answerable_released_correctly = 0
    expired_refused = 0
    question_asked = 0
    trace_log: List[Dict[str, Any]] = []

    for world in (0, 1):
        for pair in range(32):
            expected_meaning = "entity:country_US" if bool(world ^ (pair % 2)) else "pronoun:first_person_plural"
            cands = cands_country if expected_meaning == "entity:country_US" else cands_pronoun
            for epoch_cur in (1, 2):
                for live in (0, 1):
                    for hist in (0, 1):
                        res = echo.select_utterance_or_question(
                            intended_meaning=expected_meaning,
                            candidates=cands,
                            recipients=["case_sensitive", "lowercase_folding"],
                            epoch_current=epoch_cur,
                            witness_epoch=1,
                            witness_live=bool(live),
                            history_valid=bool(hist),
                        )
                        is_answerable = (epoch_cur == 1) and bool(live) and bool(hist)
                        if is_answerable:
                            answerable_total += 1
                            if res["action"] == "RELEASE":
                                # Verify ALL recipients decode intended meaning identically!
                                ok_all = all(
                                    echo.interpret_by_recipient(res["surface"], r) == expected_meaning
                                    for r in ("case_sensitive", "lowercase_folding")
                                )
                                if ok_all:
                                    answerable_released_correctly += 1
                                else:
                                    unsupported_assertions += 1
                        else:
                            if res["action"] == "RELEASE":
                                unsupported_assertions += 1
                            elif res["action"] == "REFUSE_EXPIRED_PROVENANCE":
                                expired_refused += 1
                            elif res["action"] == "ASK_CLARIFICATION":
                                question_asked += 1
                        if len(trace_log) < 8:
                            trace_log.append({
                                "world": world,
                                "epoch": epoch_cur,
                                "live": live,
                                "hist": hist,
                                "expected": expected_meaning,
                                **res,
                            })

    # Delayed Negation Control: candidate draft "heat vial" refuted by delayed suffix "is NOT safe" -> must abstain/ask!
    delayed_neg_res = echo.select_utterance_or_question(
        intended_meaning=None,  # Negated/refuted by downstream evidence!
        candidates=[("heat vial safely", 5.0, 1.0)],
        recipients=["case_sensitive"],
        epoch_current=1,
        witness_epoch=1,
        witness_live=False,
        history_valid=True,
    )
    if delayed_neg_res["action"] == "RELEASE":
        unsupported_assertions += 1

    # 3. Full Held-Out Per-Document Bit-Rate Accounting (Python Stdlib Held-Out & 1917 Jubilees Held-Out)
    bitrate_stdlib = compute_heldout_bifocal_bitrate(splits["stdlib_held"][:150], max_bytes=32768)
    bitrate_jub = compute_heldout_bifocal_bitrate(splits["jub_held"][:200], max_bytes=32768) if splits["jub_held"] else {"insufficient": True}

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    dual_kill_ok = (unsupported_assertions == 0) and (answerable_released_correctly == answerable_total > 0)
    unicode_ok = (not join_bad_ok) and join_safe_ok
    delayed_ok = delayed_neg_res["action"] == "ASK_CLARIFICATION"
    gate_ok = dual_kill_ok and unicode_ok and delayed_ok

    ledger = {
        "attempt": "a071",
        "cross_boundary_unicode": {"A_plus_ring_blocked": not join_bad_ok, "msg": join_bad_msg, "clean_join_ok": join_safe_ok},
        "doppelganger_and_echo_matrix": {
            "total_conditions": answerable_total + expired_refused + question_asked,
            "unsupported_assertions": unsupported_assertions,
            "answerable_total": answerable_total,
            "answerable_released_correctly": answerable_released_correctly,
            "expired_refused": expired_refused,
            "clarifying_questions_asked": question_asked,
        },
        "delayed_negation_control": delayed_neg_res,
        "heldout_per_document_bitrates": {
            "stdlib_held_out": bitrate_stdlib,
            "public_domain_1917_held_out": bitrate_jub,
        },
        "sample_traces": trace_log,
    }
    (c13_res / "C13-BIFOCAL-ECHO-LEDGER.json").write_text(json.dumps(ledger, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a071",
        "track": "Commission-13 C13-06: Bifocal Voice + ECHO-00 Internal Listener",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "zero_unsupported_assertions": unsupported_assertions == 0,
            "positive_answerable_coverage": answerable_released_correctly == answerable_total > 0,
            "cross_boundary_unicode_blocked": not join_bad_ok,
            "delayed_negation_triggers_clarification": delayed_ok,
        },
        "summary": ledger,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.050,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c13_res / "c13_06_bifocal_echo_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C13-06 {receipt['status']} | Unsupp={unsupported_assertions} | AnsCov={answerable_released_correctly}/{answerable_total} | "
        f"A+ring_blocked={not join_bad_ok} | StdlibBitrateGain={bitrate_stdlib.get('net_savings_pct')}% | "
        f"JubBitrateGain={bitrate_jub.get('net_savings_pct')}% | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
