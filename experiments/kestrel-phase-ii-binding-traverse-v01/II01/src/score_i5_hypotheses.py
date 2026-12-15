"""Score committed I5 partition-hypothesis coverage on exposed developmental DEV."""
from __future__ import annotations

import hashlib
import json
import random
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
I5_DIR = HEAVY / "predictions/I5/attempt-001"
CONTRACT = II01 / "II01-I5-HYPOTHESIS-SCORING-CONTRACT-V01.json"
TARGETS = (ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/"
           "revisions/release-13/pilot/dataset-r13-unique-train-full-dev/dev/targets.jsonl")
SOURCE_MAP = (ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/"
              "revisions/release-13/pilot/dataset-r13-unique-train-full-dev/dev/source_map.jsonl")
OUTPUT = HEAVY / "scores/II01-I5-AMBIGUITY-PRESERVATION-ATLAS-V01.json"
SEEDS = (101, 202, 303)
KS = (1, 2, 4)
BOOTSTRAPS = 5000
BOOTSTRAP_SEED = 20261203


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def canonical_groups(indices: list[int], labels: list[int]) -> tuple[tuple[int, ...], ...]:
    groups: dict[int, list[int]] = defaultdict(list)
    for occurrence, label in zip(indices, labels, strict=True):
        groups[label].append(occurrence)
    return tuple(sorted((tuple(sorted(group)) for group in groups.values()), key=lambda group: group[0]))


def same_partition(indices: list[int], labels: list[int], gold: dict[int, str]) -> bool:
    eligible = [i for i in indices if i in gold]
    predicted = canonical_groups(eligible, [labels[indices.index(i)] for i in eligible])
    by_gold: dict[str, list[int]] = defaultdict(list)
    for i in eligible:
        by_gold[gold[i]].append(i)
    expected = tuple(sorted((tuple(sorted(group)) for group in by_gold.values()), key=lambda group: group[0]))
    return predicted == expected


def family_id_for(doc: str, source_by_doc: dict[str, dict]) -> str:
    return source_by_doc[doc]["family_id"]


def paired_bootstrap(root_rows: dict[str, dict], field_a: str, field_b: str) -> dict:
    roots = sorted(root_rows)
    values = [root_rows[root][field_b] - root_rows[root][field_a] for root in roots]
    mean = sum(values) / len(values) if values else 0.0
    rng = random.Random(BOOTSTRAP_SEED)
    draws = []
    for _ in range(BOOTSTRAPS):
        sample = [values[rng.randrange(len(values))] for _ in roots]
        draws.append(sum(sample) / len(sample))
    draws.sort()
    return {"mean_root_level_delta": mean, "ci95_percentile": [draws[int(0.025 * BOOTSTRAPS)],
                                                                 draws[min(BOOTSTRAPS - 1, int(0.975 * BOOTSTRAPS))]],
            "resamples": BOOTSTRAPS, "root_clusters": len(roots)}


