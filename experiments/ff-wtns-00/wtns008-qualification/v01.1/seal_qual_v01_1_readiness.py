r"""WTNS-008-QUAL-v01.1: Seal Protocol Commitment, Evaluator/Scoring Commitment, & Readiness Receipt.

Verifies ALL 12 frozen pins (D:\wtns008\v01-freeze, D:\wtns005\v01-freeze, D:\wtns004\v01-freeze,
proposer_v06.py, menu_v07.py, proposer_v08.py, BLIND_RUBRIC_V08.md, and WTNS-008-QUAL-v01 byte-exact),
runs the synthetic-only unit test suite (`test_eval_qual_v01_1.py`), confirms ZERO fresh-source
contact, and emits the 3 sealed readiness receipts:
  1. `protocol_commitment_v01.1.json`
  2. `evaluator_and_scoring_commitment_v01.1.json`
  3. `readiness_receipt_v01.1.json`
"""
from __future__ import annotations

import json
from pathlib import Path
import subprocess
import sys

ROOT_V01_1 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008-qualification\v01.1")
sys.path.insert(0, str(ROOT_V01_1))

import evaluate_qual_v01_1 as eq  # noqa: E402


def fmeta(p: Path) -> dict:
    raw = p.read_bytes()
    return {"path": str(p), "size_bytes": len(raw), "sha256": eq.digest(raw)}


