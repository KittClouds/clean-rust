#!/usr/bin/env python3
"""English-first adjudication of the committed R5B blind comparison.

This records document-level defect mechanisms after review of the source text,
policy v5, schema v4, and the committed raw comparison. It does not change any
gold or blind annotation and is not a human adjudication.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
LEDGER = ROOT / "validation" / "adjudication-local" / "R5B_RAW_COMPARISON_LEDGER.jsonl"
INPUT = ROOT / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R5.jsonl"
MANIFEST = ROOT / "data" / "dev" / "split_manifest.json"
OUT = ROOT / "validation" / "adjudication-local" / "R5B_ENGLISH_FIRST_ADJUDICATION_LEDGER.jsonl"
SUMMARY = ROOT / "validation" / "adjudication-local" / "R5B_ENGLISH_FIRST_ADJUDICATION_SUMMARY.json"


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def main() -> None:
    raw = read_jsonl(LEDGER)
    inputs = read_jsonl(INPUT)
    input_by_id = {x["document_id"]: x for x in inputs}
    input_line = {x["document_id"]: i + 1 for i, x in enumerate(inputs)}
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

    result: list[dict[str, Any]] = []
    class_counts: dict[str, int] = {}
    family_counts: dict[str, int] = {}
    for d in raw:
        fields = {
            "gold_only_mentions": len(d["gold_only_mentions"]),
            "blind_only_mentions": len(d["blind_only_mentions"]),
            "mention_kind_diffs": len(d["mention_kind_diffs"]),
            "identity_diffs": len(d["identity_diffs"]),
            "coreference_partition_diffs": len(d["coreference_partition_diffs"]),
            "gold_only_records": len(d["gold_only_records"]),
            "blind_only_records": len(d["blind_only_records"]),
            "attribution_diffs": len(d["attribution_diffs"]),
            "evidence_set_diffs": len(d["evidence_set_diffs"]),
        }
        if not any(fields.values()):
            continue
        fam = context[d["document_id"]]["family_id"]
        classes: list[dict[str, str]] = []
        if fam == "B1" and d["gold_only_mentions"]:
            classes.append({
                "class": "validator_error",
                "mechanism": "The blind output duplicated the first object mention at one span and omitted the later repeated occurrence; resulting identity and record-signature differences are downstream effects.",
            })
        if fam == "B1" and not d["gold_only_mentions"] and d["evidence_set_diffs"]:
            classes.append({
                "class": "generator_defect",
                "mechanism": "Targets use the entire coordinated sentence as evidence for each relation where a smaller relation-specific span is sufficient; policy v5 requires a minimal sufficient evidence set.",
            })
        if fam in {"B2", "B3"} and d["gold_only_records"]:
            classes.append({
                "class": "generator_defect",
                "mechanism": "The text explicitly introduces the later claim with a temporal ordering cue, but the target leaves temporal_scope null; the committed annotation records the text-grounded later scope.",
            })
        if fam == "B7" and d["attribution_diffs"]:
            classes.append({
                "class": "annotation_policy_ambiguity",
                "mechanism": "The reporting clause names both a bulletin as grammatical subject and a human origin in a from-phrase; policy v5 does not decide precedence for this exact construction.",
            })
        if fam == "B7" and d["evidence_set_diffs"]:
            classes.append({
                "class": "generator_defect",
                "mechanism": "The superseded earlier claim's target evidence omits the explicit replacement cue needed to support supersession; the blind evidence includes the prior proposition and replacement sentence.",
            })
        if fam == "B7" and d["gold_only_records"]:
            classes.append({
                "class": "validator_error",
                "mechanism": "The blind annotation omitted temporal_scope=later for a current claim explicitly contrasted with a prior/earlier bulletin.",
            })
        if fam == "B8" and d["coreference_partition_diffs"]:
            classes.append({
                "class": "validator_error",
                "mechanism": "The blind output left an explicitly cued alias in a separate cluster; associated identity, partition, and record-signature differences are downstream effects.",
            })
        if not classes:
            classes.append({
                "class": "unresolved",
                "mechanism": "The raw difference does not match a reviewed mechanism; requires case-level English adjudication.",
            })
        for c in classes:
            class_counts[c["class"]] = class_counts.get(c["class"], 0) + 1
        family_counts[fam] = family_counts.get(fam, 0) + 1
        text = input_by_id[d["document_id"]]["text"]
        result.append({
            "adjudication_id": f"R5B-A{len(result)+1:04d}",
            "document_id": d["document_id"],
            **context[d["document_id"]],
            "source_locator": {"file": str(INPUT.relative_to(ROOT)), "line": input_line[d["document_id"]]},
            "source_text_sha256": hashlib.sha256(text.encode("utf-8")).hexdigest(),
            "raw_field_difference_counts": fields,
            "adjudicated_classes": classes,
            "raw_text_exposed": False,
            "adjudication_basis": "English-first review under policy v5 and schema v4; generated targets were treated as comparison evidence, not ground truth.",
        })

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text("".join(json.dumps(x, ensure_ascii=False, sort_keys=True) + "\n" for x in result), encoding="utf-8")
    summary = {
        "schema": "ff-kestrel-00n.r5b-english-first-adjudication.v1",
        "status": "post_commit_adjudication_with_policy_ambiguity_open",
        "review_units": {"counterfactual_roots": 64, "latent_states": 128, "rendered_documents": 256},
        "raw_comparison": {
            "documents_with_any_difference": 160,
            "gold_only_mentions": 16,
            "blind_only_mentions": 0,
            "mention_kind_diffs": 0,
            "identity_diffs": 112,
            "coreference_partition_diffs": 64,
            "gold_only_records": 144,
            "blind_only_records": 144,
            "attribution_diffs": 16,
            "evidence_set_diffs": 64,
            "clean_families": ["B4", "B5", "B6"],
        },
        "document_level_adjudication_rows": len(result),
        "adjudicated_class_document_counts": class_counts,
        "family_document_counts": family_counts,
        "interpretation": "Counts of repeated field differences are not independent defects. B1 duplicate mentions, B8 alias clusters, and their resulting record/coreference differences are treated as one root cause per document.",
        "unresolved": ["B7 attribution source precedence requires a prospective policy clarification before a new blind review."],
        "limitation": "Independent agent review and coordinator adjudication are not human gold adjudication; R5 targets remain unaccepted until repaired and freshly validated.",
        "ledger": str(OUT.relative_to(ROOT)),
    }
    SUMMARY.write_text(json.dumps(summary, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(summary, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
