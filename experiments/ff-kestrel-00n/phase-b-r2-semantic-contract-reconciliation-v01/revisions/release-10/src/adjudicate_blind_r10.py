#!/usr/bin/env python3
"""Compare a committed R10 blind annotation packet with DEV targets.

This is a post-commit adjudication aid, not an annotation authority.  It
compares observable, schema-defined fields and writes a compact difference
ledger for English-first human/agent adjudication.
"""

from __future__ import annotations

import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
BLIND = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_ANNOTATIONS_R10.jsonl"
INPUT = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R10.jsonl"
GOLD = ROOT / "data" / "dev" / "gold_annotations.jsonl"
OUT = ROOT / "validation" / "adjudication-local" / "R10_RAW_COMPARISON_LEDGER.jsonl"
SUMMARY = ROOT / "validation" / "adjudication-local" / "R10_RAW_COMPARISON_SUMMARY.json"


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def span_key(span: dict[str, Any]) -> tuple[int, int, str]:
    return (int(span["start_byte"]), int(span["end_byte"]), str(span["text"]))


def annotation_index(rows: list[dict[str, Any]]) -> dict[str, dict[str, Any]]:
    result: dict[str, dict[str, Any]] = {}
    for row in rows:
        doc_id = str(row["document_id"])
        if doc_id in result:
            raise ValueError(f"duplicate document_id: {doc_id}")
        result[doc_id] = row
    return result


def cluster_signatures(row: dict[str, Any]) -> dict[str, tuple[tuple[int, int, str, str], ...]]:
    mentions = {m["mention_id"]: m for m in row.get("mentions", [])}
    signatures: dict[str, tuple[tuple[int, int, str, str], ...]] = {}
    for cluster in row.get("entity_clusters", []):
        keys = []
        for mention_id in cluster.get("mention_ids", []):
            mention = mentions.get(mention_id)
            if mention is not None:
                s = mention["span"]
                keys.append((int(s["start_byte"]), int(s["end_byte"]), str(s["text"]), str(mention["entity_type"])))
        signatures[str(cluster["entity_cluster_id"])] = tuple(sorted(keys))
    return signatures


def participant_signature(p: dict[str, Any], clusters: dict[str, Any]) -> tuple[Any, ...]:
    cid = p.get("entity_cluster_id")
    return (
        str(p.get("role")),
        clusters.get(str(cid)) if cid is not None else None,
        str(p.get("resolution_status", "resolved")),
        tuple(sorted(clusters.get(str(x), ("missing", str(x))) for x in p.get("candidate_cluster_ids", []))),
    )


def scope_key(value: Any) -> Any:
    if value is None:
        return None
    text = " ".join(str(value).lower().split())
    if text in {"earlier bulletin", "earlier report", "earlier claim", "earlier correction"}:
        return "earlier"
    if text in {"later bulletin", "later report", "later claim", "later correction"}:
        return "later"
    return text


def record_core_signature(record: dict[str, Any], clusters: dict[str, Any]) -> tuple[Any, ...]:
    participants = [participant_signature(p, clusters) for p in record.get("participants", [])]
    if record.get("directionality") == "symmetric":
        # Symmetric endpoint slots are not semantic roles; ignore their order
        # and the local participant_a/participant_b labels.
        participants = [p[1:] for p in participants]
    participants.sort(key=repr)
    return (
        str(record.get("record_kind")),
        str(record.get("predicate")),
        tuple(participants),
        str(record.get("directionality")),
        str(record.get("polarity")),
        str(record.get("modality")),
        str(record.get("temporal_state")),
        scope_key(record.get("temporal_scope")),
    )


def attribution_signature(record: dict[str, Any], clusters: dict[str, Any]) -> tuple[Any, ...]:
    attribution = record.get("attribution", {})
    speaker_id = attribution.get("attribution_entity_cluster_id")
    speaker = clusters.get(str(speaker_id)) if speaker_id is not None else None
    return (
        str(attribution.get("source_kind")),
        speaker,
        str(attribution.get("attribution_entity_resolution")),
        tuple(sorted(clusters.get(str(x), ("missing", str(x))) for x in attribution.get("candidate_attribution_entity_cluster_ids", []))),
    )


def evidence_signature(record: dict[str, Any]) -> tuple[tuple[tuple[int, int, str], ...], ...]:
    alternatives = []
    for evidence_set in record.get("evidence_alternatives", []):
        alternatives.append(tuple(sorted(span_key(span) for span in evidence_set)))
    return tuple(sorted(alternatives))


def mention_key(m: dict[str, Any]) -> tuple[int, int, str, str]:
    s = m["span"]
    return (int(s["start_byte"]), int(s["end_byte"]), str(s["text"]), str(m["entity_type"]))