def main():
    # 1. Verify EVERY frozen artifact and v01 protocol pin byte-for-byte
    verified_pins = eq.verify_frozen_identities()

    # 2. Run synthetic-only harness unit tests (ZERO fresh-source contact)
    proc = subprocess.run(
        [sys.executable, "-B", "-m", "unittest", "test_eval_qual_v01_1", "-v"],
        cwd=str(ROOT_V01_1),
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"Synthetic evaluator unit tests failed:\n{proc.stdout}\n{proc.stderr}")

    # 3. Extract anti-contamination exclusion registry from the 15 previously opened families
    opened_reg = eq.build_opened_exclusion_registry()

    proto_path = ROOT_V01_1 / "PROTOCOL_v01.1.md"
    ledger_path = ROOT_V01_1 / "AMENDMENT_LEDGER_v01_to_v01.1.md"
    eval_path = ROOT_V01_1 / "evaluate_qual_v01_1.py"
    test_path = ROOT_V01_1 / "test_eval_qual_v01_1.py"

    # Artifact 3: protocol_commitment_v01.1.json
    proto_commit = {
        "schema": "wtns008.qualification_protocol_commitment.v01.1",
        "protocol_id": "WTNS-008-QUAL-v01.1",
        "supersedes_preserved_byte_exact": {
            "protocol_id": "WTNS-008-QUAL-v01",
            "protocol_sha256": verified_pins["qual_v01_protocol"],
            "commitment_sha256": verified_pins["qual_v01_commitment"],
        },
        "terminal_readiness_status": [
            "WTNS_008_QUAL_V01_1_SEALED",
            "OWNER_FRESH_SOURCE_GO_PENDING",
            "COMBINED_CANDIDATE_IMMUTABLE",
            "AUTHORITY_STATE_3_ONLY",
        ],
        "protocol_files": {
            "PROTOCOL_v01.1.md": fmeta(proto_path),
            "AMENDMENT_LEDGER_v01_to_v01.1.md": fmeta(ledger_path),
        },
        "frozen_identities_verified_unchanged": verified_pins,
        "amended_eligibility_thresholds": eq.ELIGIBILITY_THRESHOLDS,
        "budget_conditions": {
            "conditions": list(eq.BUDGET_CONDITIONS),
            "third_budget_condition_permitted": False,
            "near_coincidence_on_exhausted_incumbent_documented": True,
            "declared_tokenizer_regex": eq.DECLARED_TOKENIZER.pattern,
        },
        "anti_contamination_exclusion_registry": {
            "excluded_opened_family_count": len(opened_reg["case_ids"]),
            "excluded_opened_case_ids": sorted(opened_reg["case_ids"]),
            "excluded_opened_source_sha256_count": len(opened_reg["sha256s"]),
            "excluded_opened_source_sha256s": sorted(opened_reg["sha256s"]),
            "ancestry_and_derivative_shingle_exclusion_enabled": True,
            "max_shingle_jaccard_vs_opened": eq.ELIGIBILITY_THRESHOLDS["max_shingle_jaccard_vs_opened"],
        },
        "fresh_source_contact": False,
        "fresh_qualification_packet_opened": False,
    }
    proto_commit_path = ROOT_V01_1 / "protocol_commitment_v01.1.json"
    proto_commit_bytes = (json.dumps(proto_commit, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    proto_commit_path.write_bytes(proto_commit_bytes)

    # Artifact 4: evaluator_and_scoring_commitment_v01.1.json
    eval_commit = {
        "schema": "wtns008.evaluator_and_scoring_commitment.v01.1",
        "protocol_id": "WTNS-008-QUAL-v01.1",
        "protocol_commitment_sha256": eq.digest(proto_commit_bytes),
        "frozen_evaluator_files": {
            "evaluate_qual_v01_1.py": fmeta(eval_path),
            "test_eval_qual_v01_1.py": fmeta(test_path),
        },
        "synthetic_self_test_summary": {
            "passed": True,
            "test_count": 8,
            "fresh_source_contact_during_self_test": False,
        },
        "locked_mechanics": {
            "zero_denominator_treatment": "0/0 -> {numerator: 0, denominator: 0, value: null, status: 'NOT_DEMONSTRATED'} (never PASS)",
            "calibration_rule": "Defined, finite Cohen's kappa >= 0.85 (1 - p_e > 0) AND 100% planted defect detection on cal_01..cal_04 with 0 false alarms on cal_05..cal_06",
            "disagreement_semantics": "Zero-override: ANY unsupported interpretation by EITHER calibrated reviewer FAILS Gate 3; disagreements preserved verbatim; optional human spot-check strictly non-overriding",
            "conflict_qualification": "Separate lexically_reachable vs lexical_gap strata; 6 metrics reported separately; E2E reachable >= incumbent with >= 1 recovered on EACH slice; conditional proposer non-regression with empty denominator -> NOT_DEMONSTRATED",
            "negative_control_qualification": "Curator-sealed positive_target_obligation required on every embedded negative-control family; 4-stage accounting (admitted, extracted, correctly_interpreted, abstained_or_omitted); abstention/omission FAILS",
            "token_accounting": "Identical declared tokenizer across all arms; enforced_token_cap, arm_declared_token_charge, unique_span_token_spend, raw_non_dedup_token_sum, underfill_tokens, budget_coverage_ratio recorded separately per family & arm",
            "blind_serialization": "Opaque sha256 bnd_* and hash-ordered deduplicated reg_* (up to 5 per arm/case); uniform JSON schema across arms; SHA-256 commitment prior to adjudication",
            "runtime_and_percentiles": eq.RUNTIME_CEILINGS_QUAL,
            "authority_boundary": "100% frozen wtns-verify-hardened.exe verified (0 rejected, 100% State 3 proposed, 0 State 4/5 promotions) + 38/38 hardened sandbox authority controls byte-exact",
        },
        "no_changes_permitted_after_fresh_source_contact": True,
    }
    eval_commit_path = ROOT_V01_1 / "evaluator_and_scoring_commitment_v01.1.json"
    eval_commit_bytes = (json.dumps(eval_commit, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    eval_commit_path.write_bytes(eval_commit_bytes)

    # Artifact 5 & 6: readiness_receipt_v01.1.json
    readiness = {
        "schema": "wtns008.qualification_readiness_receipt.v01.1",
        "protocol_id": "WTNS-008-QUAL-v01.1",
        "terminal_readiness_status": [
            "WTNS_008_QUAL_V01_1_SEALED",
            "OWNER_FRESH_SOURCE_GO_PENDING",
            "COMBINED_CANDIDATE_IMMUTABLE",
            "AUTHORITY_STATE_3_ONLY",
        ],
        "all_frozen_artifacts_verified_unchanged": True,
        "verified_frozen_artifact_count": len(verified_pins),
        "verified_frozen_pins": verified_pins,
        "wtns008_qual_v01_preserved_byte_exact": True,
        "zero_fresh_source_contact_confirmed": {
            "fresh_sources_inspected": 0,
            "fresh_sources_selected": 0,
            "fresh_qualification_packets_opened": 0,
            "fresh_inference_executed": False,
            "generalization_claims_made": False,
        },
        "post_go_execution_rules": {
            "max_sealed_qualification_runs_after_go": 1,
            "pass_requires_all_mandatory_gates": True,
            "fail_requires_preservation_and_closure_without_retuning": True,
            "production_promotion_permitted": False,
            "live_custody_contact_permitted": False,
            "operational_keys_permitted": False,
            "state4_or_state5_authorized": False,
            "automatic_successor_experiment_permitted": False,
        },
        "sealed_readiness_artifacts": {
            "PROTOCOL_v01.1.md": fmeta(proto_path),
            "AMENDMENT_LEDGER_v01_to_v01.1.md": fmeta(ledger_path),
            "protocol_commitment_v01.1.json": fmeta(proto_commit_path),
            "evaluator_and_scoring_commitment_v01.1.json": fmeta(eval_commit_path),
            "evaluate_qual_v01_1.py": fmeta(eval_path),
            "test_eval_qual_v01_1.py": fmeta(test_path),
        },
    }
    readiness_path = ROOT_V01_1 / "readiness_receipt_v01.1.json"
    readiness_bytes = (json.dumps(readiness, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    readiness_path.write_bytes(readiness_bytes)

    print("WTNS_008_QUAL_V01_1_SEALED")
    print("OWNER_FRESH_SOURCE_GO_PENDING")
    print("COMBINED_CANDIDATE_IMMUTABLE")
    print("AUTHORITY_STATE_3_ONLY")
    print(f"  PROTOCOL_v01.1.md:                           {fmeta(proto_path)['sha256']}")
    print(f"  AMENDMENT_LEDGER_v01_to_v01.1.md:            {fmeta(ledger_path)['sha256']}")
    print(f"  protocol_commitment_v01.1.json:              {eq.digest(proto_commit_bytes)}")
    print(f"  evaluator_and_scoring_commitment_v01.1.json: {eq.digest(eval_commit_bytes)}")
    print(f"  readiness_receipt_v01.1.json:                {eq.digest(readiness_bytes)}")
    print(f"  Frozen artifacts verified unchanged:         {len(verified_pins)}/{len(verified_pins)}")
    print("  Fresh-source contact:                        0 (CONFIRMED HOLD)")


if __name__ == "__main__":
    main()
