"""Freeze policy and prepare an input-only family-stratified blind review."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
FAMILIES = [f"B{i}" for i in range(1, 9)]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def canonical(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def main() -> None:
    dev = ROOT / "data" / "dev"
    manifest = json.loads((dev / "split_manifest.json").read_text(encoding="utf-8"))
    texts = (dev / "model_input.txt").read_text(encoding="utf-8").splitlines()
    alignment = [json.loads(line) for line in (dev / "input_alignment.jsonl").read_text(encoding="utf-8").splitlines()]
    by_doc = {row["document_id"]: texts[row["sequence_index"]] for row in alignment}

    # Select 8 counterfactual roots per family using only opaque root IDs.
    chosen: list[tuple[str, dict[str, Any]]] = []
    crosswalk: list[dict[str, Any]] = []
    for family in FAMILIES:
        pool = [r for r in manifest["roots"] if r["family_id"] == family]
        ordered = sorted(pool, key=lambda r: hashlib.sha256(("R2-blind-selection|" + r["counterfactual_root_id"]).encode()).hexdigest())
        if len(ordered) < 8:
            raise ValueError(f"insufficient roots in {family}")
        for root in ordered[:8]:
            chosen.append((family, root))
            crosswalk.append({"family_id": family,
                              "counterfactual_root_id": root["counterfactual_root_id"],
                              "document_ids": [d["document_id"] for s in root["states"] for d in s["documents"]]})

    doc_ids = [doc_id for _family, root in chosen for state in root["states"] for doc in state["documents"]
               for doc_id in [doc["document_id"]]]
    packets = [{"document_id": doc_id, "text": by_doc[doc_id]} for doc_id in doc_ids]
    packets.sort(key=lambda row: hashlib.sha256(("R2-blind-packet|" + row["document_id"]).encode()).hexdigest())

    blind_dir = ROOT / "validation" / "blind-key-local"
    blind_dir.mkdir(parents=True, exist_ok=True)
    packet_path = blind_dir / "R2_FRESH_BLIND_INPUT_ONLY_R3.jsonl"
    crosswalk_path = blind_dir / "R2_FRESH_BLIND_SELECTION_KEY_R3.json"
    packet_path.write_text("\n".join(canonical(row) for row in packets) + "\n", encoding="utf-8")
    crosswalk_path.write_text(json.dumps({"selected_root_count": len(chosen), "per_family_roots": 8,
                                          "selection": "sha256 over opaque root ID; no labels used",
                                          "roots": crosswalk}, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")

    policy = ROOT / "ANNOTATION_POLICY_v03.md"
    schema = ROOT / "SEMANTIC_OUTPUT_SCHEMA_v02.json"
    scoring = ROOT / "SCORING_SPECIFICATION_v02.md"
    source_files = [policy, schema, scoring, ROOT / "src" / "generator_r2.py",
                    ROOT / "src" / "dataset_writer_r2.py", ROOT / "src" / "audit_dataset_r2.py",
                    ROOT / "src" / "audit_tokenizer_r2.py", ROOT / "src" / "audit_schema_r2.js",
                    ROOT / "src" / "prepare_blind_review_r2.py",
                    dev / "model_input.txt", dev / "input_alignment.jsonl", dev / "gold_annotations.jsonl",
                    dev / "split_manifest.json", packet_path, crosswalk_path]
    freeze = {
        "schema": "ff-kestrel-00n.phase-b-r2-preblind-freeze.v1",
        "release_id": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-03",
        "status": "policy_and_review_scope_frozen_before_independent_blind_contact",
        "training_updates": 0,
        "model_forward_executed": False,
        "qual_generated": False,
        "blind_sample": {
            "counterfactual_roots": 64,
            "roots_per_family": 8,
            "latent_states": 128,
            "rendered_documents": len(packets),
            "family_coverage": FAMILIES,
            "selection_is_label_blind": True,
            "counterfactual_siblings_kept_together": True,
            "meaning_preserving_and_meaning_changing_views": True,
        },
        "policy_schema_scoring_hashes": {p.name: sha(p) for p in (policy, schema, scoring)},
        "dev_manifest_sha256": sha(dev / "split_manifest.json"),
        "dev_gold_sha256": sha(dev / "gold_annotations.jsonl"),
        "blind_packet_sha256": sha(packet_path),
        "blind_selection_key_sha256": sha(crosswalk_path),
        "source_hashes": {str(p.relative_to(ROOT)): sha(p) for p in source_files},
        "review_boundary": "validator receives public policy/schema and input-only packet; no generator code, control keys, annotations, gold, QUAL, or hidden structures",
    }
    freeze_path = ROOT / "receipts" / "PREBLIND_FREEZE_R2_R3.json"
    freeze_path.write_text(json.dumps(freeze, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"packet": str(packet_path), "documents": len(packets), "roots": len(chosen),
                      "families": FAMILIES, "freeze": str(freeze_path), "freeze_sha256": sha(freeze_path)}))


if __name__ == "__main__":
    main()
