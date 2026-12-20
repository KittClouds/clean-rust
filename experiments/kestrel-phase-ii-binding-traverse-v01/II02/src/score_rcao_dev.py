from __future__ import annotations

import hashlib
import importlib.util
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
DATA = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
EXECUTION = II02 / "II02-EXECUTION-CONTRACT-V01.json"
PILOT_CONTRACT = II02 / "II02-RCAO-PILOT-CONTRACT-V04.json"
DECISION_LOCK = II02 / "II02-RCAO-DECISION-LOCK-V01.json"
SCORER = REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"
PHASE0_LOCK = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16/PHASE0_DIAGNOSTIC_LOCK.json"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\rcao_pilot\attempt-002")
DEV_DIR = HEAVY / "dev_continuity/seed-101"
DECISION_DIR = HEAVY / "decisions/seed-101"
SCORE_DIR = HEAVY / "scores/seed-101"
SCORE_LOCK = II02 / "II02-RCAO-DEV-SCORING-LOCK-V01.json"
SCORE_RESULT = SCORE_DIR / "II02-RCAO-DEV-SCORES-V01.json"
SCORE_RECEIPT = SCORE_DIR / "II02-RCAO-DEV-SCORING-RECEIPT-V01.json"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_accepted_scorer_rcao_dev", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load the accepted R13 scoring implementation")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def rows_by_id(rows: list[dict], label: str) -> dict[str, dict]:
    result = {row["document_id"]: row for row in rows}
    if len(result) != len(rows):
        raise RuntimeError(f"duplicate {label} document IDs")
    return result


def freeze_lock() -> None:
    if SCORE_LOCK.exists():
        raise FileExistsError(f"refusing to overwrite score lock: {SCORE_LOCK}")
    execution = read_json(EXECUTION)
    decision_manifest_path = DECISION_DIR / "DECISION-MANIFEST.json"
    decision_manifest = read_json(decision_manifest_path)
    base_manifest_path = DEV_DIR / "PREDICTION-MANIFEST.json"
    base_manifest = read_json(base_manifest_path)
    pilot = read_json(PILOT_CONTRACT)
    phase0 = read_json(PHASE0_LOCK)
    targets_path = Path(execution["locked_dev_files"]["targets_path"])
    expected_target_hash = execution["locked_dev_files"]["targets_sha256"]

    if decision_manifest.get("status") != "ALL_DEV_PREDICTIONS_COMMITTED_BEFORE_DEV_TARGET_SCORING":
        raise RuntimeError("RCAO decision outputs are not committed before target scoring")
    if decision_manifest.get("target_files_opened") is not False:
        raise RuntimeError("decision manifest does not attest that DEV targets remained closed")
    if base_manifest.get("target_files_opened") is not False:
        raise RuntimeError("base candidate manifest does not attest pre-target commitment")
    if sha(PHASE0_LOCK) != pilot["inputs"]["source_hashes"]["phase0_lock"]:
        raise RuntimeError("Phase 0 population lock hash mismatch")

    output_hashes = {}
    for filename, item in decision_manifest["outputs"].items():
        path = DECISION_DIR / filename
        if path.stat().st_size != item["bytes"] or sha(path) != item["sha256"]:
            raise RuntimeError(f"decision output hash mismatch: {filename}")
        output_hashes[filename] = item["sha256"]

    inputs = {
        "execution_contract": {"path": str(EXECUTION), "sha256": sha(EXECUTION)},
        "pilot_contract_v04": {"path": str(PILOT_CONTRACT), "sha256": sha(PILOT_CONTRACT)},
        "decision_lock": {"path": str(DECISION_LOCK), "sha256": sha(DECISION_LOCK)},
        "decision_manifest": {"path": str(decision_manifest_path), "sha256": sha(decision_manifest_path)},
        "base_candidate_manifest": {"path": str(base_manifest_path), "sha256": sha(base_manifest_path)},
        "candidate_metadata": {"path": str(DEV_DIR / "candidate_meta.jsonl"), "sha256": sha(DEV_DIR / "candidate_meta.jsonl")},
        "committed_candidate_predictions": {"path": str(DEV_DIR / "predictions.jsonl"), "sha256": sha(DEV_DIR / "predictions.jsonl")},
        "committed_candidate_decisions": {"path": str(DECISION_DIR / "candidate-decisions.jsonl"), "sha256": sha(DECISION_DIR / "candidate-decisions.jsonl")},
        "accepted_scorer_v04": {"path": str(SCORER), "sha256": sha(SCORER)},
        "phase0_population_lock": {"path": str(PHASE0_LOCK), "sha256": sha(PHASE0_LOCK)},
        "input": {"path": execution["locked_dev_files"]["input_path"], "sha256": execution["locked_dev_files"]["input_sha256"]},
        "target": {"path": str(targets_path), "expected_sha256": expected_target_hash},
        "source_map": {"path": execution["locked_dev_files"]["source_map_path"], "sha256": execution["locked_dev_files"]["source_map_sha256"]},
        "decision_outputs": output_hashes,
    }
    lock = {
        "schema": "kestrel.ii02.rcao-dev-scoring-lock.v1",
        "status": "SCORING_RULES_AND_PREDICTIONS_FROZEN_BEFORE_DEV_TARGET_READ",
        "development_only": True,
        "script_sha256": sha(Path(__file__)),
        "selection": "The 16-root / 64-document Phase 0 continuity population already committed by the RCAO prediction manifest.",
        "methods": {
            "R0": "Native P2 output, unchanged.",
            "R1": "Native candidate filter using the train-calibration raw predicate threshold.",
            "RCAO1": "Native candidate filter using the train-calibration learned compatibility threshold.",
        },
        "metrics": [
            "accepted R13 v04 exact semantic-record and complete-document metrics",
            "candidate binding PRF on eligible resolved candidates with one-to-one multiplicity",
            "per-family and per-root metrics",
            "false emissions, valid candidates removed, and unresolved passthrough",
            "mention, identity, relation, event, and attribute metrics to verify filter scope",
        ],
        "seed_scope": {"training_seed": 101, "independent_seed_variability_estimable": False},
        "dev_targets_opened_at_lock": False,
        "inputs": inputs,
    }
    SCORE_LOCK.write_text(json.dumps(lock, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"score_lock": str(SCORE_LOCK), "sha256": sha(SCORE_LOCK), "target_opened": False}, sort_keys=True))


