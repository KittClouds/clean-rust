"""Validate committed R10 blind annotations against the input-only packet."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

from dataset_writer_r10 import validate_annotation

ROOT = Path(__file__).resolve().parents[1]
BLIND_DIR = ROOT / "validation" / "blind-key-local"


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    packet = rows(BLIND_DIR / "R2_FRESH_BLIND_INPUT_ONLY_R10.jsonl")
    annotations = rows(BLIND_DIR / "R2_FRESH_BLIND_ANNOTATIONS_R10.jsonl")
    packet_by_id = {str(row["document_id"]): row["text"] for row in packet}
    annotation_by_id = {str(row["document_id"]): row for row in annotations}
    if len(packet_by_id) != len(packet) or len(annotation_by_id) != len(annotations):
        raise SystemExit("duplicate document ID in packet or annotation")
    if set(packet_by_id) != set(annotation_by_id):
        raise SystemExit("annotation coverage does not exactly match the frozen input packet")
    errors = []
    mentions = records = unresolved = 0
    for doc_id, text in packet_by_id.items():
        annotation = annotation_by_id[doc_id]
        if annotation.get("document_id") != doc_id:
            errors.append(f"{doc_id}:document ID mismatch")
        local_errors = validate_annotation(text, annotation)
        errors.extend(f"{doc_id}:{error}" for error in local_errors)
        mentions += len(annotation.get("mentions", []))
        records += len(annotation.get("semantic_records", []))
        unresolved += len(annotation.get("unresolved_references", []))
    if errors:
        raise SystemExit(json.dumps({"error_count": len(errors), "first_errors": errors[:30]}))

    receipt = {
        "schema": "ff-kestrel-00n.r9-blind-annotation-integrity.v1",
        "documents": len(annotations),
        "mentions": mentions,
        "semantic_records": records,
        "unresolved_mentions": unresolved,
        "packet_sha256": sha(BLIND_DIR / "R2_FRESH_BLIND_INPUT_ONLY_R10.jsonl"),
        "annotation_sha256": sha(BLIND_DIR / "R2_FRESH_BLIND_ANNOTATIONS_R10.jsonl"),
        "exact_utf8_spans_references_and_record_structure": "pass",
        "model_forward_executed": False,
        "target_comparison_performed": False,
        "qual_generated": False,
    }
    out = ROOT / "validation" / "adjudication-local" / "R10_BLIND_ANNOTATION_INTEGRITY.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
