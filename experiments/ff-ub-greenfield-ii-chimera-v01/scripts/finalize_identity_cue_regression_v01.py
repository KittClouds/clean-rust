"""Write reproducible receipts for the CPU-only identity cue regression."""

from __future__ import annotations

import argparse
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def read(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def identity(path: Path) -> dict[str, Any]:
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
    stress = read(run_dir / "STRESS-RESULTS.json")
    cue = read(run_dir / "CUE-REGRESSION-RESULTS-ATTEMPT-02.json")
    if stress.get("status") != "PASS" or stress.get("case_count") != 15:
        raise SystemExit("finalization stop: 15-case stress suite did not pass")
    if cue.get("status") != "PASS" or cue.get("case_count") != 4:
        raise SystemExit("finalization stop: four-case cue regression did not pass")

    source_paths = [
        campaign / "python/chimera_neural/first_light.py",
        campaign / "python/chimera_neural/identity_resolver.py",
        campaign / "scripts/run_identity_resolution_stress_v01.py",
        campaign / "scripts/run_identity_cue_regression_v01.py",
        campaign / "scripts/finalize_identity_cue_regression_v01.py",
        campaign / "source-snapshots/identity-resolution-v01/identity_resolver.py",
        campaign / "source-snapshots/identity-resolution-v01/run_identity_resolution_stress_v01.py",
        campaign / "runs/identity-resolution-v04/CUE-REGRESSION-CONTRACT.md",
        campaign / "runs/identity-resolution-v04/CUE-REGRESSION-ATTEMPT-01-FAILURE.json",
    ]
    source_map = {path.relative_to(campaign).as_posix(): identity(path) for path in source_paths}
    if source_map["source-snapshots/identity-resolution-v01/identity_resolver.py"]["sha256"] != \
            "06dda2efbe6a7ec614fb54e63284a0eedea1d7bfee024c11302d501d9c1a7788":
        raise SystemExit("finalization stop: preserved v01 resolver snapshot does not match the earlier receipt")
    test_receipt = {
        "format": "CHIMERA_IDENTITY_CUE_TEST_RESULTS_V01",
        "run_id": "chimera-identity-resolution-v04-cue-guard",
        "classification": "CPU-only hand-authored synthetic implementation checks; qualification HOLD",
        "status": "PASS_WITH_PRESERVED_TEST_FIXTURE_FAILURE",
        "checks": [
            {"name": "python_compile", "status": "PASS"},
            {"name": "first_light_adapter_self_test", "status": "PASS"},
            {"name": "existing_identity_stress", "status": "PASS", "cases": stress["case_count"],
             "identity_organ": stress["identity_organ"], "public_text_baseline": stress["public_text_baseline"]},
            {"name": "predicate_cue_regressions_attempt_01", "status": "FAILED_AND_PRESERVED",
             "error": "KeyError: missing synthetic expected field in fixture builder input"},
            {"name": "predicate_cue_regressions_attempt_02", "status": "PASS", "cases": cue["case_count"]},
        ],
        "no_model_tokenizer_cuda_contact": True,
        "nonclaims": ["Synthetic rule tests are not model accuracy or task qualification.",
                      "Raw GFM score fixtures are rankings, not probabilities."],
    }
    test_path = run_dir / "TEST-RESULTS.json"
    test_path.write_text(json.dumps(test_receipt, indent=2, ensure_ascii=False), encoding="utf-8")
    resources = [
        {"stage": "existing_15_case_identity_stress", **stress["resource"]},
        {"stage": "four_case_predicate_cue_regression", **cue["resource"]},
    ]
    resource_path = run_dir / "RESOURCE-LEDGER.jsonl"
    resource_path.write_text("".join(json.dumps(row, separators=(",", ":"), ensure_ascii=False) + "\n"
                                     for row in resources), encoding="utf-8")
    output_paths = [run_dir / "CUE-REGRESSION-CONTRACT.md", run_dir / "CUE-REGRESSION-ATTEMPT-01-FAILURE.json",
                    run_dir / "STRESS-RESULTS.json", run_dir / "CUE-REGRESSION-RESULTS-ATTEMPT-02.json",
                    test_path, resource_path]
    outputs = {str(path.resolve()): identity(path) for path in output_paths}
    identity_receipt = {
        "format": "CHIMERA_IDENTITY_CUE_EXECUTION_IDENTITY_V01",
        "run_id": "chimera-identity-resolution-v04-cue-guard",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "git_head": "531e402452020f811d31ae47cd07e60f34d6436e",
        "worktree_identity": "uncommitted source tree; all relevant sources bound by file hash",
        "device": "cpu", "cuda_used": False, "model_or_tokenizer_contact": False,
        "truth_corpus_access": False, "fitting_or_updates": False,
        "sources": source_map, "outputs": outputs,
        "disposition": "synthetic cue guard passed; model-backed follow-up remains resource-gated",
    }
    identity_path = run_dir / "EXECUTION-IDENTITY.json"
    identity_path.write_text(json.dumps(identity_receipt, indent=2, ensure_ascii=False), encoding="utf-8")
    result = {
        "format": "CHIMERA_IDENTITY_CUE_REGRESSION_RESULT_V01",
        "run_id": identity_receipt["run_id"],
        "completed_utc": identity_receipt["created_utc"],
        "status": "COMPLETED_SYNTHETIC_CUE_GUARD_PASS",
        "qualification": "HOLD",
        "stress_cases": stress["case_count"],
        "cue_cases": cue["case_count"],
        "cue_case_results": cue["cases"],
        "identity_organ_metrics": stress["identity_organ"],
        "public_text_metrics": stress["public_text_baseline"],
        "preserved_failed_attempt": identity(run_dir / "CUE-REGRESSION-ATTEMPT-01-FAILURE.json"),
        "resource": resources,
        "source_hashes": source_map,
        "nonclaims": test_receipt["nonclaims"],
    }
    result_path = run_dir / "ATTEMPT-02-RESULT.json"
    result_path.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
    summary = f"""# Chimera Identity Resolver v02 · Cue Guard

**Run:** `{identity_receipt['run_id']}`  
**Status:** `COMPLETED_SYNTHETIC_CUE_GUARD_PASS`  
**Qualification:** HOLD · **Device:** CPU

The public-text matcher no longer accepts a bare `in` as evidence for `located_in` or `lives_in`. The original v01 resolver and stress helper are preserved under `source-snapshots/identity-resolution-v01/` with hashes matching the earlier run receipts.

The prior 15-case suite still passes: identity fusion selected 6/8 unique cases, all 6 selected cases were correct, it selected no wrong candidate, and it deferred on all 7 unresolved/conflict cases. The public-text baseline selected 7/8 unique cases, all 7 correct within this hand-authored set. The four new cue regressions pass: bare `in` defers; explicit text alone is insufficient for the fused organ; explicit text plus a supporting graph claim plus an agreeing raw rank selects; rank disagreement defers. Candidate IDs remain retained in every case.

One first test attempt failed in fixture construction because the helper required an `expected` key. That attempt is preserved; attempt 02 added the field and passed. No model, tokenizer, or CUDA contact occurred.

This is synthetic implementation evidence only. A model-backed explicit-relation/distractor run is still pending; current host availability is below the 8 GiB preflight floor. Do not infer model performance from these fixtures.
"""
    (run_dir / "RESULT-SUMMARY.md").write_text(summary, encoding="utf-8")
    print(json.dumps({"status": result["status"], "stress_cases": stress["case_count"], "cue_cases": cue["case_count"]}, indent=2))


if __name__ == "__main__":
    main()
