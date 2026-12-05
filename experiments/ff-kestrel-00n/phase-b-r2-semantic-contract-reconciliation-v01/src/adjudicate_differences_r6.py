"""English-first, post-commit R6 discrepancy classification.

This is a reconciliation aid, not a replacement gold annotator. It emits
source locators and classifies repeated, manually inspected patterns without
copying raw blind text into the ledger.
"""
from __future__ import annotations

import hashlib
import json
from collections import Counter
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
RAW = ROOT / "validation" / "adjudication-local" / "R6_RAW_COMPARISON_LEDGER.jsonl"
INPUT = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R6.jsonl"
MANIFEST = ROOT / "data" / "dev" / "split_manifest.json"
OUT = ROOT / "validation" / "adjudication-local" / "R6_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl"
SUMMARY = ROOT / "validation" / "adjudication-local" / "R6_ENGLISH_FIRST_ADJUDICATION_SUMMARY.json"


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def span_without_terminal_punctuation(span: list[Any]) -> tuple[int, int, str]:
    start, end, text = int(span[0]), int(span[1]), str(span[2])
    trimmed = text.rstrip(".!?")
    return start, end - (len(text) - len(trimmed)), trimmed


def normalize_evidence_records(records: list[Any]) -> set[Any]:
    normalized = set()
    for record in records:
        alternatives = []
        for alternative in record:
            alternatives.append(tuple(sorted(span_without_terminal_punctuation(span) for span in alternative)))
        normalized.add(tuple(sorted(alternatives)))
    return normalized