def main() -> None:
    if OUTPUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
    lock = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if sha(Path(__file__)) != lock["scoring_script_sha256"]:
        raise RuntimeError("I5 scorer source differs from frozen contract")
    if sha(TARGETS) != lock["target_sha256"] or sha(SOURCE_MAP) != lock["source_map_sha256"]:
        raise RuntimeError("frozen DEV target/source-map identity changed")
    manifest_path = I5_DIR / "II01-I5-HYPOTHESIS-MANIFEST.json"
    correction_path = I5_DIR / "II01-I5-PREDICTION-AUDIT-CORRECTION-V01.json"
    if sha(manifest_path) != lock["hypothesis_manifest_sha256"] or sha(correction_path) != lock["prediction_audit_correction_sha256"]:
        raise RuntimeError("I5 prediction provenance differs from locked scoring contract")
    for seed in SEEDS:
        path = I5_DIR / f"seed-{seed}-hypotheses.jsonl"
        if sha(path) != lock["hypothesis_files"][str(seed)]["sha256"]:
            raise RuntimeError(f"hypothesis prediction hash mismatch for seed {seed}")

    targets = read_jsonl(TARGETS)
    sources = read_jsonl(SOURCE_MAP)
    if len(targets) != 640 or len(sources) != 640:
        raise RuntimeError("DEV population size changed")
    target_by_doc = {row["document_id"]: row for row in targets}
    source_by_doc = {row["document_id"]: row for row in sources}
    if len(target_by_doc) != 640 or len(source_by_doc) != 640:
        raise RuntimeError("duplicate document identity in DEV data")

    per_seed: dict[str, dict] = {}
    family_rows: dict[str, dict] = {}
    root_seed_counts: dict[str, dict[str, dict[str, int]]] = defaultdict(lambda: defaultdict(lambda: defaultdict(int)))
    for seed in SEEDS:
        records = read_jsonl(I5_DIR / f"seed-{seed}-hypotheses.jsonl")
        if len(records) != 640:
            raise RuntimeError(f"hypothesis count mismatch for seed {seed}")
        by_k = {str(k): {"included": 0, "eligible_documents": 0, "trivial_documents": 0}
                for k in KS}
        family_k = {fam: {str(k): {"included": 0, "eligible_documents": 0} for k in KS}
                    for fam in (f"B{i}" for i in range(1, 9))}
        # Alignment uses committed pair scores; load them only after hypotheses are locked.
        # This scorer is separate from the target-free hypothesis generator.
        import gzip
        pair_path = Path(lock["pair_files"][str(seed)]["path"])
        pair_rows = [json.loads(line) for line in gzip.open(pair_path, "rt", encoding="utf-8") if line]
        pair_by_doc = {row["document_id"]: row for row in pair_rows}
        for record in records:
            doc = record["document_id"]
            target = target_by_doc[doc]
            source = source_by_doc[doc]
            pred = pair_by_doc[doc]
            by_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
            for mention in target["mentions"]:
                by_span[(mention["span"]["start_byte"], mention["span"]["end_byte"])].append(mention)
            gold: dict[int, str] = {}
            for i in record["resolved_mention_indices"]:
                pm = pred["mentions"][i]
                span = pm["span"]
                hits = by_span.get((span["start_byte"], span["end_byte"]), [])
                if len(hits) == 1 and hits[0].get("entity_cluster_id") is not None:
                    gold[i] = hits[0]["entity_cluster_id"]
            n = len(gold)
            family = family_id_for(doc, source_by_doc)
            root = source["counterfactual_root_id"]
            if n >= 2:
                pair_total = n * (n - 1) // 2
                for k in KS:
                    hypotheses = record["document_hypotheses"][:k]
                    included = any(same_partition(record["resolved_mention_indices"], h["partition_labels"], gold)
                                   for h in hypotheses)
                    row = by_k[str(k)]
                    row["eligible_documents"] += 1
                    row["included"] += int(included)
                    family_k[family][str(k)]["eligible_documents"] += 1
                    family_k[family][str(k)]["included"] += int(included)
                    root_seed_counts[root][str(seed)][str(k) + "_eligible"] += 1
                    root_seed_counts[root][str(seed)][str(k) + "_included"] += int(included)
            else:
                for k in KS:
                    by_k[str(k)]["trivial_documents"] += 1
            # Local component coverage is exact partition inclusion within each predicted
            # positive-margin component, restricted to uniquely aligned gold-resolved mentions.
            for component in record["components"]:
                local_indices = component["occurrence_indices"]
                local_gold = {i: gold[i] for i in local_indices if i in gold}
                if len(local_gold) < 2:
                    continue
                for k in KS:
                    local_hypotheses = component["hypotheses"][:k]
                    component_included = any(
                        canonical_groups([i for i in local_indices if i in local_gold],
                                         [next(label for label, group in enumerate(h["groups"]) if i in group)
                                          for i in local_indices if i in local_gold])
                        == tuple(sorted((tuple(sorted(v)) for v in _gold_groups(local_gold).values()), key=lambda g: g[0]))
                        for h in local_hypotheses
                    )
                    # The component numerator is appended below using dynamic keys.
                    row = by_k[str(k)]
                    row.setdefault("local_component_included", 0)
                    row.setdefault("local_component_denominator", 0)
                    row["local_component_denominator"] += 1
                    row["local_component_included"] += int(component_included)
        per_seed[str(seed)] = {"documents": 640, "by_k": by_k, "family_by_k": family_k}
        for fam, metrics in family_k.items():
            family_rows.setdefault(fam, {})[str(seed)] = metrics

    root_rows = {}
    for root, by_seed in root_seed_counts.items():
        rates = {}
        for k in KS:
            eligible = included = 0
            for seed in SEEDS:
                item = by_seed.get(str(seed), {})
                eligible += item.get(f"{k}_eligible", 0)
                included += item.get(f"{k}_included", 0)
            rates[str(k)] = included / eligible if eligible else 0.0
        root_rows[root] = rates
    root_ci = {"2_minus_1": paired_bootstrap(root_rows, "1", "2"),
               "4_minus_2": paired_bootstrap(root_rows, "2", "4"),
               "4_minus_1": paired_bootstrap(root_rows, "1", "4")}
    result = {
        "schema": "kestrel.ii01.i5-ambiguity-preservation-atlas.v1",
        "status": "developmental_scoring_complete", "development_only": True,
        "qualification": False, "target_sha256": sha(TARGETS),
        "hypothesis_manifest_sha256": sha(I5_DIR / "II01-I5-HYPOTHESIS-MANIFEST.json"),
        "prediction_audit_correction_sha256": sha(I5_DIR / "II01-I5-PREDICTION-AUDIT-CORRECTION-V01.json"),
        "scoring_contract_sha256": sha(CONTRACT), "per_seed": per_seed,
        "family_results": family_rows, "root_cluster_bootstrap": root_ci,
        "root_clusters": len(root_rows),
        "limitations": [
            "DEV targets and prior native predictions were previously exposed; all results are developmental, not independent qualification.",
            "Gold-partition inclusion is an oracle coverage diagnostic over retained hypotheses, not an operational selection score.",
            "Projected partitions are evaluated only over uniquely span-aligned, predicted-resolved, gold-resolved mention occurrences; missing predicted mentions cannot be recovered by this diagnostic.",
            "The I5 score ranking is not calibrated as a probability distribution and may omit the gold partition.",
        ],
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "output": str(OUTPUT), "sha256": sha(OUTPUT),
                      "per_seed": {s: v["by_k"] for s, v in per_seed.items()},
                      "bootstrap": root_ci}, sort_keys=True))


def _gold_groups(gold: dict[int, str]) -> dict[str, list[int]]:
    groups: dict[str, list[int]] = defaultdict(list)
    for occurrence, cluster in gold.items():
        groups[cluster].append(occurrence)
    return groups


if __name__ == "__main__":
    main()
