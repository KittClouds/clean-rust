#!/usr/bin/env python3
"""Output-side dataset integrity and shortcut audit; no model contact."""

from __future__ import annotations

import hashlib
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SPLITS = ("train", "dev")
FAMILIES = tuple(f"B{i}" for i in range(1, 9))
POLARITIES = {"affirmed", "negated", "unknown"}
MODALITIES = {"asserted", "possible", "hypothetical", "uncertain"}
TEMPORAL = {"current", "past", "future", "superseded", "unknown"}
DIRECTIONALITY = {"directed", "symmetric", "reciprocal", "not_applicable"}


def fail(message: str) -> None:
    raise ValueError(message)


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def check_span(text_bytes: bytes, span: dict[str, Any], where: str) -> None:
    start, end = span.get("start_byte"), span.get("end_byte")
    if not isinstance(start, int) or not isinstance(end, int) or not (0 <= start < end <= len(text_bytes)):
        fail(f"{where}: invalid half-open byte range {start}:{end}")
    try:
        quote = text_bytes[start:end].decode("utf-8")
    except UnicodeDecodeError as exc:
        fail(f"{where}: span cuts a UTF-8 code point: {exc}")
    if quote != span.get("text"):
        fail(f"{where}: quote differs from source bytes")


def validate_annotation(annotation: dict[str, Any], text: str, where: str) -> None:
    raw = text.encode("utf-8")
    if annotation.get("schema_version") != "ff-kestrel-00n.semantic-output.v1":
        fail(f"{where}: schema version mismatch")
    if annotation.get("document_utf8_bytes") != len(raw):
        fail(f"{where}: UTF-8 byte length mismatch")
    mentions = annotation.get("mentions", [])
    mention_ids = [m.get("mention_id") for m in mentions]
    if len(set(mention_ids)) != len(mention_ids):
        fail(f"{where}: duplicate mention ID")
    mention_by_id = {m["mention_id"]: m for m in mentions}
    clusters = annotation.get("entity_clusters", [])
    cluster_by_id = {c.get("entity_cluster_id"): c for c in clusters}
    if len(cluster_by_id) != len(clusters):
        fail(f"{where}: duplicate entity cluster ID")
    memberships: Counter[str] = Counter()
    for mention in mentions:
        check_span(raw, mention["span"], f"{where}/{mention['mention_id']}")
        cid = mention.get("entity_cluster_id")
        if cid is None:
            if mention.get("identity_status") != "unresolved":
                fail(f"{where}/{mention['mention_id']}: null cluster is not unresolved")
        elif cid not in cluster_by_id:
            fail(f"{where}/{mention['mention_id']}: missing entity cluster")
    for cluster in clusters:
        if not cluster.get("mention_ids"):
            fail(f"{where}/{cluster.get('entity_cluster_id')}: empty entity cluster")
        for mid in cluster["mention_ids"]:
            mention = mention_by_id.get(mid)
            if mention is None or mention.get("entity_cluster_id") != cluster["entity_cluster_id"]:
                fail(f"{where}: broken cluster-to-mention reference")
            if mention.get("entity_type") != cluster.get("entity_type"):
                fail(f"{where}: entity type mismatch within cluster")
            memberships[mid] += 1
    for mention in mentions:
        cid = mention.get("entity_cluster_id")
        expected = 1 if cid is not None else 0
        if memberships[mention["mention_id"]] != expected:
            fail(f"{where}/{mention['mention_id']}: cluster membership cardinality mismatch")
    unresolved_by_id = {u.get("mention_id"): u for u in annotation.get("unresolved_references", [])}
    for mention in mentions:
        if mention.get("identity_status") == "unresolved":
            record = unresolved_by_id.get(mention["mention_id"])
            if record is None or record.get("abstain") is not True:
                fail(f"{where}/{mention['mention_id']}: unresolved mention lacks abstention record")
            if any(cid not in cluster_by_id for cid in record.get("candidate_cluster_ids", [])):
                fail(f"{where}/{mention['mention_id']}: unresolved candidate cluster missing")
    for record in annotation.get("semantic_records", []):
        if record.get("polarity") not in POLARITIES:
            fail(f"{where}/{record.get('record_id')}: invalid polarity")
        if record.get("modality") not in MODALITIES:
            fail(f"{where}/{record.get('record_id')}: invalid modality")
        if record.get("temporal_state") not in TEMPORAL:
            fail(f"{where}/{record.get('record_id')}: invalid temporal state")
        if record.get("directionality") not in DIRECTIONALITY:
            fail(f"{where}/{record.get('record_id')}: invalid directionality")
        for participant in record.get("participants", []):
            if participant.get("entity_cluster_id") not in cluster_by_id:
                fail(f"{where}/{record.get('record_id')}: dangling participant")
        attribution = record.get("attribution", {})
        speaker = attribution.get("speaker_cluster_id")
        if speaker is not None and speaker not in cluster_by_id:
            fail(f"{where}/{record.get('record_id')}: dangling attribution speaker")
        evidence = record.get("evidence_spans", [])
        if not evidence:
            fail(f"{where}/{record.get('record_id')}: no evidence span")
        for span in evidence:
            check_span(raw, span, f"{where}/{record.get('record_id')}/evidence")


