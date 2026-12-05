"""Build public reproducibility and SHA-256 manifests for the partial Phase B run."""

import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
EXCLUDED = {
    "SHA256_MANIFEST.json",
    "validation/blind-key-local/BLIND_CROSSWALK.jsonl",
    "validation/blind-key-local/blind_packet.jsonl",
    "validation/blind-key-local/validator_blind_annotations.jsonl",
    "validation/blind-key-local/BLIND_AMBIGUITIES.jsonl",
    "validation/blind-key-local/BLIND_RECONCILIATION.jsonl",
    "validation/blind-key-local/BLIND_RECONCILIATION.md",
}


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    audit = json.loads((ROOT / "validation" / "INTEGRITY_AUDIT.json").read_text(encoding="utf-8"))
    tokenizer = json.loads((ROOT / "validation" / "TOKENIZER_PREFLIGHT.json").read_text(encoding="utf-8"))
    source_paths = sorted((ROOT / "src").glob("*.py"))
    source = [{"path": str(p.relative_to(ROOT)), "bytes": p.stat().st_size, "sha256": sha(p)} for p in source_paths]
    receipt = {
        "schema": "ff-kestrel-00n.phase-b-reproducibility-receipt.v1",
        "run_id": "FF-KESTREL-00N-PB-TEACHING-20261128-01",
        "recorded_at_utc": datetime.now(timezone.utc).isoformat(),
        "status": "PARTIAL_NOT_FROZEN",
        "python_runtime": __import__("platform").python_version(),
        "model_execution": False,
        "feature_extraction": False,
        "head_training": False,
        "backbone_updates": 0,
        "qualification_materials_generated_or_opened": False,
        "split_totals": audit["split_summary"],
        "structural_audit": {
            "status": "PASS_STRUCTURAL_CHECKS",
            "raw_rows": audit["checks"]["raw_text_only_model_input_rows"],
            "exact_input_duplicates": audit["checks"]["exact_input_duplicates_across_open_splits"],
            "proper_name_overlap": audit["checks"]["proper_name_overlap_train_dev"],
            "construction_id_overlap": audit["checks"]["construction_id_overlap_train_dev"],
            "typed_surface_skeleton_overlap": audit["checks"]["typed_surface_skeleton_overlap_train_dev_by_family"],
        },
        "tokenizer_preflight": {
            "tokenizer_sha256": tokenizer["tokenizer_sha256"],
            "tokenizer_runtime": tokenizer["tokenizer_runtime"],
            "max_tokens": tokenizer["max_tokens"],
            "train_max": tokenizer["splits"]["train"]["max_tokens"],
            "dev_max": tokenizer["splits"]["dev"]["max_tokens"],
            "model_forward": False,
        },
        "independent_review": {
            "documents_reviewed": 64,
            "review_scope": "blind English-first DEV sample only; not human gold adjudication",
            "every_sampled_item_has_recorded_difference": True,
            "status": "UNRESOLVED_DIFFERENCES; GOLD_NOT_ACCEPTED",
        },
        "custody": "BLOCKED_NO_NAMED_AUTHORIZED_PHASE_B_CUSTODIAN_OR_RUN_BOUND_GRANT",
        "source_hashes": source,
        "dataset_file_hashes": audit["files"],
    }
    (ROOT / "REPRODUCIBILITY_RECEIPT.json").write_text(json.dumps(receipt, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    manifest_rows = []
    for path in sorted(ROOT.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(ROOT).as_posix()
        if rel in EXCLUDED or "blind-key-local" in path.parts or "__pycache__" in path.parts:
            continue
        manifest_rows.append({"path": rel, "bytes": path.stat().st_size, "sha256": sha(path)})
    manifest = {
        "schema": "ff-kestrel-00n.phase-b-public-artifact-sha256-manifest.v1",
        "run_id": "FF-KESTREL-00N-PB-TEACHING-20261128-01",
        "excludes": sorted(EXCLUDED),
        "files": manifest_rows,
    }
    (ROOT / "SHA256_MANIFEST.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"public_files_hashed": len(manifest_rows), "source_files": len(source),
                      "status": receipt["status"]}, indent=2))


if __name__ == "__main__":
    main()
