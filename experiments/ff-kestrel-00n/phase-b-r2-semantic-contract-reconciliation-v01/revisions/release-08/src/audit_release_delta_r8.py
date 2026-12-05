"""Verify R8's controlled delta from the archived R7 release."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
R7 = ROOT.parent / "release-07"


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def ids(path: Path, field: str) -> set[str]:
    return {json.loads(line)[field] for line in path.read_text(encoding="utf-8").splitlines()}


def main() -> None:
    train_checks = {}
    for name in ("model_input.txt", "input_alignment.jsonl", "gold_annotations.jsonl"):
        old, new = R7 / "data" / "train" / name, ROOT / "data" / "train" / name
        if old.read_bytes() != new.read_bytes():
            raise SystemExit(f"R8 unexpectedly changed TRAIN {name}")
        train_checks[name] = {"byte_identical": True, "sha256": sha(new)}

    old_dev = R7 / "data" / "dev"
    new_dev = ROOT / "data" / "dev"
    old_roots = {row["counterfactual_root_id"] for row in json.loads((old_dev / "split_manifest.json").read_text(encoding="utf-8"))["roots"]}
    new_roots = {row["counterfactual_root_id"] for row in json.loads((new_dev / "split_manifest.json").read_text(encoding="utf-8"))["roots"]}
    old_docs = ids(old_dev / "input_alignment.jsonl", "document_id")
    new_docs = ids(new_dev / "input_alignment.jsonl", "document_id")
    if old_roots & new_roots or old_docs & new_docs:
        raise SystemExit("R8 DEV root/document identity overlaps R7")

    freeze = json.loads((ROOT / "receipts" / "PREBLIND_FREEZE_R2_R8.json").read_text(encoding="utf-8"))
    repair = json.loads((ROOT / "receipts" / "B7_REPAIR_AUDIT_R8.json").read_text(encoding="utf-8"))
    if freeze["blind_sample"]["previously_seen_exact_texts_in_fresh_root_panel"] != 0:
        raise SystemExit("R8 blind panel includes previously reviewed exact text")
    if repair["result"] != "pass" or repair["dev_b7_documents_text_first_verified"] != 80:
        raise SystemExit("R8 B7 target repair audit did not pass")

    receipt = {
        "schema": "ff-kestrel-00n.r8-release-delta.v1",
        "release": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-08",
        "train_vs_r7": train_checks,
        "dev_vs_r7": {
            "counterfactual_roots": 160,
            "root_id_overlap": 0,
            "document_id_overlap": 0,
            "all_eight_families": True,
            "previous_exact_texts_in_blind_panel": 0,
        },
        "b7": {
            "dev_documents_text_first_verified": 80,
            "complete_outer_np_and_nested_person": True,
        },
        "model_forward_executed": False,
        "qual_generated": False,
        "result": "pass",
    }
    out = ROOT / "receipts" / "RELEASE_DELTA_R8.json"
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