def surface_skeleton(text: str, annotation: dict[str, Any]) -> str:
    """Coarsely normalize observed entity mentions for cross-split surface overlap."""
    raw = text.encode("utf-8")
    spans = []
    for mention in annotation.get("mentions", []):
        span = mention["span"]
        start = len(raw[:span["start_byte"]].decode("utf-8"))
        end = len(raw[:span["end_byte"]].decode("utf-8"))
        spans.append((start, end, f"<{mention['entity_type']}:{mention['mention_kind']}>") )
    spans.sort(key=lambda row: (row[0], -(row[1] - row[0])))
    pieces: list[str] = []
    cursor = 0
    for start, end, replacement in spans:
        if start < cursor:
            continue
        pieces.extend((text[cursor:start], replacement))
        cursor = end
    pieces.append(text[cursor:])
    return " ".join("".join(pieces).casefold().split())


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def main() -> None:
    report: dict[str, Any] = {
        "schema": "ff-kestrel-00n.phase-b-integrity-audit.v1",
        "model_contact": False,
        "qualification_materials_opened": False,
        "split_summary": {},
        "checks": {},
        "files": [],
    }
    all_text_hashes: dict[str, str] = {}
    name_mentions: dict[str, set[str]] = {s: set() for s in SPLITS}
    construction_sets: dict[str, set[str]] = {s: set() for s in SPLITS}
    family_rows: dict[tuple[str, str], list[tuple[str, dict[str, Any], dict[str, Any]]]] = defaultdict(list)
    label_counts: dict[tuple[str, str, str], Counter[str]] = defaultdict(Counter)
    skeleton_sets: dict[tuple[str, str], set[str]] = defaultdict(set)
    total_docs = 0
    total_worlds = 0
    total_pairs = 0

    for split in SPLITS:
        split_docs = 0
        split_worlds = 0
        split_pairs = 0
        for family in FAMILIES:
            directory = ROOT / "data" / split
            input_path = directory / f"{family}.inputs.txt"
            gold_path = directory / f"{family}.gold.jsonl"
            control_path = directory / f"{family}.control.jsonl"
            inputs = [json.loads(line) for line in input_path.read_text(encoding="utf-8").splitlines()]
            golds = read_jsonl(gold_path)
            controls = read_jsonl(control_path)
            if not (len(inputs) == len(golds) == len(controls)):
                fail(f"{split}/{family}: input, gold, and control row counts differ")
            seen_docs: set[str] = set()
            for row, (text, gold, control) in enumerate(zip(inputs, golds, controls)):
                if not isinstance(text, str) or not text.strip():
                    fail(f"{split}/{family}/{row}: model input is not a nonempty raw English string")
                if gold.get("document_id") != control.get("document_id"):
                    fail(f"{split}/{family}/{row}: gold/control document ID mismatch")
                if control.get("row") != row or control.get("family") != family or control.get("split") != split:
                    fail(f"{split}/{family}/{row}: control index misalignment")
                if gold["document_id"] in seen_docs:
                    fail(f"{split}/{family}: duplicate document ID")
                seen_docs.add(gold["document_id"])
                validate_annotation(gold, text, f"{split}/{family}/{row}")
                for record in gold["semantic_records"]:
                    for field in ("record_kind", "directionality", "polarity", "modality", "temporal_state"):
                        label_counts[(split, family, field)][str(record[field])] += 1
                    label_counts[(split, family, "source_kind")][str(record["attribution"]["source_kind"])] += 1
                    for participant in record["participants"]:
                        label_counts[(split, family, "participant_role")][str(participant["role"])] += 1
                skeleton_sets[(split, family)].add(surface_skeleton(text, gold))
                digest = hashlib.sha256(text.encode("utf-8")).hexdigest()
                if digest in all_text_hashes:
                    fail(f"exact input duplicate across {all_text_hashes[digest]} and {split}/{family}/{row}")
                all_text_hashes[digest] = f"{split}/{family}/{row}"
                construction_sets[split].add(control["construction_id"])
                for mention in gold["mentions"]:
                    if mention["mention_kind"] in ("proper_name", "alias"):
                        name_mentions[split].add(mention["span"]["text"])
                family_rows[(split, family)].append((text, control, gold))
                split_docs += 1
            pair_groups: dict[str, dict[int, set[int]]] = defaultdict(lambda: defaultdict(set))
            pair_twin_docs: Counter[tuple[str, int]] = Counter()
            for control in controls:
                pair_groups[control["pair_id"]][int(control["sibling"])].add(int(control["variant"]))
                pair_twin_docs[(control["pair_id"], int(control["sibling"]))] += 1
            for pair_id, siblings in pair_groups.items():
                if set(siblings) != {0, 1} or siblings[0] != {0, 1} or siblings[1] != {0, 1}:
                    fail(f"{split}/{family}/{pair_id}: counterfactual siblings or variants are split")
                if pair_twin_docs[(pair_id, 0)] != 2 or pair_twin_docs[(pair_id, 1)] != 2:
                    fail(f"{split}/{family}/{pair_id}: expected two renderings per sibling")
            split_pairs += len(pair_groups)
            split_worlds += 2 * len(pair_groups)
            for path in (input_path, gold_path, control_path):
                report["files"].append({
                    "path": str(path.relative_to(ROOT.parent)),
                    "bytes": path.stat().st_size,
                    "sha256": sha256(path),
                    "rows": len(inputs),
                })
        report["split_summary"][split] = {
            "world_states": split_worlds,
            "counterfactual_pairs": split_pairs,
            "documents": split_docs,
            "families": len(FAMILIES),
        }
        total_docs += split_docs
        total_worlds += split_worlds
        total_pairs += split_pairs

    overlap_names = sorted(name_mentions["train"] & name_mentions["dev"])
    overlap_templates = sorted(construction_sets["train"] & construction_sets["dev"])
    if overlap_names:
        fail(f"proper-name leakage across TRAIN/DEV: {overlap_names[:5]}")
    if overlap_templates:
        fail(f"construction-ID leakage across TRAIN/DEV: {overlap_templates}")

    b4 = family_rows[("train", "B4")] + family_rows[("dev", "B4")]
    b4_position = Counter()
    for text, control, row_gold in b4:
        subj = row_gold["semantic_records"][0]["participants"][0]["entity_cluster_id"]
        obj = row_gold["semantic_records"][0]["participants"][1]["entity_cluster_id"]
        spans: dict[str, int] = {}
        for mention in row_gold["mentions"]:
            cid = mention["entity_cluster_id"]
            if cid in (subj, obj):
                spans[cid] = min(spans.get(cid, 10**9), mention["span"]["start_byte"])
        b4_position[(control["split"], control["variant"], "subject_before_object" if spans[subj] < spans[obj] else "object_before_subject")] += 1

    skeleton_overlap = {
        family: len(skeleton_sets[("train", family)] & skeleton_sets[("dev", family)])
        for family in FAMILIES
    }
    report["label_distributions"] = {
        f"{split}/{family}/{field}": dict(sorted(counts.items()))
        for (split, family, field), counts in sorted(label_counts.items())
    }

    report["checks"] = {
        "raw_text_only_model_input_rows": total_docs,
        "all_utf8_byte_spans_and_evidence_verified": True,
        "all_entity_and_participant_references_resolve": True,
        "all_unresolved_references_abstain": True,
        "counterfactual_siblings_and_variants_colocated": True,
        "exact_input_duplicates_across_open_splits": 0,
        "proper_name_overlap_train_dev": len(overlap_names),
        "construction_id_overlap_train_dev": len(overlap_templates),
        "typed_surface_skeleton_overlap_train_dev_by_family": skeleton_overlap,
        "typed_surface_skeleton_method": "coarse heuristic replacing nonoverlapping observed mention spans with typed placeholders; not a semantic independence proof",
        "b4_position_by_split_and_rendering": [
            {"split": k[0], "variant": k[1], "order": k[2], "count": v}
            for k, v in sorted(b4_position.items())
        ],
        "validation_limits": [
            "This integrity audit checks serialization, span arithmetic, references, split grouping, and selected surface shortcuts; it does not independently decide English semantics.",
            "The independent English-first validator must complete and its labels must be reconciled before accepted gold is declared clean.",
            "QUAL is intentionally absent until an independent custodian and exact custody grant are bound."
        ],
    }
    report["totals"] = {
        "world_states": total_worlds,
        "counterfactual_pairs": total_pairs,
        "documents": total_docs,
        "qualification_worlds": 0,
    }
    output = ROOT / "validation" / "INTEGRITY_AUDIT.json"
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "world_states": total_worlds,
                      "counterfactual_pairs": total_pairs, "documents": total_docs,
                      "proper_name_overlap": len(overlap_names),
                      "construction_overlap": len(overlap_templates),
                      "status": "PASS_STRUCTURAL_CHECKS"}, indent=2))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"AUDIT_FAILURE: {exc}", file=sys.stderr)
        raise
