"""Read-only support audit of sealed D07/D08-B TRAIN artifacts only."""
from __future__ import annotations

import hashlib
import json
import re
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parent
D07 = Path(r"C:\phoenix-target-overgraph\ssa-d07-two-axis-binding-20261018-v01")
D08B = Path(r"C:\phoenix-target-overgraph\ssa-d08-predicate-anchored-20261018-v03")
EXPECTED_D07_FINAL = "f1d11c84b9bf0155e5668ef07e55a3fd881dcba2d36dd4110c182365b382540e"
EXPECTED_D07_TRAINING_EXAMPLES = "0db5e359302954f93857f58042da6e3e4ba3889772092ac0e6665f9c437a4f71"
EXPECTED_D07_TRAINING_INPUTS = "f99e5abb0e83c93d7e762f000da8fb881074d6335452f2a7de50cbbc47eacc55"
READ_ALLOWLIST = (
    "D07/FINAL-RECEIPT.json (hash manifest only)",
    "D07/TRAINING-EXAMPLES.jsonl",
    "D07/TRAINING-INPUTS.jsonl",
    "D07/PROTOCOL.json",
    "D08B/TRAIN-INPUTS.jsonl",
    "D08B/TRAIN-SPANS.jsonl",
    "D08B/TRAIN-TARGETS.jsonl",
)


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def audit() -> dict:
    final_path = D07 / "FINAL-RECEIPT.json"
    if sha(final_path) != EXPECTED_D07_FINAL:
        raise ValueError("D07_FINAL_RECEIPT_HASH_MISMATCH")
    final = json.loads(final_path.read_text(encoding="utf-8"))
    source_files = {
        "TRAINING-EXAMPLES.jsonl": (D07 / "TRAINING-EXAMPLES.jsonl", EXPECTED_D07_TRAINING_EXAMPLES),
        "TRAINING-INPUTS.jsonl": (D07 / "TRAINING-INPUTS.jsonl", EXPECTED_D07_TRAINING_INPUTS),
    }
    for name, (path, expected) in source_files.items():
        if sha(path) != expected or final["output_hashes"].get(name) != expected:
            raise ValueError("D07_TRAIN_FILE_HASH_MISMATCH:" + name)

    examples = jsonl(source_files["TRAINING-EXAMPLES.jsonl"][0])
    inputs = jsonl(source_files["TRAINING-INPUTS.jsonl"][0])
    high_examples = [row for row in examples if row["arm"] == "high_diversity"]
    high_ids = {row["id"] for row in high_examples}
    high_inputs = [row for row in inputs if row["id"] in high_ids]
    if len(high_examples) != 64 or len(high_inputs) != 64:
        raise ValueError("D07_HIGH_DIV_TRAIN_CARDINALITY")
    input_by_id = {row["id"]: row for row in high_inputs}
    if set(input_by_id) != high_ids:
        raise ValueError("D07_HIGH_DIV_TRAIN_ID_MISMATCH")

    by_family: dict[str, list[dict]] = defaultdict(list)
    by_world: dict[str, list[dict]] = defaultdict(list)
    for row in high_examples:
        by_family[row["construction_family"]].append(row)
        by_world[row["world_id"]].append(row)
        if row.get("relation") != "TRUSTS":
            raise ValueError("UNEXPECTED_D07_TRAIN_RELATION")
    family_worlds = {family: sorted({row["world_id"] for row in rows})
                     for family, rows in by_family.items()}
    family_rows = {family: len(rows) for family, rows in by_family.items()}
    cells_ok = all(
        {(row["voice"], row["direction"]) for row in rows} ==
        {("active", 0), ("active", 1), ("passive", 0), ("passive", 1)}
        for rows in by_family.values()
    )
    if not cells_ok or any(len(worlds) != 1 for worlds in family_worlds.values()):
        raise ValueError("D07_FAMILY_WORLD_CELL_CONTRACT")
    if any(len(rows) != 4 for rows in by_family.values()):
        raise ValueError("D07_FAMILY_ROW_COUNT")

    train_texts = [input_by_id[row["id"]]["text"] for row in high_examples]
    trust_forms = sorted({word.casefold() for text in train_texts
                          for word in re.findall(r"\b[a-z]+\b", text)
                          if word.casefold() in {"trust", "trusts", "trusted", "trusting"}})
    names = {entity["name"].casefold() for row in high_inputs for entity in row["entities"]}

    d08_inputs = jsonl(D08B / "TRAIN-INPUTS.jsonl")
    d08_spans = jsonl(D08B / "TRAIN-SPANS.jsonl")
    d08_targets = jsonl(D08B / "TRAIN-TARGETS.jsonl")
    if not (len(d08_inputs) == len(d08_spans) == len(d08_targets) == 64):
        raise ValueError("D08B_TRAIN_CARDINALITY")
    d08_by_id = {row["id"]: row for row in d08_inputs}
    if set(d08_by_id) != high_ids:
        raise ValueError("D08B_NOT_SAME_D07_HIGH_DIV_ID_SET")
    if any(d08_by_id[row_id]["text"] != input_by_id[row_id]["text"] for row_id in high_ids):
        raise ValueError("D08B_TRAIN_TEXT_DIFFERS_FROM_D07_HIGH_DIV")
    if {row["id"] for row in d08_spans} != high_ids or {row["id"] for row in d08_targets} != high_ids:
        raise ValueError("D08B_TRAIN_SIDECAR_ID_MISMATCH")

    family_count = len(by_family)
    total_family_worlds = sum(len(worlds) for worlds in family_worlds.values())
    return {
        "identity": "SSA-CB-01-TRAINING-SUPPORT-AUDIT-v01",
        "status": "READ_ONLY_TRAINING_SOURCE_AUDIT",
        "evaluation_inputs_or_predictions_opened": False,
        "read_allowlist": list(READ_ALLOWLIST),
        "source_identities": {
            "D07": {"final_receipt_sha256": sha(final_path),
                    "training_examples_sha256": sha(source_files["TRAINING-EXAMPLES.jsonl"][0]),
                    "training_inputs_sha256": sha(source_files["TRAINING-INPUTS.jsonl"][0])},
            "D08B": {"train_inputs_sha256": sha(D08B / "TRAIN-INPUTS.jsonl"),
                     "train_spans_sha256": sha(D08B / "TRAIN-SPANS.jsonl"),
                     "train_targets_sha256": sha(D08B / "TRAIN-TARGETS.jsonl")},
        },
        "D07_high_diversity": {
            "rows": len(high_examples),
            "construction_family_count": family_count,
            "semantic_world_count": len(by_world),
            "family_world_combinations": total_family_worlds,
            "rows_per_family": sorted(set(family_rows.values())),
            "worlds_per_family": sorted({len(worlds) for worlds in family_worlds.values()}),
            "cells_per_family": 4,
            "active_passive_and_forward_reverse_cells_balanced": cells_ok,
            "predicate_lexical_forms_observed": trust_forms,
            "distinct_entity_names": len(names),
            "construction_family_boundary": "Exact active/passive template-pair family as declared in the frozen D07 protocol; not independently audited as 16 broad or independent grammatical transformations.",
            "family_world_counts": {family: len(worlds) for family, worlds in sorted(family_worlds.items())},
        },
        "D08B_training": {
            "rows": len(d08_inputs),
            "same_ids_and_text_as_D07_high_diversity": True,
            "TRAIN_only_files_read": True,
        },
        "proposed_floor_comparison": {
            "required_family_world_combinations": 24 * 8,
            "available_high_diversity_family_world_combinations": total_family_worlds,
            "support_ratio": round(total_family_worlds / (24 * 8), 6),
            "deficit": "The prior 64-row source does not satisfy the proposed 24-family x 8-world teaching support. A new training-only teaching corpus is required before any future fit.",
        },
    }


def main() -> None:
    result = audit()
    result["audit_script_sha256"] = sha(Path(__file__))
    output = ROOT / "TRAINING-SUPPORT-AUDIT-v01.json"
    output.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
