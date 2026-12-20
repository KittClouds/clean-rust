"""Score committed D4-D6 predictions on the locked 64-document subset."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
PHASE0 = REL / "phase0-capability-anatomy/diagnostics/K2_PRETRAINED_seed101_subset16"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
ORACLE = HEAVY / "runs/IA05/oracle/D4-D6"
OUT = HEAVY / "runs/IA05/scoring/D4-D6"
CONTRACT = PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"
SCORER = REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_scorer_d4_d6_ia05", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError("could not import accepted scorer")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def prediction_records(manifest: dict) -> dict[str, dict[str, dict]]:
    out = {}
    for name, row in manifest["files"].items():
        path = Path(row["path"])
        if sha(path) != row["sha256"]:
            raise RuntimeError(f"prediction hash mismatch: {name}")
        pred_rows = rows(path)
        if len(pred_rows) != 64:
            raise RuntimeError(f"wrong prediction row count: {name}")
        out[name] = {x["document_id"]: x for x in pred_rows}
    return out


def matched_gold_indices(scorer, gold: dict, pred: dict) -> set[int]:
    _tp, _fp, _fn, _m, pairs = scorer.gold_pred_record_match(gold, pred)
    return {gi for gi, _pi in pairs}


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite D4-D6 scores: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    lock = json.loads((PHASE / "IA05/IA05-D4-D6-INTERVENTION-LOCK-V01.json").read_text(encoding="utf-8"))
    manifest_path = ORACLE / "IA05-D4-D6-PREDICTION-MANIFEST.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if manifest.get("status") != "predictions_committed_before_scoring":
        raise RuntimeError("D4-D6 predictions are not sealed")
    expected_conditions = set(lock["D6"]["independent_variants"])
    expected_conditions = {f"D6_gold_{field}" for field in expected_conditions} | {"D4_gold_unordered_record_anchor", "D5_gold_roles"}
    if set(manifest["files"]) != expected_conditions:
        raise RuntimeError("D4-D6 manifest does not contain the frozen conditions")
    preds = prediction_records(manifest)

    d1d3_manifest_path = HEAVY / "runs/IA05/oracle/D1-D3/IA05-ORACLE-PREDICTION-MANIFEST.json"
    d1d3_manifest = json.loads(d1d3_manifest_path.read_text(encoding="utf-8"))
    d3u_path = HEAVY / "runs/IA05/oracle/D1-D3/D3U_gold_unresolved_candidates/seed-101/predictions.jsonl"
    if sha(d3u_path) != d1d3_manifest["systems"]["101"]["rungs"]["D3U_gold_unresolved_candidates"]["sha256"]:
        raise RuntimeError("D3U parent hash mismatch")
    d3u_rows = {r["document_id"]: r for r in rows(d3u_path)}
    p2_d0_path = HEAVY / "runs/IA03/inference/dev/P2/seed-101/dev-predictions.jsonl"
    expected_d0 = contract["candidate_systems"]["P2"]["locked_dev_predictions"]["101"]
    if sha(p2_d0_path) != expected_d0:
        raise RuntimeError("P2 D0 lock mismatch")
    d0_rows = {r["document_id"]: r for r in rows(p2_d0_path)}

    # Only after all D4-D6 and parent predictions pass hash/count checks are semantic targets read.
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source = rows(DATA / "source_map.jsonl")
    source_by_doc = {r["document_id"]: r for r in source}
    selected_roots = set(json.loads((PHASE0 / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))["roots"])
    selected = [x["document_id"] for x in inputs if source_by_doc[x["document_id"]]["counterfactual_root_id"] in selected_roots]
    if len(selected) != 64:
        raise RuntimeError("continuity population mismatch")
    input_by_doc = {x["document_id"]: x for x in inputs}
    target_by_doc = {x["document_id"]: x for x in targets}
    scorer = load_scorer()
    OUT.mkdir(parents=True, exist_ok=True)
    result = {"schema": "kestrel.ia05.d4-d6-score-atlas.v1", "development_only": True,
              "contract_sha256": sha(CONTRACT), "intervention_lock_sha256": sha(PHASE / "IA05/IA05-D4-D6-INTERVENTION-LOCK-V01.json"),
              "prediction_manifest_sha256": sha(manifest_path), "scorer_sha256": sha(SCORER),
              "input_sha256": sha(DATA / "input.jsonl"), "target_sha256": sha(DATA / "targets.jsonl"),
              "population": {"documents": 64, "source_roots": 16, "distinct_gold_mentions": 360,
                             "seed": 101, "historical_continuity_subset": True}, "conditions": {}, "transition_ledger": []}
    names = ["D4_gold_unordered_record_anchor", "D5_gold_roles", *sorted(expected_conditions - {"D4_gold_unordered_record_anchor", "D5_gold_roles"})]
    for name in names:
        scored = []
        transition = {"preserved_correct_gold_records": 0, "newly_correct_vs_D3U": 0, "lost_correct_vs_D3U": 0,
                      "still_incorrect": 0, "D3U_false_emissions": 0, "condition_false_emissions": 0}
        for doc_id in selected:
            x, y = input_by_doc[doc_id], target_by_doc[doc_id]
            pr = preds[name][doc_id]
            d3u = d3u_rows[doc_id]
            if pr["document_id"] != doc_id:
                raise RuntimeError(f"D4-D6 row mismatch {name}/{doc_id}")
            metrics = scorer.metric_doc(x["text"], y, pr["prediction"])
            scored.append({"document_id": doc_id, "family": source_by_doc[doc_id]["family_id"],
                           "root": source_by_doc[doc_id]["counterfactual_root_id"], "metrics": metrics})
            gold_count = len(y["semantic_records"])
            d3_correct = matched_gold_indices(scorer, y, d3u["prediction"])
            cond_correct = matched_gold_indices(scorer, y, pr["prediction"])
            transition["preserved_correct_gold_records"] += len(d3_correct & cond_correct)
            transition["newly_correct_vs_D3U"] += len(cond_correct - d3_correct)
            transition["lost_correct_vs_D3U"] += len(d3_correct - cond_correct)
            transition["still_incorrect"] += gold_count - len(d3_correct | cond_correct)
            transition["D3U_false_emissions"] += len(d3u["prediction"]["semantic_records"]) - len(d3_correct)
            transition["condition_false_emissions"] += len(pr["prediction"]["semantic_records"]) - len(cond_correct)
            d0 = d0_rows[doc_id]
            d0_correct = matched_gold_indices(scorer, y, d0["prediction"])
            result["transition_ledger"].append({"condition": name, "document_id": doc_id,
                "family": source_by_doc[doc_id]["family_id"], "root": source_by_doc[doc_id]["counterfactual_root_id"],
                "gold_records": gold_count, "D0_correct": len(d0_correct), "D3U_correct": len(d3_correct),
                "condition_correct": len(cond_correct), "recovered_vs_D3U": len(cond_correct - d3_correct),
                "lost_vs_D3U": len(d3_correct - cond_correct),
                "D3U_false_emissions": len(d3u["prediction"]["semantic_records"]) - len(d3_correct),
                "condition_false_emissions": len(pr["prediction"]["semantic_records"]) - len(cond_correct)})
        roots = {}
        for root in sorted({r["root"] for r in scored}):
            group = [r for r in scored if r["root"] == root]
            roots[root] = {"documents": len(group), "complete_root_exact": len(group) == 4 and
                           all(r["metrics"]["complete_document_exact"] for r in group), "metrics": scorer.aggregate(group)}
        family_metrics = {f: scorer.aggregate([r for r in scored if r["family"] == f])
                          for f in sorted({r["family"] for r in scored})}
        result["conditions"][name] = {"overall": scorer.aggregate(scored), "per_family": family_metrics,
            "complete_roots": sum(int(v["complete_root_exact"]) for v in roots.values()), "roots": roots,
            "transition_vs_D3U": transition}

    output = OUT / "IA05-D4-D6-SCORES.json"
    output.write_text(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    ledger = OUT / "IA05-D4-D6-RECOVERY-REGRESSION-LEDGER.jsonl"
    ledger.write_text("".join(json.dumps(r, sort_keys=True, separators=(",", ":")) + "\n" for r in result["transition_ledger"]), encoding="utf-8")
    summary = {name: {"mention_f1": v["overall"]["mention_span_type"]["f1"],
                      "record_f1": v["overall"]["complete_record"]["f1"],
                      "complete_documents": v["overall"]["complete_document_exact"],
                      "complete_roots": v["complete_roots"], "transitions": v["transition_vs_D3U"]}
               for name, v in result["conditions"].items()}
    print(json.dumps({"output": str(output), "sha256": sha(output), "ledger": str(ledger),
                      "ledger_sha256": sha(ledger), "summary": summary}, sort_keys=True))


if __name__ == "__main__":
    main()
