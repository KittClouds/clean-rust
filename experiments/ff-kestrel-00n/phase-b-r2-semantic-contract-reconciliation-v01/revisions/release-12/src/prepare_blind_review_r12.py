"""Prepare a fresh, input-only R12 validation panel from unreviewed DEV roots."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SOURCE_ROOT = ROOT.parents[1]
FAMILIES = [f"B{i}" for i in range(1, 9)]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def canonical(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def main() -> None:
    train = ROOT / "data" / "train"
    dev = ROOT / "data" / "dev"
    manifest = json.loads((dev / "split_manifest.json").read_text(encoding="utf-8"))
    texts = (dev / "model_input.txt").read_text(encoding="utf-8").splitlines()
    alignment = [json.loads(line) for line in (dev / "input_alignment.jsonl").read_text(encoding="utf-8").splitlines()]
    by_doc = {row["document_id"]: texts[row["sequence_index"]] for row in alignment}
    prior_blind_dir = SOURCE_ROOT / "validation" / "blind-key-local"
    out_blind_dir = ROOT / "validation" / "blind-key-local"
    out_blind_dir.mkdir(parents=True, exist_ok=True)

    excluded_doc_ids: set[str] = set()
    prior_text_hashes: set[str] = set()
    exclusion_files = []
    for name in (
        "R2_FRESH_BLIND_INPUT_ONLY.jsonl",
        "R2_FRESH_BLIND_INPUT_ONLY_R2.jsonl",
        "R2_FRESH_BLIND_INPUT_ONLY_R3.jsonl",
        "R2_FRESH_BLIND_INPUT_ONLY_R4.jsonl",
        "R2_FRESH_BLIND_INPUT_ONLY_R5.jsonl",
        "R2_FRESH_BLIND_INPUT_ONLY_R6.jsonl",
        "R2_FRESH_BLIND_INPUT_ONLY_R7.jsonl",
    ):
        path = prior_blind_dir / name
        if path.exists():
            rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]
            excluded_doc_ids.update(str(row["document_id"]) for row in rows)
            prior_text_hashes.update(hashlib.sha256(str(row["text"]).encode("utf-8")).hexdigest() for row in rows)
            exclusion_files.append({"path": str(path.relative_to(SOURCE_ROOT)), "sha256": sha(path), "documents": len(rows)})

    # R8 is in the versioned revisions tree rather than the campaign root.
    r8_panel = SOURCE_ROOT / "revisions" / "release-08" / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R8.jsonl"
    if r8_panel.exists():
        rows = [json.loads(line) for line in r8_panel.read_text(encoding="utf-8").splitlines()]
        excluded_doc_ids.update(str(row["document_id"]) for row in rows)
        prior_text_hashes.update(hashlib.sha256(str(row["text"]).encode("utf-8")).hexdigest() for row in rows)
        exclusion_files.append({"path": str(r8_panel.relative_to(SOURCE_ROOT)), "sha256": sha(r8_panel), "documents": len(rows)})

    # R9's packet was inspected by the reviewer but produced no annotations.
    # Exclude it anyway so no inspected text re-enters a blind review.
    r9_panel = SOURCE_ROOT / "revisions" / "release-09" / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R9.jsonl"
    if r9_panel.exists():
        rows = [json.loads(line) for line in r9_panel.read_text(encoding="utf-8").splitlines()]
        excluded_doc_ids.update(str(row["document_id"]) for row in rows)
        prior_text_hashes.update(hashlib.sha256(str(row["text"]).encode("utf-8")).hexdigest() for row in rows)
        exclusion_files.append({"path": str(r9_panel.relative_to(SOURCE_ROOT)), "sha256": sha(r9_panel), "documents": len(rows)})

    # R10 never reached blind review, but its B1 text was used in preflight; keep
    # that intermediate candidate out of the fresh panel as well.
    r10_texts = SOURCE_ROOT / "revisions" / "release-10" / "data" / "dev" / "model_input.txt"
    if r10_texts.exists():
        lines = r10_texts.read_text(encoding="utf-8").splitlines()
        prior_text_hashes.update(hashlib.sha256(line.encode("utf-8")).hexdigest() for line in lines)
        exclusion_files.append({"path": str(r10_texts.relative_to(SOURCE_ROOT)), "sha256": sha(r10_texts), "documents": len(lines)})

    # R11's selected input-only packet has already been semantically reviewed;
    # keep every reviewed exact text out of this fresh panel.
    r11_panel = SOURCE_ROOT / "revisions" / "release-11" / "validation" / "blind-key-local" / "R2_FRESH_BLIND_INPUT_ONLY_R11.jsonl"
    if r11_panel.exists():
        rows = [json.loads(line) for line in r11_panel.read_text(encoding="utf-8").splitlines()]
        excluded_doc_ids.update(str(row["document_id"]) for row in rows)
        prior_text_hashes.update(hashlib.sha256(str(row["text"]).encode("utf-8")).hexdigest() for row in rows)
        exclusion_files.append({"path": str(r11_panel.relative_to(SOURCE_ROOT)), "sha256": sha(r11_panel), "documents": len(rows)})

    chosen: list[tuple[str, dict[str, Any]]] = []
    crosswalk: list[dict[str, Any]] = []
    for family in FAMILIES:
        pool = []
        for root in manifest["roots"]:
            if root["family_id"] != family:
                continue
            ids = [d["document_id"] for state in root["states"] for d in state["documents"]]
            if not any(doc_id in excluded_doc_ids for doc_id in ids) and not any(
                hashlib.sha256(by_doc[doc_id].encode("utf-8")).hexdigest() in prior_text_hashes
                for doc_id in ids
            ):
                pool.append(root)
        ordered = sorted(
            pool,
            key=lambda root: hashlib.sha256(("R12-blind-selection|" + root["counterfactual_root_id"]).encode()).hexdigest(),
        )
        selected_roots = []
        selected_text_hashes: set[str] = set()
        for root in ordered:
            ids = [d["document_id"] for state in root["states"] for d in state["documents"]]
            hashes = [hashlib.sha256(by_doc[doc_id].encode("utf-8")).hexdigest() for doc_id in ids]
            if len(hashes) != len(set(hashes)) or selected_text_hashes.intersection(hashes):
                continue
            selected_roots.append(root)
            selected_text_hashes.update(hashes)
            if len(selected_roots) == 8:
                break
        if len(selected_roots) < 8:
            raise ValueError(f"insufficient text-unique unreviewed roots in {family}: {len(selected_roots)}")
        for root in selected_roots:
            chosen.append((family, root))
            crosswalk.append({
                "family_id": family,
                "counterfactual_root_id": root["counterfactual_root_id"],
                "document_ids": [d["document_id"] for s in root["states"] for d in s["documents"]],
            })

    doc_ids = [d["document_id"] for _family, root in chosen for state in root["states"] for d in state["documents"]]
    packets = [{"document_id": doc_id, "text": by_doc[doc_id]} for doc_id in doc_ids]
    packets.sort(key=lambda row: hashlib.sha256(("R12-blind-packet|" + row["document_id"]).encode()).hexdigest())
    panel_text_hashes = [hashlib.sha256(row["text"].encode("utf-8")).hexdigest() for row in packets]
    if len(panel_text_hashes) != len(set(panel_text_hashes)):
        raise ValueError("within-panel exact-text duplicate detected")
    repeated_texts = [row for row in packets if hashlib.sha256(row["text"].encode("utf-8")).hexdigest() in prior_text_hashes]
    repeated_texts_by_family = {}
    selected_family_by_doc = {
        doc["document_id"]: family
        for family, root in chosen
        for state in root["states"]
        for doc in state["documents"]
    }
    for row in repeated_texts:
        family = selected_family_by_doc[row["document_id"]]
        repeated_texts_by_family[family] = repeated_texts_by_family.get(family, 0) + 1

    packet_path = out_blind_dir / "R2_FRESH_BLIND_INPUT_ONLY_R12.jsonl"
    key_path = out_blind_dir / "R2_FRESH_BLIND_SELECTION_KEY_R12.json"
    packet_path.write_text("\n".join(canonical(row) for row in packets) + "\n", encoding="utf-8")
    key_path.write_text(json.dumps({
        "selected_root_count": len(chosen),
        "per_family_roots": 8,
        "selection": "sha256 over opaque root ID after excluding previously reviewed document IDs and exact text hashes; no labels used",
        "roots": crosswalk,
    }, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")

    policy = ROOT / "ANNOTATION_POLICY_v09.md"
    schema = ROOT / "SEMANTIC_OUTPUT_SCHEMA_v05.json"
    scoring = ROOT / "SCORING_SPECIFICATION_v07.md"
    sources = [
        policy, schema, scoring,
        ROOT / "src" / "generator_r12.py", ROOT / "src" / "dataset_writer_r12.py",
        ROOT / "src" / "audit_dataset_r12.py", ROOT / "src" / "audit_tokenizer_r12.py",
        ROOT / "src" / "audit_schema_r12.js", ROOT / "src" / "audit_b7_repair_r12.py",
        ROOT / "src" / "audit_b3_integrated_names_r12.py",
        ROOT / "src" / "audit_b1_semantics_r12.py",
        ROOT / "src" / "prepare_blind_review_r12.py",
        ROOT / "receipts" / "DATASET_STRUCTURAL_AUDIT_R12.json",
        ROOT / "receipts" / "TOKENIZER_AUDIT_R12.json",
        ROOT / "receipts" / "SCHEMA_VALIDATION_R12.json",
        ROOT / "receipts" / "B7_REPAIR_AUDIT_R12.json",
        ROOT / "receipts" / "B3_INTEGRATED_NAME_AUDIT_R12.json",
        ROOT / "receipts" / "B1_SEMANTICS_AUDIT_R12.json",
        train / "model_input.txt", train / "input_alignment.jsonl", train / "gold_annotations.jsonl",
        train / "split_manifest.json",
        dev / "model_input.txt", dev / "input_alignment.jsonl", dev / "gold_annotations.jsonl",
        dev / "split_manifest.json", packet_path, key_path,
    ]
    freeze = {
        "schema": "ff-kestrel-00n.phase-b-r2-preblind-freeze.v1",
        "release_id": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-12",
        "status": "policy_and_review_scope_frozen_before_independent_blind_contact",
        "training_updates": 0,
        "model_forward_executed": False,
        "qual_generated": False,
        "blind_sample": {
            "counterfactual_roots": len(chosen),
            "roots_per_family": 8,
            "latent_states": len(chosen) * 2,
            "rendered_documents": len(packets),
            "family_coverage": FAMILIES,
            "selection_is_label_blind": True,
            "counterfactual_siblings_kept_together": True,
            "meaning_preserving_and_meaning_changing_views": True,
            "previously_reviewed_document_ids_excluded": len(excluded_doc_ids),
            "previously_seen_exact_texts_in_fresh_root_panel": len(repeated_texts),
            "previously_seen_exact_texts_by_family": dict(sorted(repeated_texts_by_family.items())),
            "within_panel_unique_exact_texts": len(panel_text_hashes),
            "within_panel_duplicate_excess": len(panel_text_hashes) - len(set(panel_text_hashes)),
            "selection_excludes_prior_roots_by_document_identity": True,
        },
        "previous_panel_exclusion_files": exclusion_files,
        "policy_schema_scoring_hashes": {p.name: sha(p) for p in (policy, schema, scoring)},
        "dev_manifest_sha256": sha(dev / "split_manifest.json"),
        "dev_gold_sha256": sha(dev / "gold_annotations.jsonl"),
        "blind_packet_sha256": sha(packet_path),
        "blind_selection_key_sha256": sha(key_path),
        "source_hashes": {str(p.relative_to(ROOT)): sha(p) for p in sources},
        "review_boundary": "validator receives only public policy/schema and input-only packet; no generator code, control key, annotations, gold, QUAL, or hidden structures",
    }
    freeze_path = ROOT / "receipts" / "PREBLIND_FREEZE_R2_R12.json"
    freeze_path.write_text(json.dumps(freeze, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "packet": str(packet_path),
        "documents": len(packets),
        "roots": len(chosen),
        "families": FAMILIES,
        "excluded_prior_documents": len(excluded_doc_ids),
        "freeze": str(freeze_path),
        "freeze_sha256": sha(freeze_path),
    }, sort_keys=True))


if __name__ == "__main__":
    main()

