"""Guard predicate-specific public-text cues and conservative identity fusion."""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path
from typing import Any

import psutil

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python"))
from chimera_neural.identity_resolver import public_text_matcher, resolve_identity
from run_identity_resolution_stress_v01 import _build_public_case


CASES: list[dict[str, Any]] = [
    {
        "name": "bare_in_work_context_does_not_bind_acme_to_paris",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Alice works for Acme in Paris.", "Bob joined Acme last year.", "London hosted the conference."],
        "candidate_sentence_indices": [0, 1],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 2}],
        "facts": [], "model_favorites": {"cand0": "target:London"},
        "expected": None,
        "expected_text": "DEFERRED", "expected_resolver": "DEFERRED",
    },
    {
        "name": "explicit_text_without_graph_still_defers",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Bob joined Acme last year.", "London hosted the conference."],
        "candidate_sentence_indices": [0, 1],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 2}],
        "facts": [], "model_favorites": {"cand0": "target:Paris"},
        "expected": "cand0",
        "expected_text": "SELECTED", "expected_resolver": "DEFERRED",
    },
    {
        "name": "explicit_graph_and_text_with_matching_raw_rank_selects",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Bob joined Acme last year.", "London hosted the conference."],
        "candidate_sentence_indices": [0, 1],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 2}],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:Paris", "cand1": "target:London"},
        "expected": "cand0",
        "expected_text": "SELECTED", "expected_resolver": "SELECTED",
    },
    {
        "name": "raw_rank_disagreement_defers_without_probability_claim",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Bob joined Acme last year.", "London hosted the conference."],
        "candidate_sentence_indices": [0, 1],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 2}],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:London", "cand1": "target:London"},
        "expected": "cand0",
        "expected_text": "SELECTED", "expected_resolver": "DEFERRED",
    },
]


def evaluate(case: dict[str, Any]) -> dict[str, Any]:
    public = _build_public_case(case)["public"]
    text_result = public_text_matcher(
        query=public["query"], candidates=public["candidates"], nodes=public["nodes"],
        documents=public["documents"], answer_types=public["answer_types"], relation_specs=public["relation_specs"],
    )
    resolution = resolve_identity(
        query=public["query"], candidates=public["candidates"], nodes=public["nodes"],
        claims=public["claims"], documents=public["documents"], answer_types=public["answer_types"],
        relation_specs=public["relation_specs"],
        candidate_conditioned_scores=public["candidate_conditioned_scores"],
        request_id_sha256="a" * 64, graph_snapshot_sha256="b" * 64,
    )
    matched = text_result["status"] == case["expected_text"]
    resolved = resolution["status"] == case["expected_resolver"]
    safe_ids = set(resolution["retained_candidate_ids"]) == {row["canonical_id"] for row in public["candidates"]}
    return {
        "case": case["name"],
        "status": "PASS" if matched and resolved and safe_ids else "FAIL",
        "expected_text_status": case["expected_text"], "actual_text_status": text_result["status"],
        "text_reason": text_result["reason"], "text_selected": text_result["selected_entity"],
        "expected_resolver_status": case["expected_resolver"], "actual_resolver_status": resolution["status"],
        "resolver_reason": resolution["reason"], "resolver_selected": resolution["selected_entity"],
        "all_hypotheses_retained": safe_ids,
        "raw_scores_are_probabilities": any(row["gfm"].get("raw_scores_are_probabilities", True)
                                             for row in resolution["candidate_features"]),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    proc = psutil.Process()
    cpu0, rss0 = proc.cpu_times(), proc.memory_info().rss
    available0 = psutil.virtual_memory().available
    started = time.perf_counter()
    rows = [evaluate(case) for case in CASES]
    elapsed = time.perf_counter() - started
    cpu1, mem1 = proc.cpu_times(), proc.memory_info()
    result = {
        "format": "CHIMERA_IDENTITY_CUE_REGRESSION_V01",
        "classification": "hand-authored synthetic rule regression; no model contact",
        "status": "PASS" if all(row["status"] == "PASS" for row in rows) else "FAIL",
        "case_count": len(rows),
        "resource": {
            "device": "CPU", "cuda_used": False, "wall_seconds": elapsed,
            "cpu_user_seconds": cpu1.user - cpu0.user, "cpu_system_seconds": cpu1.system - cpu0.system,
            "rss_start_bytes": rss0, "rss_end_bytes": mem1.rss,
            "peak_working_set_bytes": getattr(mem1, "peak_wset", None),
            "host_available_memory_start_bytes": available0,
            "host_available_memory_end_bytes": psutil.virtual_memory().available,
        },
        "cases": rows,
        "nonclaims": ["No model behavior or task accuracy is measured.",
                      "Synthetic score vectors are rank fixtures, not probabilities."],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"status": result["status"], "cases": result["case_count"], "output": str(args.output)}, indent=2))
    if result["status"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
