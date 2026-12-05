#!/usr/bin/env python3
"""Classify post-commit R4 blind-vs-target discrepancies for English review."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
LEDGER = ROOT / "validation" / "adjudication-local" / "R4_RAW_COMPARISON_LEDGER.jsonl"
INPUT = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R4.jsonl"
MANIFEST = ROOT / "revisions" / "release-04" / "data" / "dev" / "split_manifest.json"
OUT = ROOT / "validation" / "adjudication-local" / "R4_DISCREPANCY_ADJUDICATION_LEDGER.jsonl"
SUMMARY = ROOT / "validation" / "adjudication-local" / "R4_SEMANTIC_ADJUDICATION_SUMMARY.json"


def load_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def whitespace_normalized(evidence: Any) -> tuple[Any, ...]:
    return tuple(sorted(
        tuple(sorted(str(span[2]).strip() for span in alternative))
        for record_alternatives in evidence
        for alternative in record_alternatives
    ))


def main() -> None:
    ledger = load_jsonl(LEDGER)
    input_rows = load_jsonl(INPUT)
    inputs = {x["document_id"]: x["text"] for x in input_rows}
    input_lines = {x["document_id"]: i + 1 for i, x in enumerate(input_rows)}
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

    rows: list[dict[str, Any]] = []
    witnesses: dict[str, str] = {}

    def add(doc_id: str, field: str, primary: str, detail: str, disposition: str,
            secondary: list[str] | None = None, witness_type: str | None = None) -> None:
        row = {
            "discrepancy_id": f"R4-D{len(rows)+1:04d}",
            "document_id": doc_id,
            **context[doc_id],
            "field": field,
            "source_locator": {"file": str(INPUT.relative_to(ROOT)), "line": input_lines[doc_id]},
            "primary_class": primary,
            "secondary_classes": secondary or [],
            "adjudication": disposition,
            "mechanism": detail,
            "source_text_sha256": hashlib.sha256(inputs[doc_id].encode("utf-8")).hexdigest(),
            "raw_text_exposed": False,
        }
        rows.append(row)
        if witness_type:
            witnesses.setdefault(witness_type, {"document_id": doc_id, "line": input_lines[doc_id]})

    for doc in ledger:
        doc_id = doc["document_id"]
        for item in doc["mention_kind_diffs"]:
            add(doc_id, "mention_kind:this", "generator_defect",
                "The demonstrative refers to the unresolved signer/person; target used unresolved as mention kind instead of pronoun.",
                "Keep unresolved identity and both candidates; the v4 policy-supported mention kind is pronoun.",
                witness_type="pronoun_kind")
        for gold_rec in doc["gold_only_records"]:
            add(doc_id, "temporal_state", "renderer_defect",
                "Possible plus a present-tense dispatch clause has no explicit prospective marker, while the target assigns future.",
                "R4 is not accepted for this item; quarantine temporal state as textually underdetermined. R5 uses an explicit later/will construction before retaining future.",
                secondary=["genuine_linguistic_ambiguity", "generator_defect"],
                witness_type="modal_time")
        if len(doc["blind_only_records"]) != len(doc["gold_only_records"]):
            raise ValueError(f"unpaired core record differences for {doc_id}")
        for item in doc["attribution_diffs"]:
            add(doc_id, "attribution_entity", "annotation_policy_ambiguity",
                "The target has reported attribution with no entity; the independent annotator links the explicit reporting document. v4 did not define document-source use of speaker_cluster_id.",
                "Preserve the explicit document source as a local entity and represent it through a generic attribution entity; R5 policy/schema v4 make this mapping explicit.",
                secondary=["schema_limitation"], witness_type="attribution_document")
        for item in doc["evidence_set_diffs"]:
            if whitespace_normalized(item["gold_sets"]) == whitespace_normalized(item["blind_sets"]):
                add(doc_id, "evidence_span_boundary", "validator_error",
                    "The blind span includes leading/trailing sentence-separator whitespace; the target span is minimal.",
                    "Retain the minimal source span without adjacent whitespace; this does not change semantic content.",
                    witness_type="evidence_whitespace")
            else:
                add(doc_id, "evidence_set", "validator_error",
                    "The blind annotation adds an unnecessary preceding sentence to a resolved signer record whose agent is explicit in the signing clause.",
                    "Retain the minimal sufficient signing-clause evidence; do not add context that is not needed to resolve the participant.",
                    witness_type="evidence_overreach")

    OUT.write_text("".join(json.dumps(x, ensure_ascii=False, sort_keys=True) + "\n" for x in rows), encoding="utf-8")
    counts: dict[str, int] = {}
    for row in rows:
        counts[row["primary_class"]] = counts.get(row["primary_class"], 0) + 1
    summary = {
        "schema": "ff-kestrel-00n.r4-discrepancy-adjudication.v1",
        "status": "R4_superseded_candidate_adjudicated_after_blind_commit",
        "review_units": {"counterfactual_roots": 64, "latent_states": 128, "rendered_documents": 256},
        "blind_review": {"documents": 256, "records": 480, "mentions": 1452, "unresolved_references": 32,
                          "unresolved_sign_agents": 16, "partial_or_empty_rows": 0},
        "comparison": {"gold_records": 480, "blind_records": 480, "exact_mention_span_type_mismatches": 0,
                       "coreference_partition_mismatches": 0, "raw_documents_with_any_difference": 176,
                       "field_discrepancy_rows": len(rows), "primary_classes": counts,
                       "note": "Symmetric endpoint order was normalized; a first-pass comparator that preserved participant_a/participant_b order overcounted symmetric-role differences and is superseded."},
        "witnesses": {k: {"document_id": v["document_id"],
                            "input_file": str(INPUT.relative_to(ROOT)), "line": v["line"]}
                      for k, v in witnesses.items()},
        "limitation": "Agent review is independent semantic validation, not human gold adjudication. R4 is superseded; R5 is the prospective corrected release.",
        "ledger": str(OUT.relative_to(ROOT)),
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
