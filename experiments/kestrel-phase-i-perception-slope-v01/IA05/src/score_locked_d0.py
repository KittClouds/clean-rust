"""Score the already committed P2 and IA04 V2 DEV locks under R13 scorer v04."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
OUT = HEAVY / "runs/IA05/scoring/D0_NATIVE"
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
    spec = importlib.util.spec_from_file_location("r13_scorer_v04_ia05", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load scorer {SCORER}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def prediction_path(system: str, seed: int) -> Path:
    if system == "P2":
        return HEAVY / f"runs/IA03/inference/dev/P2/seed-{seed}/dev-predictions.jsonl"
    return HEAVY / f"runs/IA04/inference/dev/IA04-V2/seed-{seed}/dev-predictions.jsonl"


def expected_prediction_hash(contract: dict, system: str, seed: int) -> str:
    key = "P2" if system == "P2" else "IA04_V2"
    return contract["candidate_systems"][key]["locked_dev_predictions"][str(seed)]


def root_aggregate(rows_, scorer):
    return scorer.aggregate(rows_)


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite IA05 score outputs: {OUT}")
    contract = json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract.get("status") != "FROZEN_BEFORE_IA05_ORACLE_SCORING":
        raise RuntimeError("IA05 execution contract is not frozen")
    if sha(SCORER) != contract["scorer"]["sha256"]:
        raise RuntimeError("accepted R13 v04 scorer hash mismatch")

    # Verify every model output and its population length before any target file is opened.
    committed = {}
    for system in ("P2", "IA04_V2"):
        for seed in (101, 202, 303):
            path = prediction_path(system, seed)
            actual = sha(path)
            expected = expected_prediction_hash(contract, system, seed)
            if actual != expected:
                raise RuntimeError(f"prediction lock mismatch for {system}/{seed}: {actual}")
            pred_rows = rows(path)
            if len(pred_rows) != 640:
                raise RuntimeError(f"prediction count mismatch for {system}/{seed}: {len(pred_rows)}")
            committed[(system, seed)] = (path, pred_rows)

    scorer = load_scorer()
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(source) == 640):
        raise RuntimeError("DEV source/target/prediction population mismatch")
    docids = [x["document_id"] for x in inputs]
    if docids != [y["document_id"] for y in targets] or docids != [s["document_id"] for s in source]:
        raise RuntimeError("DEV input/target/source-map alignment mismatch")

    OUT.mkdir(parents=True, exist_ok=True)
    result = {"schema": "kestrel.ia05.d0-native-score.v1", "development_only": True,
              "contract_sha256": sha(CONTRACT), "scorer_sha256": sha(SCORER),
              "input_sha256": sha(DATA / "input.jsonl"), "target_sha256": sha(DATA / "targets.jsonl"),
              "source_map_sha256": sha(DATA / "source_map.jsonl"),
              "population": {"documents": 640, "source_roots": 160, "families": 8,
                             "distinct_gold_mentions": 3620, "seeds": [101, 202, 303],
                             "seed_unit_note": "Repeated evaluations of the same documents and mentions."},
              "systems": {}, "paired_seed_deltas_IA04_minus_P2": {},
              "scored_predictions": []}
    scored_by_system_seed = {}
    for system in ("P2", "IA04_V2"):
        result["systems"][system] = {}
        for seed in (101, 202, 303):
            path, pred_rows = committed[(system, seed)]
            scored = []
            for x, y, s, pr in zip(inputs, targets, source, pred_rows, strict=True):
                if x["document_id"] != pr["document_id"]:
                    raise RuntimeError(f"prediction join mismatch: {system}/{seed}/{x['document_id']}")
                metrics = scorer.metric_doc(x["text"], y, pr["prediction"])
                scored.append({"document_id": x["document_id"], "family": s["family_id"],
                               "root": s["counterfactual_root_id"], "sibling": s["sibling_index"],
                               "variant": s["variant_index"], "metrics": metrics})
            root_rows = {}
            for root in sorted({r["root"] for r in scored}):
                group = [r for r in scored if r["root"] == root]
                root_rows[root] = {"documents": len(group), "complete_root_exact": len(group) == 4 and
                                   all(r["metrics"]["complete_document_exact"] for r in group),
                                   "metrics": root_aggregate(group, scorer)}
            family_rows = {f: root_aggregate([r for r in scored if r["family"] == f], scorer)
                           for f in sorted({r["family"] for r in scored})}
            overall = scorer.aggregate(scored)
            result["systems"][system][str(seed)] = {
                "prediction_sha256": sha(path), "prediction_rows": len(pred_rows),
                "overall": overall, "per_family": family_rows,
                "counterfactual_roots": {"count": len(root_rows),
                    "complete_root_exact": sum(int(r["complete_root_exact"]) for r in root_rows.values()),
                    "family_vector": [int(root_rows[k]["complete_root_exact"]) for k in sorted(root_rows)]},
                "per_root": root_rows}
            scored_by_system_seed[(system, seed)] = scored
            result["scored_predictions"].append({"system": system, "seed": seed,
                "path": str(path), "sha256": sha(path)})

    for metric in ("mention_span_type", "boundary_only", "coreference_pairwise", "relation_directed",
                   "relation_symmetric", "relation_reciprocal", "event_detection", "complete_record"):
        deltas = []
        for seed in (101, 202, 303):
            p2 = result["systems"]["P2"][str(seed)]["overall"][metric]
            ia = result["systems"]["IA04_V2"][str(seed)]["overall"][metric]
            deltas.append({"seed": seed, "delta_f1": ia["f1"] - p2["f1"],
                           "P2": {k: p2[k] for k in ("precision", "recall", "f1", "tp", "fp", "fn")},
                           "IA04_V2": {k: ia[k] for k in ("precision", "recall", "f1", "tp", "fp", "fn")}})
        result["paired_seed_deltas_IA04_minus_P2"][metric] = {
            "per_seed": deltas, "mean_delta_f1": sum(x["delta_f1"] for x in deltas) / len(deltas)}

    output = OUT / "IA05-D0-NATIVE-FULL-DEV-SCORES.json"
    output.write_text(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "sha256": sha(output),
                      "summary": {system: {str(seed): {
                          "mention_f1": result["systems"][system][str(seed)]["overall"]["mention_span_type"]["f1"],
                          "record_f1": result["systems"][system][str(seed)]["overall"]["complete_record"]["f1"],
                          "complete_documents": result["systems"][system][str(seed)]["overall"]["complete_document_exact"],
                          "complete_roots": result["systems"][system][str(seed)]["counterfactual_roots"]["complete_root_exact"]}
                          for seed in (101, 202, 303)} for system in ("P2", "IA04_V2")}}, sort_keys=True))


if __name__ == "__main__":
    main()
