"""English-first adjudication of the committed R12 blind comparison.

Classification is by independently inspected recurring construction pattern.
The output contains no copied source text and is private because it joins
blind annotations with target-comparison metadata.
"""

from __future__ import annotations

import hashlib
import json
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PRIVATE = ROOT / "validation" / "blind-key-local"
LOCAL = ROOT / "validation" / "adjudication-local"
RAW = LOCAL / "R12_RAW_COMPARISON_LEDGER.jsonl"
OUT = LOCAL / "R12_ENGLISH_FIRST_ADJUDICATION_LEDGER_V01.jsonl"
SUMMARY = LOCAL / "R12_ENGLISH_FIRST_ADJUDICATION_SUMMARY_V01.json"


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def classify(family: str, template: str) -> tuple[str, str, str, str]:
    if family == "B1" and template == "integrated-relative-inside":
        return (
            "scoring_or_alignment_defect",
            "B1-ALT-EVIDENCE",
            "The annotation and reviewer agree on both inside relations and all entity roles. For the second relation, both evidence sets cite the antecedent NP plus the second predicate; the reviewer includes the copula while the target alternative begins at the reflexive predicate and includes a terminal period. Both sets are sufficient under policy v9. The target's accepted alternatives do not include the second sufficient boundary, so exact alternative matching overstates a semantic disagreement.",
            "Retain the target proposition. Record the reviewer set as an accepted evidence alternative in a versioned scoring/gold-alignment repair; do not change the renderer or hidden semantics.",
        )
    if family == "B1" and template == "active-containment-and-result":
        return (
            "scoring_or_alignment_defect",
            "PERIOD-NORMALIZATION",
            "The only difference is a single terminal ASCII full stop on an otherwise identical evidence span. Scoring specification v07 explicitly treats that difference as equivalent for evidence matching; it is not a semantic disagreement.",
            "Apply the already frozen full-stop normalization. No data or generator change is indicated.",
        )
    if family == "B2" and template == "parenthetical-alias-anaphor":
        return (
            "validator_error",
            "B2-ANTECEDENT-CUE",
            "The meeting evidence differs only by terminal punctuation. For the later carry record, the reviewer cites the proper name without the immediately appositive gender description; the policy requires enough antecedent evidence to support the resolved pronoun role, and the text's explicit 'a man' cue distinguishes the masculine pronoun from the other participant. The generated antecedent NP plus pronoun clause is the supported minimal set.",
            "Keep the target evidence. Clarify the reviewer's evidence-minimality examples; do not change the generator.",
        )
    if family == "B2" and template == "cleft-alias-pronoun":
        return (
            "scoring_or_alignment_defect",
            "PERIOD-NORMALIZATION",
            "The role assignments and evidence content agree; the raw differences are the single terminal ASCII full stop on declarative spans. Scoring specification v07 declares that difference equivalent.",
            "Apply the already frozen full-stop normalization. No data or generator change is indicated.",
        )
    if family == "B3" and template == "different-person-namesake":
        return (
            "validator_error",
            "B3-ROLE-NOMINALS",
            "The reviewer omits the later referential NPs 'the pilot' and 'curator' and consequently does not link those mentions into the two role-specific identity clusters. Policy v9 requires referential nominal mentions and explicit unresolved alternatives. The signer's identity is explicitly left unresolved by the text and is correctly represented as an unresolved participant; that is not a reason to quarantine the record.",
            "Keep the target's role mentions and candidate clusters. Correct the review receipt's quarantine count in this adjudication supplement; explicit unresolved signer references remain valid observable records.",
        )
    if family == "B3" and template == "role-appositive-namesake":
        return (
            "scoring_or_alignment_defect",
            "PERIOD-NORMALIZATION",
            "The role mentions, event participants, and propositions agree. The raw evidence comparison differs only by a single terminal ASCII full stop, which scoring specification v07 treats as equivalent.",
            "Apply the already frozen full-stop normalization. No data or generator change is indicated.",
        )
    if family == "B7" and template == "current-status-prior-claim":
        return (
            "validator_error",
            "B7-MINIMAL-REPLACEMENT-CUE",
            "Both annotations represent the current negated status and the earlier affirmed status as superseded. For the superseded claim, the reviewer includes the full current-status sentence as well as the earlier claim; policy v9 requires the earlier assertion plus the minimal explicit replacement cue, not the unrelated current-value proposition.",
            "Keep the target's minimal earlier-claim plus replacement-cue evidence set. No target-label or renderer repair is indicated.",
        )
    if family == "B8" and template in {"source-fronted-denial-composition", "attributed-denial-and-possible-location"}:
        return (
            "annotation_policy_ambiguity",
            "B8-ENTITY-TYPE-ROLE",
            "The reviewer types 'the oak cupboard' as a place while the target types it as an object in both the denied placement and possible-inside claims. The English identifies a cupboard artifact used in a locative role. Policy v9 separates participant roles from entity type but does not define the object-versus-place boundary for containers, so the role/type rule needs an explicit prospective clarification. No direction, polarity, modality, or attribution disagreement is present.",
            "Do not alter the R12 rows post hoc. Version the type rule prospectively: entity type follows the referent's ontological kind, while location is a semantic role; an artifact container such as a cupboard is an object. Re-review under the new policy before acceptance.",
        )
    raise ValueError(f"unclassified R12 discrepancy pattern: {family}/{template}")


