"""Build an allowlisted SHA-256 manifest for open R12 evidence only."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


WORKSPACE = Path(__file__).resolve().parents[6]
ROOT = WORKSPACE / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01"
RELEASE = ROOT / "revisions" / "release-12"
OUT = RELEASE / "OPEN_ARTIFACT_MANIFEST_R12.json"

ALLOWLIST = [
    "revisions/release-12/PHASE_B_R2_CONSOLIDATED_EXIT_REPORT_R12.md",
    "revisions/release-12/R12_GENERATOR_RENDERER_REPAIR_REPORT_V01.md",
    "revisions/release-12/R12_MINIMAL_DISCREPANCY_WITNESSES_V01.md",
    "revisions/release-12/ANNOTATION_POLICY_v09.md",
    "revisions/release-12/SEMANTIC_OUTPUT_SCHEMA_v05.json",
    "revisions/release-12/SCORING_SPECIFICATION_v07.md",
    "revisions/release-12/ANNOTATION_POLICY_v10.md",
    "revisions/release-12/SEMANTIC_OUTPUT_SCHEMA_v06.json",
    "revisions/release-12/SCORING_SPECIFICATION_v08.md",
    "revisions/release-12/src/generator_r12.py",
    "revisions/release-12/src/dataset_writer_r12.py",
    "revisions/release-12/src/audit_dataset_r12.py",
    "revisions/release-12/src/audit_schema_r12.js",
    "revisions/release-12/src/audit_tokenizer_r12.py",
    "revisions/release-12/src/audit_b1_semantics_r12.py",
    "revisions/release-12/src/audit_b3_integrated_names_r12.py",
    "revisions/release-12/src/audit_b7_repair_r12.py",
    "revisions/release-12/receipts/DATASET_STRUCTURAL_AUDIT_R12.json",
    "revisions/release-12/receipts/SCHEMA_VALIDATION_R12.json",
    "revisions/release-12/receipts/TOKENIZER_AUDIT_R12.json",
    "revisions/release-12/receipts/B1_SEMANTICS_AUDIT_R12.json",
    "revisions/release-12/receipts/B3_INTEGRATED_NAME_AUDIT_R12.json",
    "revisions/release-12/receipts/B7_REPAIR_AUDIT_R12.json",
    "revisions/release-12/data/train/split_manifest.json",
    "revisions/release-12/data/dev/split_manifest.json",
    "revisions/release-11/R11_ADJUDICATION_ADDENDUM_V01.md",
    "revisions/release-11/R11_DISCREPANCY_MINIMAL_WITNESSES_V01.md",
]


def main() -> None:
    entries = []
    for relative in ALLOWLIST:
        path = ROOT / relative
        if not path.is_file():
            raise SystemExit(f"missing allowlisted open artifact: {relative}")
        data = path.read_bytes()
        entries.append({
            "path": str(path),
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
            "exposure": "open research evidence; proposed authority only",
        })
    manifest = {
        "schema": "ff-kestrel-00n.open-artifact-manifest.v1",
        "run": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-12",
        "status": "open_allowlist_only",
        "artifact_count": len(entries),
        "artifacts": entries,
        "excluded_artifact_classes": [
            "blind input packets and selection keys",
            "blind annotations and private discrepancy ledgers",
            "private adjudication receipts and custody state",
            "QUAL or protected materials",
        ],
        "model_forward_executed": False,
        "qual_generated": False,
        "phase_c_authorized": False,
    }
    OUT.write_text(json.dumps(manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"manifest": str(OUT), "artifact_count": len(entries), "sha256": hashlib.sha256(OUT.read_bytes()).hexdigest()}, sort_keys=True))


if __name__ == "__main__":
    main()
