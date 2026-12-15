"""Score committed IA03 end-to-end DEV predictions with the frozen R13 v04 scorer."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
CONTRACT = PHASE / "IA03/IA03_EXECUTION_CONTRACT_V01.json"
SCORER_DIR = REL / "phase0-capability-anatomy"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=("P0", "P1", "P2"))
    ap.add_argument("--seed", type=int, choices=(101, 202, 303), required=True)
    ap.add_argument("--lambda-exist", type=float, choices=(1.5, 2.0, 3.0))
    args = ap.parse_args()
    if args.mode == "P1" and args.lambda_exist is None:
        ap.error("P1 requires --lambda-exist")
    if args.mode != "P1" and args.lambda_exist is not None:
        ap.error("--lambda-exist applies only to P1")
    label = f"P1-lambda-{args.lambda_exist:g}" if args.mode == "P1" else args.mode
    inference_dir = HEAVY / f"runs/IA03/inference/dev/{label}/seed-{args.seed}"
    receipt_path = inference_dir / "INFERENCE_RECEIPT.json"
    receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
    predictions_path = inference_dir / "dev-predictions.jsonl"
    if receipt.get("split") != "dev" or receipt.get("gold_targets_read") or not receipt.get("predictions_committed_before_scoring"):
        raise RuntimeError("DEV predictions were not committed blind to labels")
    if receipt.get("contract_sha256") != sha(CONTRACT) or receipt.get("source_script_sha256") != sha(PHASE / "IA03/src/run_ia03_inference.py"):
        raise RuntimeError("DEV inference code or contract hash mismatch")
    if sha(predictions_path) != receipt["prediction_file_sha256"]:
        raise RuntimeError("DEV prediction file hash mismatch")
    predictions = read_jsonl(predictions_path)
    # Use the accepted v04 identity-aware scorer; never modify its implementation.
    sys.path.insert(0, str(SCORER_DIR))
    import score_r13_v04_phase0 as scorer
    inputs = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/input.jsonl")
    targets = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/targets.jsonl")
    sources = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == len(predictions) == 640):
        raise RuntimeError("DEV scoring census mismatch")
    historical = None
    historical_receipt = None
    if args.mode == "P0":
        old = HEAVY / f"runs/IA01/uniform_control/prediction_workspace/predictions/K2_PRETRAINED/seed-{args.seed}"
        historical_path = old / "dev-predictions.jsonl"
        historical_receipt_path = old / "PREDICTION_LOCK.json"
        historical_receipt = json.loads(historical_receipt_path.read_text(encoding="utf-8"))
        if sha(historical_path) != historical_receipt["prediction_file_sha256"]:
            raise RuntimeError("historical P0 DEV lock hash mismatch")
        historical = read_jsonl(historical_path)
        if len(historical) != 640:
            raise RuntimeError("historical P0 prediction lock has unexpected row count")

    rows = []
    for i, (x, y, source, pred) in enumerate(zip(inputs, targets, sources, predictions, strict=True)):
        if x["document_id"] != y["document_id"] or x["document_id"] != source["document_id"] or x["document_id"] != pred["document_id"]:
            raise RuntimeError(f"DEV scoring join mismatch at row {i}")
        if historical is not None and pred["prediction"] != historical[i]["prediction"]:
            raise RuntimeError(f"P0 prediction differs from historical lock at row {i}; stop before interpreting candidate results")
        rows.append({"family": source["family_id"], "root": source["counterfactual_root_id"],
                     "metrics": scorer.metric_doc(x["text"], y, pred["prediction"])})
    overall = scorer.aggregate(rows)
    family = {f: scorer.aggregate([r for r in rows if r["family"] == f]) for f in sorted({r["family"] for r in rows})}
    root_summary = {}
    for root in sorted({r["root"] for r in rows}):
        selected = [r for r in rows if r["root"] == root]
        root_summary[root] = {"documents": len(selected), "complete_root_exact": len(selected) == 4 and all(r["metrics"]["complete_document_exact"] for r in selected),
                              "metrics": scorer.aggregate(selected)}
    result = {
        "schema": "kestrel.ia03.pipeline-score.v1", "mode": args.mode, "lambda_exist": args.lambda_exist,
        "seed": args.seed, "developmental_only": True, "qual_access": False, "protected_access": False,
        "contract_sha256": sha(CONTRACT), "inference_receipt_sha256": sha(receipt_path),
        "prediction_sha256": sha(predictions_path), "scorer_sha256": sha(SCORER_DIR / "score_r13_v04_phase0.py"),
        "target_sha256": sha(PILOT / "dataset-r13-unique-train-full-dev/dev/targets.jsonl"),
        "historical_p0_prediction_lock_sha256": sha(HEAVY / f"runs/IA01/uniform_control/prediction_workspace/predictions/K2_PRETRAINED/seed-{args.seed}/dev-predictions.jsonl") if historical is not None else None,
        "historical_p0_exact_prediction_replay": historical is not None,
        "documents": len(rows), "overall": overall, "family_results": family,
        "counterfactual_roots": {"count": len(root_summary), "complete_root_exact": sum(int(x["complete_root_exact"]) for x in root_summary.values()),
                                  "complete_root_exact_vector": [int(root_summary[k]["complete_root_exact"]) for k in sorted(root_summary)]},
        "threshold_tuning": False, "gold_upstream_inputs_used": False,
        "limitations": ["DEV is developmental and has repeated construction roots; no metric is independent qualification.",
                        "P0 is expected to replay the historical prediction lock exactly; new P1/P2 behavior is measured under the same frozen downstream code."]
    }
    out = PHASE / f"IA03/results/dev/pipeline/{label}/seed-{args.seed}-SCORED.json"
    if out.exists():
        raise FileExistsError(f"refusing to overwrite pipeline score: {out}")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps({"mode": args.mode, "seed": args.seed, "lambda_exist": args.lambda_exist,
                      "mention_span_type": overall.get("mention_span_type"),
                      "complete_document_rate": overall.get("complete_document_rate"),
                      "complete_record": overall.get("complete_record"),
                      "historical_p0_exact_prediction_replay": result["historical_p0_exact_prediction_replay"],
                      "output": str(out)}, sort_keys=True))


if __name__ == "__main__":
    main()