def compare_doc(gold: dict[str, Any], blind: dict[str, Any]) -> dict[str, Any]:
    gm = {mention_key(m): m for m in gold.get("mentions", [])}
    bm = {mention_key(m): m for m in blind.get("mentions", [])}
    gkeys, bkeys = set(gm), set(bm)
    exact_common = sorted(gkeys & bkeys)
    gclusters = cluster_signatures(gold)
    bclusters = cluster_signatures(blind)

    mention_kind_diffs = [
        {"span": k[:3], "gold": gm[k].get("mention_kind"), "blind": bm[k].get("mention_kind")}
        for k in exact_common if gm[k].get("mention_kind") != bm[k].get("mention_kind")
    ]
    identity_diffs = []
    common_clusters: dict[tuple[int, int, str, str], tuple[Any, Any]] = {}
    for k in exact_common:
        gcid = gm[k].get("entity_cluster_id")
        bcid = bm[k].get("entity_cluster_id")
        common_clusters[k] = (gclusters.get(str(gcid)) if gcid is not None else None,
                              bclusters.get(str(bcid)) if bcid is not None else None)
        if (gm[k].get("identity_status"), common_clusters[k][0]) != (bm[k].get("identity_status"), common_clusters[k][1]):
            identity_diffs.append({"span": k[:3], "gold_status": gm[k].get("identity_status"), "blind_status": bm[k].get("identity_status")})
    partition_diffs = []
    for i, left in enumerate(exact_common):
        for right in exact_common[i + 1:]:
            gsame = common_clusters[left][0] is not None and common_clusters[left][0] == common_clusters[right][0]
            bsame = common_clusters[left][1] is not None and common_clusters[left][1] == common_clusters[right][1]
            if gsame != bsame:
                partition_diffs.append({"left": left[:3], "right": right[:3], "gold_same": gsame, "blind_same": bsame})

    gr = defaultdict(list)
    br = defaultdict(list)
    for r in gold.get("semantic_records", []):
        gr[record_core_signature(r, gclusters)].append(r)
    for r in blind.get("semantic_records", []):
        br[record_core_signature(r, bclusters)].append(r)
    gsig, bsig = set(gr), set(br)
    attribution_diffs = []
    evidence_diffs = []
    for sig in sorted(gsig & bsig, key=repr):
        gold_records = gr[sig]
        blind_records = br[sig]
        ga = sorted((attribution_signature(r, gclusters) for r in gold_records), key=repr)
        ba = sorted((attribution_signature(r, bclusters) for r in blind_records), key=repr)
        if ga != ba:
            attribution_diffs.append({"record": repr(sig[:2]), "gold": ga, "blind": ba})
        ge = sorted((evidence_signature(r) for r in gold_records), key=repr)
        be = sorted((evidence_signature(r) for r in blind_records), key=repr)
        if ge != be:
            evidence_diffs.append({"record": repr(sig[:2]), "gold_sets": ge, "blind_sets": be})

    return {
        "document_id": gold["document_id"],
        "gold_completeness": gold.get("annotation_completeness"),
        "blind_completeness": blind.get("annotation_completeness"),
        "gold_mentions": len(gm),
        "blind_mentions": len(bm),
        "exact_mention_intersection": len(exact_common),
        "gold_only_mentions": [k for k in sorted(gkeys - bkeys)],
        "blind_only_mentions": [k for k in sorted(bkeys - gkeys)],
        "mention_kind_diffs": mention_kind_diffs,
        "identity_diffs": identity_diffs,
        "coreference_partition_diffs": partition_diffs,
        "gold_records": len(gold.get("semantic_records", [])),
        "blind_records": len(blind.get("semantic_records", [])),
        "gold_only_records": [repr(x) for x in sorted(gsig - bsig, key=repr)],
        "blind_only_records": [repr(x) for x in sorted(bsig - gsig, key=repr)],
        "attribution_diffs": attribution_diffs,
        "evidence_set_diffs": evidence_diffs,
        "completeness_diff": gold.get("annotation_completeness") != blind.get("annotation_completeness"),
    }


def main() -> None:
    blind_rows = read_jsonl(BLIND)
    input_rows = read_jsonl(INPUT)
    gold_rows = read_jsonl(GOLD)
    blind = annotation_index(blind_rows)
    gold = annotation_index(gold_rows)
    inputs = {str(x["document_id"]): x for x in input_rows}
    ids = set(blind)
    if ids != set(inputs):
        raise SystemExit(f"blind/input ID mismatch: blind={len(ids)} input={len(inputs)}")
    missing_gold = sorted(ids - set(gold))
    if missing_gold:
        raise SystemExit(f"{len(missing_gold)} blind IDs lack DEV targets; first={missing_gold[:3]}")
    diffs = [compare_doc(gold[k], blind[k]) for k in sorted(ids)]
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("".join(json.dumps(x, ensure_ascii=False, sort_keys=True) + "\n" for x in diffs), encoding="utf-8")
    totals = Counter()
    families = Counter()
    for x in diffs:
        for field, key in (
            ("gold_only_mentions", "gold_only_mentions"),
            ("blind_only_mentions", "blind_only_mentions"),
            ("mention_kind_diffs", "mention_kind_diffs"),
            ("identity_diffs", "identity_diffs"),
            ("coreference_partition_diffs", "coreference_partition_diffs"),
            ("gold_only_records", "gold_only_records"),
            ("blind_only_records", "blind_only_records"),
            ("attribution_diffs", "attribution_diffs"),
            ("evidence_set_diffs", "evidence_set_diffs"),
        ):
            totals[field] += len(x[key])
        totals["documents_with_any_raw_difference"] += int(any((
            x["gold_only_mentions"], x["blind_only_mentions"], x["mention_kind_diffs"],
            x["identity_diffs"], x["coreference_partition_diffs"], x["gold_only_records"],
            x["blind_only_records"], x["attribution_diffs"], x["evidence_set_diffs"], x["completeness_diff"]
        )))
    summary = {
        "schema": "ff-kestrel-00n.r9-raw-blind-comparison.v1",
        "status": "post_commit_raw_difference_inventory_not_adjudicated_accuracy",
        "blind_documents": len(blind),
        "matched_input_documents": len(inputs),
        "matched_gold_documents": len(ids),
        "counterfactual_root_count": 64,
        "gold_annotation_records": sum(len(gold[k].get("semantic_records", [])) for k in ids),
        "blind_annotation_records": sum(len(blind[k].get("semantic_records", [])) for k in ids),
        "raw_difference_counts": dict(totals),
        "warning": "Generated targets are comparison evidence, not semantic ground truth. Read English under policy v8 before classification; terminal punctuation equivalence belongs to the scoring adjudication, not span validation.",
        "ledger": str(OUT),
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()




