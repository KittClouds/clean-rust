"""Build split-separated, deterministic R2 text/gold corpora and receipts."""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from generator_r7 import FAMILIES, ROOTS, SEEDS, TEMPLATES, canonical_json_line, render_document  # noqa: E402


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def byte_span_ok(text: str, span: dict[str, Any]) -> bool:
    raw = text.encode("utf-8")
    start, end = span["start_byte"], span["end_byte"]
    return 0 <= start < end <= len(raw) and raw[start:end].decode("utf-8") == span["text"]


def validate_annotation(text: str, ann: dict[str, Any]) -> list[str]:
    errors: list[str] = []
    raw = text.encode("utf-8")
    if ann["document_utf8_bytes"] != len(raw):
        errors.append("document_utf8_bytes")
    mentions = {m["mention_id"]: m for m in ann["mentions"]}
    clusters = {c["entity_cluster_id"]: c for c in ann["entity_clusters"]}
    unresolved = {u["mention_id"]: u for u in ann["unresolved_references"]}
    if len(mentions) != len(ann["mentions"]):
        errors.append("duplicate_mention_id")
    if len(clusters) != len(ann["entity_clusters"]):
        errors.append("duplicate_cluster_id")
    for m in ann["mentions"]:
        if not byte_span_ok(text, m["span"]):
            errors.append(f"span:{m['mention_id']}")
        cid = m["entity_cluster_id"]
        if m["identity_status"] == "resolved":
            if cid not in clusters or m["mention_id"] in unresolved:
                errors.append(f"resolved_reference:{m['mention_id']}")
            elif m["mention_id"] not in clusters[cid]["mention_ids"]:
                errors.append(f"cluster_membership:{m['mention_id']}")
        elif cid is not None or m["mention_id"] not in unresolved:
            errors.append(f"unresolved_reference:{m['mention_id']}")
    for c in ann["entity_clusters"]:
        if not c["mention_ids"] or any(mid not in mentions for mid in c["mention_ids"]):
            errors.append(f"cluster_mentions:{c['entity_cluster_id']}")
        if any(mentions[mid]["entity_cluster_id"] != c["entity_cluster_id"] for mid in c["mention_ids"] if mid in mentions):
            errors.append(f"cluster_backlink:{c['entity_cluster_id']}")
    for u in ann["unresolved_references"]:
        if u["mention_id"] not in mentions or any(cid not in clusters for cid in u["candidate_cluster_ids"]):
            errors.append(f"unresolved_candidates:{u['mention_id']}")
    for r in ann["semantic_records"]:
        if r["record_kind"] == "event" and not r["event_id"]:
            errors.append(f"event_id:{r['record_id']}")
        if r["record_kind"] != "event" and r["event_id"] is not None:
            errors.append(f"non_event_id:{r['record_id']}")
        for p in r["participants"]:
            cid = p["entity_cluster_id"]
            if cid is not None and cid not in clusters:
                errors.append(f"participant_cluster:{r['record_id']}:{p['role']}")
            if p["resolution_status"] == "unresolved" and any(x not in clusters for x in p["candidate_cluster_ids"]):
                errors.append(f"participant_candidates:{r['record_id']}:{p['role']}")
        if not r["evidence_alternatives"]:
            errors.append(f"evidence_missing:{r['record_id']}")
        for alt_i, alternative in enumerate(r["evidence_alternatives"]):
            if not alternative or any(not byte_span_ok(text, s) for s in alternative):
                errors.append(f"evidence_span:{r['record_id']}:{alt_i}")
    return errors


def build_split(split: str, output_root: Path) -> dict[str, Any]:
    roots: list[dict[str, Any]] = []
    model_texts: list[str] = []
    alignment_rows: list[dict[str, Any]] = []
    gold_rows: list[dict[str, Any]] = []
    family_count = ROOTS[split] // len(FAMILIES)
    for family_i, family in enumerate(FAMILIES):
        for root_i in range(family_count):
            root_key = f"{split}|{family}|{root_i}|{SEEDS[split]}"
            root_id = hashlib.sha256(root_key.encode()).hexdigest()[:24]
            state_rows: list[dict[str, Any]] = []
            for sibling in (0, 1):
                docs = []
                for variant in (0, 1):
                    text, annotation, template_id = render_document(
                        split, family, family_i, root_i, sibling, variant
                    )
                    errs = validate_annotation(text, annotation)
                    if errs:
                        raise ValueError(f"{annotation['document_id']}:{','.join(errs)}")
                    docs.append({
                        "document_id": annotation["document_id"],
                        "template_id": template_id,
                        "variant_index": variant,
                    })
                    # The actual model-facing file contains English text only.
                    model_texts.append(text)
                    alignment_rows.append({"sequence_index": len(model_texts) - 1,
                                           "document_id": annotation["document_id"]})
                    gold_rows.append(annotation)
                state_rows.append({"sibling_index": sibling, "documents": docs})
            roots.append({
                "counterfactual_root_id": root_id,
                "split_seed": SEEDS[split],
                "family_id": family,
                "root_index_within_family": root_i,
                "latent_state_count": 2,
                "rendered_document_count": 4,
                "states": state_rows,
            })

    target = output_root / "data" / split
    target.mkdir(parents=True, exist_ok=True)
    input_path = target / "model_input.txt"
    alignment_path = target / "input_alignment.jsonl"
    gold_path = target / "gold_annotations.jsonl"
    manifest_path = target / "split_manifest.json"
    input_path.write_text("\n".join(model_texts) + "\n", encoding="utf-8")
    alignment_path.write_text("\n".join(canonical_json_line(r) for r in alignment_rows) + "\n", encoding="utf-8")
    gold_path.write_text("\n".join(canonical_json_line(r) for r in gold_rows) + "\n", encoding="utf-8")
    manifest = {
        "release": "FF-KESTREL-00N-PB-R2-TEACHING-20261129-07",
        "split": split,
        "split_seed": SEEDS[split],
        "independent_counterfactual_root_count": len(roots),
        "family_root_counts": {f: family_count for f in FAMILIES},
        "latent_state_count": len(roots) * 2,
        "rendered_document_count": len(model_texts),
        "rendering_variants_per_state": 2,
        "counterfactual_siblings_per_root": 2,
        "templates_by_family": {f: TEMPLATES[f][split] for f in FAMILIES},
        "input_file": input_path.name,
        "input_alignment_file": alignment_path.name,
        "gold_file": gold_path.name,
        "input_sha256": sha256(input_path),
        "input_alignment_sha256": sha256(alignment_path),
        "gold_sha256": sha256(gold_path),
        "roots": roots,
    }
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    return {"manifest": manifest_path, "input": input_path, "alignment": alignment_path,
            "gold": gold_path, "root_count": len(roots), "docs": len(model_texts)}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-root", type=Path, required=True)
    args = parser.parse_args()
    results = [build_split(split, args.output_root) for split in ("train", "dev")]
    ids = [json.loads(line)["document_id"] for split in results for line in split["gold"].read_text(encoding="utf-8").splitlines()]
    if len(ids) != len(set(ids)):
        raise SystemExit("document ID collision")
    for result in results:
        print(json.dumps({k: str(v) if isinstance(v, Path) else v for k, v in result.items()}, sort_keys=True))


if __name__ == "__main__":
    main()


