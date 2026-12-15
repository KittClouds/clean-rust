"""Compare release-06 targets with archived release-05 targets for scoped repairs."""

from __future__ import annotations

import json
from collections import Counter
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
OLD = ROOT / "revisions" / "release-05" / "data"
NEW = ROOT / "data"
OUT = ROOT / "receipts" / "SEMANTIC_REPAIR_DELTA_R6.json"
ALLOWED = {"temporal_scope", "attribution", "evidence_alternatives"}


def rows(path: Path) -> dict[str, dict[str, Any]]:
    return {x["document_id"]: x for x in map(json.loads, path.read_text(encoding="utf-8").splitlines())}


def main() -> None:
    families: dict[str, str] = {}
    for split in ("train", "dev"):
        old_manifest = json.loads((OLD / split / "split_manifest.json").read_text(encoding="utf-8"))
        new_manifest = json.loads((NEW / split / "split_manifest.json").read_text(encoding="utf-8"))
        if len(old_manifest["roots"]) != len(new_manifest["roots"]):
            raise SystemExit(f"root count changed in {split}")
        old_text = (OLD / split / "model_input.txt").read_bytes()
        new_text = (NEW / split / "model_input.txt").read_bytes()
        old_align = (OLD / split / "input_alignment.jsonl").read_bytes()
        new_align = (NEW / split / "input_alignment.jsonl").read_bytes()
        if old_text != new_text or old_align != new_align:
            raise SystemExit(f"non-gold input changed in {split}")
        for root in new_manifest["roots"]:
            for state in root["states"]:
                for doc in state["documents"]:
                    families[doc["document_id"]] = root["family_id"]

        old_gold = rows(OLD / split / "gold_annotations.jsonl")
        new_gold = rows(NEW / split / "gold_annotations.jsonl")
        if set(old_gold) != set(new_gold):
            raise SystemExit(f"document ID population changed in {split}")
        for document_id in old_gold:
            old_row, new_row = old_gold[document_id], new_gold[document_id]
            for key in old_row:
                if key != "semantic_records" and old_row[key] != new_row[key]:
                    raise SystemExit(f"unexpected non-record annotation change: {split}/{document_id}/{key}")
            old_records = {x["record_id"]: x for x in old_row["semantic_records"]}
            new_records = {x["record_id"]: x for x in new_row["semantic_records"]}
            if set(old_records) != set(new_records):
                raise SystemExit(f"record ID population changed: {split}/{document_id}")
            for record_id in old_records:
                old_record, new_record = old_records[record_id], new_records[record_id]
                for key in old_record:
                    if key in ALLOWED:
                        continue
                    if old_record[key] != new_record[key]:
                        raise SystemExit(f"unexpected semantic field change: {split}/{document_id}/{record_id}/{key}")

    delta = Counter()
    changed_docs = Counter()
    changed_fields_by_family: dict[str, Counter[str]] = {f"B{i}": Counter() for i in range(1, 9)}
    for split in ("train", "dev"):
        old_gold = rows(OLD / split / "gold_annotations.jsonl")
        new_gold = rows(NEW / split / "gold_annotations.jsonl")
        for document_id in old_gold:
            doc_fields = Counter()
            old_records = {x["record_id"]: x for x in old_gold[document_id]["semantic_records"]}
            new_records = {x["record_id"]: x for x in new_gold[document_id]["semantic_records"]}
            for record_id in old_records:
                for field in ALLOWED:
                    if old_records[record_id][field] != new_records[record_id][field]:
                        doc_fields[field] += 1
            if doc_fields:
                family = families[document_id]
                changed_docs[family] += 1
                for field, count in doc_fields.items():
                    delta[(family, field)] += count
                    changed_fields_by_family[family][field] += count

    expected_families = {"B1", "B2", "B3", "B7"}
    unexpected_families = {family for family, _field in delta} - expected_families
    if unexpected_families:
        raise SystemExit(f"unexpectedly changed target families: {sorted(unexpected_families)}")
    receipt = {
        "schema": "ff-kestrel-00n.semantic-repair-delta.v1",
        "release_id": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-06",
        "status": "pass_scoped_target_repairs_only",
        "old_release": "release-05",
        "new_release": "release-06",
        "non_gold_input_and_alignment_identical_to_old_release": True,
        "changed_annotation_families": sorted({family for family, _field in delta}),
        "changed_documents_by_family": dict(changed_docs),
        "record_field_deltas_by_family": {f: dict(c) for f, c in changed_fields_by_family.items() if c},
        "total_record_field_deltas": sum(delta.values()),
        "allowed_changed_fields": sorted(ALLOWED),
        "other_target_fields_changed": False,
        "model_forward_executed": False,
        "training_updates": 0,
    }
    OUT.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
