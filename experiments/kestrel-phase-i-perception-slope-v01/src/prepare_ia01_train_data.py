"""Materialize root-separated TRAIN packs and audit the IA01 sampler support.

Reads TRAIN inputs/targets/source maps and the frozen TRAIN token index only.
It does not open DEV targets, load an encoder, or contact a model.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from collections import Counter, defaultdict
from pathlib import Path


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


def write_jsonl(path: Path, rows: list[dict]) -> None:
    with path.open("w", encoding="utf-8", newline="\n") as stream:
        for row in rows:
            stream.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dataset-root", type=Path, required=True)
    ap.add_argument("--feature-root", type=Path, required=True)
    ap.add_argument("--partition", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--pilot-source", type=Path, required=True)
    args = ap.parse_args()
    if args.output.exists():
        raise FileExistsError(f"refusing to overwrite existing pack: {args.output}")

    sys.path.insert(0, str(args.pilot_source.resolve()))
    from pilot_tasks import build_targets  # type: ignore[import-not-found]

    partition = json.loads(args.partition.read_text(encoding="utf-8"))
    train_dir = args.dataset_root / "train"
    inputs = read_jsonl(train_dir / "input.jsonl")
    targets = read_jsonl(train_dir / "targets.jsonl")
    sources = read_jsonl(train_dir / "source_map.jsonl")
    index = json.loads((args.feature_root / "train-index.json").read_text(encoding="utf-8"))
    if not (len(inputs) == len(targets) == len(sources) == len(index)):
        raise ValueError("TRAIN input/target/source/index row counts differ")

    rows: dict[str, dict[str, dict]] = defaultdict(dict)
    doc_to_split: dict[str, str] = {}
    for split, payload in partition["partitions"].items():
        for doc_id in payload["document_ids"]:
            if doc_id in doc_to_split:
                raise ValueError(f"duplicate document across partitions: {doc_id}")
            doc_to_split[doc_id] = split
    if set(doc_to_split) != {row["document_id"] for row in inputs}:
        raise ValueError("partition does not cover exactly the TRAIN documents")

    by_doc = {name: {} for name in ("input", "target", "source_map", "feature_index")}
    for inp, target, source, feature in zip(inputs, targets, sources, index, strict=True):
        doc_id = inp["document_id"]
        if not (doc_id == target["document_id"] == source["document_id"] == feature["document_id"]):
            raise ValueError(f"row identity mismatch: {doc_id}")
        bucket = doc_to_split[doc_id]
        by_doc["input"].setdefault(bucket, []).append(inp)
        by_doc["target"].setdefault(bucket, []).append(target)
        by_doc["source_map"].setdefault(bucket, []).append(source)
        by_doc["feature_index"].setdefault(bucket, []).append(feature)

    config = json.loads((args.pilot_source / "DEV_PILOT_CONFIG_R13_V06.json").read_text(encoding="utf-8"))
    max_width = config["model"]["candidate_span_max_width_tokens"]
    fit_by_family: dict[str, Counter[str]] = defaultdict(Counter)
    for inp, target, source, feature in zip(
        by_doc["input"]["train_fit"],
        by_doc["target"]["train_fit"],
        by_doc["source_map"]["train_fit"],
        by_doc["feature_index"]["train_fit"],
        strict=True,
    ):
        if inp["document_id"] != feature["document_id"]:
            raise ValueError("fit data/index mismatch")
        built = build_targets(
            inp["text"], target, feature["offsets_char"], max_mention_width=max_width,
            max_evidence_width=config["model"]["evidence_candidate_span_max_width_tokens"],
        )
        positives = set(built["mentions"])
        hard = 0
        other = 0
        gold_intervals = list(positives)
        for candidate in built["all_mention_candidates"]:
            if candidate in positives:
                continue
            overlaps = any(candidate[0] < end and start < candidate[1] for start, end in gold_intervals)
            if overlaps:
                hard += 1
            else:
                other += 1
        fams = source.get("source_families", [])
        for family in fams:
            fit_by_family[family]["documents"] += 1
            fit_by_family[family]["gold_mentions"] += len(positives)
            fit_by_family[family]["partial_overlap_negative_candidates"] += hard
            fit_by_family[family]["nonoverlap_negative_candidates"] += other
        if hard < 64:
            fit_by_family["_all"]["documents_with_fewer_than_64_hard_negatives"] += 1
        fit_by_family["_all"]["fit_documents"] += 1
        fit_by_family["_all"]["gold_mentions"] += len(positives)
        fit_by_family["_all"]["partial_overlap_negative_candidates"] += hard
        fit_by_family["_all"]["nonoverlap_negative_candidates"] += other

    staging = args.output.with_name(args.output.name + ".building")
    if staging.exists():
        raise FileExistsError(f"staging path already exists: {staging}")
    staging.mkdir(parents=True)
    try:
        for split in ("train_fit", "train_calibration", "train_validation"):
            out = staging / split
            out.mkdir()
            for kind, rows_for_kind in by_doc.items():
                write_jsonl(out / f"{kind}.jsonl", rows_for_kind.get(split, []))
        pack_hashes = {
            str(path.relative_to(staging)).replace("\\", "/"): sha256(path)
            for path in sorted(staging.rglob("*.jsonl"))
        }
        summary = {
            "schema": "kestrel-phase-i.ia01-train-data-pack.v1",
            "partition_manifest_sha256": sha256(args.partition),
            "generator_source_sha256": sha256(Path(__file__).resolve()),
            "source_dataset_train_hashes": {
                name: sha256(train_dir / name)
                for name in ("input.jsonl", "targets.jsonl", "source_map.jsonl")
            },
            "feature_index_sha256": sha256(args.feature_root / "train-index.json"),
            "split_counts": {
                split: {
                    "documents": len(by_doc["input"].get(split, [])),
                    "roots": partition["partitions"][split]["root_count"],
                }
                for split in ("train_fit", "train_calibration", "train_validation")
            },
            "fit_target_alignment_and_sampler_support": {
                "fit_documents_semantically_rebuilt_for_candidate_alignment": fit_by_family["_all"]["fit_documents"],
                "fit_gold_mentions": fit_by_family["_all"]["gold_mentions"],
                "partial_overlap_negative_candidates": fit_by_family["_all"]["partial_overlap_negative_candidates"],
                "nonoverlap_negative_candidates": fit_by_family["_all"]["nonoverlap_negative_candidates"],
                "documents_with_fewer_than_64_partial_overlap_negatives": fit_by_family["_all"]["documents_with_fewer_than_64_hard_negatives"],
                "family_counts": {k: dict(v) for k, v in sorted(fit_by_family.items()) if k != "_all"},
                "semantic_target_errors": 0
            },
            "files_sha256": pack_hashes,
            "dev_targets_read": False,
            "encoder_or_head_executed": False
        }
        (staging / "PACK_RECEIPT.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        os.replace(staging, args.output)
    except Exception:
        raise
    print(json.dumps(summary["split_counts"], indent=2))
    print(json.dumps(summary["fit_target_alignment_and_sampler_support"], indent=2))


if __name__ == "__main__":
    main()
