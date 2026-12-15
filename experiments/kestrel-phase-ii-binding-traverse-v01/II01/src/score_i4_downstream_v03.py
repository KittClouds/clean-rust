"""Score committed I4 decoder outputs against the locked native baseline."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import random
import sys
from collections import Counter, defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
DOWNSTREAM = HEAVY / "predictions/I4/attempt-001"
PARENT_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
LOCK = II01 / "II01-I4-DOWNSTREAM-SCORING-CONTRACT-V03.json"
OUTPUT = HEAVY / "scores/II01-I4-DOWNSTREAM-COMPARISON-V03.json"
SEEDS = (101, 202, 303)
METHODS = ("I0_NATIVE", "I4_EXACT")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer(path: Path):
    spec = importlib.util.spec_from_file_location("ii01_r13_scorer", path)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load the pinned R13 scorer")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def f1(tp: int, fp: int, fn: int) -> float:
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return 2 * p * r / (p + r) if p + r else 0.0


def tuple_count(nodes: int, max_arity: int = 4) -> int:
    from math import comb
    return sum(comb(nodes, arity) for arity in range(1, min(nodes, max_arity) + 1))


def compact_metrics(m: dict) -> dict:
    keys = ("mention_span_type", "boundary_only", "coreference_pairwise", "coreference_b_cubed",
            "relation_by_directionality", "event_detection", "role_reversal", "complete_record",
            "complete_document_exact", "mention_partition_exact", "semantic_records_exact",
            "record_attribute_accuracy", "unresolved", "unresolved_participant", "evidence_set",
            "false_merge_count", "schema_errors")
    return {k: m[k] for k in keys if k in m}


def main() -> None:
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    if sha(Path(__file__)) != lock["scoring_script_sha256"]:
        raise RuntimeError("scoring script differs from frozen scoring contract")
    for path, expected in lock["verified_inputs"].items():
        if sha(Path(path)) != expected:
            raise RuntimeError(f"input hash mismatch: {path}")
    import gzip
    manifest_path = DOWNSTREAM / "II01-I4-DOWNSTREAM-MANIFEST.json"
    if sha(manifest_path) != lock["i4_prediction_manifest_sha256"]:
        raise RuntimeError("I4 prediction manifest hash mismatch")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for seed in SEEDS:
        item = manifest["per_seed"][str(seed)]
        path = Path(item["i4_prediction_path"])
        if sha(path) != item["i4_prediction_sha256"]:
            raise RuntimeError(f"I4 prediction file mismatch for seed {seed}")
    targets_path = PILOT / "dataset-r13-unique-train-full-dev/dev/targets.jsonl"
    if sha(targets_path) != lock["target_sha256"]:
        raise RuntimeError("DEV target differs from pinned R13 target identity")

    scorer = load_scorer(REL / "pilot/score_r13_v02.py")
    inputs = rows(PILOT / "dataset-r13-unique-train-full-dev/dev/input.jsonl")
    targets = rows(targets_path)
    sources = rows(PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise RuntimeError("DEV panel cardinality mismatch")
    index = {x["document_id"]: (x, y, s) for x, y, s in zip(inputs, targets, sources, strict=True)}
    if len(index) != 640:
        raise RuntimeError("duplicate DEV document ID")
    all_scored: dict[str, dict[str, list[dict]]] = defaultdict(lambda: defaultdict(list))
    candidate_work: dict[str, dict[str, Counter]] = defaultdict(lambda: defaultdict(Counter))
    for seed in SEEDS:
        native_path = PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl"
        native = rows(native_path)
        i4_path = DOWNSTREAM / f"seed-{seed}-i4-predictions.jsonl"
        alternative = rows(i4_path)
        if not (len(native) == len(alternative) == 640):
            raise RuntimeError(f"prediction row count mismatch for seed {seed}")
        for method, predictions in (("I0_NATIVE", native), ("I4_EXACT", alternative)):
            for row in predictions:
                doc = row["document_id"]
                if doc not in index:
                    raise RuntimeError(f"unknown document {doc}")
                x, gold, source = index[doc]
                pred = row["prediction"]
                if pred["document_id"] != doc:
                    raise RuntimeError("prediction/document join mismatch")
                metrics = scorer.metric_doc(x["text"], gold, pred)
                all_scored[str(seed)][method].append({"family": source["family_id"], "root": source["counterfactual_root_id"],
                                                       "document_id": doc, "metrics": metrics})
                if method == "I0_NATIVE":
                    node_count = len(pred.get("entity_clusters", [])) + len(pred.get("unresolved_references", []))
                else:
                    node_count = len(pred.get("entity_clusters", [])) + len(pred.get("unresolved_references", []))
                candidate_work[str(seed)][method].update({"documents": 1, "nodes": node_count,
                    "tuple_candidates": tuple_count(node_count, 4), "predicate_evaluations": tuple_count(node_count, 4) * 12,
                    "uncapped_positive_record_candidates": row.get("uncapped_positive_record_candidates", 0) if method == "I4_EXACT" else row.get("diagnostics", {}).get("uncapped_positive_record_candidates", 0),
                    "candidate_record_cap_dropped": row.get("candidate_record_cap_dropped", 0) if method == "I4_EXACT" else row.get("diagnostics", {}).get("candidate_record_cap_dropped", 0)})

    result = {"schema": "kestrel.ii01.i4-downstream-comparison.v3", "status": "developmental_scoring_complete",
              "development_only": True, "qualification": False, "scoring_contract_sha256": sha(LOCK),
              "i4_prediction_manifest_sha256": lock["i4_prediction_manifest_sha256"], "target_sha256": lock["target_sha256"],
              "per_seed": {}, "family_results": {}, "root_results": {}, "paired_root_bootstrap": {},
              "candidate_work": {}, "document_rows": {},
              "limitations": ["DEV labels and historical native predictions were previously exposed; this is developmental evidence, not independent qualification.",
                              "I4 was selected after DEV-guided identity-atlas analysis; comparisons are not confirmatory.",
                              "The scorer measures final record quality; I4 changes predicted entity partitions only, while mention/type predictions and frozen downstream weights remain unchanged."]}
    for seed in SEEDS:
        s = str(seed)
        result["per_seed"][s] = {}
        result["candidate_work"][s] = {}
        for method in METHODS:
            scored = all_scored[s][method]
            result["per_seed"][s][method] = scorer.aggregate(scored)
            result["candidate_work"][s][method] = dict(candidate_work[s][method])
            result["family_results"].setdefault(s, {})[method] = {
                family: scorer.aggregate([r for r in scored if r["family"] == family])
                for family in sorted({r["family"] for r in scored})}
            result["root_results"].setdefault(s, {})[method] = {
                root: scorer.aggregate([r for r in scored if r["root"] == root])
                for root in sorted({r["root"] for r in scored})}
            result["document_rows"].setdefault(s, {})[method] = [
                {"family": r["family"], "root": r["root"], "document_id": r["document_id"], "metrics": compact_metrics(r["metrics"])}
                for r in scored]
    roots = sorted({r["root"] for rows_ in all_scored.values() for method in METHODS for r in rows_[method]})
    root_stats: dict[str, dict[str, dict[str, dict]]] = defaultdict(lambda: defaultdict(dict))
    for seed in map(str, SEEDS):
        for method in METHODS:
            for root in roots:
                root_docs = [r for r in all_scored[seed][method] if r["root"] == root]
                if not root_docs:
                    continue
                root_stats[seed][method][root] = {}
                for metric_name, path in (("coreference_pairwise", ("coreference_pairwise",)),
                                          ("directed_relation", ("relation_by_directionality", "directed")),
                                          ("complete_record", ("complete_record",))):
                    counts = Counter()
                    for row in root_docs:
                        value = row["metrics"]
                        for key in path:
                            value = value[key]
                        for key in ("tp", "fp", "fn"):
                            counts[key] += value[key]
                    root_stats[seed][method][root][metric_name] = counts
                root_stats[seed][method][root]["complete_document_exact"] = {
                    "success": sum(bool(r["metrics"]["complete_document_exact"]) for r in root_docs),
                    "documents": len(root_docs),
                }
    rng = random.Random(4502)
    for metric_name, path in (("coreference_pairwise", ("coreference_pairwise",)),
                              ("directed_relation", ("relation_by_directionality", "directed")),
                              ("complete_record", ("complete_record",)),
                              ("complete_document_exact", ("complete_document_exact",))):
        deltas = []
        for _ in range(5000):
            sample = [roots[rng.randrange(len(roots))] for _ in roots]
            per_seed = []
            for seed in map(str, SEEDS):
                values = {}
                for method in METHODS:
                    if metric_name == "complete_document_exact":
                        success = documents = 0
                        for root in sample:
                            stat = root_stats[seed][method][root][metric_name]
                            success += stat["success"]
                            documents += stat["documents"]
                        values[method] = success / documents if documents else 0.0
                    else:
                        c = Counter()
                        for root in sample:
                            c.update(root_stats[seed][method][root][metric_name])
                        values[method] = f1(c["tp"], c["fp"], c["fn"])
                per_seed.append(values["I4_EXACT"] - values["I0_NATIVE"])
            deltas.append(sum(per_seed) / len(per_seed))
        deltas.sort()
        result["paired_root_bootstrap"][metric_name] = {"mean_seed_averaged_delta_i4_minus_i0": sum(deltas) / len(deltas),
            "ci95_percentile": [deltas[124], deltas[4874]], "resamples": 5000, "roots": len(roots)}

    if OUTPUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "output": str(OUTPUT), "output_sha256": sha(OUTPUT),
                      "seed_overall": {s: {m: {k: result["per_seed"][s][m][k] for k in ("coreference_pairwise", "relation_directed", "relation_symmetric", "relation_reciprocal", "event_detection", "complete_record", "complete_document_exact", "false_merge_count") if k in result["per_seed"][s][m]} for m in METHODS} for s in map(str, SEEDS)},
                      "bootstrap": result["paired_root_bootstrap"]}, sort_keys=True))


if __name__ == "__main__":
    main()
