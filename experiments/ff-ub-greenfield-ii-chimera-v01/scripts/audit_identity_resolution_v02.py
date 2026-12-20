"""Independent post-run audit for the synthetic First Light identity decision."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
from typing import Any


def _read(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def audit(result_path: Path, input_path: Path, oracle_path: Path) -> dict[str, Any]:
    result = _read(result_path)
    public_input = _read(input_path)
    oracle = _read(oracle_path)
    document = public_input["documents"][0]
    text = document["text"]
    expected_candidate_span = oracle["expected_candidate_span_bytes"]
    expected_target_span = oracle["expected_target_span_bytes"]
    raw = text.encode("utf-8")
    expected_candidate_bytes = raw[expected_candidate_span["start"]:expected_candidate_span["end"]]
    expected_target_bytes = raw[expected_target_span["start"]:expected_target_span["end"]]
    checks: list[dict[str, Any]] = []

    def check(name: str, passed: bool, observed: Any) -> None:
        checks.append({"check": name, "status": "PASS" if passed else "FAIL", "observed": observed})

    check("result_completed", result.get("status") == "SMOKE_COMPLETE", result.get("status"))
    check("runtime_input_excludes_expected_identity", "expected_selected_surface" not in public_input
          and "expected_candidate_span_bytes" not in public_input, sorted(public_input.keys()))
    check("sidecar_candidate_span_matches_input", expected_candidate_bytes.decode("utf-8")
          == oracle["expected_selected_surface"], expected_candidate_bytes.decode("utf-8", errors="replace"))
    check("sidecar_target_span_matches_input", expected_target_bytes.decode("utf-8")
          == oracle["expected_target_surface"], expected_target_bytes.decode("utf-8", errors="replace"))

    hypotheses = result.get("identity_hypotheses", {})
    resolution = result.get("identity_resolution", {})
    feedback = result.get("identity_feedback", {})
    candidates = result.get("start_node_candidates", [])
    graph_nodes = result.get("graph", {}).get("nodes", [])
    retained = resolution.get("retained_candidate_ids", [])
    selected_id = resolution.get("selected_entity")
    selected_node = next((node for node in graph_nodes if node.get("canonical_id") == selected_id), None)
    target_node = next((node for node in graph_nodes
                        if node.get("name") == oracle["expected_target_surface"]
                        and node.get("span_bytes") == expected_target_span), None)
    distractor_node = next((node for node in graph_nodes
                            if node.get("name") == oracle.get("expected_distractor_target_surface")
                            and node.get("span_bytes") == oracle.get("expected_distractor_target_span_bytes")), None)
    selected_candidate = next((node for node in candidates if node.get("canonical_id") == selected_id), None)

    check("union_baseline_remains_ambiguous", hypotheses.get("status") == "AMBIGUOUS_NO_AUTOMATIC_RESOLUTION"
          and len(hypotheses.get("union_start_node_indices", [])) == 2, {
              "status": hypotheses.get("status"),
              "union_start_node_indices": hypotheses.get("union_start_node_indices"),
          })
    check("two_distinct_same_name_candidates_retained", len(candidates) == 2 and len(set(retained)) == 2
          and len(retained) == 2 and all(row.get("name") == oracle["expected_selected_surface"]
                                         for row in candidates), {
              "candidate_count": len(candidates), "retained_ids": retained,
          })
    alternative_span = oracle["expected_alternative_candidate_span_bytes"]
    alternative_node = next((node for node in graph_nodes
                             if node.get("name") == oracle["expected_selected_surface"]
                             and node.get("span_bytes") == alternative_span), None)
    check("alternative_same_name_occurrence_present", alternative_node is not None
          and alternative_node.get("canonical_id") in retained
          and alternative_node.get("canonical_id") != selected_id, {
              "expected_alternative_span": alternative_span,
              "alternative_id": None if alternative_node is None else alternative_node.get("canonical_id"),
          })
    check("resolver_selected_expected_occurrence", resolution.get("status") == "SELECTED"
          and selected_node is not None and selected_node.get("span_bytes") == expected_candidate_span, {
              "status": resolution.get("status"), "reason": resolution.get("reason"),
              "selected_span": None if selected_node is None else selected_node.get("span_bytes"),
          })
    check("deterministic_public_text_matcher_agrees", resolution.get("public_text_matcher", {}).get(
          "selected_entity") == selected_id, resolution.get("public_text_matcher", {}).get("reason"))

    selected_features = next((row for row in resolution.get("candidate_features", [])
                              if row.get("canonical_id") == selected_id), {})
    target_id = None if target_node is None else target_node.get("canonical_id")
    check("selected_candidate_has_expected_graph_and_text_target", target_id is not None
          and target_id in selected_features.get("directed_graph_target_ids", [])
          and target_id in selected_features.get("public_text_target_ids", []), {
              "expected_target_id": target_id,
              "text_targets": selected_features.get("public_text_target_ids"),
              "graph_targets": selected_features.get("directed_graph_target_ids"),
          })
    gfm = selected_features.get("gfm", {})
    check("raw_gfm_ranks_supported_target_first", gfm.get("agrees_with_supported_target") is True
          and gfm.get("supported_target_rank") == 1
          and gfm.get("raw_scores_are_probabilities") is False, gfm)
    answer_types = {str(value).casefold() for value in result.get("answer_type_hints", {}).get("types", [])}
    competing_target_nodes = [node for node in graph_nodes
                              if str(node.get("entity_type", "")).casefold() in answer_types]
    check("target_ranking_has_a_real_answer_type_competitor", distractor_node is not None
          and len(competing_target_nodes) >= 2
          and distractor_node.get("entity_type", "").casefold() in answer_types, {
              "answer_type_target_count": len(competing_target_nodes),
              "distractor_node_present": distractor_node is not None,
              "distractor_type": None if distractor_node is None else distractor_node.get("entity_type"),
          })

    selected_index = None if selected_candidate is None else selected_candidate.get("node_index")
    check("selection_reenters_graph_reasoner", feedback.get("status") == "SELECTED_START_RECOMPUTED"
          and feedback.get("selected_entity") == selected_id
          and feedback.get("active_start_node_indices") == [selected_index]
          and feedback.get("additional_gfm_forward") is True, {
              "status": feedback.get("status"), "active_start_node_indices": feedback.get("active_start_node_indices"),
              "additional_gfm_forward": feedback.get("additional_gfm_forward"),
          })
    check("feedback_reference_parity_exact", feedback.get("adapter_reference_parity", {}).get("status")
          == "PASS_EXACT" and feedback.get("adapter_reference_parity", {}).get("bitwise_equal") is True,
          feedback.get("adapter_reference_parity"))
    feedback_targets = feedback.get("final_answer_type_candidates", [])
    check("feedback_answer_target_is_expected", bool(feedback_targets)
          and feedback_targets[0].get("canonical_node_id") == target_id, feedback_targets[:1])
    check("request_and_graph_bindings_present", len(resolution.get("request_id_sha256", "")) == 64
          and len(resolution.get("graph_snapshot_sha256", "")) == 64, {
              "request_id_sha256": resolution.get("request_id_sha256"),
              "graph_snapshot_sha256": resolution.get("graph_snapshot_sha256"),
          })

    return {
        "format": "CHIMERA_IDENTITY_RESOLUTION_AUDIT_V02",
        "classification": "independent post-run developmental fixture audit; not qualification",
        "status": "PASS" if all(item["status"] == "PASS" for item in checks) else "FAIL",
        "result_sha256": _sha256(result_path),
        "input_sha256": _sha256(input_path),
        "oracle_sha256": _sha256(oracle_path),
        "check_count": len(checks),
        "checks_passed": sum(item["status"] == "PASS" for item in checks),
        "checks": checks,
        "limitations": [
            "One reused synthetic development fixture; no estimate of general identity accuracy.",
            "The deterministic text matcher and resolver are hand-coded rules, not learned policies.",
            "The G-reasoner score vector is raw and uncalibrated; the fixture has limited answer-type diversity.",
            "Source-backed extraction is proposed evidence and does not prove the relation is true.",
        ],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--result", type=Path, required=True)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--oracle", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    receipt = audit(args.result, args.input, args.oracle)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(receipt, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"status": receipt["status"], "checks": receipt["checks_passed"],
                      "output": str(args.output)}, indent=2))
    if receipt["status"] != "PASS":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
