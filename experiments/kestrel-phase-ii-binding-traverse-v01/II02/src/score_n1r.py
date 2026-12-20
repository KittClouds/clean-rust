"""Score locked N1-R predictions with the pinned R13 developmental scorer."""
from __future__ import annotations

import hashlib
import importlib.util
import itertools
import json
import random
import sys
from collections import Counter, defaultdict
from math import comb
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
PARENT_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
II01_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
II02_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02")
CONTRACT = II02 / "II02-SCORING-CONTRACT-V03.json"
PRED_MANIFEST = II02_HEAVY / "predictions/n1r-attempt-001/II02-N1R-PREDICTION-MANIFEST-V01.json"
PARTITION_MANIFEST = II02_HEAVY / "partitions/n1r-attempt-001/II02-N1R-PARTITION-MANIFEST-V01.json"
OUTPUT = II02_HEAVY / "scores/II02-N1R-COMPARISON-V01.json"
SCORER = REL / "pilot/score_r13_v02.py"
SEEDS = (101, 202, 303)
METHODS = ("N0_NATIVE", "I4_EXACT", "N1R_SINGLETON", "N1R_PRESERVE")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    with path.open("r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def load_scorer():
    spec = importlib.util.spec_from_file_location("ii02_pinned_r13_scorer", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load pinned R13 scorer")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def tuple_count(nodes: int, max_arity: int = 4) -> int:
    return sum(comb(nodes, arity) for arity in range(1, min(nodes, max_arity) + 1))


def verify_before_targets(lock: dict) -> dict:
    if sha(Path(__file__)) != lock["scoring_script_sha256"]:
        raise RuntimeError("scoring script changed after scoring contract freeze")
    execution_contract = II02 / "II02-EXECUTION-CONTRACT-V01.json"
    if sha(execution_contract) != lock["execution_contract_sha256"]:
        raise RuntimeError("II02 execution contract changed")
    if sha(SCORER) != lock["pinned_scorer_sha256"]:
        raise RuntimeError("pinned R13 scorer changed")
    locked = lock["predictions_locked_before_target_open"]
    if sha(PRED_MANIFEST) != locked["n1r_prediction_manifest_sha256"]:
        raise RuntimeError("N1-R prediction manifest changed")
    pred_manifest = json.loads(PRED_MANIFEST.read_text(encoding="utf-8"))
    if sha(PARTITION_MANIFEST) != locked["n1r_partition_manifest_sha256"]:
        raise RuntimeError("N1-R partition manifest changed")
    if pred_manifest["execution_contract_sha256"] != lock["execution_contract_sha256"]:
        raise RuntimeError("N1-R predictions do not bind the frozen execution contract")
    if pred_manifest["partition_manifest_sha256"] != sha(PARTITION_MANIFEST):
        raise RuntimeError("N1-R predictions do not bind the committed partition manifest")
    if pred_manifest["status"] != "n1r_outputs_committed_with_exact_native_parity":
        raise RuntimeError("N1-R outputs did not pass required parity gates")
    for seed in SEEDS:
        parity = pred_manifest["per_seed"][str(seed)]["parity"]
        if any(parity[k] != 640 for k in ("candidate_score_arrays_bit_identical", "pair_logits_bit_identical", "native_predictions_exact", "documents")):
            raise RuntimeError(f"required parity gate failed for seed {seed}")
        for method in ("singleton", "preserve_native_ineligible"):
            item = pred_manifest["per_seed"][str(seed)]["outputs"][method]
            path = Path(item["path"])
            if path.stat().st_size != item["bytes"] or sha(path) != item["sha256"]:
                raise RuntimeError(f"N1-R prediction lock mismatch {seed}/{method}")
    # Existing comparator output and all predictions must be hash-checked before target rows are loaded.
    i4_manifest_path = II01_HEAVY / "predictions/I4/attempt-001/II01-I4-DOWNSTREAM-MANIFEST.json"
    if sha(i4_manifest_path) != locked["i4_prediction_manifest_sha256"]:
        raise RuntimeError("I4 prediction manifest changed")
    i4_manifest = json.loads(i4_manifest_path.read_text(encoding="utf-8"))
    for seed in SEEDS:
        i4_item = i4_manifest["per_seed"][str(seed)]
        if sha(Path(i4_item["i4_prediction_path"])) != i4_item["i4_prediction_sha256"]:
            raise RuntimeError(f"I4 prediction changed for seed {seed}")
        native = PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl"
        if sha(native) != locked["native_prediction_sha256"][str(seed)]:
            raise RuntimeError(f"native prediction changed for seed {seed}")
    # Only after every prediction and comparator is locked do we verify labels, then later parse them.
    labels = lock["locked_labels"]
    for path_key, hash_key in (("input_path", "input_sha256"), ("target_path", "target_sha256"),
                               ("source_map_path", "source_map_sha256")):
        if sha(Path(labels[path_key])) != labels[hash_key]:
            raise RuntimeError(f"R13 DEV file changed: {path_key}")
    return pred_manifest


def main() -> None:
    lock = json.loads(CONTRACT.read_text(encoding="utf-8"))
    pred_manifest = verify_before_targets(lock)
    scorer = load_scorer()
    # Target labels are opened only after every candidate prediction and comparator is hash-verified.
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    sources = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise RuntimeError("R13 DEV population is not the locked 640 documents")
    joined = {}
    for x, y, s in zip(inputs, targets, sources, strict=True):
        if x["document_id"] != y["document_id"] or x["document_id"] != s["document_id"]:
            raise RuntimeError("DEV label/source join mismatch")
        joined[x["document_id"]] = (x, y, s)

    predictions: dict[str, dict[str, list[dict]]] = defaultdict(dict)
    files: dict[str, dict[str, Path]] = defaultdict(dict)
    for seed in SEEDS:
        native_path = PARENT_HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl"
        i4_path = II01_HEAVY / f"predictions/I4/attempt-001/seed-{seed}-i4-predictions.jsonl"
        n1r_single = Path(pred_manifest["per_seed"][str(seed)]["outputs"]["singleton"]["path"])
        n1r_preserve = Path(pred_manifest["per_seed"][str(seed)]["outputs"]["preserve_native_ineligible"]["path"])
        for method, path in (("N0_NATIVE", native_path), ("I4_EXACT", i4_path),
                             ("N1R_SINGLETON", n1r_single), ("N1R_PRESERVE", n1r_preserve)):
            predictions[method][str(seed)] = rows(path)
            files[method][str(seed)] = path
            if len(predictions[method][str(seed)]) != 640:
                raise RuntimeError(f"prediction count mismatch: {method}/{seed}")

    scored: dict[str, dict[str, list[dict]]] = defaultdict(lambda: defaultdict(list))
    rows_index: dict[tuple[str, str, str], dict] = {}
    transitions = []
    identity_pair_changes = []
    resource: dict[str, dict[str, Counter]] = defaultdict(lambda: defaultdict(Counter))
    for method in METHODS:
        for seed in SEEDS:
            s = str(seed)
            for row in predictions[method][s]:
                doc = row["document_id"]
                if doc not in joined:
                    raise RuntimeError(f"unknown document id {doc}")
                x, gold, source = joined[doc]
                pred = row.get("prediction", row)
                if pred.get("document_id") != doc:
                    raise RuntimeError(f"prediction/document mismatch: {method}/{seed}/{doc}")
                metrics = scorer.metric_doc(x["text"], gold, pred)
                entry = {"family": source["family_id"], "root": source["counterfactual_root_id"],
                         "document_id": doc, "metrics": metrics}
                scored[s][method].append(entry)
                rows_index[(s, method, doc)] = {"gold": gold, "pred": pred, "metrics": metrics, "source": source, "row": row}
                n = len(pred.get("entity_clusters", [])) + len(pred.get("unresolved_references", []))
                resource[s][method].update({"documents": 1, "predicted_identity_nodes": n,
                    "tuple_candidates_max_arity_4": tuple_count(n, 4),
                    "predicate_evaluations_at_12_labels": tuple_count(n, 4) * 12,
                    "records_emitted": len(pred.get("semantic_records", [])),
                    "candidate_cap_dropped": int(row.get("candidate_record_cap_dropped", 0)),
                    "uncapped_positive_record_candidates": int(row.get("uncapped_positive_record_candidates", 0))})

    # Record-instance transitions and identity-pair changes are keyed by stable DEV document/record IDs.
    for seed in SEEDS:
        s = str(seed)
        for doc in joined:
            _, gold, source = joined[doc]
            base = rows_index[(s, "N0_NATIVE", doc)]
            base_pred = base["pred"]
            _, _, _, base_mp, base_pairs = scorer.gold_pred_record_match(gold, base_pred)
            base_map = {gi: pi for gi, pi in base_pairs}
            for method in ("I4_EXACT", "N1R_SINGLETON", "N1R_PRESERVE"):
                current = rows_index[(s, method, doc)]
                _, _, _, cur_mp, cur_pairs = scorer.gold_pred_record_match(gold, current["pred"])
                cur_map = {gi: pi for gi, pi in cur_pairs}
                for gi, grec in enumerate(gold["semantic_records"]):
                    was, now = gi in base_map, gi in cur_map
                    if was != now:
                        transitions.append({"seed": seed, "family": source["family_id"], "root": source["counterfactual_root_id"],
                            "document_id": doc, "gold_record_id": grec["record_id"], "predicate": grec["predicate"],
                            "method": method, "transition": "recovered" if now else "lost", "n0_exact": was, "candidate_exact": now,
                            "candidate_prediction_record_id": current["pred"]["semantic_records"][cur_map[gi]]["record_id"] if now else None})
                unmatched = [i for i in range(len(current["pred"]["semantic_records"])) if i not in cur_mp]
                for pi in unmatched:
                    rec = current["pred"]["semantic_records"][pi]
                    transitions.append({"seed": seed, "family": source["family_id"], "root": source["counterfactual_root_id"],
                        "document_id": doc, "gold_record_id": None, "predicate": rec.get("predicate"), "method": method,
                        "transition": "unmatched_predicted_record", "n0_exact": None, "candidate_exact": False,
                        "candidate_prediction_record_id": rec.get("record_id")})

                # Compare cluster decisions only for unique, resolved exact-span alignments.
                gold_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
                pred_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
                for m in gold["mentions"]:
                    gold_span[(m["span"]["start_byte"], m["span"]["end_byte"])].append(m)
                for m in base_pred["mentions"]:
                    pred_span[(m["span"]["start_byte"], m["span"]["end_byte"])].append(m)
                candidate_by_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
                for m in current["pred"]["mentions"]:
                    candidate_by_span[(m["span"]["start_byte"], m["span"]["end_byte"])].append(m)
                eligible_spans = [k for k in gold_span.keys() & pred_span.keys() & candidate_by_span.keys()
                    if len(gold_span[k]) == len(pred_span[k]) == len(candidate_by_span[k]) == 1
                    and gold_span[k][0].get("entity_cluster_id") is not None
                    and pred_span[k][0].get("entity_cluster_id") is not None
                    and candidate_by_span[k][0].get("entity_cluster_id") is not None]
                for a, b in itertools.combinations(sorted(eligible_spans), 2):
                    same_gold = gold_span[a][0]["entity_cluster_id"] == gold_span[b][0]["entity_cluster_id"]
                    same_n0 = pred_span[a][0]["entity_cluster_id"] == pred_span[b][0]["entity_cluster_id"]
                    same_new = candidate_by_span[a][0]["entity_cluster_id"] == candidate_by_span[b][0]["entity_cluster_id"]
                    if same_n0 != same_new:
                        change = ("repaired_false_merge" if same_n0 and not same_gold and not same_new else
                                  "repaired_false_split" if not same_n0 and same_gold and same_new else
                                  "introduced_false_merge" if not same_n0 and not same_gold and same_new else
                                  "introduced_false_split" if same_n0 and same_gold and not same_new else "other_partition_change")
                        identity_pair_changes.append({"seed": seed, "family": source["family_id"], "root": source["counterfactual_root_id"],
                            "document_id": doc, "candidate_method": method,
                            "left_span": list(a), "right_span": list(b), "gold_same_entity": same_gold,
                            "n0_same_entity": same_n0, "candidate_same_entity": same_new, "change": change})

    roots = sorted({r["root"] for seed in map(str, SEEDS) for method in METHODS for r in scored[seed][method]})
    families = sorted({r["family"] for seed in map(str, SEEDS) for method in METHODS for r in scored[seed][method]})
    result = {"schema": "kestrel.ii02.n1r-comparison.v1", "status": "developmental_scoring_complete",
        "development_only": True, "qualification": False, "execution_contract_sha256": lock["execution_contract_sha256"],
        "scoring_contract_sha256": sha(CONTRACT), "n1r_prediction_manifest_sha256": sha(PRED_MANIFEST),
        "target_sha256": sha(DATA / "targets.jsonl"), "scorer_sha256": sha(SCORER),
        "unit_counts": {"documents": 640, "roots": len(roots), "families": len(families), "gold_mentions": 3620,
                        "gold_records_per_seed": 1200, "seeds_repeated_not_independent": True},
        "per_seed": {}, "per_family": {}, "per_root": {}, "paired_root_bootstrap_vs_n0": {},
        "resource": {}, "record_transitions": transitions, "identity_pair_changes": identity_pair_changes,
        "limitations": ["R13 DEV was previously exposed and is used developmentally, not as independent qualification.",
          "N1-R injects corrected gold identity only for uniquely exact-span-aligned, natively resolved occurrences; it is an oracle diagnostic, not a native capability.",
          "The two unmatched-occurrence policies are prespecified sensitivity bounds; neither resolves the alignment ambiguity.",
          "N0, I4, and N1-R reuse the same frozen IA04 heads and cached UltraBERT features; no training or encoder forward was performed."]}

    for seed in map(str, SEEDS):
        result["per_seed"][seed], result["per_family"][seed], result["per_root"][seed], result["resource"][seed] = {}, {}, {}, {}
        for method in METHODS:
            vals = scored[seed][method]
            result["per_seed"][seed][method] = scorer.aggregate(vals)
            result["resource"][seed][method] = dict(resource[seed][method])
            result["per_family"][seed][method] = {f: scorer.aggregate([r for r in vals if r["family"] == f]) for f in families}
            result["per_root"][seed][method] = {root: scorer.aggregate([r for r in vals if r["root"] == root]) for root in roots}

    # Preserve complete-root counts by family and seed without collapsing the family vector.
    result["family_root_exactness"] = {}
    for method in METHODS:
        result["family_root_exactness"][method] = {}
        for family in families:
            result["family_root_exactness"][method][family] = []
            for seed in map(str, SEEDS):
                family_roots = [root for root in roots if any(
                    row["root"] == root and row["family"] == family for row in scored[seed][method])]
                exact_roots = sum(
                    result["per_root"][seed][method][root]["complete_record"]["f1"] == 1.0 and
                    result["per_root"][seed][method][root]["complete_document_exact"] == 4
                    for root in family_roots)
                result["family_root_exactness"][method][family].append({
                    "seed": int(seed), "roots": len(family_roots), "complete_roots_exact": exact_roots})

    root_counts: dict[str, dict[str, dict[str, dict[str, Counter]]]] = defaultdict(lambda: defaultdict(lambda: defaultdict(dict)))
    metric_paths = {"coreference_pairwise": ("coreference_pairwise",),
                    "directed_relation": ("relation_by_directionality", "directed"),
                    "complete_record": ("complete_record",)}
    for seed in map(str, SEEDS):
        for method in METHODS:
            for root in roots:
                docs = [r for r in scored[seed][method] if r["root"] == root]
                if not docs:
                    continue
                for name, path in metric_paths.items():
                    c = Counter()
                    for row in docs:
                        v = row["metrics"]
                        for key in path:
                            v = v[key]
                        c.update({k: v[k] for k in ("tp", "fp", "fn")})
                    root_counts[seed][method][root][name] = c
                root_counts[seed][method][root]["complete_document_exact"] = Counter({
                    "success": sum(bool(r["metrics"]["complete_document_exact"]) for r in docs), "documents": len(docs)})

    rng = random.Random(5202)
    for method in METHODS[1:]:
        method_results = {}
        for metric in ("coreference_pairwise", "directed_relation", "complete_record", "complete_document_exact"):
            deltas = []
            for _ in range(5000):
                sample = [roots[rng.randrange(len(roots))] for _ in roots]
                seed_deltas = []
                for seed in map(str, SEEDS):
                    if metric == "complete_document_exact":
                        vals = {}
                        for candidate in ("N0_NATIVE", method):
                            succ = docs = 0
                            for root in sample:
                                q = root_counts[seed][candidate][root][metric]
                                succ += q["success"]; docs += q["documents"]
                            vals[candidate] = succ / docs if docs else 0.
                    else:
                        vals = {}
                        for candidate in ("N0_NATIVE", method):
                            c = Counter()
                            for root in sample:
                                c.update(root_counts[seed][candidate][root][metric])
                            tp, fp, fn = c["tp"], c["fp"], c["fn"]
                            p = tp / (tp + fp) if tp + fp else 0.
                            r = tp / (tp + fn) if tp + fn else 0.
                            vals[candidate] = 2 * p * r / (p + r) if p + r else 0.
                    seed_deltas.append(vals[method] - vals["N0_NATIVE"])
                deltas.append(sum(seed_deltas) / len(seed_deltas))
            deltas.sort()
            method_results[metric] = {"mean_seed_averaged_delta": sum(deltas) / len(deltas),
                "ci95_percentile": [deltas[124], deltas[4874]], "resamples": 5000, "roots": len(roots), "seed_averaged": True}
        result["paired_root_bootstrap_vs_n0"][method] = method_results

    if OUTPUT.exists():
        raise FileExistsError(f"refusing to overwrite score receipt: {OUTPUT}")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    summary = {s: {m: {k: result["per_seed"][s][m].get(k) for k in
        ("coreference_pairwise", "relation_by_directionality", "event_detection", "complete_record",
         "complete_document_exact", "false_merge_count", "unresolved_participant")}
        for m in METHODS} for s in map(str, SEEDS)}
    print(json.dumps({"status": result["status"], "output": str(OUTPUT), "sha256": sha(OUTPUT),
        "per_seed": summary, "bootstrap": result["paired_root_bootstrap_vs_n0"],
        "identity_pair_change_counts": dict(Counter(x["change"] for x in identity_pair_changes)),
        "record_transition_counts": dict(Counter(x["transition"] + ":" + x["method"] for x in transitions))}, sort_keys=True))


if __name__ == "__main__":
    main()
