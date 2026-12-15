"""Score already-locked IA01 primary DEV predictions with the accepted R13 v04 scorer."""
from __future__ import annotations

import hashlib
import json
import random
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np


ROOT = Path(__file__).resolve().parents[3]
PILOT = ROOT / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01" / "revisions" / "release-13" / "pilot"
SCORER_DIR = ROOT / "experiments" / "ff-kestrel-00n" / "phase-b-r2-semantic-contract-reconciliation-v01" / "revisions" / "release-13" / "phase0-capability-anatomy"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
RUNS = HEAVY / "runs" / "IA01"
ARMS = ("uniform_control", "overlap_curriculum")
SEEDS = (101, 202, 303)
BOOTSTRAP_REPLICATES = 5000
BOOTSTRAP_SEED = 20261202


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def prediction_paths(arm: str, seed: int) -> tuple[Path, Path, Path]:
    base = RUNS / arm / "prediction_workspace" / "predictions" / "K2_PRETRAINED" / f"seed-{seed}"
    return base / "dev-predictions.jsonl", base / "PREDICTION_LOCK.json", base / "IA01_PREDICTION_LINK.json"


def verify_all_commits() -> list[dict]:
    commits = []
    for arm in ARMS:
        for seed in SEEDS:
            pred_path, lock_path, link_path = prediction_paths(arm, seed)
            if not (pred_path.is_file() and lock_path.is_file() and link_path.is_file()):
                raise FileNotFoundError(f"all six predictions must be committed before scoring: {arm}/{seed}")
            lock = json.loads(lock_path.read_text(encoding="utf-8"))
            link = json.loads(link_path.read_text(encoding="utf-8"))
            if sha256(pred_path) != lock["prediction_file_sha256"] or sha256(pred_path) != link["prediction_sha256"]:
                raise RuntimeError(f"prediction hash mismatch: {arm}/{seed}")
            if lock["dev_targets_read"] or lock["semantic_record_targets_read_as_model_inputs"]:
                raise RuntimeError(f"candidate read DEV labels: {arm}/{seed}")
            if not lock.get("prediction_committed_before_scoring"):
                raise RuntimeError(f"prediction lock does not attest pre-score commit: {arm}/{seed}")
            if lock["checkpoint_sha256"] != link["checkpoint_sha256"]:
                raise RuntimeError(f"checkpoint binding mismatch: {arm}/{seed}")
            predictions = read_jsonl(pred_path)
            if len(predictions) != 640:
                raise RuntimeError(f"expected 640 locked DEV rows, got {len(predictions)}: {arm}/{seed}")
            commits.append({
                "arm": arm,
                "seed": seed,
                "prediction_sha256": sha256(pred_path),
                "prediction_lock_sha256": sha256(lock_path),
                "prediction_link_sha256": sha256(link_path),
                "checkpoint_sha256": lock["checkpoint_sha256"],
            })
    if len(commits) != 6:
        raise RuntimeError("candidate commit census is incomplete")
    return commits


