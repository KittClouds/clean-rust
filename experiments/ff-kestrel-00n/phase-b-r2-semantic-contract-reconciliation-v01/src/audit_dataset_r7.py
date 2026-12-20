"""Structural, reference, split, and counterfactual audit for R2 datasets."""

from __future__ import annotations

import hashlib
import json
from collections import Counter
from pathlib import Path
from typing import Any

from dataset_writer_r7 import validate_annotation
from generator_r7 import FAMILIES, ROOTS, TEMPLATES

ROOT = Path(__file__).resolve().parents[1]


def read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def semantic_core(annotation: dict[str, Any]) -> list[dict[str, Any]]:
    result = []
    for record in annotation["semantic_records"]:
        result.append({k: record[k] for k in (
            "record_kind", "predicate", "participants", "directionality", "polarity", "modality",
            "attribution", "temporal_state", "temporal_scope")})
    return result


def main() -> None:
    report: dict[str, Any] = {
        "schema": "ff-kestrel-00n.dataset-audit.v1",
        "release": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-07",
        "model_forward_executed": False,
        "splits": {},
        "checks": {},
        "counterfactual": {},
    }
    all_texts: dict[str, set[str]] = {}
    all_name_tokens: dict[str, set[str]] = {}
    all_docs: dict[str, dict[str, Any]] = {}
    all_roots: dict[str, dict[str, Any]] = {}
    all_templates: dict[str, set[str]] = {}
    total_errors = 0
    for split in ("train", "dev"):
        folder = ROOT / "data" / split
        manifest = json.loads((folder / "split_manifest.json").read_text(encoding="utf-8"))
        texts = (folder / "model_input.txt").read_text(encoding="utf-8").splitlines()
        alignment = read_jsonl(folder / "input_alignment.jsonl")
        gold = read_jsonl(folder / "gold_annotations.jsonl")
        ids = [a["document_id"] for a in alignment]
        if len(texts) != ROOTS[split] * 4 or len(alignment) != len(texts) or len(gold) != len(texts):
            raise ValueError(f"{split}: expected {ROOTS[split]} roots x 4 documents")
        if len(set(ids)) != len(ids) or set(ids) != {g["document_id"] for g in gold}:
            raise ValueError(f"{split}: input/gold alignment IDs mismatch")
        if [x["sequence_index"] for x in alignment] != list(range(len(texts))):
            raise ValueError(f"{split}: noncanonical sequence index")
        if any(not line or line.startswith("{") for line in texts):
            raise ValueError(f"{split}: model input is not raw English only")
        if len(manifest["roots"]) != ROOTS[split] or manifest["latent_state_count"] != ROOTS[split] * 2:
            raise ValueError(f"{split}: incorrect root/state counts")
        if manifest["rendered_document_count"] != ROOTS[split] * 4:
            raise ValueError(f"{split}: incorrect rendered document count")
        family_roots = Counter(r["family_id"] for r in manifest["roots"])
        if family_roots != Counter({f: ROOTS[split] // 8 for f in FAMILIES}):
            raise ValueError(f"{split}: family root distribution mismatch")

        by_id = dict(zip(ids, texts))
        for ann in gold:
            text = by_id[ann["document_id"]]
            errors = validate_annotation(text, ann)
            total_errors += len(errors)
            if errors:
                raise ValueError(f"{split}:{ann['document_id']}:{errors}")
            all_docs[ann["document_id"]] = ann
        templates = set()
        for root in manifest["roots"]:
            rid = root["counterfactual_root_id"]
            if rid in all_roots:
                raise ValueError("counterfactual root ID collision")
            all_roots[rid] = root
            if root["latent_state_count"] != 2 or root["rendered_document_count"] != 4:
                raise ValueError(f"root unit counts wrong: {rid}")
            if len(root["states"]) != 2:
                raise ValueError(f"counterfactual sibling count wrong: {rid}")
            state_cores = []
            for state in root["states"]:
                if len(state["documents"]) != 2:
                    raise ValueError(f"rendering count wrong: {rid}")
                docs = [all_docs.get(doc["document_id"]) for doc in state["documents"]]
                if any(d is None for d in docs):
                    raise ValueError(f"missing target for root: {rid}")
                cores = [semantic_core(d) for d in docs]
                if cores[0] != cores[1]:
                    raise ValueError(f"meaning-preserving rendering mismatch: {rid}")
                state_cores.append(cores[0])
                templates.update(doc["template_id"] for doc in state["documents"])
            if state_cores[0] == state_cores[1]:
                raise ValueError(f"counterfactual labels did not change: {rid}")
        all_templates[split] = templates
        all_texts[split] = set(texts)
        # Audit role/name-string leakage conservatively at the surface token level.
        all_name_tokens[split] = {token for line in texts for token in line.replace(".", " ").replace(",", " ").split()
                                  if len(token) > 1 and token[:1].isupper() and token not in {"The", "Later", "Earlier", "It", "If", "According", "She", "He", "I"}}
        report["splits"][split] = {
            "independent_counterfactual_roots": len(manifest["roots"]),
            "latent_states": manifest["latent_state_count"],
            "rendered_documents": len(texts),
            "roots_per_family": dict(family_roots),
            "annotation_records_checked": len(gold),
            "accepted_gold_span_or_reference_errors": 0,
            "input_is_english_only_text": True,
            "input_sha256": hashlib.sha256((folder / "model_input.txt").read_bytes()).hexdigest(),
        }
    if all_texts["train"] & all_texts["dev"]:
        raise ValueError("exact train/dev text overlap")
    if all_templates["train"] & all_templates["dev"]:
        raise ValueError("template ID overlap across train/dev")
    name_overlap = sorted(all_name_tokens["train"] & all_name_tokens["dev"])
    # Common sentence-initial words and schema vocabulary are not identity leakage.
    name_overlap = [x for x in name_overlap if x not in {"A", "The", "Later", "Earlier", "If", "It", "According", "I"}]
    if name_overlap:
        raise ValueError(f"train/dev capitalized surface token overlap: {name_overlap[:20]}")
    report["checks"] = {
        "unique_document_ids": len(all_docs),
        "unique_counterfactual_roots": len(all_roots),
        "all_source_spans_utf8_exact": True,
        "all_entity_and_candidate_references_valid": True,
        "all_evidence_spans_source_valid": True,
        "meaning_preserving_rendering_pairs": sum(ROOTS.values()),
        "meaning_changing_sibling_pairs": sum(ROOTS.values()),
        "train_dev_exact_text_overlap": 0,
        "train_dev_template_id_overlap": 0,
        "train_dev_identity_token_overlap": 0,
        "known_structural_errors": total_errors,
        "qual_generated": False,
    }
    report["counterfactual"] = {
        "per_root": "two latent states, two renderings per state",
        "expected_root_total": 960,
        "expected_state_total": 1920,
        "expected_document_total": 3840,
        "cross-family_template_holdout": True,
        "semantic_coverage_claim": "structural checks only; independent blind semantic review pending",
    }
    out = ROOT / "receipts" / "DATASET_STRUCTURAL_AUDIT_R7.json"
    out.write_text(json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": "pass", "docs": len(all_docs), "roots": len(all_roots), "receipt": str(out)}))


if __name__ == "__main__":
    main()


