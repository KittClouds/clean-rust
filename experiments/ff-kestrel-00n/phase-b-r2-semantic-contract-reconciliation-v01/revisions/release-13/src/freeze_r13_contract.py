"""Freeze v10/v6/v8 and the deterministic R13 generator before generation."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


R13 = Path(__file__).resolve().parents[1]
R12 = R13.parent / "release-12"
SOURCE = R12 / "src"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    copies = {
        "ANNOTATION_POLICY_v10.md": R12 / "ANNOTATION_POLICY_v10.md",
        "SEMANTIC_OUTPUT_SCHEMA_v06.json": R12 / "SEMANTIC_OUTPUT_SCHEMA_v06.json",
        "SCORING_SPECIFICATION_v08.md": R12 / "SCORING_SPECIFICATION_v08.md",
    }
    for name, source in copies.items():
        target = R13 / name
        if target.exists():
            raise SystemExit(f"refusing to overwrite frozen R13 contract: {target}")
        target.write_bytes(source.read_bytes())

    generator = (SOURCE / "generator_r12.py").read_text(encoding="utf-8")
    replacements = {
        'SCHEMA_VERSION = "ff-kestrel-00n.semantic-output.v5"':
            'SCHEMA_VERSION = "ff-kestrel-00n.semantic-output.v6"',
        'RELEASE_ID = "FF-KESTREL-00N-PB-R2-TEACHING-20261129-12"':
            'RELEASE_ID = "FF-KESTREL-00N-PB-R2-TEACHING-20261129-13"',
    }
    for old, new in replacements.items():
        if generator.count(old) != 1:
            raise SystemExit(f"expected one generator anchor, found {generator.count(old)}: {old}")
        generator = generator.replace(old, new)
    generator_path = R13 / "src" / "generator_r13.py"
    writer_path = R13 / "src" / "dataset_writer_r13.py"
    writer = (SOURCE / "dataset_writer_r12.py").read_text(encoding="utf-8")
    if "from generator_r12 import" not in writer:
        raise SystemExit("dataset writer import anchor changed")
    writer = writer.replace("from generator_r12 import", "from generator_r13 import", 1)
    generator_path.write_text(generator, encoding="utf-8", newline="\n")
    writer_path.write_text(writer, encoding="utf-8", newline="\n")

    frozen = [R13 / name for name in copies]
    frozen.extend([generator_path, writer_path])
    receipt = {
        "schema": "ff-kestrel-00n.r13-preblind-freeze.v1",
        "status": "frozen_before_regeneration_and_blind_review",
        "run_id": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-13",
        "contracts": {
            "annotation_policy": "v10",
            "output_schema": "v6",
            "scoring_specification": "v8",
        },
        "generation": {
            "roots": {"train": 800, "dev": 160},
            "root_seed_schedule": "preserved R12 root schedule; R13 document IDs versioned",
            "audit_roots_per_family_split": 4,
            "audit_family_count": 8,
            "audit_document_count": 256,
            "selection": "deterministic hash over split/family/root ID, excluding prior reviewed DEV roots",
        },
        "qualification": {
            "generated": False,
            "accessed": False,
            "protected_evaluation_opened": False,
        },
        "model_execution": False,
        "frozen_sha256": {p.name: digest(p) for p in frozen},
    }
    receipt_path = R13 / "receipts" / "PREBLIND_FREEZE_R13.json"
    receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(receipt_path), "hashes": receipt["frozen_sha256"]}, sort_keys=True))


if __name__ == "__main__":
    main()
