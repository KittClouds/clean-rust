"""Commit and verify the independently annotated R12 blind partitions.

This script uses only the frozen blind panel, its partition inputs, reviewer
annotations, and their receipts. It deliberately does not read generated gold.
"""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PRIVATE = ROOT / "validation" / "blind-key-local"
OUT_DIR = ROOT / "validation" / "adjudication-local"
PARTS = ("A", "B", "C")


def load_rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    full_panel_path = PRIVATE / "R2_FRESH_BLIND_INPUT_ONLY_R12.jsonl"
    full_panel = load_rows(full_panel_path)
    full_ids = [str(row["document_id"]) for row in full_panel]
    if len(full_ids) != len(set(full_ids)):
        raise SystemExit("duplicate document ID in frozen full panel")

    annotation_by_id: dict[str, dict] = {}
    input_ids_seen: set[str] = set()
    partition_receipts: dict[str, dict] = {}
    partition_input_hashes: dict[str, str] = {}
    for part in PARTS:
        input_path = PRIVATE / f"R12_BLIND_INPUT_PART_{part}.jsonl"
        annotation_path = PRIVATE / f"R12_BLIND_ANNOTATIONS_PART_{part}.jsonl"
        receipt_candidates = [
            PRIVATE / f"R12_BLIND_ANNOTATIONS_PART_{part}.receipt.json",
            PRIVATE / f"R12_BLIND_ANNOTATIONS_PART_{part}_RECEIPT.json",
        ]
        receipt_path = next((path for path in receipt_candidates if path.exists()), None)
        if receipt_path is None:
            raise SystemExit(f"missing partition {part} receipt")
        part_input = load_rows(input_path)
        part_annotations = load_rows(annotation_path)
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        part_ids = [str(row["document_id"]) for row in part_input]
        annotation_ids = [str(row["document_id"]) for row in part_annotations]
        if len(part_ids) != len(set(part_ids)) or len(annotation_ids) != len(set(annotation_ids)):
            raise SystemExit(f"duplicate IDs in partition {part}")
        if part_ids != annotation_ids:
            raise SystemExit(f"partition {part} annotation coverage/order mismatch")
        if input_ids_seen.intersection(part_ids):
            raise SystemExit(f"partition {part} overlaps an earlier partition")
        input_ids_seen.update(part_ids)
        expected_hash = receipt.get("output_sha256")
        if expected_hash is None:
            expected_hash = receipt.get("output_sha256")
        if expected_hash != sha256(annotation_path):
            raise SystemExit(f"partition {part} annotation hash does not match its receipt")
        for row in part_annotations:
            annotation_by_id[str(row["document_id"])] = row
        partition_receipts[part] = {
            "annotation_path": str(annotation_path),
            "receipt_path": str(receipt_path),
            "annotation_sha256": sha256(annotation_path),
            "input_sha256": sha256(input_path),
            "documents": len(part_annotations),
        }
        partition_input_hashes[part] = sha256(input_path)

    if input_ids_seen != set(full_ids):
        raise SystemExit("partition union differs from frozen full panel")
    if set(annotation_by_id) != set(full_ids):
        raise SystemExit("annotation union differs from frozen full panel")

    out_path = PRIVATE / "R2_FRESH_BLIND_ANNOTATIONS_R12.jsonl"
    out_path.write_text(
        "".join(json.dumps(annotation_by_id[doc_id], ensure_ascii=False, sort_keys=True) + "\n" for doc_id in full_ids),
        encoding="utf-8",
    )
    receipt = {
        "schema": "ff-kestrel-00n.r12-blind-annotation-merge.v1",
        "status": "predictions_committed_before_target_comparison",
        "document_count": len(full_ids),
        "partition_counts": {part: partition_receipts[part]["documents"] for part in PARTS},
        "partition_disjoint_union_equals_full_panel": True,
        "full_panel_sha256": sha256(full_panel_path),
        "partition_receipts": partition_receipts,
        "annotation_path": str(out_path),
        "annotation_sha256": sha256(out_path),
        "target_comparison_performed": False,
        "qual_generated": False,
        "model_forward_executed": False,
    }
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    receipt_path = OUT_DIR / "R12_BLIND_ANNOTATION_MERGE_COMMIT.json"
    receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
