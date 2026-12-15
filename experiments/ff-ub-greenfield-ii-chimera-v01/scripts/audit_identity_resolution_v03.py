"""Independent receipt audit for the resolver V03 synthetic/replay checkpoint."""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def sentence_bounds(text: bytes, start: int, end: int) -> tuple[int, int]:
    left = max(text.rfind(marker, 0, start) + 1 for marker in (b".", b"?", b"!", b"\n"))
    right_candidates = [position for marker in (b".", b"?", b"!", b"\n")
                        if (position := text.find(marker, end)) >= 0]
    return left, min(right_candidates) if right_candidates else len(text)


def run(run_dir: Path) -> dict:
    project = Path(__file__).resolve().parents[1]
    tests_path = run_dir / "TEST-RESULTS.json"
    tests = json.loads(tests_path.read_text(encoding="utf-8"))
    input_path = project / "runs" / "identity-resolution-v02" / "result.json"
    model_output = json.loads(input_path.read_text(encoding="utf-8"))
    replay = tests["preserved_model_output_replay"]
    checks: list[dict] = []

    def check(name: str, passed: bool, detail: str) -> None:
        checks.append({"name": name, "status": "PASS" if passed else "FAIL", "detail": detail})

    actual_input_hash = sha256(input_path)
    check("test_receipt_all_green", tests.get("status") == "PASS" and tests.get("failed") == 0,
          "all declared regression cases passed")
    check("preserved_model_artifact_hash", actual_input_hash == replay.get("input_sha256"),
          "replay comparator is the exact preserved v02 model-output artifact")
    check("prior_selection_recorded", model_output["identity_resolution"].get("status") == "SELECTED",
          "historical selection remains present in its original immutable result")

    nodes = model_output["graph"]["nodes"]
    node_by_id = {str(row["canonical_id"]): row for row in nodes}
    source_docs = {
        (str(row["source_id"]), str(row["revision"])): str(row["text"]).encode("utf-8")
        for row in model_output["jointie_document_outputs"]
    }
    candidates = model_output["start_node_candidates"]
    candidate_ids = [str(row["canonical_id"]) for row in candidates]
    claim = next((row for row in model_output["graph"]["claims"]
                  if row.get("predicate") == "located_in"), None)
    exact_claim_binding = False
    local_without_explicit_relation = False
    if claim is not None:
        subject = node_by_id.get(str(claim.get("subject", "")))
        object_node = node_by_id.get(str(claim.get("object", "")))
        if subject is not None and object_node is not None:
            expected = {
                ((str(subject.get("source", {}).get("source_id", "")),
                  str(subject.get("source", {}).get("revision", ""))),
                 (int(subject["span_bytes"]["start"]), int(subject["span_bytes"]["end"]))),
                ((str(object_node.get("source", {}).get("source_id", "")),
                  str(object_node.get("source", {}).get("revision", ""))),
                 (int(object_node["span_bytes"]["start"]), int(object_node["span_bytes"]["end"]))),
            }
            actual = set()
            for evidence in claim.get("evidence", []):
                source = evidence.get("source", {})
                span = evidence.get("span", {})
                actual.add(((str(source.get("source_id", "")), str(source.get("revision", ""))),
                            (int(span.get("start", -1)), int(span.get("end", -1)))))
            exact_claim_binding = len(expected) == 2 and expected.issubset(actual)
            source_key = next(iter(expected))[0]
            text = source_docs.get(source_key)
            s_start, s_end = (int(x) for x in subject["span_bytes"].values())
            o_start, o_end = (int(x) for x in object_node["span_bytes"].values())
            bounds_s = sentence_bounds(text, s_start, s_end) if text is not None else None
            bounds_o = sentence_bounds(text, o_start, o_end) if text is not None else None
            if text is not None and bounds_s == bounds_o and s_end <= o_start:
                between = text[s_end:o_start].decode("utf-8", errors="replace").casefold()
                local_without_explicit_relation = not any(
                    cue in between for cue in ("located in", "situated in", "based in")
                )

    check("claim_is_endpoint_bound", exact_claim_binding,
          "stored located_in proposal points to the exact Acme and Paris occurrences")
    check("claim_is_same_sentence_ambiguous", local_without_explicit_relation,
          "same sentence contains only a bare in-phrase, without an explicit organization-location binding cue")
    expected_replay = (
        replay.get("current_status") == "DEFERRED"
        and replay.get("current_reason") == "SAME_SENTENCE_GRAPH_SUPPORT_NOT_TEXT_CORROBORATED"
        and replay.get("current_selected_entity") is None
        and replay.get("current_retained_candidate_ids") == candidate_ids
    )
    check("resolver_defers_and_retains_union_hypotheses", expected_replay,
          "current resolver refuses the unsupported binding and retains every original Acme candidate")
    check("union_computation_preserved", len(model_output["identity_hypotheses"]["union_start_node_indices"]) == 2
          and len(model_output["identity_hypotheses"]["union_start_mask_scores_raw_by_node"]) == len(nodes),
          "preserved model artifact still contains both union starts and the complete raw score vector")

    return {
        "format": "CHIMERA_IDENTITY_RESOLVER_V03_INDEPENDENT_AUDIT",
        "status": "PASS" if all(row["status"] == "PASS" for row in checks) else "FAIL",
        "input_sha256": actual_input_hash,
        "check_count": len(checks), "passed": sum(row["status"] == "PASS" for row in checks),
        "failed": sum(row["status"] == "FAIL" for row in checks), "checks": checks,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = run(args.run_dir)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))
