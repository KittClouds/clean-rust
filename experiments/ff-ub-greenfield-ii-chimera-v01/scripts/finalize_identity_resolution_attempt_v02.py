"""Seal local receipts for one completed, safely deferred identity fixture."""

from __future__ import annotations

import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def read(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def identify(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return {"path": str(path.resolve()), "bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--campaign", type=Path, required=True)
    parser.add_argument("--run-dir", type=Path, required=True)
    args = parser.parse_args()
    campaign, run_dir = args.campaign.resolve(), args.run_dir.resolve()
    start_path, result_path, audit_path = (run_dir / name for name in
                                           ("ATTEMPT-01-START.json", "result.json", "IDENTITY-AUDIT.json"))
    start, result, audit = read(start_path), read(result_path), read(audit_path)
    continuity = []
    for relative, expected in start["source_files"].items():
        actual = identify(campaign / relative)
        continuity.append({"path": relative, "pass": actual["bytes"] == expected["bytes"]
                           and actual["sha256"] == expected["sha256"],
                           "expected_sha256": expected["sha256"], "actual_sha256": actual["sha256"]})
    if not all(row["pass"] for row in continuity):
        raise SystemExit("finalization stop: pre-run source hash changed")
    if result.get("identity", {}).get("model_artifacts") != start.get("model_artifacts_verified_against_v09"):
        raise SystemExit("finalization stop: runtime model identity differs from the preflight")
    if result.get("status") != "SMOKE_COMPLETE" or result.get("resource", {}).get("cuda_used") is not False:
        raise SystemExit("finalization stop: model execution status or CPU-only boundary differs")
    if result.get("identity_resolution", {}).get("status") != "DEFERRED":
        raise SystemExit("finalization stop: this receipt writer is only for the observed safe-defer outcome")

    public_matcher = result["identity_resolution"]["public_text_matcher"]
    selected_features = result["identity_resolution"]["candidate_features"]
    resource = result["resource"]
    tests = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_TEST_RESULTS_V02",
        "classification": "development checks; a fixture expectation was semantically overclaimed",
        "status": "PARTIAL",
        "checks": [
            {"name": "pre_run_source_hash_continuity", "status": "PASS", "count": len(continuity)},
            {"name": "pinned_model_identity_continuity", "status": "PASS"},
            {"name": "cpu_only_boundary", "status": "PASS", "cuda_used": False},
            {"name": "model_pipeline_completion", "status": "PASS", "result_status": result["status"]},
            {"name": "identity_oracle_audit", "status": "FAIL", "checks_passed": audit["checks_passed"],
             "check_count": audit["check_count"], "meaning": "Declared positive-selection sidecar was not met."},
            {"name": "safe_defer_and_hypothesis_retention", "status": "PASS",
             "identity_status": result["identity_resolution"]["status"],
             "reason": result["identity_resolution"]["reason"],
             "retained_candidates": len(result["identity_resolution"]["retained_candidate_ids"]),
             "union_start_preserved": result["identity_feedback"]["status"] == "UNRESOLVED_UNION_START_RETAINED"},
            {"name": "text_baseline_positive_match", "status": public_matcher["status"],
             "reason": public_matcher["reason"], "selected_id": public_matcher["selected_entity"]},
        ],
        "interpretation": "A test expectation is unresolved/underspecified; keep the model's conservative defer and preserve the failing audit.",
    }
    (run_dir / "TEST-RESULTS.json").write_text(json.dumps(tests, indent=2, ensure_ascii=False), encoding="utf-8")
    resource_rows = [
        {"stage": "preflight", **read(run_dir / "RESOURCE-PREFLIGHT.json")},
        {"stage": "model_backed_context_swap", **resource, "timings_ms": result["timings_ms"]},
    ]
    resource_path = run_dir / "RESOURCE-LEDGER.jsonl"
    resource_path.write_text("".join(json.dumps(row, separators=(",", ":"), ensure_ascii=False) + "\n"
                                     for row in resource_rows), encoding="utf-8")

    files = [run_dir / "IDENTITY-RESOLUTION-EXECUTION-CONTRACT.md",
             campaign / "examples/first-light-identity-context-swap-v11.json",
             start_path, result_path, run_dir / "result.jointie-stage.json", audit_path,
             run_dir / "DEVELOPMENT-TRUTH-SIDECAR.json", run_dir / "TEST-RESULTS.json", resource_path]
    artifacts = {str(path.resolve()): identify(path) for path in files}
    outcome = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_ATTEMPT_RESULT_V02",
        "run_id": start["run_id"],
        "completed_utc": datetime.now(timezone.utc).isoformat(),
        "status": "COMPLETED_NEGATIVE_SAFE_DEFER_ORACLE_UNSUPPORTED",
        "qualification": "HOLD",
        "model_pipeline_status": result["status"],
        "declared_oracle_audit_status": audit["status"],
        "audit_checks_passed": audit["checks_passed"],
        "audit_check_count": audit["check_count"],
        "resolver_status": result["identity_resolution"]["status"],
        "resolver_reason": result["identity_resolution"]["reason"],
        "retained_candidate_ids": result["identity_resolution"]["retained_candidate_ids"],
        "public_text_matcher_status": public_matcher["status"],
        "public_text_matcher_selected": public_matcher["selected_entity"],
        "feedback_status": result["identity_feedback"]["status"],
        "additional_gfm_forward": result["identity_feedback"]["additional_gfm_forward"],
        "adapter_reference_parity": result["adapter_reference_parity"]["status"],
        "resource": resource,
        "timings_ms": result["timings_ms"],
        "source_hash_continuity": continuity,
        "artifacts": artifacts,
        "semantic_review": (
            "The public sentence 'Alice works for Acme in Paris' does not uniquely assert that Acme is located in Paris; "
            "the locative phrase may modify Alice's work context. The sidecar's expected Acme-to-Paris identity was not "
            "justified by an unambiguous proposition. Preserve the failed audit and the safe defer."
        ),
        "nonclaims": ["No task-accuracy or generalization estimate.",
                      "Raw G-reasoner scores are uncalibrated rankings.",
                      "Extracted claims are proposals, not truth.",
                      "No fitting, model updates, CUDA, protected evaluation, deployment, or qualification."],
    }
    (run_dir / "ATTEMPT-01-RESULT.json").write_text(json.dumps(outcome, indent=2, ensure_ascii=False), encoding="utf-8")
    identity = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_EXECUTION_IDENTITY_V02",
        "run_id": start["run_id"],
        "git_head": start["git_head"],
        "worktree_identity": start["worktree_identity"],
        "start_receipt_sha256": identify(start_path)["sha256"],
        "source_files": start["source_files"],
        "source_files_git_tracked": start["source_files_git_tracked"],
        "input": start["input"],
        "predecessor_v09_result": start["predecessor_v09_result"],
        "model_artifacts": start["model_artifacts_verified_against_v09"],
        "runtime_packages": start["runtime_packages"],
        "python": start["python"],
        "device": "cpu", "cuda_used": False, "training_or_optimizer_updates": False,
        "truth_sidecar_access": "post-run audit only",
        "terminal": outcome["status"],
        "result_sha256": identify(result_path)["sha256"],
        "audit_sha256": identify(audit_path)["sha256"],
    }
    (run_dir / "EXECUTION-IDENTITY.json").write_text(json.dumps(identity, indent=2, ensure_ascii=False), encoding="utf-8")
    summary = f"""# Chimera Second Light · Identity Resolution v03

**Run:** `{start['run_id']}`  
**Disposition:** `COMPLETED_NEGATIVE_SAFE_DEFER_ORACLE_UNSUPPORTED`  
**Qualification:** HOLD · **Device:** CPU

## Observation

The context-swapped input retained two `Acme` occurrences and two location nodes, Paris and London. The deterministic text matcher selected the second Acme because the phrase was `Alice works for Acme in Paris`. The graph extractor admitted only the `works_for` claim from Alice to Acme; it produced no `located_in` claim for that occurrence. Under both Acme candidate starts, raw G-reasoner ranking put London above Paris. The identity organ returned `DEFERRED / TEXT_ONLY_SUPPORT`, retained both IDs, preserved the union start and performed no selected-start forward. The union adapter/reference parity remained exact.

This was a useful safe refusal. The sentence does not uniquely say that Acme is located in Paris; “in Paris” can describe where Alice works. Therefore the prewritten sidecar's positive Acme-to-Paris expectation was not semantically justified. The independent audit correctly failed against that declared expectation (10/16 checks); preserve the audit and sidecar unchanged. The text-only baseline's positive choice exposes a real over-broad cue: the generic word `in` is insufficient to bind a locative relation to the candidate entity.

## Cost and limits

Reported wall time {result['timings_ms']['total']:.1f} ms; peak working set {resource['peak_working_set_bytes'] / (1024**3):.2f} GiB; CPU user/system deltas {resource['cpu_user_seconds_delta']:.2f}/{resource['cpu_system_seconds_delta']:.2f} s. Available host memory was {resource['start']['host_available_memory_bytes'] / (1024**3):.2f} GiB at process start and {resource['end']['host_available_memory_bytes'] / (1024**3):.2f} GiB at end. No CUDA was used.

The result is a single synthetic development case, not an accuracy estimate. Raw GFM scores are not probabilities. The safe defer is the observed policy behavior; neither Paris nor London is established as Acme's location by this input.

## Next comparison

Use an unambiguous sentence (`Acme is located in Paris`) plus a separate London distractor, then require the graph extractor to bind the explicit relation and GFM to rank Paris above London before selecting the occurrence. Host preflight for further model contact is currently below the 8 GiB admission threshold; no next model run was started.

Evidence: `result.json`, `IDENTITY-AUDIT.json`, `DEVELOPMENT-TRUTH-SIDECAR.json`, `TEST-RESULTS.json`, `RESOURCE-LEDGER.jsonl`, and execution start/result/identity receipts.
"""
    (run_dir / "RESULT-SUMMARY.md").write_text(summary, encoding="utf-8")
    print(json.dumps({"status": outcome["status"], "resolver": outcome["resolver_status"],
                      "reason": outcome["resolver_reason"], "audit": audit["status"]}, indent=2))


if __name__ == "__main__":
    main()