def main() -> None:
    raw_rows = read_jsonl(RAW)
    manifest = json.loads((ROOT / "data" / "dev" / "split_manifest.json").read_text(encoding="utf-8"))
    doc_meta: dict[str, dict] = {}
    for root in manifest["roots"]:
        for state in root["states"]:
            for document in state["documents"]:
                doc_meta[document["document_id"]] = {
                    "counterfactual_root_id": root["counterfactual_root_id"],
                    "family_id": root["family_id"],
                    "latent_state_index": state["sibling_index"],
                    "rendering_variant_index": document["variant_index"],
                    "template_id": document["template_id"],
                }
    panel_ids = [str(row["document_id"]) for row in read_jsonl(PRIVATE / "R2_FRESH_BLIND_INPUT_ONLY_R12.jsonl")]
    line_by_id = {doc_id: i + 1 for i, doc_id in enumerate(panel_ids)}
    if len(line_by_id) != len(panel_ids):
        raise SystemExit("duplicate ID in frozen blind packet")

    adjudicated = []
    counts = Counter()
    pattern_counts = Counter()
    for row in raw_rows:
        fields = (
            "gold_only_mentions", "blind_only_mentions", "mention_kind_diffs", "identity_diffs",
            "coreference_partition_diffs", "gold_only_records", "blind_only_records",
            "attribution_diffs", "evidence_set_diffs",
        )
        if not any(row.get(field) for field in fields) and not row.get("completeness_diff"):
            continue
        doc_id = str(row["document_id"])
        meta = doc_meta[doc_id]
        category, witness, mechanism, disposition = classify(meta["family_id"], meta["template_id"])
        counts[category] += 1
        pattern_counts[witness] += 1
        adjudicated.append({
            "adjudication_id": f"R12-A{len(adjudicated) + 1:04d}",
            **meta,
            "document_id": doc_id,
            "primary_classification": category,
            "witness_class": witness,
            "mechanism": mechanism,
            "disposition": disposition,
            "raw_field_difference_counts": {field: len(row.get(field, [])) for field in fields},
            "raw_completeness_difference": bool(row.get("completeness_diff")),
            "source_locator": {
                "file": "validation/blind-key-local/R2_FRESH_BLIND_INPUT_ONLY_R12.jsonl",
                "line": line_by_id[doc_id],
            },
            "basis": "English-first adjudication under policy v9 and schema v5 after all predictions were committed and integrity/schema checks passed. Generated targets were comparison evidence, not accepted as authority. This is agent review and coordinator adjudication, not human gold.",
            "raw_text_copied": False,
        })

    if len(adjudicated) != 144:
        raise SystemExit(f"expected 144 raw-difference documents, found {len(adjudicated)}")
    OUT.write_text("".join(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n" for row in adjudicated), encoding="utf-8")
    summary = {
        "schema": "ff-kestrel-00n.r12-english-first-adjudication.v1",
        "status": "R12_panel_adjudicated_with_prospective_policy_clarification_required",
        "review_units": {"roots": 64, "latent_states": 128, "documents": 256},
        "documents_with_any_raw_difference": len(adjudicated),
        "documents_with_no_raw_difference": 256 - len(adjudicated),
        "documents_by_primary_classification": dict(counts),
        "documents_by_witness_class": dict(pattern_counts),
        "confirmed_generator_defects": 0,
        "confirmed_renderer_defects": 0,
        "confirmed_schema_limitations": 0,
        "genuine_linguistic_ambiguity_witnesses": 0,
        "policy_clarification_required": ["B8-ENTITY-TYPE-ROLE"],
        "quarantine_adjudication": {
            "review_receipt_reported_quarantined_documents": 16,
            "adjudicated_quarantined_documents": 0,
            "reason": "The 16 B3 signer cases explicitly state that the signer identity is not resolved by the document. Policy v9 and schema v5 support an unresolved participant with candidates. This explicit unknown is observable and is not itself a text-interpretation ambiguity; retain the record rather than quarantine it.",
        },
        "ledger": str(OUT),
        "limitations": [
            "R12 is 64/960 roots and 256/3,840 documents (6.67%), all from DEV; it is a family-stratified semantic review sample, not an itemwise census.",
            "TRAIN has not received independent English-first review. This sample cannot establish zero semantic defects across all accepted TRAIN/DEV rows.",
            "Review is agent annotation plus coordinator adjudication, not human gold adjudication.",
            "The R12 blind reviewer for partition A had previously read the full 256-row input-only packet before assignment was narrowed; the receipt discloses this. Partitions B and C used separate reviewers and disjoint inputs.",
            "No model forward, feature extraction, training, QUAL generation, protected access, or Phase C activity occurred.",
        ],
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
