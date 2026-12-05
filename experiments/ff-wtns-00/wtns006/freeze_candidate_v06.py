"""Freeze the qualified WTNS-006 v01 candidate (`obligation_ranked_k8`) and verify parent immutability."""
from hashlib import sha256
import json
from pathlib import Path
import sys

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT_WTNS005_QUAL))

from contract import PINS, arm_manifests, load, require  # noqa: E402


def pin_file(path: Path) -> dict:
    raw = path.read_bytes()
    return {
        "path": str(path),
        "size_bytes": len(raw),
        "sha256": sha256(raw).hexdigest(),
    }


def main():
    # 1. Verify frozen WTNS-004 and WTNS-005 manifests & binaries are 100% untouched!
    arm_manifests()

    art = ROOT_WTNS006 / "artifacts"
    ablation = load(art / "wtns006_ablation_results_v01.json")
    blind = load(art / "blind_semantic_score_v01.json")
    auth = load(art / "authority_replay_v06.json")

    # 2. Enforce quantitative freeze gates on normal-input slices (oracle excluded from gate!)
    cand = "obligation_ranked_k8"
    prim_m = ablation["slices"]["wtns005_primary_matched"]["arms"]
    prim_f = ablation["slices"]["wtns005_primary_full"]["arms"]
    s003 = ablation["slices"]["wtns003_full"]["arms"]
    s004 = ablation["slices"]["wtns004_full"]["arms"]
    blind_f = blind["slices"]["wtns005_primary_full"]["summary_by_arm"]

    require(prim_m[cand]["excerpts_typed_cited"] > prim_m["frozen_lexical"]["excerpts_typed_cited"], "matched typed recall gate")
    require(prim_f[cand]["excerpts_typed_cited"] > prim_f["frozen_lexical"]["excerpts_typed_cited"], "full typed recall gate")
    require(prim_f[cand]["byte_precision"] > prim_f["whole_region_echo"]["byte_precision"], "full precision vs echo gate")
    require(prim_m[cand]["byte_precision"] > prim_m["whole_region_echo"]["byte_precision"], "matched precision vs echo gate")
    require(s003[cand]["byte_precision"] > s003["whole_region_echo"]["byte_precision"], "wtns003 precision vs echo gate")
    require(s004[cand]["byte_precision"] > s004["whole_region_echo"]["byte_precision"], "wtns004 precision vs echo gate")
    require(s003[cand]["conflict_typed_cited"] == 1 and s004[cand]["conflict_typed_cited"] == 1, "admitted conflict typed recall gate")
    require(blind_f[cand]["unsupported_interpretation_rate"] == 0.0, "blinded unsupported interpretation gate")
    require(blind_f[cand]["polarity_regression_count"] == 0, "blinded polarity regression gate")
    require(auth["passes"]["hardened"] == 38, "38/38 hardened sandbox authority controls gate")

    source_files = [
        "proposer_v06.py",
        "trace_loss_7stage.py",
        "evaluate_v06.py",
        "score_blind_review_v06.py",
        "test_proposer_v06.py",
        "freeze_candidate_v06.py",
    ]
    receipt_files = [
        "artifacts/step1_7stage_loss_trace.json",
        "artifacts/wtns006_ablation_results_v01.json",
        "artifacts/blind_review_commitment_v01.json",
        "artifacts/blind_review_input_v01.json",
        "artifacts/blind_judgments_v01.json",
        "artifacts/blind_semantic_score_v01.json",
        "artifacts/authority_replay_v06.json",
    ]

    pinned_sources = {name: pin_file(ROOT_WTNS006 / name) for name in source_files}
    pinned_receipts = {name: pin_file(ROOT_WTNS006 / name) for name in receipt_files}

    manifest = {
        "schema": "wtns006.candidate_freeze.v1",
        "disposition": "WTNS_006_DEV_CANDIDATE_FROZEN_OBLIGATION_RANKED_K8",
        "frozen_candidate_arm": cand,
        "rejected_arm_note": "obligation_inventory_bundles (K=12) was NOT frozen: failed echo precision gate on primary/WTNS-003/WTNS-004 and incurred 1/6 unsupported interpretation (false-positive conflict synthesis on r03) in blinded review.",
        "parent_pins_verified_unchanged": {str(k): v for k, v in PINS.items()},
        "authority_boundary": {
            "proposer_state": "State 3 (proposed only)",
            "state4_promotions": 0,
            "state5_promotions": 0,
            "hardened_verifier_sandbox_controls": auth["passes"]["hardened"],
            "live_custody_integration": False,
            "fresh_qualification_initiated": False,
            "neural_models_added": False,
        },
        "source_files": pinned_sources,
        "receipts": pinned_receipts,
    }
    canonical = json.dumps(manifest, sort_keys=True, separators=(",", ":")).encode("utf-8")
    manifest["manifest_sha256"] = sha256(canonical).hexdigest()

    out_path = art / "wtns006_candidate_freeze_v01.json"
    out_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"DISPOSITION: {manifest['disposition']}")
    print(f"FROZEN_CANDIDATE_ARM: {cand}")
    print(f"MANIFEST_SHA256: {manifest['manifest_sha256']}")
    print(f"WRITTEN: {out_path}")


if __name__ == "__main__":
    main()
