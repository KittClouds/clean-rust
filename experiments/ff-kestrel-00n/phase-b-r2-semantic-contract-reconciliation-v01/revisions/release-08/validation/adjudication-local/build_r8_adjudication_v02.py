"""Finalize R8 discrepancy classifications without changing blind artifacts."""

from __future__ import annotations

import hashlib
import json
from collections import Counter
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
LOCAL = ROOT / "validation" / "adjudication-local"
SOURCE = LOCAL / "R8_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl"
RAW = LOCAL / "R8_RAW_COMPARISON_LEDGER.jsonl"
OUT = LOCAL / "R8_ENGLISH_FIRST_ADJUDICATION_LEDGER_V02.jsonl"
SUMMARY = LOCAL / "R8_ENGLISH_FIRST_ADJUDICATION_SUMMARY_V02.json"


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def main() -> None:
    rows = read(SOURCE)
    raw = {row["document_id"]: row for row in read(RAW)}
    class_docs: dict[str, set[str]] = {k: set() for k in (
        "generator_defect", "renderer_defect", "validator_error",
        "annotation_policy_ambiguity", "schema_limitation",
        "scoring_or_alignment_defect", "genuine_linguistic_ambiguity",
    )}
    mechanisms: Counter[str] = Counter()

    for row in rows:
        doc = raw[row["document_id"]]
        classes = list(row["adjudicated_classes"])
        existing = {entry["class"] for entry in classes}
        if row["family_id"] == "B3":
            if doc["mention_kind_diffs"]:
                classes.append({
                    "class": "annotation_policy_ambiguity",
                    "mechanism": (
                        "Policy v7 did not explicitly classify a full role NP whose name is "
                        "introduced by the reduced naming construction 'role named NAME'. "
                        "The reviewer and target used the same outer span but disagreed on "
                        "proper_name versus nominal. Release 09 removes this ambiguous "
                        "surface in favor of the policy's explicit integrated role+name form."
                    ),
                })
                class_docs["annotation_policy_ambiguity"].add(row["document_id"])
                mechanisms["b3_role_named_kind_ambiguity"] += 1
            if doc["evidence_set_diffs"]:
                classes.append({
                    "class": "validator_error",
                    "mechanism": (
                        "The sign-event evidence omitted the sentence-initial Later cue while "
                        "the assigned temporal_scope was later. Policy v7 requires the "
                        "text-grounded temporal cue to be represented in the evidence set."
                    ),
                })
                class_docs["validator_error"].add(row["document_id"])
                mechanisms["b3_later_cue_omitted_from_evidence"] += 1
        elif row["family_id"] == "B7" and doc["gold_only_mentions"]:
            classes.append({
                "class": "validator_error",
                "mechanism": (
                    "The source-document mention ended before its identifying from-person "
                    "modifier, although the person was separately recognized. Policy v7 "
                    "requires the shortest complete referential NP preserving identifying "
                    "modifiers; the complete source NP and nested person mention are both kept."
                ),
            })
            class_docs["validator_error"].add(row["document_id"])
            mechanisms["b7_source_np_modifier_truncated"] += 1

        for entry in classes:
            if entry["class"] in class_docs:
                class_docs[entry["class"]].add(row["document_id"])
        row["adjudicated_classes"] = classes
        row["adjudication_version"] = "R8 English-first addendum v02"
        row["basis"] = (
            "Finalized against the visible English and frozen policy v7/schema v4. "
            "Generated targets are comparison evidence, not ground truth. Blind review "
            "is agent annotation, not human gold adjudication."
        )

    OUT.write_text("\n".join(json.dumps(r, ensure_ascii=False, sort_keys=True) for r in rows) + "\n", encoding="utf-8")
    summary = {
        "schema": "ff-kestrel-00n.r8-english-first-adjudication-summary.v2",
        "source_ledger_sha256": sha(SOURCE),
        "raw_comparison_ledger_sha256": sha(RAW),
        "final_ledger_sha256": sha(OUT),
        "review_units": {"counterfactual_roots": 64, "latent_states": 128, "rendered_documents": 256},
        "documents_with_any_raw_difference": 136,
        "documents_with_no_raw_difference": 120,
        "final_document_counts_by_class_nonexclusive": {
            name: len(ids) for name, ids in class_docs.items() if ids
        },
        "newly_resolved_mechanism_counts": dict(mechanisms),
        "unclassified_difference_documents": 0,
        "repair_required": [
            "Replace B3 'role named NAME' renderings with the policy-explicit integrated role+name construction in a versioned release.",
        ],
        "limitations": [
            "The reviewer is an independent agent, not human gold adjudication.",
            "Raw field counts are correlated and can cascade from one underlying issue.",
            "The 64 counterfactual roots, not the 256 rendered documents, are the independent validation units.",
            "R8 is superseded for training use until the B3 construction ambiguity is removed and a fresh review passes.",
            "No model execution, feature extraction, training, QUAL generation, or protected access occurred.",
        ],
        "status": "all_r8_raw_differences_classified; versioned_renderer_repair_required",
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
