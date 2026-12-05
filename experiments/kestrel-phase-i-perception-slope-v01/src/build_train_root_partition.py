"""Create a deterministic root-disjoint TRAIN-only partition for Phase I.

The script reads only input text and source-map metadata. It never reads target
annotations or runs a model. Roots connected by one document or exact duplicate
text are kept in the same partition.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path


SEED = "kestrel-phase-i-train-partition-v04-20261202"
BUCKETS = ("train_fit", "train_calibration", "train_validation")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    with path.open("r", encoding="utf-8") as stream:
        return [json.loads(line) for line in stream if line.strip()]


class DisjointSet:
    def __init__(self) -> None:
        self.parent: dict[str, str] = {}

    def add(self, item: str) -> None:
        self.parent.setdefault(item, item)

    def find(self, item: str) -> str:
        parent = self.parent[item]
        if parent != item:
            self.parent[item] = self.find(parent)
        return self.parent[item]

    def union(self, left: str, right: str) -> None:
        self.add(left)
        self.add(right)
        a, b = self.find(left), self.find(right)
        if a != b:
            self.parent[max(a, b)] = min(a, b)


def load_split(root: Path, split: str) -> tuple[list[dict], list[dict]]:
    base = root / split
    inputs = read_jsonl(base / "input.jsonl")
    sources = read_jsonl(base / "source_map.jsonl")
    if len(inputs) != len(sources):
        raise ValueError(f"{split}: input/source row mismatch")
    for inp, src in zip(inputs, sources, strict=True):
        if inp["document_id"] != src["document_id"]:
            raise ValueError(f"{split}: document identity mismatch")
    return inputs, sources


def stable_bucket(component: list[str]) -> str:
    key = "\n".join(sorted(component))
    number = int(hashlib.sha256(f"{SEED}\n{key}".encode()).hexdigest()[:8], 16) % 100
    if number < 15:
        return "train_calibration"
    if number < 30:
        return "train_validation"
    return "train_fit"


def roots_for(row: dict, split: str) -> list[str]:
    if split == "train":
        return sorted(set(row["source_roots"]))
    return [row["counterfactual_root_id"]]


def families_for(row: dict, split: str) -> list[str]:
    if split == "train":
        return sorted(set(row["source_families"]))
    return [row["family_id"]]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dataset-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    train_inputs, train_sources = load_split(args.dataset_root, "train")
    dev_inputs, dev_sources = load_split(args.dataset_root, "dev")
    dsu = DisjointSet()
    hash_roots: dict[str, list[str]] = defaultdict(list)
    train_root_ids: set[str] = set()
    dev_root_ids: set[str] = set()

    for split, sources, roots_seen in (("train", train_sources, train_root_ids), ("dev", dev_sources, dev_root_ids)):
        for row in sources:
            roots = roots_for(row, split)
            if not roots:
                raise ValueError(f"missing source root: {row['document_id']}")
            for item in roots:
                dsu.add(item)
                roots_seen.add(item)
            for item in roots[1:]:
                dsu.union(roots[0], item)
            hash_roots[row["text_sha256"]].extend(roots)

    overlap_roots = sorted(train_root_ids & dev_root_ids)
    if overlap_roots:
        raise ValueError(f"TRAIN/DEV source-root overlap: {len(overlap_roots)}")

    duplicate_text_groups = 0
    cross_split_duplicate_rows = 0
    train_hash_roots: dict[str, list[str]] = defaultdict(list)
    train_hash_counts: Counter[str] = Counter()
    dev_hashes = {row["text_sha256"] for row in dev_sources}
    for row in train_sources:
        train_hash_roots[row["text_sha256"]].extend(row["source_roots"])
        train_hash_counts[row["text_sha256"]] += 1
        if row["text_sha256"] in dev_hashes:
            cross_split_duplicate_rows += 1
    for text_hash, roots in train_hash_roots.items():
        if train_hash_counts[text_hash] > 1:
            duplicate_text_groups += 1
            for item in roots[1:]:
                dsu.union(roots[0], item)
    if cross_split_duplicate_rows:
        raise ValueError(f"exact TRAIN/DEV text overlap in {cross_split_duplicate_rows} TRAIN rows")

    root_family: dict[str, set[str]] = defaultdict(set)
    for src in train_sources:
        for root_id in src["source_roots"]:
            root_family[root_id].update(families_for(src, "train"))

    components: dict[str, list[str]] = defaultdict(list)
    for root_id in sorted(train_root_ids):
        components[dsu.find(root_id)].append(root_id)
    component_families = {
        key: set().union(*(root_family[root_id] for root_id in members))
        for key, members in components.items()
    }
    family_names = sorted({f for fs in component_families.values() for f in fs})
    family_totals = {
        family: sum(family in fs for fs in component_families.values())
        for family in family_names
    }
    targets = {
        family: {
            "train_fit": round(0.70 * total),
            "train_calibration": round(0.15 * total),
            "train_validation": total - round(0.70 * total) - round(0.15 * total),
        }
        for family, total in family_totals.items()
    }
    current = {family: Counter() for family in family_names}
    component_family_counts = {
        key: Counter({family: 1 for family in component_families[key]})
        for key in components
    }
    component_bucket: dict[str, str] = {}
    cross_family = [key for key in components if len(component_families[key]) > 1]
    cross_family.sort(key=lambda key: hashlib.sha256(
        f"{SEED}|{'|'.join(components[key])}".encode()
    ).hexdigest())
    for key in cross_family:
        counts = component_family_counts[key]
        def cost(bucket: str) -> float:
            total_cost = 0.0
            for family, amount in counts.items():
                scale = max(1, family_totals[family] ** 2)
                for candidate in BUCKETS:
                    before = current[family][candidate] - targets[family][candidate]
                    after = before + amount if candidate == bucket else before
                    total_cost += (after * after - before * before) / scale
            return total_cost
        bucket = min(BUCKETS, key=lambda candidate: (cost(candidate), candidate))
        component_bucket[key] = bucket
        for family, amount in counts.items():
            current[family][bucket] += amount
    for family in family_names:
        pure = [key for key in components if component_families[key] == {family}]
        pure.sort(key=lambda key: hashlib.sha256(
            f"{SEED}|{family}|{'|'.join(components[key])}".encode()
        ).hexdigest())
        remaining = {
            bucket: targets[family][bucket] - current[family][bucket]
            for bucket in BUCKETS
        }
        if any(value < 0 for value in remaining.values()) or sum(remaining.values()) != len(pure):
            raise ValueError(f"family component quotas inconsistent for {family}: {remaining}")
        for key in pure:
            bucket = max(BUCKETS, key=lambda candidate: (remaining[candidate], candidate))
            component_bucket[key] = bucket
            remaining[bucket] -= 1

    if len(component_bucket) != len(components):
        raise ValueError("unassigned root component")
    bucket_by_root = {
        root_id: component_bucket[key]
        for key, members in components.items()
        for root_id in members
    }

    doc_bucket: dict[str, str] = {}
    for src in train_sources:
        buckets = {bucket_by_root[root_id] for root_id in src["source_roots"]}
        if len(buckets) != 1:
            raise ValueError(f"connected roots split across buckets: {src['document_id']}")
        doc_bucket[src["document_id"]] = next(iter(buckets))

    split_docs = {name: [] for name in BUCKETS}
    for row in train_inputs:
        split_docs[doc_bucket[row["document_id"]]].append(row["document_id"])

    summary: dict[str, dict] = {}
    doc_families = {
        row["document_id"]: set(families_for(row, "train"))
        for row in train_sources
    }
    for bucket in BUCKETS:
        roots = sorted(root_id for root_id, value in bucket_by_root.items() if value == bucket)
        docs = [doc for doc, value in doc_bucket.items() if value == bucket]
        component_keys = sorted(key for key, value in component_bucket.items() if value == bucket)
        families: Counter[str] = Counter()
        for root_id in roots:
            for family in root_family[root_id]:
                families[family] += 1
        document_families: Counter[str] = Counter()
        for doc in docs:
            document_families.update(doc_families[doc])
        components_by_family = Counter(
            family for key in component_keys for family in component_families[key]
        )
        summary[bucket] = {
            "root_count": len(roots),
            "component_count": len(component_keys),
            "document_count": len(docs),
            "roots_by_family": dict(sorted(families.items())),
            "components_by_family": dict(sorted(components_by_family.items())),
            "documents_by_family": dict(sorted(document_families.items())),
            "document_ids": sorted(docs),
            "source_root_ids": roots,
            "component_ids": component_keys,
        }

    result = {
        "schema": "kestrel-phase-i-train-root-partition.v4",
        "campaign": "kestrel-phase-i-perception-slope-v01",
        "partition_seed": SEED,
        "source_policy": "TRAIN-only; no targets read; root links and exact duplicate text remain grouped; connected components are allocation units and are stratified toward per-family 70/15/15 component quotas",
        "source_hashes": {
            f"{split}/{name}": sha256(args.dataset_root / split / name)
            for split in ("train", "dev")
            for name in ("input.jsonl", "source_map.jsonl")
        },
        "audit": {
            "train_document_count": len(train_inputs),
            "dev_document_count": len(dev_inputs),
            "train_source_root_count": len(train_root_ids),
            "dev_source_root_count": len(dev_root_ids),
            "train_dev_root_overlap": len(overlap_roots),
            "train_components_by_family": {family: family_totals[family] for family in family_names},
            "exact_duplicate_text_groups_in_train": duplicate_text_groups,
            "exact_train_dev_duplicate_rows": cross_split_duplicate_rows,
            "connected_root_component_count": len(components),
            "multi_root_documents": sum(len(roots_for(row, "train")) > 1 for row in train_sources),
        },
        "partitions": summary,
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"audit": result["audit"], "partitions": {k: {key: value for key, value in v.items() if key != "document_ids" and key != "source_root_ids"} for k, v in summary.items()}}, indent=2))


if __name__ == "__main__":
    main()
