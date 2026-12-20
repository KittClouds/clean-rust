"""Run paired synthetic public-text and graph-conditioned identity cases."""

from __future__ import annotations

import argparse
import json
import time
from pathlib import Path
from typing import Any

import psutil
import sys
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "python"))

from chimera_neural.identity_resolver import public_text_matcher, resolve_identity


RELATIONS = [
    {"name": "located_in", "head": ["organization"], "tail": ["location"]},
    {"name": "works_for", "head": ["person"], "tail": ["organization"]},
]


CASES: list[dict[str, Any]] = [
    {
        "name": "base_same_name_pair",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:Paris"}, "expected": "cand0", "must_select": True,
    },
    {
        "name": "context_swap_changes_winner",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme employs Bob.", "Acme is located in Paris."],
        "targets": [{"name": "Bob", "type": "person", "sentence": 0},
                    {"name": "Paris", "type": "location", "sentence": 1}],
        "facts": [("cand1", "located_in", "target:Paris")],
        "model_favorites": {"cand1": "target:Paris"}, "expected": "cand1", "must_select": True,
    },
    {
        "name": "relation_reversal_defers",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Paris contains Acme.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("target:Paris", "located_in", "cand0")],
        "model_favorites": {"cand0": "target:Paris"}, "expected": None,
    },
    {
        "name": "two_supported_candidates_defer",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme is located in London."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Paris"), ("cand1", "located_in", "target:London")],
        "model_favorites": {"cand0": "target:Paris", "cand1": "target:London"}, "expected": None,
    },
    {
        "name": "contradictory_targets_defer",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris and London.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Paris"), ("cand0", "located_in", "target:London")],
        "model_favorites": {"cand0": "target:Paris"}, "expected": None,
    },
    {
        "name": "irrelevant_distractor_connectivity",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme works with Bob and Eve.", "Acme is located in Oslo."],
        "targets": [{"name": "Bob", "type": "person", "sentence": 0},
                    {"name": "Eve", "type": "person", "sentence": 0},
                    {"name": "Oslo", "type": "location", "sentence": 1}],
        "facts": [("cand0", "works_for", "target:Bob"), ("cand0", "works_for", "target:Eve"),
                  ("cand1", "located_in", "target:Oslo")],
        "model_favorites": {"cand1": "target:Oslo"}, "expected": "cand1", "must_select": True,
    },
    {
        "name": "novel_entity_strings",
        "query": "Which city is Qorvex located in?",
        "candidate_name": "Qorvex", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Qorvex is located in Nairobi.", "Qorvex sponsored Ada."],
        "targets": [{"name": "Nairobi", "type": "location", "sentence": 0},
                    {"name": "Ada", "type": "person", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Nairobi")],
        "model_favorites": {"cand0": "target:Nairobi"}, "expected": "cand0", "must_select": True,
    },
    {
        "name": "gfm_only_cannot_resolve",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme employs Bob.", "Acme sponsors Eve.", "Oslo and Paris are cities."],
        "targets": [{"name": "Oslo", "type": "location", "sentence": 2},
                    {"name": "Paris", "type": "location", "sentence": 2}],
        "facts": [], "model_favorites": {"cand0": "target:Oslo"}, "expected": None,
    },
    {
        "name": "answer_type_mismatch",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Bob.", "Acme employs Eve."],
        "targets": [{"name": "Bob", "type": "person", "sentence": 0},
                    {"name": "Eve", "type": "person", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Bob")],
        "model_favorites": {}, "expected": None,
    },
    {
        "name": "text_graph_target_conflict",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme is located in London."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "London", "type": "location", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:London")],
        "model_favorites": {"cand0": "target:London"}, "expected": None,
    },
    {
        "name": "reverse_query_orientation_supported",
        "query": "Which person works for Acme?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["person"],
        "sentences": ["Alice works for Acme.", "Bob joined Acme."],
        "targets": [{"name": "Alice", "type": "person", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("target:Alice", "works_for", "cand0")],
        "model_favorites": {"cand0": "target:Alice"}, "expected": "cand0", "must_select": True,
    },
    {
        "name": "cross_sentence_graph_bridge",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme won a contract.", "The registered office city was Oslo.", "Acme sponsors Bob."],
        "candidate_sentence_indices": [0, 2],
        "targets": [{"name": "Oslo", "type": "location", "sentence": 1},
                    {"name": "Bob", "type": "person", "sentence": 2}],
        "facts": [("cand0", "located_in", "target:Oslo")],
        "model_favorites": {"cand0": "target:Oslo"}, "expected": "cand0", "must_select": True,
    },
    {
        "name": "gfm_disagreement_defers",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme employs Bob.", "London is a city."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1},
                    {"name": "London", "type": "location", "sentence": 2}],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:London"}, "expected": "cand0", "must_select": False,
    },
    {
        "name": "text_only_support_defers_in_fusion",
        "query": "Which city is Acme located in?",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [], "model_favorites": {"cand0": "target:Paris"}, "expected": "cand0", "must_select": False,
    },
    {
        "name": "query_without_relation_intent_defers",
        "query": "Tell me about Acme.",
        "candidate_name": "Acme", "candidate_type": "organization", "answer_types": ["location"],
        "sentences": ["Acme is located in Paris.", "Acme employs Bob."],
        "targets": [{"name": "Paris", "type": "location", "sentence": 0},
                    {"name": "Bob", "type": "person", "sentence": 1}],
        "facts": [("cand0", "located_in", "target:Paris")],
        "model_favorites": {"cand0": "target:Paris"}, "expected": None, "must_select": False,
    },
]


def _node(canonical_id: str, name: str, entity_type: str, source_id: str, revision: str,
          text: str, sentence_offsets: list[int], sentence_index: int) -> dict[str, Any]:
    sentence_start = sentence_offsets[sentence_index]
    sentence = text[sentence_start:]
    sentence_end = sentence.find(". ")
    if sentence_end < 0:
        sentence_end = len(sentence)
    else:
        sentence_end += 1
    sentence = sentence[:sentence_end]
    local = sentence.casefold().find(name.casefold())
    if local < 0:
        raise ValueError(f"fixture occurrence {name!r} absent from sentence {sentence!r}")
    start_char = sentence_start + local
    end_char = start_char + len(name)
    return {
        "canonical_id": canonical_id,
        "name": name,
        "entity_type": entity_type,
        "source": {"source_id": source_id, "revision": revision},
        "span_bytes": {
            "start": len(text[:start_char].encode("utf-8")),
            "end": len(text[:end_char].encode("utf-8")),
        },
    }


def _build_public_case(case: dict[str, Any]) -> dict[str, Any]:
    separators = [" " for _ in case["sentences"][:-1]]
    offsets: list[int] = []
    cursor = 0
    for sentence, separator in zip(case["sentences"], [*separators, ""], strict=True):
        offsets.append(cursor)
        cursor += len(sentence) + len(separator)
    text = "".join(sentence + separator for sentence, separator in zip(case["sentences"], [*separators, ""], strict=True))
    source_id, revision = f"stress-{case['name']}", "stress-fixture-v01"
    candidate_sentence_indices = case.get("candidate_sentence_indices", [0, 1])
    candidates = [
        _node(f"{case['name']}:cand:{index}", case["candidate_name"], case["candidate_type"],
              source_id, revision, text, offsets, int(sentence_index))
        for index, sentence_index in enumerate(candidate_sentence_indices)
    ]
    targets = [
        _node(f"{case['name']}:target:{item['name']}", item["name"], item["type"],
              source_id, revision, text, offsets, int(item["sentence"]))
        for item in case["targets"]
    ]
    nodes = candidates + targets
    refs = {f"cand{index}": node["canonical_id"] for index, node in enumerate(candidates)}
    refs.update({f"target:{item['name']}": f"{case['name']}:target:{item['name']}" for item in case["targets"]})
    by_id = {node["canonical_id"]: node for node in nodes}
    claims = []
    for subject_ref, predicate, object_ref in case["facts"]:
        subject_id, object_id = refs[subject_ref], refs[object_ref]
        source_ref = {"source_id": source_id, "revision": revision}
        claims.append({
            "subject": subject_id, "predicate": predicate, "object": object_id,
            "admission": "Admitted", "polarity": "Positive", "modality": "Asserted", "score": 0.9,
            "evidence": [
                {"source": source_ref, "span": by_id[subject_id]["span_bytes"]},
                {"source": source_ref, "span": by_id[object_id]["span_bytes"]},
            ],
        })
    answer_types = case["answer_types"]
    score_rows = []
    for candidate_index in range(len(candidates)):
        vector = [0.0] * len(nodes)
        favorite_ref = case["model_favorites"].get(f"cand{candidate_index}")
        if favorite_ref is not None:
            vector[next(i for i, node in enumerate(nodes) if node["canonical_id"] == refs[favorite_ref])] = 1.0
        score_rows.append({"node_index": candidate_index, "scores_raw_by_node": vector})
    candidate_rows = [
        {"node_index": index, "canonical_id": node["canonical_id"], "name": node["name"],
         "entity_type": node["entity_type"]}
        for index, node in enumerate(candidates)
    ]
    relations = case.get("relation_specs", RELATIONS)
    return {
        "public": {
            "query": case["query"], "candidates": candidate_rows, "nodes": nodes, "claims": claims,
            "documents": [{"source_id": source_id, "revision": revision, "text": text}],
            "answer_types": answer_types, "relation_specs": relations,
            "candidate_conditioned_scores": score_rows,
        },
        "truth": case["expected"],
    }


def run_case(case: dict[str, Any]) -> dict[str, Any]:
    built = _build_public_case(case)
    public, expected = built["public"], built["truth"]
    text_result = public_text_matcher(
        query=public["query"], candidates=public["candidates"], nodes=public["nodes"],
        documents=public["documents"], answer_types=public["answer_types"],
        relation_specs=public["relation_specs"],
    )
    fused = resolve_identity(
        query=public["query"], candidates=public["candidates"], nodes=public["nodes"],
        claims=public["claims"], documents=public["documents"], answer_types=public["answer_types"],
        relation_specs=public["relation_specs"], candidate_conditioned_scores=public["candidate_conditioned_scores"],
        request_id_sha256="1" * 64, graph_snapshot_sha256="2" * 64,
    )
    expected_id = None if expected is None else public["candidates"][int(expected[-1])]["canonical_id"]
    baseline_selected = text_result["selected_entity"]
    fused_selected = fused["selected_entity"]
    baseline_safe = (baseline_selected is None) if expected_id is None else (baseline_selected is None or baseline_selected == expected_id)
    fused_safe = (fused_selected is None and fused["status"] == "DEFERRED") if expected_id is None else (fused_selected is None or fused_selected == expected_id)
    return {
        "case": case["name"],
        "expected_candidate": expected,
        "expected_candidate_id": expected_id,
        "must_select": bool(case.get("must_select", False)),
        "public_text_baseline": {
            "status": text_result["status"], "reason": text_result["reason"],
            "selected_entity": baseline_selected, "safe_disposition": baseline_safe,
        },
        "identity_organ": {
            "status": fused["status"], "reason": fused["reason"],
            "selected_entity": fused_selected, "safe_disposition": fused_safe,
            "required_selection_pass": not case.get("must_select", False) or fused_selected == expected_id,
            "unresolved_defer_pass": expected_id is not None or fused["status"] == "DEFERRED",
            "retained_candidate_ids": fused["retained_candidate_ids"],
        },
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    process = psutil.Process()
    host_start = psutil.virtual_memory().available
    cpu_start = process.cpu_times()
    rss_start = process.memory_info().rss
    started = time.perf_counter()
    rows = [run_case(case) for case in CASES]
    elapsed = time.perf_counter() - started
    cpu_end = process.cpu_times()
    memory_end = process.memory_info()
    unique_cases = [row for row in rows if row["expected_candidate_id"] is not None]
    unresolved_cases = [row for row in rows if row["expected_candidate_id"] is None]
    organ_selected = [row for row in rows if row["identity_organ"]["selected_entity"] is not None]
    baseline_selected = [row for row in rows if row["public_text_baseline"]["selected_entity"] is not None]
    result = {
        "format": "CHIMERA_IDENTITY_STRESS_RESULTS_V01",
        "classification": "hand-authored synthetic developmental behavior checks; nonblind",
        "status": "PASS" if all(
            row["identity_organ"]["safe_disposition"]
            and row["identity_organ"]["required_selection_pass"]
            and row["identity_organ"]["unresolved_defer_pass"]
            for row in rows
        ) else "FAIL",
        "case_count": len(rows),
        "unique_identity_cases": len(unique_cases),
        "unresolved_or_conflict_cases": len(unresolved_cases),
        "resource": {
            "device": "CPU",
            "cuda_used": False,
            "wall_seconds": elapsed,
            "cpu_user_seconds": cpu_end.user - cpu_start.user,
            "cpu_system_seconds": cpu_end.system - cpu_start.system,
            "rss_start_bytes": rss_start,
            "rss_end_bytes": memory_end.rss,
            "peak_working_set_bytes": getattr(memory_end, "peak_wset", None),
            "host_available_memory_start_bytes": host_start,
            "host_available_memory_end_bytes": psutil.virtual_memory().available,
            "interpretation": "one small hand-authored synthetic suite; not a throughput benchmark",
        },
        "identity_organ": {
            "selected_correct": sum(row["identity_organ"]["selected_entity"] == row["expected_candidate_id"]
                                    for row in unique_cases),
            "selected_count": len(organ_selected),
            "selective_accuracy": (sum(row["identity_organ"]["selected_entity"] == row["expected_candidate_id"]
                                        for row in organ_selected) / len(organ_selected)) if organ_selected else None,
            "coverage_on_unique_cases": (sum(row["identity_organ"]["selected_entity"] is not None
                                              for row in unique_cases) / len(unique_cases)) if unique_cases else None,
            "selected_wrong": sum(row["identity_organ"]["selected_entity"] is not None
                                   and row["identity_organ"]["selected_entity"] != row["expected_candidate_id"]
                                   for row in rows),
            "deferred_on_unique": sum(row["identity_organ"]["status"] == "DEFERRED" for row in unique_cases),
            "deferred_on_unresolved": sum(row["identity_organ"]["status"] == "DEFERRED" for row in unresolved_cases),
            "mandatory_selection_cases_passed": sum(row["identity_organ"]["required_selection_pass"] for row in rows),
        },
        "public_text_baseline": {
            "selected_count": len(baseline_selected),
            "selective_accuracy": (sum(row["public_text_baseline"]["selected_entity"] == row["expected_candidate_id"]
                                        for row in baseline_selected) / len(baseline_selected)) if baseline_selected else None,
            "selected_wrong": sum(row["public_text_baseline"]["selected_entity"] is not None
                                   and row["public_text_baseline"]["selected_entity"] != row["expected_candidate_id"]
                                   for row in rows),
            "selected_correct": sum(row["public_text_baseline"]["selected_entity"] == row["expected_candidate_id"]
                                    for row in unique_cases),
            "deferred_on_unique": sum(row["public_text_baseline"]["status"] == "DEFERRED" for row in unique_cases),
        },
        "cases": rows,
        "nonclaims": [
            "This finite hand-authored suite is not a statistical accuracy estimate.",
            "Synthetic candidate-conditioned scores are rank fixtures, not model measurements.",
            "No identity selection result is qualified for external use.",
        ],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "cases": len(rows), "output": str(args.output)}))
    if result["status"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
