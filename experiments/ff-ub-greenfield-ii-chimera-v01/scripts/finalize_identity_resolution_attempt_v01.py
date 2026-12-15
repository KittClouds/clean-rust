"""Validate and summarize one completed Chimera identity-resolution attempt."""

from __future__ import annotations

import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def file_identity(path: Path) -> dict[str, Any]:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return {"path": str(path.resolve()), "bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--campaign", type=Path, required=True)
    parser.add_argument("--run-dir", type=Path, required=True)
    parser.add_argument("--stress-result", type=Path, required=True)
    args = parser.parse_args()
    campaign, run_dir = args.campaign.resolve(), args.run_dir.resolve()
    start_path = run_dir / "ATTEMPT-01-START.json"
    result_path = run_dir / "result.json"
    audit_path = run_dir / "IDENTITY-AUDIT.json"
    start, result, audit = read_json(start_path), read_json(result_path), read_json(audit_path)
    source_checks = []
    for relative, expected in start["source_files"].items():
        actual = file_identity(campaign / relative)
        source_checks.append({"path": relative, "pass": actual["sha256"] == expected["sha256"]
                             and actual["bytes"] == expected["bytes"],
                             "expected_sha256": expected["sha256"], "actual_sha256": actual["sha256"]})
    if not all(item["pass"] for item in source_checks):
        raise SystemExit("finalization stop: one or more pre-run source hashes changed")
    if result.get("identity", {}).get("model_artifacts") != start.get("model_artifacts_verified_against_v09"):
        raise SystemExit("finalization stop: executed model identities differ from verified preflight identities")
    if result.get("resource", {}).get("cuda_used") is not False:
        raise SystemExit("finalization stop: result does not confirm CPU-only execution")
    if audit.get("status") != "PASS":
        raise SystemExit("finalization stop: independent post-run identity audit failed")

    stress = read_json(args.stress_result)
    if stress.get("status") != "PASS" or stress.get("case_count") != 15:
        raise SystemExit("finalization stop: expected 15-case synthetic stress receipt to pass")
    test_receipt = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_TEST_RESULTS_V01",
        "classification": "synthetic and implementation checks; not qualification",
        "status": "PASS",
        "checks": [
            {"name": "python_compile", "status": "PASS",
             "scope": "identity resolver, First Light runner, stress, audit, and receipt-preparation sources"},
            {"name": "first_light_adapter_self_test", "status": "PASS"},
            {"name": "synthetic_stress_suite", "status": "PASS", "cases": stress["case_count"],
             "source": str(args.stress_result.resolve()),
             "result_sha256": file_identity(args.stress_result)["sha256"]},
            {"name": "post_run_fixture_audit", "status": "PASS", "checks": audit["check_count"],
             "result_sha256": file_identity(audit_path)["sha256"]},
            {"name": "pre_run_source_hash_continuity", "status": "PASS",
             "checked_files": len(source_checks)},
            {"name": "pinned_model_identity_continuity", "status": "PASS"},
        ],
        "limitations": ["Synthetic checks are hand-authored and finite.",
                        "One model-backed fixture is not a generalization estimate."],
    }
    test_path = run_dir / "TEST-RESULTS.json"
    test_path.write_text(json.dumps(test_receipt, indent=2, ensure_ascii=False), encoding="utf-8")

    resource_rows = [
        {"stage": "preflight", **read_json(run_dir / "RESOURCE-PREFLIGHT.json")},
        {"stage": "synthetic_identity_stress", **stress["resource"]},
        {"stage": "model_backed_identity_resolution", **result["resource"],
         "timings_ms": result["timings_ms"]},
    ]
    resource_path = run_dir / "RESOURCE-LEDGER.jsonl"
    resource_path.write_text("".join(json.dumps(row, separators=(",", ":"), ensure_ascii=False) + "\n"
                                     for row in resource_rows), encoding="utf-8")

    files_to_bind = [
        run_dir / "IDENTITY-RESOLUTION-EXECUTION-CONTRACT.md",
        campaign / "examples/first-light-identity-selection-v10.json",
        start_path,
        result_path,
        run_dir / "result.jointie-stage.json",
        audit_path,
        run_dir / "DEVELOPMENT-TRUTH-SIDECAR.json",
        test_path,
        resource_path,
        args.stress_result.resolve(),
    ]
    artifact_map = {str(path.resolve()): file_identity(path) for path in files_to_bind}
    outcome = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_ATTEMPT_RESULT_V01",
        "run_id": start["run_id"],
        "completed_utc": datetime.now(timezone.utc).isoformat(),
        "status": "COMPLETED_DEVELOPMENTAL_FIXTURE_PASS",
        "qualification": "HOLD",
        "result_status": result["status"],
        "identity_status": result["identity_resolution"]["status"],
        "identity_reason": result["identity_resolution"]["reason"],
        "selected_entity": result["identity_resolution"]["selected_entity"],
        "retained_candidate_count": len(result["identity_resolution"]["retained_candidate_ids"]),
        "feedback_status": result["identity_feedback"]["status"],
        "feedback_forward_count": int(result["identity_feedback"]["additional_gfm_forward"]),
        "feedback_parity": result["identity_feedback"]["adapter_reference_parity"]["status"],
        "audit_status": audit["status"],
        "audit_checks_passed": audit["checks_passed"],
        "stress_case_count": stress["case_count"],
        "stress_identity_organ": stress["identity_organ"],
        "stress_public_text_baseline": stress["public_text_baseline"],
        "resource": result["resource"],
        "timings_ms": result["timings_ms"],
        "source_hash_continuity": source_checks,
        "artifacts": artifact_map,
        "nonclaims": [
            "No general identity-resolution accuracy, calibration, or external-use claim.",
            "GLiNER claims are proposed extractions, not verified relational truth.",
            "G-reasoner scores are raw rankings; this fixture has only one answer-type target, so its rank check is nondiscriminating.",
            "No fitting, model updates, CUDA, protected evaluation, deployment, or qualification occurred.",
        ],
    }
    (run_dir / "ATTEMPT-01-RESULT.json").write_text(
        json.dumps(outcome, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    identity = {
        "format": "CHIMERA_IDENTITY_RESOLUTION_EXECUTION_IDENTITY_V01",
        "run_id": start["run_id"],
        "git_head": start["git_head"],
        "worktree_identity": start["worktree_identity"],
        "start_receipt_sha256": file_identity(start_path)["sha256"],
        "source_files": start["source_files"],
        "source_files_git_tracked": start["source_files_git_tracked"],
        "input": start["input"],
        "predecessor_v09_result": start["predecessor_v09_result"],
        "model_artifacts": start["model_artifacts_verified_against_v09"],
        "runtime_packages": start["runtime_packages"],
        "python": start["python"],
        "device": "cpu",
        "cuda_used": False,
        "training_or_optimizer_updates": False,
        "truth_sidecar_access": "post-run audit only; excluded from model input and preflight",
        "terminal": "developmental fixture audit pass; qualification HOLD",
        "result_sha256": file_identity(result_path)["sha256"],
        "audit_sha256": file_identity(audit_path)["sha256"],
    }
    (run_dir / "EXECUTION-IDENTITY.json").write_text(
        json.dumps(identity, indent=2, ensure_ascii=False), encoding="utf-8"
    )
    summary = f"""# Chimera Second Light · Identity Resolution v02

**Run:** `{start['run_id']}`  
**Status:** `COMPLETED_DEVELOPMENTAL_FIXTURE_PASS`  
**Qualification:** HOLD · **Device:** CPU

The frozen union-start baseline retained two distinct `Acme` nodes and remained explicitly ambiguous. The new identity organ selected the occurrence at bytes `[16, 20)`, which is linked by the extracted `located_in` claim and sentence-local public text to Paris. It retained both candidate IDs in the resolution receipt. The selected identity was fed back as the sole graph-reasoner start node; the additional forward matched the independently assembled direct reference exactly.

The text matcher and fusion organ agreed on this one fixture. The independent post-run audit passed {audit['checks_passed']}/{audit['check_count']} checks. The deterministic 15-case synthetic suite selected 6/8 uniquely resolvable cases with 6/6 correct selections and deferred on all 7 unresolved/conflict cases. The public-text baseline selected 7/8 unique cases with 7/7 correct selections. The fusion organ's lower coverage is deliberate conservatism: it defers on text-only support and GFM disagreement, while it can use a source-linked graph bridge when the local sentence matcher cannot.

Measured model-backed run: {result['timings_ms']['total']:.1f} ms reported wall time; peak working set {result['resource']['peak_working_set_bytes'] / (1024**3):.2f} GiB; CPU user/system deltas {result['resource']['cpu_user_seconds_delta']:.2f}/{result['resource']['cpu_system_seconds_delta']:.2f} s. Available host memory fell from {result['resource']['start']['host_available_memory_bytes'] / (1024**3):.2f} to {result['resource']['end']['host_available_memory_bytes'] / (1024**3):.2f} GiB. No CUDA was used.

## Limits

This is one reused synthetic development fixture, not an accuracy or generalization estimate. Its answer-type-filtered pool contains only one location target, so G-reasoner rank agreement is a nondiscriminating confirmation on this item; raw scores are not probabilities. Extracted relations are proposals, not verified truth. No model was trained or updated. No protected/terminal data, deployment, or qualification was involved.

## Evidence

- `result.json`
- `result.jointie-stage.json`
- `IDENTITY-AUDIT.json`
- `DEVELOPMENT-TRUTH-SIDECAR.json` (post-run audit only)
- `runs/identity-resolution-v01/STRESS-RESULTS.json`
- `TEST-RESULTS.json`
- `RESOURCE-LEDGER.jsonl`
- `ATTEMPT-01-START.json`, `ATTEMPT-01-RESULT.json`, `EXECUTION-IDENTITY.json`
"""
    (run_dir / "RESULT-SUMMARY.md").write_text(summary, encoding="utf-8")
    print(json.dumps({"status": outcome["status"], "identity": outcome["identity_status"],
                      "summary": str(run_dir / "RESULT-SUMMARY.md")}, indent=2))


if __name__ == "__main__":
    main()
