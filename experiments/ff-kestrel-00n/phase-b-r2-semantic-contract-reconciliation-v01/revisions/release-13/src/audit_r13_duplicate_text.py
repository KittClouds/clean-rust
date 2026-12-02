"""Report exact duplicate English documents by family, root, and split."""

from __future__ import annotations

import collections
import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def rows(path: Path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def main() -> None:
    all_rows = []
    annotations = {}
    for split in ("train", "dev"):
        folder = ROOT / "data" / split
        texts = (folder / "model_input.txt").read_text(encoding="utf-8").splitlines()
        alignment = rows(folder / "input_alignment.jsonl")
        gold = {r["document_id"]: r for r in rows(folder / "gold_annotations.jsonl")}
        manifest = json.loads((folder / "split_manifest.json").read_text(encoding="utf-8"))
        location = {
            d["document_id"]: (root["family_id"], root["counterfactual_root_id"], state["sibling_index"], d["variant_index"], d["template_id"])
            for root in manifest["roots"] for state in root["states"] for d in state["documents"]
        }
        cur = []
        for row, text in zip(alignment, texts):
            family, root_id, sibling, variant, template = location[row["document_id"]]
            item = {"split": split, "family": family, "root_id": root_id, "sibling": sibling,
                    "variant": variant, "template": template, "document_id": row["document_id"], "text": text}
            cur.append(item)
            all_rows.append(item)
        annotations.update(gold)

    groups = collections.defaultdict(list)
    for row in all_rows:
        groups[row["text"]].append(row)
    duplicate_groups = [g for g in groups.values() if len(g) > 1]
    within_root_excess = sum(
        n - 1 for n in collections.Counter((r["split"], r["root_id"], r["text"]) for r in all_rows).values() if n > 1
    )
    cross_root_groups = [g for g in duplicate_groups if len({(r["split"], r["root_id"]) for r in g}) > 1]

    def canonical_annotation(doc_id: str) -> str:
        ann = annotations[doc_id]
        clusters = {c["entity_cluster_id"]: sorted(
            (m["span"]["start_byte"], m["span"]["end_byte"], m["span"]["text"])
            for m in ann["mentions"] if m["entity_cluster_id"] == c["entity_cluster_id"]
        ) for c in ann["entity_clusters"]}
        cluster_types = {c["entity_cluster_id"]: c["entity_type"] for c in ann["entity_clusters"]}
        mentions = sorted((m["span"]["start_byte"], m["span"]["end_byte"], m["span"]["text"],
                           m["entity_type"], m["mention_kind"], m["identity_status"],
                           None if m["entity_cluster_id"] is None else clusters[m["entity_cluster_id"]])
                          for m in ann["mentions"])
        unresolved = sorted((u["mention_id"], u["reason"], tuple(sorted(clusters[c] for c in u["candidate_cluster_ids"])))
                            for u in ann["unresolved_references"])
        records = []
        for r in ann["semantic_records"]:
            participants = []
            for p in r["participants"]:
                cid = p["entity_cluster_id"]
                participants.append((p["role"], p["resolution_status"], None if cid is None else clusters[cid],
                                     None if cid is None else cluster_types[cid],
                                     tuple(sorted(clusters[c] for c in p["candidate_cluster_ids"]))))
            attrib = r["attribution"]
            ac = attrib["attribution_entity_cluster_id"]
            candidate_attrib = tuple(sorted(clusters[c] for c in attrib["candidate_attribution_entity_cluster_ids"]))
            evidence = tuple(sorted(tuple(sorted((s["start_byte"], s["end_byte"], s["text"]) for s in alt))
                                    for alt in r["evidence_alternatives"]))
            records.append((r["record_kind"], r["predicate"], tuple(sorted(participants)), r["directionality"],
                            r["polarity"], r["modality"], attrib["source_kind"], attrib["attribution_entity_resolution"],
                            None if ac is None else clusters[ac], candidate_attrib,
                            r["temporal_state"], r["temporal_scope"], evidence))
        return json.dumps({"mentions": mentions, "unresolved": unresolved, "records": sorted(records)}, sort_keys=True, default=str)

    conflicting = []
    for group in duplicate_groups:
        signatures = {canonical_annotation(r["document_id"]) for r in group}
        if len(signatures) > 1:
            conflicting.append(group)
    report = {
        "schema": "ff-kestrel-00n.r13-exact-duplicate-audit.v1",
        "documents": len(all_rows),
        "unique_exact_texts": len(groups),
        "duplicate_text_groups": len(duplicate_groups),
        "duplicate_document_excess": sum(len(g) - 1 for g in duplicate_groups),
        "same_root_duplicate_document_excess": within_root_excess,
        "cross_root_duplicate_groups": len(cross_root_groups),
        "cross_root_duplicate_document_excess": sum(len(g) - len({(r["split"], r["root_id"]) for r in g}) for g in cross_root_groups),
        "duplicate_text_groups_with_conflicting_gold": len(conflicting),
        "duplicates_by_family_split": {},
        "cross_root_witnesses": [],
        "conflicting_gold_witnesses": [],
    }
    for split in ("train", "dev"):
        for family in (f"B{i}" for i in range(1, 9)):
            rows_f = [r for r in all_rows if r["split"] == split and r["family"] == family]
            c = collections.Counter(r["text"] for r in rows_f)
            report["duplicates_by_family_split"][f"{split}/{family}"] = {
                "unique_texts": len(c), "duplicate_excess_docs": sum(n - 1 for n in c.values() if n > 1)
            }
    for g in cross_root_groups:
        report["cross_root_witnesses"].append({"text_sha256": hashlib.sha256(g[0]["text"].encode("utf-8")).hexdigest(),
                                                "family": g[0]["family"],
                                                "members": [{k: r[k] for k in ("split", "root_id", "sibling", "variant", "template", "document_id")} for r in g]})
    for g in conflicting:
        report["conflicting_gold_witnesses"].append({"text_sha256": hashlib.sha256(g[0]["text"].encode("utf-8")).hexdigest(),
                                                      "members": [r["document_id"] for r in g]})
    out = ROOT / "receipts" / "EXACT_DUPLICATE_AUDIT_R13.json"
    out.write_text(json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k: report[k] for k in ("documents", "unique_exact_texts", "duplicate_text_groups", "duplicate_document_excess", "same_root_duplicate_document_excess", "cross_root_duplicate_groups", "cross_root_duplicate_document_excess", "duplicate_text_groups_with_conflicting_gold", "duplicates_by_family_split")}, sort_keys=True))


if __name__ == "__main__":
    main()
