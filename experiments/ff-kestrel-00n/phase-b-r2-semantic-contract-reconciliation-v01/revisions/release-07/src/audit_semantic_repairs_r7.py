"""Compare the regenerated R7 training labels with the immutable R6 archive."""

from __future__ import annotations

import hashlib
import json
import re
from collections import Counter
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
R6 = ROOT / "revisions" / "release-06" / "data" / "train"
R7 = ROOT / "data" / "train"


def load_rows(path: Path) -> dict[str, dict[str, Any]]:
    return {x["document_id"]: x for x in (json.loads(line) for line in path.read_text(encoding="utf-8").splitlines())}


def diffs(a: Any, b: Any, prefix: str = "") -> list[str]:
    if type(a) is not type(b):
        return [prefix]
    if isinstance(a, dict):
        out: list[str] = []
        for key in sorted(set(a) | set(b)):
            out.extend(diffs(a.get(key), b.get(key), f"{prefix}.{key}" if prefix else key))
        return out
    if isinstance(a, list):
        if len(a) != len(b):
            return [prefix]
        out = []
        for i, (x, y) in enumerate(zip(a, b)):
            out.extend(diffs(x, y, f"{prefix}[{i}]"))
        return out
    return [] if a == b else [prefix]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    old_text = (R6 / "model_input.txt").read_bytes()
    new_text = (R7 / "model_input.txt").read_bytes()
    old = load_rows(R6 / "gold_annotations.jsonl")
    new = load_rows(R7 / "gold_annotations.jsonl")
    manifest = json.loads((R7 / "split_manifest.json").read_text(encoding="utf-8"))
    family_by_doc = {
        doc["document_id"]: root["family_id"]
        for root in manifest["roots"]
        for state in root["states"]
        for doc in state["documents"]
    }
    aligned = [json.loads(line) for line in (R7 / "input_alignment.jsonl").read_text(encoding="utf-8").splitlines()]
    input_lines = (R7 / "model_input.txt").read_text(encoding="utf-8").splitlines()
    text_by_doc = {row["document_id"]: input_lines[row["sequence_index"]] for row in aligned}
    old_ids, new_ids = set(old), set(new)
    if old_ids != new_ids:
        raise SystemExit("TRAIN document identity changed across R6/R7")
    if old_text != new_text:
        raise SystemExit("TRAIN English input changed across R6/R7")

    changed_docs = 0
    path_counts: Counter[str] = Counter()
    family_counts: Counter[str] = Counter()
    unexpected: list[dict[str, Any]] = []
    for doc_id in sorted(old_ids):
        before, after = old[doc_id], new[doc_id]
        paths = diffs(before, after)
        if not paths:
            continue
        changed_docs += 1
        family = family_by_doc[doc_id]
        family_counts[family] += 1
        for path in paths:
            path_counts[path.split(".")[0]] += 1
            allowed = (
                (family == "B2" and ".evidence_alternatives" in path)
                or (family == "B3" and ".temporal_scope" in path)
                or (family == "B6" and ".temporal_scope" in path)
                or (family == "B7" and ".evidence_alternatives" in path)
            )
            if not allowed:
                unexpected.append({"document_id": doc_id, "family_prefix": family, "path": path})

    if unexpected:
        raise SystemExit(json.dumps({"unexpected": unexpected[:20]}, ensure_ascii=False))

    # Parse B1's observable teaching constructions and check their relation
    # direction against the annotation records without reading latent roots.
    b1_count = 0
    b1_errors: list[str] = []
    b1_rendering_patterns = (
        re.compile(r"^The (.+?) that was (inside|contained by|beside) the (.+?) was inside the (.+?)\.$"),
        re.compile(r"^The (.+?), (inside|beside) the (.+?), was itself inside the (.+?)\.$"),
        re.compile(r"^The (.+?) (contained|was beside) the (.+?), and the (.+?) was inside the (.+?)\.$"),
    )

    def normalize_phrase(value: str) -> str:
        return re.sub(r"^(?:the)\s+", "", value, flags=re.IGNORECASE).strip().casefold()

    def cluster_for_phrase(ann: dict[str, Any], phrase: str, allow_relational_outer: bool = False) -> str | None:
        wanted = normalize_phrase(phrase)
        found = {
            mention["entity_cluster_id"]
            for mention in ann["mentions"]
            if mention["entity_cluster_id"] is not None
            and (
                normalize_phrase(mention["span"]["text"]) == wanted
                or (
                    allow_relational_outer
                    and (
                        normalize_phrase(mention["span"]["text"]).startswith(wanted + " that was ")
                        or normalize_phrase(mention["span"]["text"]).startswith(wanted + ", ")
                    )
                )
            )
        }
        return next(iter(found)) if len(found) == 1 else None

    b1_docs = 0
    legacy_inspector_phrase_count = 0
    for split in ("train", "dev"):
        split_path = ROOT / "data" / split
        manifest = json.loads((split_path / "split_manifest.json").read_text(encoding="utf-8"))
        annotations = load_rows(split_path / "gold_annotations.jsonl")
        align = [json.loads(line) for line in (split_path / "input_alignment.jsonl").read_text(encoding="utf-8").splitlines()]
        lines = (split_path / "model_input.txt").read_text(encoding="utf-8").splitlines()
        texts = {row["document_id"]: lines[row["sequence_index"]] for row in align}
        families = {
            doc["document_id"]: root["family_id"]
            for root in manifest["roots"] for state in root["states"] for doc in state["documents"]
        }
        for doc_id, ann in annotations.items():
            if families.get(doc_id) != "B1":
                continue
            b1_count += 1
            text = texts[doc_id]
            legacy_inspector_phrase_count += int("inspected" in text.casefold() or "recorded" in text.casefold())
            parsed = next((m for pattern in b1_rendering_patterns if (m := pattern.fullmatch(text))), None)
            if parsed is None:
                b1_errors.append(f"{doc_id}:unparsed_b1_surface")
                continue
            b1_docs += 1
            if len(parsed.groups()) == 4:
                item, first_rel, box, place = parsed.groups()
                first_predicate = "inside" if first_rel in {"inside", "contained by"} else "beside"
            else:
                subject, first_rel, object_or_item, *tail = parsed.groups()
                if first_rel == "contained":
                    item, box, place = object_or_item, subject, tail[-1]
                    first_predicate = "inside"
                elif first_rel == "was beside":
                    item, box, place = object_or_item, subject, tail[-1]
                    first_predicate = "beside"
                else:
                    b1_errors.append(f"{doc_id}:unsupported_b1_relation_surface")
                    continue

            records = ann["semantic_records"]
            first = next((r for r in records if r["predicate"] == first_predicate), None)
            second = next((r for r in records if r["predicate"] == "inside" and r is not first), None)
            if len(parsed.groups()) == 5 and normalize_phrase(tail[0]) != normalize_phrase(item):
                b1_errors.append(f"{doc_id}:active_containment_repeats_different_entity")
            item_cluster = cluster_for_phrase(ann, item, allow_relational_outer=True)
            box_cluster = cluster_for_phrase(ann, box)
            place_cluster = cluster_for_phrase(ann, place)
            if None in (first, second, item_cluster, box_cluster, place_cluster):
                b1_errors.append(f"{doc_id}:b1_entity_or_record_binding")
                continue
            if first_predicate == "inside":
                slots = {p["role"]: p["entity_cluster_id"] for p in first["participants"]}
                if first["directionality"] != "directed" or slots != {"theme": item_cluster, "location": box_cluster}:
                    b1_errors.append(f"{doc_id}:inside_direction_or_roles")
            else:
                participants = {p["entity_cluster_id"] for p in first["participants"]}
                if first["directionality"] != "symmetric" or participants != {item_cluster, box_cluster}:
                    b1_errors.append(f"{doc_id}:beside_direction_or_roles")
            second_slots = {p["role"]: p["entity_cluster_id"] for p in second["participants"]}
            if second["directionality"] != "directed" or second_slots != {"theme": item_cluster, "location": place_cluster}:
                b1_errors.append(f"{doc_id}:result_inside_direction_or_roles")
    if b1_errors:
        raise SystemExit(json.dumps({"b1_errors": b1_errors[:20], "b1_count": b1_count}))

    receipt = {
        "schema": "ff-kestrel-00n.semantic-repair-delta-r7.v1",
        "r6_train_gold_sha256": sha(R6 / "gold_annotations.jsonl"),
        "r7_train_gold_sha256": sha(R7 / "gold_annotations.jsonl"),
        "r6_train_input_sha256": sha(R6 / "model_input.txt"),
        "r7_train_input_sha256": sha(R7 / "model_input.txt"),
        "train_documents": len(new),
        "train_input_byte_identical": True,
        "changed_gold_documents": changed_docs,
        "changed_gold_documents_by_family_prefix": dict(sorted(family_counts.items())),
        "top_level_field_difference_counts": dict(sorted(path_counts.items())),
        "only_expected_fields_changed": True,
        "b1_documents_checked": b1_count,
        "b1_surfaces_parsed_against_observable_text": b1_docs,
        "b1_inside_directed_and_beside_symmetric": True,
        "legacy_inspector_or_recording_surface_occurrences": legacy_inspector_phrase_count,
        "b1_rendered_roles_match_records": True,
        "model_forward_executed": False,
        "qual_generated": False,
    }
    out = ROOT / "receipts" / "SEMANTIC_REPAIR_DELTA_R7.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(out), **receipt}, sort_keys=True))


if __name__ == "__main__":
    main()
