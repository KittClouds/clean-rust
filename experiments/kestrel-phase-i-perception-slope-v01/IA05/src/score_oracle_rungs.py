"""Score frozen IA05 oracle-rung predictions only after their manifest is complete."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from collections import Counter
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
ORACLE = HEAVY / "runs/IA05/oracle/D1-D3"
MANIFEST = ORACLE / "IA05-ORACLE-PREDICTION-MANIFEST.json"
OUT = HEAVY / "runs/IA05/scoring/D1-D3"
CONTRACT = PHASE / "IA05/IA05-EXECUTION-CONTRACT-V01.json"
SCORER = REL / "phase0-capability-anatomy/score_r13_v04_phase0.py"
RUNGS = ("D1_gold_boundaries", "D2_gold_typed_mentions", "D3_gold_resolved_partition", "D3U_gold_unresolved_candidates")
SEEDS = (101, 202, 303)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_scorer_v04_ia05_oracle", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError("accepted R13 scorer load failed")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def pred_path(rung: str, seed: int) -> Path:
    return ORACLE / rung / f"seed-{seed}" / "predictions.jsonl"


def verify_before_targets() -> tuple[dict, dict]:
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    if manifest.get("status") != "predictions_committed_before_oracle_scoring":
        raise RuntimeError("oracle predictions are not sealed for scoring")
    verified = {}
    for seed in SEEDS:
        for rung in RUNGS:
            path = pred_path(rung, seed)
            rec = manifest["systems"][str(seed)]["rungs"][rung]
            actual = sha(path)
            if actual != rec["sha256"]:
                raise RuntimeError(f"oracle prediction hash mismatch: {rung}/{seed}")
            predictions = rows(path)
            if len(predictions) != 640:
                raise RuntimeError(f"oracle prediction count mismatch: {rung}/{seed}")
            verified[(rung, seed)] = predictions
    return manifest, verified


def matched_gold_indices(scorer, gold: dict, pred: dict) -> set[int]:
    _tp, _fp, _fn, _matched_pred, pairs = scorer.gold_pred_record_match(gold, pred)
    return {gi for gi, _pi in pairs}


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite IA05 oracle scores: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    manifest, prediction_map = verify_before_targets()
    if sha(SCORER) != contract["scorer"]["sha256"]:
        raise RuntimeError("accepted scorer hash mismatch")
    scorer = load_scorer()

    # Target labels are opened only after every prediction file has passed the commit check above.
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(source) == 640):
        raise RuntimeError("DEV population size mismatch")
    if [r["document_id"] for r in inputs] != [r["document_id"] for r in targets] or [r["document_id"] for r in inputs] != [r["document_id"] for r in source]:
        raise RuntimeError("DEV data alignment mismatch")
    source_by_doc = {r["document_id"]: r for r in source}

    d0_path = HEAVY / "runs/IA03/inference/dev/P2/seed-{seed}/dev-predictions.jsonl"
    p2_d0 = {}
    for seed in SEEDS:
        path = Path(str(d0_path).format(seed=seed))
        expected = contract["candidate_systems"]["P2"]["locked_dev_predictions"][str(seed)]
        if sha(path) != expected:
            raise RuntimeError(f"P2 D0 lock mismatch for seed {seed}")
        p2_d0[seed] = rows(path)

    OUT.mkdir(parents=True, exist_ok=True)
    result = {"schema": "kestrel.ia05.oracle-score-atlas.v1", "development_only": True,
              "contract_sha256": sha(CONTRACT), "oracle_manifest_sha256": sha(MANIFEST), "scorer_sha256": sha(SCORER),
              "input_sha256": sha(DATA / "input.jsonl"), "target_sha256": sha(DATA / "targets.jsonl"),
              "source_map_sha256": sha(DATA / "source_map.jsonl"),
              "population": {"documents": 640, "source_roots": 160, "families": 8, "distinct_gold_mentions": 3620,
                             "seeds": list(SEEDS), "seed_repeats_are_not_independent": True},
              "rungs": {}, "transitions_vs_D0": {}, "record_survival_rows": []}

    for rung in RUNGS:
        result["rungs"][rung] = {}
        for seed in SEEDS:
            pred_rows = prediction_map[(rung, seed)]
            scored = []
            for x, y, s, pr in zip(inputs, targets, source, pred_rows, strict=True):
                if pr["document_id"] != x["document_id"]:
                    raise RuntimeError(f"prediction join mismatch {rung}/{seed}/{x['document_id']}")
                metrics = scorer.metric_doc(x["text"], y, pr["prediction"])
                scored.append({"document_id": x["document_id"], "family": s["family_id"], "root": s["counterfactual_root_id"],
                               "sibling": s["sibling_index"], "variant": s["variant_index"], "metrics": metrics})
            roots = {}
            for root in sorted({r["root"] for r in scored}):
                group = [r for r in scored if r["root"] == root]
                roots[root] = {"documents": len(group),
                               "complete_root_exact": len(group) == 4 and all(r["metrics"]["complete_document_exact"] for r in group),
                               "metrics": scorer.aggregate(group)}
            families = {fam: scorer.aggregate([r for r in scored if r["family"] == fam])
                        for fam in sorted({r["family"] for r in scored})}
            result["rungs"][rung][str(seed)] = {
                "prediction_sha256": manifest["systems"][str(seed)]["rungs"][rung]["sha256"],
                "overall": scorer.aggregate(scored), "per_family": families,
                "counterfactual_roots": {"count": len(roots), "complete_root_exact": sum(int(v["complete_root_exact"]) for v in roots.values()),
                    "family_vector": [int(roots[k]["complete_root_exact"]) for k in sorted(roots)]},
                "per_root": roots}

            d0_rows = p2_d0[seed]
            recovery = {"preserved_correct_gold_records": 0, "newly_correct_gold_records": 0,
                        "lost_previously_correct_gold_records": 0, "still_incorrect_gold_records": 0,
                        "D0_false_emissions": 0, "rung_false_emissions": 0, "documents": 640}
            for x, y, d0, pred in zip(inputs, targets, d0_rows, pred_rows, strict=True):
                d0_correct = matched_gold_indices(scorer, y, d0["prediction"])
                rung_correct = matched_gold_indices(scorer, y, pred["prediction"])
                gold_count = len(y["semantic_records"])
                recovery["preserved_correct_gold_records"] += len(d0_correct & rung_correct)
                recovery["newly_correct_gold_records"] += len(rung_correct - d0_correct)
                recovery["lost_previously_correct_gold_records"] += len(d0_correct - rung_correct)
                recovery["still_incorrect_gold_records"] += gold_count - len(d0_correct | rung_correct)
                recovery["D0_false_emissions"] += len(d0["prediction"]["semantic_records"]) - len(d0_correct)
                recovery["rung_false_emissions"] += len(pred["prediction"]["semantic_records"]) - len(rung_correct)
                result["record_survival_rows"].append({"rung": rung, "seed": seed, "document_id": x["document_id"],
                    "family": source_by_doc[x["document_id"]]["family_id"],
                    "root": source_by_doc[x["document_id"]]["counterfactual_root_id"],
                    "gold_records": gold_count, "D0_correct": len(d0_correct), "rung_correct": len(rung_correct),
                    "recovered": len(rung_correct - d0_correct), "lost": len(d0_correct - rung_correct),
                    "D0_false_emissions": len(d0["prediction"]["semantic_records"]) - len(d0_correct),
                    "rung_false_emissions": len(pred["prediction"]["semantic_records"]) - len(rung_correct)})
            result["transitions_vs_D0"].setdefault(rung, {})[str(seed)] = recovery

    score_path = OUT / "IA05-D1-D3-SCORES.json"
    score_path.write_text(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    survival_path = OUT / "IA05-RECORD-SURVIVAL-ATLAS.json"
    survival = {"schema": "kestrel.ia05.record-survival-atlas.v1", "developmental_only": True,
                "contract_sha256": sha(CONTRACT), "oracle_score_sha256": sha(score_path),
                "rows": result["record_survival_rows"]}
    survival_path.write_text(json.dumps(survival, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    compact = {r: {str(s): {"mention_f1": result["rungs"][r][str(s)]["overall"]["mention_span_type"]["f1"],
                            "record_f1": result["rungs"][r][str(s)]["overall"]["complete_record"]["f1"],
                            "complete_docs": result["rungs"][r][str(s)]["overall"]["complete_document_exact"]}
                   for s in SEEDS} for r in RUNGS}
    print(json.dumps({"score_path": str(score_path), "score_sha256": sha(score_path),
                      "survival_path": str(survival_path), "survival_sha256": sha(survival_path),
                      "summary": compact, "transitions": result["transitions_vs_D0"]}, sort_keys=True))


if __name__ == "__main__":
    main()
