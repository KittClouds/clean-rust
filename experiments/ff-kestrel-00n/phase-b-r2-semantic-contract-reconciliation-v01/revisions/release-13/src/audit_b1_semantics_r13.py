"""Text-first B1 direction and mention-boundary audit for R12."""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]


def load_rows(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def main() -> None:
    checked = 0
    errors: list[str] = []
    patterns = (
        re.compile(r"^The (.+?) that was (inside|contained by|beside) the (.+?) was (?:itself )?inside the (.+?)\.$"),
        re.compile(r"^The (.+?) (contained|was beside) the (.+?), and the (.+?) was inside the (.+?)\.$"),
    )
    for split in ("train", "dev"):
        base = ROOT / "data" / split
        manifest = json.loads((base / "split_manifest.json").read_text(encoding="utf-8"))
        texts = (base / "model_input.txt").read_text(encoding="utf-8").splitlines()
        alignment = load_rows(base / "input_alignment.jsonl")
        annotations = {row["document_id"]: row for row in load_rows(base / "gold_annotations.jsonl")}
        family_by_doc = {
            doc["document_id"]: root["family_id"]
            for root in manifest["roots"] for state in root["states"] for doc in state["documents"]
        }
        text_by_doc = {row["document_id"]: texts[row["sequence_index"]] for row in alignment}
        for doc_id, annotation in annotations.items():
            if family_by_doc.get(doc_id) != "B1":
                continue
            checked += 1
            text = text_by_doc[doc_id]
            match = None
            for pattern in patterns:
                match = pattern.fullmatch(text)
                if match is not None:
                    break
            if match is None:
                errors.append(f"{split}:{doc_id}:unparsed_text")
                continue
            groups = match.groups()
            if len(groups) == 4:
                item, first_relation, box, place = groups
                relation = "beside" if first_relation == "beside" else "inside"
                expected_item_surface = f"The {item} that was {first_relation} the {box}"
            else:
                subject, verb, object_surface, repeated_item, place = groups
                if verb == "contained":
                    item, box, relation = object_surface, subject, "inside"
                else:
                    item, box, relation = object_surface, subject, "beside"
                if item.casefold() != repeated_item.casefold():
                    errors.append(f"{split}:{doc_id}:repeated_item_mismatch")
                    continue
                expected_item_surface = f"the {item}"

            mentions = annotation["mentions"]
            item_clusters = {
                m["entity_cluster_id"] for m in mentions
                if m.get("entity_cluster_id") is not None and m["span"]["text"].casefold() == expected_item_surface.casefold()
            }
            if len(item_clusters) != 1:
                errors.append(f"{split}:{doc_id}:item_mention_boundary_or_cluster")
                continue
            item_cluster = next(iter(item_clusters))
            def cluster_for(surface: str) -> str | None:
                found = {m["entity_cluster_id"] for m in mentions if m["span"]["text"].casefold() == f"the {surface}".casefold() and m["entity_cluster_id"] is not None}
                return next(iter(found)) if len(found) == 1 else None
            box_cluster, place_cluster = cluster_for(box), cluster_for(place)
            if box_cluster is None or place_cluster is None:
                errors.append(f"{split}:{doc_id}:endpoint_cluster")
                continue
            records = annotation["semantic_records"]
            first = next((r for r in records if r["predicate"] == relation), None)
            second = next((r for r in records if r["predicate"] == "inside" and r is not first), None)
            if first is None or second is None:
                errors.append(f"{split}:{doc_id}:relationship_record_missing")
                continue
            if relation == "inside":
                roles = {p["role"]: p["entity_cluster_id"] for p in first["participants"]}
                if first["directionality"] != "directed" or roles != {"theme": item_cluster, "location": box_cluster}:
                    errors.append(f"{split}:{doc_id}:inside_direction_or_roles")
            else:
                endpoints = {p["entity_cluster_id"] for p in first["participants"]}
                if first["directionality"] != "symmetric" or endpoints != {item_cluster, box_cluster}:
                    errors.append(f"{split}:{doc_id}:beside_direction_or_roles")
            result_roles = {p["role"]: p["entity_cluster_id"] for p in second["participants"]}
            if second["directionality"] != "directed" or result_roles != {"theme": item_cluster, "location": place_cluster}:
                errors.append(f"{split}:{doc_id}:result_direction_or_roles")

    if errors:
        raise SystemExit(json.dumps({"error_count": len(errors), "first_errors": errors[:30]}))
    receipt = {
        "schema": "ff-kestrel-00n.b1-text-first-semantics-audit.v1",
        "release": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-13",
        "documents_checked": checked,
        "integrated_relative_mention_boundary": "pass",
        "inside_is_directed_and_beside_is_symmetric": "pass",
        "result_inside_role_binding": "pass",
        "model_forward_executed": False,
        "qual_generated": False,
    }
    out = ROOT / "receipts" / "B1_SEMANTICS_AUDIT_R13.json"
    out.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(out), **receipt}, sort_keys=True))


if __name__ == "__main__":
    main()
