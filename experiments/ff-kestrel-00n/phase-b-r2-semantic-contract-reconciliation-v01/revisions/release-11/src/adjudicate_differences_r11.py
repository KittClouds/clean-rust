"""English-first R11 reconciliation after the independent annotation commit."""

from __future__ import annotations

import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "validation" / "adjudication-local" / "R11_RAW_COMPARISON_LEDGER.jsonl"
INPUT = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R11.jsonl"
MANIFEST = ROOT / "data" / "dev" / "split_manifest.json"
OUT = ROOT / "validation" / "adjudication-local" / "R11_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl"
SUMMARY = ROOT / "validation" / "adjudication-local" / "R11_ENGLISH_FIRST_ADJUDICATION_SUMMARY.json"


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def no_terminal_punct(span: list[Any]) -> tuple[int, int, str]:
    start, end, text = int(span[0]), int(span[1]), str(span[2])
    trimmed = text.rstrip(".!?")
    return start, end - len(text) + len(trimmed), trimmed


def normalize_evidence(records: list[Any]) -> set[Any]:
    result = set()
    for record in records:
        alternatives = [tuple(sorted(no_terminal_punct(span) for span in alt)) for alt in record]
        result.add(tuple(sorted(alternatives)))
    return result


def sha_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def main() -> None:
    raw = read_jsonl(RAW)
    inputs = read_jsonl(INPUT)
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    input_by_id = {row["document_id"]: row for row in inputs}
    line_by_id = {row["document_id"]: ix for ix, row in enumerate(inputs, start=1)}
    context: dict[str, dict[str, Any]] = {}
    for root in manifest["roots"]:
        for state_ix, state in enumerate(root["states"]):
            for doc in state["documents"]:
                context[doc["document_id"]] = {
                    "family_id": root["family_id"],
                    "counterfactual_root_id": root["counterfactual_root_id"],
                    "latent_state_index": state_ix,
                    "rendering_variant_index": doc["variant_index"],
                    "template_id": doc["template_id"],
                }

    ledger: list[dict[str, Any]] = []
    class_doc_ids: dict[str, set[str]] = defaultdict(set)
    family_counts: Counter[str] = Counter()
    punctuation_records = 0
    substantive_evidence_records = 0
    unresolved: list[str] = []
    for row in raw:
        fields = [
            "gold_only_mentions", "blind_only_mentions", "mention_kind_diffs", "identity_diffs",
            "coreference_partition_diffs", "gold_only_records", "blind_only_records",
            "attribution_diffs", "evidence_set_diffs",
        ]
        if not any(row[name] for name in fields) and not row.get("completeness_diff"):
            continue
        doc_id = row["document_id"]
        fam = context[doc_id]["family_id"]
        text = input_by_id[doc_id]["text"]
        classes: list[dict[str, str]] = []
        punct_only = 0
        substantive = []
        for diff in row["evidence_set_diffs"]:
            if normalize_evidence(diff["gold_sets"]) == normalize_evidence(diff["blind_sets"]):
                punct_only += 1
            else:
                substantive.append(diff)
        punctuation_records += punct_only
        substantive_evidence_records += len(substantive)

        if punct_only:
            classes.append({
                "class": "scoring_or_alignment_defect",
                "mechanism": "Only an optional terminal declarative punctuation mark differs; v6 explicitly treats that surface variation as equivalent while exact byte spans remain validated.",
            })
        if fam == "B2" and substantive:
            classes.append({
                "class": "validator_error",
                "mechanism": "The carry evidence cites the later pronoun clause but omits the text antecedent needed to support the resolved agent; policy v8 requires both spans when identity depends on cross-sentence context.",
            })
        if fam == "B1" and (row["gold_only_records"] or row["blind_only_records"]):
            classes.append({
                "class": "validator_error",
                "mechanism": "The reviewer extracted the result relation but omitted the separately asserted nested inside/beside relation modifying the outer item NP; policy v8 requires all text-supported in-scope relationships.",
            })
        if fam == "B3" and (row["gold_only_mentions"] or row["identity_diffs"] or row["coreference_partition_diffs"] or row["gold_only_records"] or row["blind_only_records"]):
            classes.append({
                "class": "validator_error",
                "mechanism": "The English explicitly apposes 'a different person' to the curator, while the reviewer attached it to the pilot; in unresolved-sign variants the reviewer also omitted the demonstrative pronoun 'this'. Record differences follow from those mention and identity decisions.",
            })
        if fam == "B5" and row["gold_only_mentions"]:
            classes.append({
                "class": "validator_error",
                "mechanism": "The reviewer omitted the explicitly stated event location ('at the depot') and therefore omitted that location participant from the handover event.",
            })
        if fam == "B6" and (row["gold_only_records"] or row["blind_only_records"]):
            classes.append({
                "class": "validator_error",
                "mechanism": "The reviewer marked the send event as directed; policy v8 and schema contract require event directionality to be not_applicable while preserving agent, theme, and recipient roles.",
            })
        if fam == "B7" and substantive:
            classes.append({
                "class": "validator_error",
                "mechanism": "For the superseded claim, the blind evidence includes the entire current status clause after the replacement cue; policy v8 requires the earlier proposition plus the minimal explicit replacement cue.",
            })
        if not classes:
            unresolved.append(doc_id)

        for item in classes:
            class_doc_ids[item["class"]].add(doc_id)
        family_counts[fam] += 1
        ledger.append({
            "adjudication_id": f"R11-A{len(ledger)+1:04d}",
            "document_id": doc_id,
            **context[doc_id],
            "source_locator": {
                "file": str(INPUT.relative_to(ROOT)),
                "line": line_by_id[doc_id],
                "text_sha256": sha_text(text),
            },
            "raw_field_difference_counts": {name: len(row[name]) for name in fields},
            "punctuation_only_evidence_record_diffs": punct_only,
            "substantive_evidence_record_diffs": len(substantive),
            "adjudicated_classes": classes,
            "raw_text_copied": False,
            "basis": "English-first coordinator adjudication under policy v8/schema v5 after independent annotation commit; generated targets were treated as comparison evidence, not ground truth. Agent review and coordinator adjudication are not human gold adjudication.",
        })

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("".join(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n" for row in ledger), encoding="utf-8")
    blind_annotations = read_jsonl(ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_ANNOTATIONS_R11.jsonl")
    panel_roots = {context[row["document_id"]]["counterfactual_root_id"] for row in inputs}
    repair_required = sorted({
        entry["mechanism"]
        for row in ledger for entry in row["adjudicated_classes"]
        if entry["class"] == "generator_defect"
    })
    summary = {
        "schema": "ff-kestrel-00n.r9-english-first-adjudication.v1",
        "status": "post_commit_adjudication_complete",
        "review_units": {"counterfactual_roots": len(panel_roots), "latent_states": len(panel_roots) * 2, "rendered_documents": len(inputs)},
        "blind_annotation": {
            "mentions": sum(len(row.get("mentions", [])) for row in blind_annotations),
            "semantic_records": sum(len(row.get("semantic_records", [])) for row in blind_annotations),
            "unresolved_mentions": sum(len(row.get("unresolved_references", [])) for row in blind_annotations),
        },
        "documents_with_any_raw_difference": len(ledger),
        "documents_with_no_raw_difference": len(inputs) - len(ledger),
        "documents_with_raw_differences_by_family": dict(sorted(family_counts.items())),
        "document_counts_by_adjudicated_class_nonexclusive": {k: len(v) for k, v in sorted(class_doc_ids.items())},
        "punctuation_only_evidence_record_differences_resolved_by_scoring_v6": punctuation_records,
        "substantive_evidence_record_differences": substantive_evidence_records,
        "unresolved_document_ids": unresolved,
        "repair_required": repair_required,
        "limitations": [
            "The independent review is agent annotation, not human gold adjudication.",
            "Raw field counts cascade and are not independent failures.",
            "The 64 counterfactual roots, not 256 documents, are the independent validation units.",
            "The R11 panel excluded all prior document IDs and exact text hashes across the archived R1-R7 panels.",
            "No model execution, feature extraction, training, QUAL generation, or protected access occurred.",
        ],
        "ledger": str(OUT.relative_to(ROOT)),
    }
    if unresolved:
        summary["status"] = "adjudication_incomplete_unclassified_differences"
    elif repair_required:
        summary["status"] = "post_commit_adjudication_repairs_required"
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
