"""Score sealed record-conditioned role-view predictions on the Phase 0 subset."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import random
import sys
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
DATA = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
PHASE0 = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16"
SCORER_PATH = REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"
PRED_DIR = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\role_views\attempt-001")
OUT = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\scores")
CONTRACT = II02 / "II02-RECORD-CONDITIONED-VIEWS-CONTRACT-V02.json"
STRATEGIES = ("mean_baseline", "first_member", "hash_member", "max_role_confidence")
SEEDS = (101, 202, 303)
BOOTSTRAP_SEED = 20261203
BOOTSTRAP_REPS = 5000


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot import {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


def role_counter(scorer, doc: dict, record: dict) -> Counter:
    return Counter((repr(scorer.participant_sig(doc, p)), p["role"]) for p in record["participants"])


def strip_roles(record: dict) -> dict:
    value = json.loads(json.dumps(record))
    for participant in value.get("participants", []):
        participant.pop("role", None)
    return value


def load_scorer():
    return load_module("r13_scorer_ii02_role_views", SCORER_PATH)


def main() -> None:
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    manifest_path = PRED_DIR / "II02-ROLE-VIEW-PREDICTION-MANIFEST.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("status") != "predictions_committed_before_semantic_scoring":
        raise RuntimeError("predictions were not committed before scoring")
    expected_prediction_contract = contract.get("prediction_contract_sha256", sha(CONTRACT))
    if manifest.get("contract_sha256") != expected_prediction_contract:
        raise RuntimeError("prediction manifest does not bind to the frozen protocol")
    code_paths = {"runner": II02 / "src/run_record_conditioned_views.py",
        "scorer_script": Path(__file__),
        "metric_scorer": REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"}
    for name, path in code_paths.items():
        if sha(path) != contract["code_hashes"][name]:
            raise RuntimeError(f"locked scoring code changed: {name}")
    if manifest.get("encoder_forward_passes") != 0 or manifest.get("optimizer_updates") != 0:
        raise RuntimeError("unexpected model training or encoder execution")
    for name, expected in contract["hashes"].items():
        path = Path(contract["input_paths"][name])
        if sha(path) != expected:
            raise RuntimeError(f"locked input changed before scoring: {name}")
    OUT.mkdir(parents=True, exist_ok=True)
    output = OUT / "II02-RECORD-CONDITIONED-VIEW-SCORES-V02.json"
    if output.exists():
        raise SystemExit(f"refusing to overwrite score output: {output}")
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source = rows(DATA / "source_map.jsonl")
    lock = json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    rootset = set(lock["roots"])
    source_by_doc = {row["document_id"]: row for row in source}
    chosen = [row["document_id"] for row in inputs
              if source_by_doc[row["document_id"]]["counterfactual_root_id"] in rootset]
    if chosen != manifest["population"]["document_ids"]:
        raise RuntimeError("scoring population differs from prediction manifest")
    input_by_doc = {row["document_id"]: row for row in inputs}
    target_by_doc = {row["document_id"]: row for row in targets}
    scorer = load_scorer()
    result = {"schema": "kestrel.ii02.record-conditioned-view-scores.v1", "development_only": True,
        "contract_sha256": sha(CONTRACT), "prediction_manifest_sha256": sha(manifest_path),
        "scorer_sha256": sha(SCORER_PATH), "population": {"documents": 64, "roots": 16,
          "gold_mentions": 360, "seeds": list(SEEDS), "seed_repeats_are_not_independent": True},
        "inference": {"encoder_forwards": 0, "optimizer_updates": 0,
          "upstream": "D3 gold mention spans, entity types and resolved partition; semantic records used only after prediction lock"},
        "conditions": {}, "paired_bootstrap": {"root_resamples": BOOTSTRAP_REPS,
          "seed": BOOTSTRAP_SEED, "sampling_unit": "16 Phase 0 roots; all three model seeds retained together"}}
    all_root_ids = sorted(rootset)
    for strategy in STRATEGIES:
        result["conditions"][strategy] = {}
        for seed in SEEDS:
            key = f"{strategy}-seed-{seed}"
            meta = manifest["files"][key]
            pred_path = Path(meta["predictions_path"])
            trace_path = Path(meta["trace_path"])
            if sha(pred_path) != meta["predictions_sha256"] or sha(trace_path) != meta["trace_sha256"]:
                raise RuntimeError(f"prediction/trace hash mismatch for {key}")
            pred_rows = rows(pred_path)
            if len(pred_rows) != 64:
                raise RuntimeError(f"wrong prediction count for {key}")
            scored, transitions = [], []
            for row in pred_rows:
                doc_id = row["document_id"]
                if doc_id not in target_by_doc or doc_id not in input_by_doc:
                    raise RuntimeError(f"unknown document in committed outputs: {doc_id}")
                source_row = source_by_doc[doc_id]
                gold = target_by_doc[doc_id]
                pred = row["prediction"]
                metrics = scorer.metric_doc(input_by_doc[doc_id]["text"], gold, pred)
                tp, fp, fn, _matched, pairs = scorer.gold_pred_record_match(gold, pred)
                anchor_pairs = scorer._pair_anchor_records(gold, pred)
                role_correct = role_total = 0
                for (_gi, gr), (_pi, pr) in anchor_pairs:
                    gc, pc = role_counter(scorer, gold, gr), role_counter(scorer, pred, pr)
                    role_correct += sum((gc & pc).values())
                    role_total += sum(gc.values())
                scored.append({"document_id": doc_id, "family": source_row["family_id"],
                    "root": source_row["counterfactual_root_id"], "metrics": metrics,
                    "record_counts": {"tp": tp, "fp": fp, "fn": fn, "predicted": len(pred["semantic_records"]),
                                      "gold": len(gold["semantic_records"])},
                    "role_anchor_pairs": len(anchor_pairs), "role_correct_slots": role_correct,
                    "role_total_slots": role_total})
                transitions.append({"document_id": doc_id, "root": source_row["counterfactual_root_id"],
                    "family": source_row["family_id"], "record_tp": tp, "record_fp": fp, "record_fn": fn,
                    "role_anchor_pairs": len(anchor_pairs), "role_correct_slots": role_correct,
                    "role_total_slots": role_total})
            by_root = {}
            for root in all_root_ids:
                group = [r for r in scored if r["root"] == root]
                by_root[root] = {"documents": len(group), "complete_root_exact": len(group) == 4 and
                    all(r["metrics"]["complete_document_exact"] for r in group),
                    "metrics": scorer.aggregate(group),
                    "role_correct_slots": sum(r["role_correct_slots"] for r in group),
                    "role_total_slots": sum(r["role_total_slots"] for r in group)}
            summary = scorer.aggregate(scored)
            roles_correct = sum(r["role_correct_slots"] for r in scored)
            roles_total = sum(r["role_total_slots"] for r in scored)
            result["conditions"][strategy][str(seed)] = {
                "overall": summary,
                "per_family": {family: scorer.aggregate([r for r in scored if r["family"] == family])
                               for family in sorted({r["family"] for r in scored})},
                "complete_roots": sum(int(r["complete_root_exact"]) for r in by_root.values()),
                "roots": by_root, "role_binding_on_anchor_matched_records": {
                    "correct_participant_role_slots": roles_correct, "gold_slots_with_anchor_match": roles_total,
                    "accuracy": roles_correct / roles_total if roles_total else None,
                    "record_anchor_pairs": sum(r["role_anchor_pairs"] for r in scored)},
                "transition_rows": transitions,
                "prediction_sha256": meta["predictions_sha256"], "trace_sha256": meta["trace_sha256"]}
    # Verify the intervention stayed on the declared role seam: non-role fields and
    # record inventories are invariant relative to the exact mean baseline.
    invariance = {name: {"documents": 0, "record_lists_role_stripped_identical": 0,
                         "non_record_fields_identical": 0} for name in STRATEGIES if name != "mean_baseline"}
    for seed in SEEDS:
        base_key = f"mean_baseline-seed-{seed}"
        base_rows = {r["document_id"]: r for r in rows(Path(manifest["files"][base_key]["predictions_path"]))}
        for strategy in invariance:
            other_key = f"{strategy}-seed-{seed}"
            for row in rows(Path(manifest["files"][other_key]["predictions_path"])):
                base = base_rows[row["document_id"]]["prediction"]
                pred = row["prediction"]
                inv = invariance[strategy]
                inv["documents"] += 1
                base_non = {k: v for k, v in base.items() if k != "semantic_records"}
                pred_non = {k: v for k, v in pred.items() if k != "semantic_records"}
                if base_non == pred_non:
                    inv["non_record_fields_identical"] += 1
                base_records = [strip_roles(r) for r in base["semantic_records"]]
                pred_records = [strip_roles(r) for r in pred["semantic_records"]]
                if base_records == pred_records:
                    inv["record_lists_role_stripped_identical"] += 1
    result["role_seam_invariance"] = invariance
    # Paired root-cluster bootstrap pools counts across repeated seeds without treating
    # seeds as independent roots.
    # F1 needs all three counts, so compute an explicit paired bootstrap.
    rng = random.Random(BOOTSTRAP_SEED)
    delta_rows = {name: [] for name in STRATEGIES if name != "mean_baseline"}
    root_counts = {name: {root: Counter() for root in all_root_ids} for name in STRATEGIES}
    for name in STRATEGIES:
        for seed in SEEDS:
            for root, r in result["conditions"][name][str(seed)]["roots"].items():
                m = r["metrics"]["complete_record"]
                root_counts[name][root]["tp"] += m["tp"]
                root_counts[name][root]["fp"] += m["fp"]
                root_counts[name][root]["fn"] += m["fn"]
    for _ in range(BOOTSTRAP_REPS):
        sample = [rng.choice(all_root_ids) for _ in all_root_ids]
        base = Counter()
        for root in sample:
            base.update(root_counts["mean_baseline"][root])
        bp = base["tp"] / (base["tp"] + base["fp"]) if base["tp"] + base["fp"] else 0.0
        br = base["tp"] / (base["tp"] + base["fn"]) if base["tp"] + base["fn"] else 0.0
        bf1 = 2 * bp * br / (bp + br) if bp + br else 0.0
        for name in delta_rows:
            counts = Counter()
            for root in sample:
                counts.update(root_counts[name][root])
            p = counts["tp"] / (counts["tp"] + counts["fp"]) if counts["tp"] + counts["fp"] else 0.0
            r = counts["tp"] / (counts["tp"] + counts["fn"]) if counts["tp"] + counts["fn"] else 0.0
            f1 = 2 * p * r / (p + r) if p + r else 0.0
            delta_rows[name].append(f1 - bf1)
    result["complete_record_f1_paired_root_bootstrap"] = {}
    for name, vals in delta_rows.items():
        vals.sort()
        result["complete_record_f1_paired_root_bootstrap"][name] = {
            "mean_delta": sum(vals) / len(vals),
            "percentile_95_interval": [vals[int(.025 * len(vals))], vals[min(len(vals)-1, int(.975 * len(vals)))]]}
    output.write_text(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "sha256": sha(output),
        "summary": {strategy: {seed: {"record": v["overall"]["complete_record"],
            "complete_docs": v["overall"]["complete_document_exact"],
            "role": v["role_binding_on_anchor_matched_records"]}
            for seed, v in seeds.items()} for strategy, seeds in result["conditions"].items()},
        "role_seam_invariance": invariance}, sort_keys=True))


if __name__ == "__main__":
    main()