def main() -> None:
    raw_rows = read_jsonl(RAW)
    inputs = read_jsonl(INPUT)
    input_by_id = {row["document_id"]: row for row in inputs}
    input_line = {row["document_id"]: ix for ix, row in enumerate(inputs, start=1)}
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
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
    class_doc_ids: dict[str, set[str]] = {}
    family_docs: Counter[str] = Counter()
    punctuation_only_record_count = 0
    substantive_evidence_record_count = 0
    for row in raw_rows:
        fields = [
            "gold_only_mentions", "blind_only_mentions", "mention_kind_diffs",
            "identity_diffs", "coreference_partition_diffs", "gold_only_records",
            "blind_only_records", "attribution_diffs", "evidence_set_diffs",
        ]
        if not any(row[name] for name in fields) and not row.get("completeness_diff"):
            continue
        doc_id = row["document_id"]
        fam = context[doc_id]["family_id"]
        text = input_by_id[doc_id]["text"]
        classes: list[dict[str, str]] = []
        punct_count = 0
        substantive = []
        for evidence_diff in row["evidence_set_diffs"]:
            if normalize_evidence_records(evidence_diff["gold_sets"]) == normalize_evidence_records(evidence_diff["blind_sets"]):
                punct_count += 1
            else:
                substantive.append(evidence_diff)

        if punct_count:
            punctuation_only_record_count += punct_count
            classes.append({
                "class": "scoring_or_alignment_defect",
                "mechanism": "The two evidence sets differ only by inclusion of terminal sentence punctuation; byte spans are valid and the punctuation does not change supported meaning. The v5 scorer's exact alternative comparison over-penalizes this surface variation.",
            })

        if fam == "B1" and (row["gold_only_mentions"] or row["blind_only_mentions"] or row["identity_diffs"] or row["coreference_partition_diffs"]):
            classes.append({
                "class": "validator_error",
                "mechanism": "The R6 reviewer omitted the full relationally modified outer mention and kept only its head; Policy v6 requires the complete referring NP and links the reflexive to that referent. Record differences follow from this boundary omission.",
            })

        if fam == "B2" and row["mention_kind_diffs"]:
            classes.append({
                "class": "validator_error",
                "mechanism": "The R6 reviewer labeled role-bearing proper-name NPs as nominal. Policy v6 assigns proper_name when the title/role is syntactically integrated into the referring NP.",
            })
        if fam == "B2" and substantive:
            classes.append({
                "class": "generator_defect",
                "mechanism": "The target's cross-sentence pronoun evidence cites the whole antecedent sentence instead of a minimal antecedent set, so it has no target alternative for the role-bearing NP plus the later predicate.",
            })
            classes.append({
                "class": "validator_error",
                "mechanism": "The blind evidence span for the carried relation does not consistently include the gendered/role-bearing antecedent needed to support the pronoun assignment; in the affected male-pronoun cases it points to the other person.",
            })

        if fam == "B3" and (row["gold_only_mentions"] or row["blind_only_mentions"] or row["mention_kind_diffs"] or row["identity_diffs"] or row["coreference_partition_diffs"]):
            classes.append({
                "class": "validator_error",
                "mechanism": "The reviewer omitted demonstrative this when it denotes the unresolved signer, mislabeled integrated role/name NPs, and in curator-first variants swapped the pilot and curator clusters. The English explicitly distinguishes the homonyms and preserves the unresolved signer alternatives.",
            })
        if fam == "B3" and (row["gold_only_records"] or row["blind_only_records"]) and "but does not identify whether" not in text:
            classes.append({
                "class": "generator_defect",
                "mechanism": "The resolved-sign branch omits temporal_scope=later although the document explicitly begins the signing claim with Later; the reviewer records that text-grounded ordering cue.",
            })

        if fam == "B6" and (row["gold_only_records"] or row["blind_only_records"]):
            classes.append({
                "class": "annotation_policy_ambiguity",
                "mechanism": "The text has a future event with a sentence-final later modifier, while temporal_state is already future; Policy v6 does not state whether that lexical modifier also requires temporal_scope=later when no second claim is ordered against it.",
            })

        if fam == "B7" and substantive:
            classes.append({
                "class": "generator_defect",
                "mechanism": "For the superseded claim in the current-status/prior-claim construction, the target cites the entire current status clause and prior sentence; the blind set's update-cue clause plus prior proposition is a smaller sufficient alternative under Policy v6.",
            })

        if not classes:
            classes.append({
                "class": "unresolved",
                "mechanism": "No inspected mechanism matched this raw difference; requires case-level review before acceptance.",
            })

        for item in classes:
            class_doc_ids.setdefault(item["class"], set()).add(doc_id)
        substantive_evidence_record_count += len(substantive)
        family_docs[fam] += 1
        ledger.append({
            "adjudication_id": f"R6-A{len(ledger)+1:04d}",
            "document_id": doc_id,
            **context[doc_id],
            "source_locator": {
                "file": str(INPUT.relative_to(ROOT)),
                "line": input_line[doc_id],
                "text_sha256": hashlib.sha256(text.encode("utf-8")).hexdigest(),
            },
            "raw_field_difference_counts": {name: len(row[name]) for name in fields},
            "punctuation_only_evidence_record_diffs": punct_count,
            "substantive_evidence_record_diffs": len(substantive),
            "adjudicated_classes": classes,
            "raw_text_copied": False,
            "basis": "English-first coordinator review under Annotation Policy v6 and Schema v4; target labels were treated as comparison evidence, not ground truth. Agent review plus coordinator adjudication is not human gold adjudication.",
        })

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("".join(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n" for row in ledger), encoding="utf-8")
    summary = {
        "schema": "ff-kestrel-00n.r6-english-first-adjudication.v1",
        "status": "post_commit_adjudication_with_versioned_repairs_required",
        "review_units": {"counterfactual_roots": 64, "latent_states": 128, "rendered_documents": 256},
        "blind_packet": {"mentions": 1436, "entity_clusters": 908, "semantic_records": 480, "unresolved_references": 16, "event_records": 160},
        "raw_documents_with_differences": 256,
        "raw_comparison_ledger": str(RAW.relative_to(ROOT)),
        "punctuation_only_evidence_record_differences": punctuation_only_record_count,
        "substantive_evidence_record_differences": substantive_evidence_record_count,
        "document_counts_by_primary_family": dict(sorted(family_docs.items())),
        "document_counts_by_adjudicated_class_nonexclusive": {
            key: len(value) for key, value in sorted(class_doc_ids.items())
        },
        "confirmed_repair_branches": [
            "B2 cross-sentence pronoun evidence minimality",
            "B3 resolved-sign Later scope",
            "B7 minimal supersession evidence alternative",
            "Scoring v5 terminal-punctuation equivalence",
        ],
        "open_policy_question": "B6 future event modified by later and temporal_scope granularity; resolve prospectively before another blind review.",
        "limitations": [
            "The comparison and adjudication are agent-assisted, not human gold adjudication.",
            "Raw field counts cascade and are not independent failures.",
            "The 64 counterfactual roots, not the 256 documents, are the independent validation units.",
            "No model execution, feature extraction, training, QUAL generation, or protected access occurred.",
        ],
        "ledger": str(OUT.relative_to(ROOT)),
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
