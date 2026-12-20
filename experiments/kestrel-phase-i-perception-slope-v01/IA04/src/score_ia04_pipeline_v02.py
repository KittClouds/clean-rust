"""Score locked IA04 native predictions with the unchanged R13 v04 scorer."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA04 = PHASE / "IA04"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
CONTRACT = IA04 / "IA04_BOUNDARY_VERIFIER_CONTRACT_V02.json"
SCORER_DIR = REL / "phase0-capability-anatomy"


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(row) for row in path.read_text(encoding="utf-8").splitlines() if row]


def main() -> None:
    contract_hash = sha(CONTRACT)
    all_locked = []
    for seed in (101, 202, 303):
        folder = HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}"
        receipt_path = folder / "INFERENCE_RECEIPT.json"
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        prediction_path = folder / "dev-predictions.jsonl"
        if (receipt.get("split") != "dev" or receipt.get("gold_targets_read")
                or not receipt.get("predictions_committed_before_scoring")
                or receipt.get("contract_sha256") != contract_hash
                or receipt.get("source_script_sha256") != sha(IA04 / "src/run_ia04_inference_v02.py")
                or sha(prediction_path) != receipt.get("prediction_file_sha256")):
            raise RuntimeError(f"IA04 seed {seed} prediction lock failed provenance checks")
        all_locked.append((seed, folder, receipt_path, receipt, prediction_path, read_jsonl(prediction_path)))
    sys.path.insert(0, str(SCORER_DIR))
    import score_r13_v04_phase0 as scorer
    inputs = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/input.jsonl")
    targets = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/targets.jsonl")
    sources = read_jsonl(PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise RuntimeError("IA04 DEV scoring census mismatch")
    outputs = []
    for seed, folder, receipt_path, receipt, prediction_path, predictions in all_locked:
        if len(predictions) != 640:
            raise RuntimeError("IA04 prediction count differs from locked DEV panel")
        rows = []
        for i, (x, y, source, pred) in enumerate(zip(inputs, targets, sources, predictions, strict=True)):
            did = x["document_id"]
            if did != y["document_id"] or did != source["document_id"] or did != pred["document_id"]:
                raise RuntimeError(f"IA04 DEV identity join mismatch at row {i}")
            rows.append({"family": source["family_id"], "root": source["counterfactual_root_id"],
                         "metrics": scorer.metric_doc(x["text"], y, pred["prediction"])})
        overall = scorer.aggregate(rows)
        families = {f: scorer.aggregate([r for r in rows if r["family"] == f])
                    for f in sorted({r["family"] for r in rows})}
        roots = {}
        for root in sorted({r["root"] for r in rows}):
            group = [r for r in rows if r["root"] == root]
            roots[root] = {"documents": len(group),
                "complete_root_exact": len(group) == 4 and all(r["metrics"]["complete_document_exact"] for r in group),
                "metrics": scorer.aggregate(group)}
        result = {"schema": "kestrel.ia04.pipeline-score.v1", "candidate": "IA04 V2 local boundary verifier",
            "seed": seed, "developmental_only": True, "qual_access": False, "protected_access": False,
            "contract_sha256": contract_hash, "inference_receipt_sha256": sha(receipt_path),
            "prediction_sha256": sha(prediction_path), "scorer_sha256": sha(SCORER_DIR / "score_r13_v04_phase0.py"),
            "target_sha256": sha(PILOT / "dataset-r13-unique-train-full-dev/dev/targets.jsonl"),
            "documents": len(rows), "overall": overall, "family_results": families,
            "counterfactual_roots": {"count": len(roots), "complete_root_exact": sum(int(x["complete_root_exact"]) for x in roots.values()),
                "complete_root_exact_vector": [int(roots[k]["complete_root_exact"]) for k in sorted(roots)]},
            "threshold_tuning": False, "gold_upstream_inputs_used": False,
            "limitations": ["Repeated use of the already inspected DEV panel is developmental, not independent qualification.",
                "No gold-upstream measurement; upstream candidate admission and downstream decoding remain coupled."]}
        out = IA04 / f"results/IA04-V2/seed-{seed}-PIPELINE-SCORED.json"
        if out.exists():
            raise FileExistsError(f"refusing to overwrite IA04 score: {out}")
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        outputs.append({"seed": seed, "path": str(out), "typed_mention": overall["mention_span_type"],
                        "directed": overall["relation_directed"], "complete_record": overall["complete_record"],
                        "exact_documents": overall["complete_document_exact"],
                        "exact_roots": result["counterfactual_roots"]["complete_root_exact"], "sha256": sha(out)})
    print(json.dumps(outputs, sort_keys=True))


if __name__ == "__main__":
    main()