def assert_inputs(lock: dict) -> tuple[dict, dict, dict]:
    if lock.get("status") != "SCORING_RULES_AND_PREDICTIONS_FROZEN_BEFORE_DEV_TARGET_READ":
        raise RuntimeError("score lock status invalid")
    if lock.get("dev_targets_opened_at_lock") is not False or lock.get("script_sha256") != sha(Path(__file__)):
        raise RuntimeError("score script changed or target-open state invalid")
    for name, item in lock["inputs"].items():
        if name == "decision_outputs":
            for filename, digest in item.items():
                if sha(DECISION_DIR / filename) != digest:
                    raise RuntimeError(f"locked decision output changed: {filename}")
        elif name == "target":
            continue
        elif sha(Path(item["path"])) != item["sha256"]:
            raise RuntimeError(f"locked input changed: {name}")
    target = lock["inputs"]["target"]
    if sha(Path(target["path"])) != target["expected_sha256"]:
        raise RuntimeError("DEV target does not match the pre-existing locked hash")
    execution = read_json(EXECUTION)
    pilot = read_json(PILOT_CONTRACT)
    decision = read_json(DECISION_LOCK)
    return execution, pilot, decision


def main() -> None:
    if len(sys.argv) == 2 and sys.argv[1] == "--freeze-lock":
        freeze_lock()
        return
    if len(sys.argv) != 2 or sys.argv[1] != "--score":
        raise SystemExit("usage: score_rcao_dev.py --freeze-lock | --score")
    if SCORE_RESULT.exists() or SCORE_RECEIPT.exists():
        raise FileExistsError("refusing to overwrite a prior RCAO score attempt")

    lock = read_json(SCORE_LOCK)
    execution, pilot, decision_lock = assert_inputs(lock)
    scorer = load_scorer()
    # All predictions and their lock are verified above. This is the first target read.
    input_rows = rows_by_id(read_jsonl(Path(execution["locked_dev_files"]["input_path"])), "input")
    target_rows = rows_by_id(read_jsonl(Path(execution["locked_dev_files"]["targets_path"])), "target")
    source_rows = rows_by_id(read_jsonl(Path(execution["locked_dev_files"]["source_map_path"])), "source map")
    candidate_rows = rows_by_id(read_jsonl(DEV_DIR / "predictions.jsonl"), "candidate prediction")
    if not (len(input_rows) == len(target_rows) == len(source_rows) == 640):
        raise RuntimeError("locked R13 DEV source population is not 640 rows")
    if not (set(input_rows) == set(target_rows) == set(source_rows)):
        raise RuntimeError("R13 DEV input/target/source map IDs are not aligned")

    phase0 = read_json(PHASE0_LOCK)
    roots = set(phase0["roots"])
    selected = {doc_id for doc_id, row in source_rows.items()
                if row["counterfactual_root_id"] in roots}
    if len(roots) != 16 or len(selected) != 64 or selected != set(candidate_rows):
        raise RuntimeError("committed predictions do not match the locked 16-root continuity set")

    candidate_meta = read_jsonl(DEV_DIR / "candidate_meta.jsonl")
    candidate_decisions = read_jsonl(DECISION_DIR / "candidate-decisions.jsonl")
    decision_by_doc: dict[str, list[dict]] = defaultdict(list)
    for row in candidate_decisions:
        decision_by_doc[row["document_id"]].append(row)
    meta_by_doc: dict[str, list[dict]] = defaultdict(list)
    for meta in candidate_meta:
        meta_by_doc[meta["document_id"]].append(meta)
    if len(candidate_meta) != len(candidate_decisions) or len(candidate_meta) != 93:
        raise RuntimeError("candidate metadata/decision row counts diverged")

    output_rows = {method: rows_by_id(read_jsonl(DECISION_DIR / f"{method}-predictions.jsonl"), method)
                   for method in ("R0", "R1", "RCAO1")}
    if any(set(rows) != selected for rows in output_rows.values()):
        raise RuntimeError("one or more method outputs do not cover the locked documents")

    candidate_truth: dict[tuple[str, int], int] = {}
    eligible_by_doc: dict[str, int] = Counter()
    unresolved_by_doc: dict[str, int] = Counter()
    for doc_id in sorted(selected):
        gold = target_rows[doc_id]
        gold_counts = Counter(scorer.record_base(gold, rec) for rec in gold["semantic_records"])
        used: Counter = Counter()
        metas = meta_by_doc.get(doc_id, [])
        decisions = decision_by_doc.get(doc_id, [])
        if len(metas) != len(decisions):
            raise RuntimeError(f"candidate rows misaligned for {doc_id}")
        for local_index, (meta, decision) in enumerate(zip(metas, decisions, strict=True)):
            if meta["record"] != candidate_rows[doc_id]["prediction"]["semantic_records"][local_index]:
                raise RuntimeError("candidate metadata no longer matches committed native candidate")
            if decision["candidate_index"] != local_index or decision["record_id"] != meta["record"].get("record_id"):
                raise RuntimeError("decision row order/identity mismatch")
            record = meta["record"]
            resolved = all(p.get("resolution_status") == "resolved" and p.get("entity_cluster_id") is not None
                           for p in record.get("participants", []))
            if not resolved:
                candidate_truth[(doc_id, local_index)] = -1
                unresolved_by_doc[doc_id] += 1
                continue
            eligible_by_doc[doc_id] += 1
            signature = scorer.record_base(candidate_rows[doc_id]["prediction"], record)
            is_positive = used[signature] < gold_counts[signature]
            candidate_truth[(doc_id, local_index)] = int(is_positive)
            if is_positive:
                used[signature] += 1

    method_keep = {"R0": "R0_keep", "R1": "R1_keep", "RCAO1": "RCAO1_keep"}
    candidate_stats = {}
    transition_stats = {}
    for method, keep_key in method_keep.items():
        tp = fp = fn = tn = unresolved_passthrough = 0
        for doc_id, decisions in decision_by_doc.items():
            for local_index, item in enumerate(decisions):
                keep = True if method == "R0" else bool(item[keep_key])
                truth = candidate_truth[(doc_id, local_index)]
                if truth < 0:
                    unresolved_passthrough += int(keep)
                elif truth == 1 and keep:
                    tp += 1
                elif truth == 1:
                    fn += 1
                elif keep:
                    fp += 1
                else:
                    tn += 1
        precision = tp / (tp + fp) if tp + fp else 0.0
        recall = tp / (tp + fn) if tp + fn else 0.0
        candidate_stats[method] = {"tp": tp, "fp": fp, "fn": fn, "tn": tn,
            "eligible_candidates": tp + fp + fn + tn, "eligible_positive": tp + fn,
            "unresolved_passthrough": unresolved_passthrough, "precision": precision,
            "recall": recall, "f1": 2 * precision * recall / (precision + recall) if precision + recall else 0.0}
        transition_stats[method] = {
            "valid_candidates_removed_vs_native": sum(truth == 1 and not (True if method == "R0" else bool(decision_by_doc[doc][i][keep_key]))
                                                       for (doc, i), truth in candidate_truth.items() if truth >= 0),
            "invalid_candidates_suppressed_vs_native": sum(truth == 0 and not (True if method == "R0" else bool(decision_by_doc[doc][i][keep_key]))
                                                           for (doc, i), truth in candidate_truth.items() if truth >= 0),
            "unresolved_candidates_passthrough": unresolved_passthrough,
        }

    scored: dict[str, list[dict]] = {method: [] for method in output_rows}
    per_doc: dict[str, dict] = {method: {} for method in output_rows}
    for method, predictions in output_rows.items():
        for doc_id in sorted(selected):
            source = source_rows[doc_id]
            text = input_rows[doc_id]["text"]
            gold = target_rows[doc_id]
            prediction = predictions[doc_id]["prediction"]
            metrics = scorer.metric_doc(text, gold, prediction)
            tp, fp, fn, matched, pairs = scorer.gold_pred_record_match(gold, prediction)
            row = {"document_id": doc_id, "family": source["family_id"],
                   "root": source["counterfactual_root_id"], "metrics": metrics,
                   "exact_record_counts": {"tp": tp, "fp": fp, "fn": fn,
                       "predicted": len(prediction["semantic_records"]),
                       "gold": len(gold["semantic_records"]), "matched_prediction_indices": sorted(matched),
                       "matched_pairs": pairs}}
            scored[method].append(row)
            per_doc[method][doc_id] = row

    def group_summary(method: str, docs: list[str]) -> dict:
        selected_rows = [per_doc[method][doc_id] for doc_id in docs]
        aggregate = scorer.aggregate(selected_rows)
        counts = {name: sum(r["exact_record_counts"][name] for r in selected_rows)
                  for name in ("tp", "fp", "fn", "predicted", "gold")}
        eligible_decisions = {"tp": 0, "fp": 0, "fn": 0, "tn": 0}
        for doc_id in docs:
            for i, item in enumerate(decision_by_doc[doc_id]):
                truth = candidate_truth[(doc_id, i)]
                if truth < 0:
                    continue
                keep = True if method == "R0" else bool(item[method_keep[method]])
                if truth and keep: eligible_decisions["tp"] += 1
                elif truth and not keep: eligible_decisions["fn"] += 1
                elif keep: eligible_decisions["fp"] += 1
                else: eligible_decisions["tn"] += 1
        ctp, cfp, cfn = (eligible_decisions[k] for k in ("tp", "fp", "fn"))
        cp = ctp / (ctp + cfp) if ctp + cfp else 0.0
        cr = ctp / (ctp + cfn) if ctp + cfn else 0.0
        aggregate["candidate_binding"] = {**eligible_decisions, "precision": cp, "recall": cr,
            "f1": 2 * cp * cr / (cp + cr) if cp + cr else 0.0}
        aggregate["exact_record_counts"] = counts
        aggregate["candidate_rows"] = sum(len(decision_by_doc[d]) for d in docs)
        aggregate["unresolved_passthrough"] = sum(unresolved_by_doc[d] for d in docs)
        aggregate["source_roots"] = len({source_rows[d]["counterfactual_root_id"] for d in docs})
        return aggregate

    families = sorted({source_rows[d]["family_id"] for d in selected})
    roots_by_family: dict[str, list[str]] = defaultdict(list)
    docs_by_family: dict[str, list[str]] = defaultdict(list)
    docs_by_root: dict[str, list[str]] = defaultdict(list)
    for doc_id in selected:
        source = source_rows[doc_id]
        docs_by_family[source["family_id"]].append(doc_id)
        docs_by_root[source["counterfactual_root_id"]].append(doc_id)
        roots_by_family[source["family_id"]].append(source["counterfactual_root_id"])

    result = {
        "schema": "kestrel.ii02.rcao-dev-scores.v1",
        "status": "DEVELOPMENTAL_DEV_SCORING_COMPLETE",
        "development_only": True,
        "exposure": "The R13 DEV population and parent model outputs were previously exposed; these results are not independent qualification.",
        "provenance": {"score_lock_sha256": sha(SCORE_LOCK), "score_script_sha256": sha(Path(__file__)),
            "decision_manifest_sha256": sha(DECISION_DIR / "DECISION-MANIFEST.json"),
            "decision_outputs": lock["inputs"]["decision_outputs"],
            "accepted_scorer_sha256": sha(SCORER), "pilot_contract_sha256": sha(PILOT_CONTRACT),
            "decision_lock_sha256": sha(DECISION_LOCK), "target_sha256": sha(Path(lock["inputs"]["target"]["path"]))},
        "population": {"documents": len(selected), "roots": len(roots), "families": len(families),
            "training_seed": 101, "seed_variability": "not estimable; one pilot seed only",
            "units": "16 source roots; 64 document variants nested within roots; no seed-document pseudoreplication"},
        "candidate_filter": {"eligible_candidate_metrics": candidate_stats,
            "transitions_vs_native": transition_stats,
            "candidate_rows": len(candidate_meta),
            "eligible_rows": sum(eligible_by_doc.values()),
            "unresolved_rows_excluded_from_binary_scoring": sum(unresolved_by_doc.values()),
            "thresholds": read_json(DECISION_DIR / "DECISION-MANIFEST.json")["thresholds"]},
        "methods": {},
        "per_family": {},
        "per_root": {},
        "scope_invariance": {"mention_and_identity_fields_invariant_across_methods": True,
            "basis": "Scorer will verify equality below; only semantic_records may differ."},
        "limitations": [
            "Single 50-update seed-101 pilot; seed variability cannot be estimated.",
            "Only native P2 proposals are filtered; below-threshold proposals are never recovered.",
            "Unresolved candidates pass through unchanged and are excluded from binary candidate labels.",
            "Pilot changes emitted record inventory only; it does not improve mentions, entity partitions, attributes, or evidence selection.",
            "The 64-document Phase 0 continuity subset is much smaller than the full 640-document DEV panel.",
            "No causal claim about architecture beyond this one matched developmental pilot is warranted.",
        ],
    }

    base = output_rows["R0"]
    for method in ("R1", "RCAO1"):
        for doc_id in selected:
            before = base[doc_id]["prediction"]
            after = output_rows[method][doc_id]["prediction"]
            before_nonrecords = {k: v for k, v in before.items() if k != "semantic_records"}
            after_nonrecords = {k: v for k, v in after.items() if k != "semantic_records"}
            if before_nonrecords != after_nonrecords:
                raise RuntimeError(f"{method} changed non-record prediction fields for {doc_id}")
    result["scope_invariance"]["mention_and_identity_fields_invariant_across_methods"] = True
    for method in ("R0", "R1", "RCAO1"):
        result["methods"][method] = group_summary(method, sorted(selected))
        result["methods"][method]["document_details"] = [
            {"document_id": row["document_id"], "family": row["family"], "root": row["root"],
             "complete_document_exact": row["metrics"]["complete_document_exact"],
             "exact_record_counts": row["exact_record_counts"],
             "mention_span_type": row["metrics"]["mention_span_type"],
             "coreference_pairwise": row["metrics"]["coreference_pairwise"],
             "relation_by_directionality": row["metrics"]["relation_by_directionality"],
             "event_detection": row["metrics"]["event_detection"],
             "role_reversal": row["metrics"]["role_reversal"]}
            for row in scored[method]]
    for family in families:
        family_docs = sorted(docs_by_family[family])
        result["per_family"][family] = {method: group_summary(method, family_docs)
                                         for method in ("R0", "R1", "RCAO1")}
    for root, root_docs in sorted(docs_by_root.items()):
        result["per_root"][root] = {method: group_summary(method, sorted(root_docs))
                                    for method in ("R0", "R1", "RCAO1")}

    SCORE_DIR.mkdir(parents=True, exist_ok=False)
    SCORE_RESULT.write_text(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    receipt = {"schema": "kestrel.ii02.rcao-dev-scoring-receipt.v1",
        "status": "DEV_TARGETS_SCORED_AFTER_ALL_PREDICTIONS_COMMITTED",
        "score_lock_sha256": sha(SCORE_LOCK), "score_result_sha256": sha(SCORE_RESULT),
        "score_result_bytes": SCORE_RESULT.stat().st_size,
        "target_sha256": sha(Path(lock["inputs"]["target"]["path"])),
        "documents_scored": len(selected), "roots": len(roots), "families": len(families),
        "encoder_forwards": 0, "optimizer_updates": 0, "new_training": False,
        "dev_target_opened": True, "qualification_claim": False}
    SCORE_RECEIPT.write_text(json.dumps(receipt, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"score_result": str(SCORE_RESULT), "score_sha256": sha(SCORE_RESULT),
        "receipt": str(SCORE_RECEIPT), "receipt_sha256": sha(SCORE_RECEIPT),
        "methods": {method: {"candidate_binding": result["methods"][method]["candidate_binding"],
            "complete_record": result["methods"][method]["complete_record"],
            "complete_documents": result["methods"][method]["complete_document_exact"],
            "records": result["methods"][method]["exact_record_counts"]}
            for method in ("R0", "R1", "RCAO1")}}, sort_keys=True))


if __name__ == "__main__":
    main()