def main() -> None:
    sys.path.insert(0, str(SCORER_DIR))
    import score_r13_v04_phase0 as scorer  # accepted identity-partition scorer

    # This gate is intentionally completed before the first read of DEV targets.
    commits = verify_all_commits()
    inputs = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev" / "dev" / "input.jsonl")
    targets = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev" / "dev" / "targets.jsonl")
    sources = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev" / "dev" / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise RuntimeError("DEV scoring input/target/source census mismatch")

    scored: dict[tuple[str, int], list[dict]] = {}
    family_results: dict[str, dict] = {}
    root_results: dict[str, dict] = {}
    for arm in ARMS:
        family_results[arm] = {}
        root_results[arm] = {}
        for seed in SEEDS:
            pred_path, _, _ = prediction_paths(arm, seed)
            predictions = read_jsonl(pred_path)
            rows = []
            for x, y, source, pred in zip(inputs, targets, sources, predictions, strict=True):
                if x["document_id"] != y["document_id"] or x["document_id"] != source["document_id"] or x["document_id"] != pred["document_id"]:
                    raise RuntimeError("scoring join mismatch")
                metric = scorer.metric_doc(x["text"], y, pred["prediction"])
                rows.append({"family": source["family_id"], "root": source["counterfactual_root_id"], "metrics": metric})
            scored[(arm, seed)] = rows
            family_results[arm][str(seed)] = {
                family: scorer.aggregate([row for row in rows if row["family"] == family])
                for family in sorted({row["family"] for row in rows})
            }
            roots = {}
            for root in sorted({row["root"] for row in rows}):
                root_rows = [row for row in rows if row["root"] == root]
                roots[root] = {
                    "documents": len(root_rows),
                    "complete_root_exact": len(root_rows) == 4 and all(row["metrics"]["complete_document_exact"] for row in root_rows),
                    "metrics": scorer.aggregate(root_rows),
                }
            root_results[arm][str(seed)] = {
                "count": len(roots),
                "complete_root_exact": sum(int(value["complete_root_exact"]) for value in roots.values()),
                "family_vector": [int(roots[root]["complete_root_exact"]) for root in sorted(roots)],
            }

    overall = {
        arm: {str(seed): scorer.aggregate(scored[(arm, seed)]) for seed in SEEDS}
        for arm in ARMS
    }
    per_seed_differences = {
        str(seed): {
            "mention_span_type_f1": overall["overlap_curriculum"][str(seed)]["mention_span_type"]["f1"] - overall["uniform_control"][str(seed)]["mention_span_type"]["f1"],
            "complete_document_rate": overall["overlap_curriculum"][str(seed)]["complete_document_rate"] - overall["uniform_control"][str(seed)]["complete_document_rate"],
        }
        for seed in SEEDS
    }

    roots = sorted({row["root"] for row in scored[(ARMS[0], SEEDS[0])]})
    root_rows = {
        (arm, seed): defaultdict(list)
        for arm in ARMS for seed in SEEDS
    }
    for arm in ARMS:
        for seed in SEEDS:
            for row in scored[(arm, seed)]:
                root_rows[(arm, seed)][row["root"]].append(row)
    rng = random.Random(BOOTSTRAP_SEED)
    boot_span, boot_complete = [], []
    for _ in range(BOOTSTRAP_REPLICATES):
        sample_roots = [rng.choice(roots) for _ in roots]
        seed_span, seed_complete = [], []
        for seed in SEEDS:
            arm_metrics = {}
            for arm in ARMS:
                expanded = [row for root in sample_roots for row in root_rows[(arm, seed)][root]]
                arm_metrics[arm] = scorer.aggregate(expanded)
            seed_span.append(arm_metrics["overlap_curriculum"]["mention_span_type"]["f1"] - arm_metrics["uniform_control"]["mention_span_type"]["f1"])
            seed_complete.append(arm_metrics["overlap_curriculum"]["complete_document_rate"] - arm_metrics["uniform_control"]["complete_document_rate"])
        boot_span.append(float(np.mean(seed_span)))
        boot_complete.append(float(np.mean(seed_complete)))
    bootstrap = {
        "unit": "DEV counterfactual root, keeping all four variants and all model seeds together within each draw",
        "replicates": BOOTSTRAP_REPLICATES,
        "seed": BOOTSTRAP_SEED,
        "seed_mean_paired_difference": {
            "mention_span_type_f1": {"estimate": float(np.mean([v["mention_span_type_f1"] for v in per_seed_differences.values()])), "ci95": np.quantile(boot_span, [0.025, 0.975]).tolist()},
            "complete_document_rate": {"estimate": float(np.mean([v["complete_document_rate"] for v in per_seed_differences.values()])), "ci95": np.quantile(boot_complete, [0.025, 0.975]).tolist()},
        },
        "warning": "Repeated DEV inspection is developmental exposure, not independent qualification; B1 has only 18 source documents and is descriptive.",
    }

    result = {
        "schema": "kestrel-phase-i.ia01-developmental-dev-metrics.v1",
        "campaign": "kestrel-phase-i-perception-slope-v01",
        "experiment": "IA01_MENTION_NEGATIVE_SAMPLING",
        "developmental_only": True,
        "qual_access": False,
        "protected_access": False,
        "scorer_source_sha256": sha256(SCORER_DIR / "score_r13_v04_phase0.py"),
        "prediction_commits": commits,
        "overall_by_arm_and_seed": overall,
        "family_by_arm_and_seed": family_results,
        "counterfactual_roots_by_arm_and_seed": root_results,
        "paired_seed_differences": per_seed_differences,
        "root_cluster_bootstrap": bootstrap,
        "primary_metric": "exact span-and-type micro F1 at fixed categorical argmax",
        "complete_document_exact": "all predicted mentions, identity partition, semantic records, attributes and evidence exactly match accepted gold under R13 v04 scorer",
        "threshold_tuning": False,
        "gold_upstream_inputs_used": False,
        "training_on_dev_targets": False,
    }
    output = RUNS / "scoring" / "IA01_DEV_METRICS_V01.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        raise FileExistsError(f"refusing to overwrite previous scoring artifact: {output}")
    output.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({
        "receipt": str(output),
        "arms": {arm: {seed: {"mention_span_type": metrics["mention_span_type"], "complete_document_rate": metrics["complete_document_rate"], "complete_record": metrics["complete_record"]} for seed, metrics in values.items()} for arm, values in overall.items()},
        "paired_seed_differences": per_seed_differences,
        "root_cluster_bootstrap": bootstrap,
    }, sort_keys=True), flush=True)


if __name__ == "__main__":
    main()
