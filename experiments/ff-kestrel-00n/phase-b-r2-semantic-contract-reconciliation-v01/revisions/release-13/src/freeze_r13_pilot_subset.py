"""Build and hash-freeze the accepted provisional R13 learning subset."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
FAMILIES = tuple(f"B{i}" for i in range(1, 9))


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def canonical_gold(ann: dict) -> str:
    clusters = {c["entity_cluster_id"]: sorted(
        (m["span"]["start_byte"], m["span"]["end_byte"], m["span"]["text"])
        for m in ann["mentions"] if m["entity_cluster_id"] == c["entity_cluster_id"]
    ) for c in ann["entity_clusters"]}
    types = {c["entity_cluster_id"]: c["entity_type"] for c in ann["entity_clusters"]}
    mentions = sorted((m["span"]["start_byte"], m["span"]["end_byte"], m["span"]["text"], m["entity_type"],
                       m["mention_kind"], m["identity_status"], None if m["entity_cluster_id"] is None else clusters[m["entity_cluster_id"]])
                      for m in ann["mentions"])
    unresolved = sorted((u["reason"], u["abstain"], tuple(sorted(clusters[c] for c in u["candidate_cluster_ids"])))
                        for u in ann["unresolved_references"])
    records = []
    for r in ann["semantic_records"]:
        ps = tuple(sorted((p["role"], p["resolution_status"], None if p["entity_cluster_id"] is None else clusters[p["entity_cluster_id"]],
                           None if p["entity_cluster_id"] is None else types[p["entity_cluster_id"]],
                           tuple(sorted(clusters[c] for c in p["candidate_cluster_ids"]))) for p in r["participants"]))
        at = r["attribution"]
        evidence = tuple(sorted(tuple(sorted((s["start_byte"], s["end_byte"], s["text"]) for s in alt)) for alt in r["evidence_alternatives"]))
        records.append((r["record_kind"], r["predicate"], ps, r["directionality"], r["polarity"], r["modality"],
                        at["source_kind"], at["attribution_entity_resolution"],
                        None if at["attribution_entity_cluster_id"] is None else clusters[at["attribution_entity_cluster_id"]],
                        tuple(sorted(clusters[c] for c in at["candidate_attribution_entity_cluster_ids"])),
                        r["temporal_state"], r["temporal_scope"], evidence))
    return json.dumps({"mentions": mentions, "unresolved": unresolved, "records": sorted(records),
                       "annotation_completeness": ann["annotation_completeness"],
                       "coverage_notes": ann["coverage_notes"]}, ensure_ascii=False, sort_keys=True, default=str)


def build_split(split: str, deduplicate: bool, out: Path) -> dict:
    source = ROOT / "data" / split
    texts = (source / "model_input.txt").read_text(encoding="utf-8").splitlines()
    alignment = rows(source / "input_alignment.jsonl")
    annotations = {a["document_id"]: a for a in rows(source / "gold_annotations.jsonl")}
    manifest = json.loads((source / "split_manifest.json").read_text(encoding="utf-8"))
    location = {
        d["document_id"]: {"family_id": root["family_id"], "counterfactual_root_id": root["counterfactual_root_id"],
                           "root_index_within_family": root["root_index_within_family"],
                           "sibling_index": st["sibling_index"], "variant_index": d["variant_index"], "template_id": d["template_id"]}
        for root in manifest["roots"] for st in root["states"] for d in st["documents"]
    }
    by_text: dict[str, list[dict]] = {}
    for row in alignment:
        doc_id = row["document_id"]
        text = texts[row["sequence_index"]]
        by_text.setdefault(text, []).append({"document_id": doc_id, "annotation": annotations[doc_id], "source": location[doc_id]})
    selected = []
    duplicate_excess = 0
    for text, group in by_text.items():
        signatures = {canonical_gold(item["annotation"]) for item in group}
        if len(signatures) != 1:
            raise SystemExit(f"same exact text has conflicting targets in {split}: {group[0]['document_id']}")
        duplicate_excess += len(group) - 1
        if deduplicate:
            selected.append((text, group[0], group))
        else:
            selected.extend((text, item, [item]) for item in group)
    selected.sort(key=lambda item: item[1]["document_id"])

    inputs, targets, sources = [], [], []
    families_by_text: dict[str, set[str]] = {}
    represented_roots = set()
    for text, representative, members in selected:
        text_sha = hashlib.sha256(text.encode("utf-8")).hexdigest()
        example_id = f"tx_{text_sha[:20]}" if deduplicate else representative["document_id"]
        if deduplicate:
            target = dict(representative["annotation"])
            target["document_id"] = example_id
            inputs.append({"document_id": example_id, "text": text})
            targets.append(target)
            sources.append({"document_id": example_id, "text_sha256": text_sha,
                            "source_document_ids": [m["document_id"] for m in members],
                            "source_roots": sorted({m["source"]["counterfactual_root_id"] for m in members}),
                            "source_families": sorted({m["source"]["family_id"] for m in members})})
            represented_roots.update(m["source"]["counterfactual_root_id"] for m in members)
            families_by_text[text_sha] = {m["source"]["family_id"] for m in members}
        else:
            inputs.append({"document_id": example_id, "text": text})
            targets.append(representative["annotation"])
            source = representative["source"]
            sources.append({"document_id": example_id, "text_sha256": text_sha, **source})
            represented_roots.add(source["counterfactual_root_id"])
            families_by_text.setdefault(text_sha, set()).add(source["family_id"])

    split_out = out / split
    split_out.mkdir(parents=True, exist_ok=True)
    files = {
        "inputs": split_out / "input.jsonl",
        "targets": split_out / "targets.jsonl",
        "source_map": split_out / "source_map.jsonl",
    }
    for key, data in (("inputs", inputs), ("targets", targets), ("source_map", sources)):
        files[key].write_text("\n".join(json.dumps(row, ensure_ascii=False, sort_keys=True, separators=(",", ":")) for row in data) + "\n", encoding="utf-8")
    collisions = sum(1 for fams in families_by_text.values() if len(fams) > 1)
    return {
        "source_roots": manifest["independent_counterfactual_root_count"],
        "source_documents": len(texts),
        "unique_exact_texts": len(by_text),
        "pilot_examples": len(inputs),
        "duplicate_excess_documents": duplicate_excess,
        "represented_source_roots": len(represented_roots),
        "cross_family_texts": collisions,
        "files": {k: {"path": str(v), "sha256": sha(v), "bytes": v.stat().st_size} for k, v in files.items()},
    }


def main() -> None:
    out = ROOT / "pilot" / "dataset-r13-unique-train-full-dev"
    receipt_path = ROOT / "receipts" / "PILOT_DATA_FREEZE_R13.json"
    if receipt_path.exists() or out.exists():
        raise SystemExit("refusing to replace a frozen pilot subset")
    out.mkdir(parents=True, exist_ok=False)
    train = build_split("train", True, out)
    dev = build_split("dev", False, out)
    family_dispositions = {}
    for family in FAMILIES:
        if family == "B1":
            use = "exploratory_only_not_suitable_for_a_stable_family_level_learning_claim"
            limitation = "Only 18 distinct exact training texts remain after deduplication; severe construction repetition limits learnability interpretation."
        elif family == "B6":
            use = "included_for_developmental_measurement_with_duplicate_weighting_control"
            limitation = "25 train and 5 dev exact duplicate documents; targets agree. Train duplicates are deduplicated; DEV repeats remain and are correlated."
        else:
            use = "suitable_for_developmental_measurement_not_formal_qualification"
            limitation = None
        family_dispositions[family] = {
            "developmental_use": use,
            "semantic_audit": "bounded single-reviewer pass; 4 train + 4 dev roots reviewed",
            "limitation": limitation,
        }
    receipt = {
        "schema": "ff-kestrel-00n.r13-pilot-data-freeze.v1",
        "status": "provisional_development_only_frozen",
        "run_id": "FF-KESTREL-00N-R13-DEV-PILOT-20261129-01",
        "contracts": {
            "annotation_policy_v10_sha256": sha(ROOT / "ANNOTATION_POLICY_v10.md"),
            "schema_v6_sha256": sha(ROOT / "SEMANTIC_OUTPUT_SCHEMA_v06.json"),
            "scoring_v8_sha256": sha(ROOT / "SCORING_SPECIFICATION_v08.md"),
            "preblind_freeze_sha256": sha(ROOT / "receipts" / "PREBLIND_FREEZE_R13.json"),
        },
        "validation": {
            "structural_audit": sha(ROOT / "receipts" / "DATASET_STRUCTURAL_AUDIT_R13.json"),
            "schema_audit": sha(ROOT / "receipts" / "SCHEMA_VALIDATION_R13.json"),
            "tokenizer_audit": sha(ROOT / "receipts" / "TOKENIZER_AUDIT_R13.json"),
            "b1_semantic_audit": sha(ROOT / "receipts" / "B1_SEMANTICS_AUDIT_R13.json"),
            "b3_integrated_name_audit": sha(ROOT / "receipts" / "B3_INTEGRATED_NAME_AUDIT_R13.json"),
            "b7_semantic_audit": sha(ROOT / "receipts" / "B7_REPAIR_AUDIT_R13.json"),
            "blind_panel_text_commit": sha(ROOT / "validation" / "blind-private" / "R13_BLIND_TEXT_REVIEW_COMMIT.json"),
            "blind_panel_comparison": sha(ROOT / "receipts" / "BLIND_SEMANTIC_AUDIT_R13_V03.json"),
            "duplicate_audit": sha(ROOT / "receipts" / "EXACT_DUPLICATE_AUDIT_R13.json"),
        },
        "train": train,
        "dev": dev,
        "family_dispositions": family_dispositions,
        "qualification": {"qual_generated": False, "protected_data_accessed": False, "phase_c_formal_qualification": False},
        "scope_note": "This is a hash-frozen provisional pilot subset after one bounded single-reviewer semantic audit; it is not exhaustively semantically validated gold.",
    }
    receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"receipt": str(receipt_path), "train": train, "dev": dev, "families": family_dispositions}, sort_keys=True))


if __name__ == "__main__":
    main()
