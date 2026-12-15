"""Score committed I5 partition alternatives on the locked continuity panel."""
from __future__ import annotations

import hashlib
import importlib.util
import json
import random
import sys
from collections import Counter, defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev/dev"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
CONTRACT = II01 / "II01-I5-DOWNSTREAM-SCORING-CONTRACT-V02.json"
I4_DIR = HEAVY / "predictions/I4/attempt-001"
I5_DIR = HEAVY / "predictions/I5/downstream-64/attempt-003"
OUTPUT = HEAVY / "scores/II01-I5-DOWNSTREAM-COMPARISON-V02.json"
SCORER = PILOT / "score_r13_v02.py"
SEEDS = (101, 202, 303)
RANKS = (1, 2, 3, 4)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("ii01_i5_r13_scorer", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load accepted R13 scorer")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def contract_check(lock: dict) -> None:
    if sha(Path(__file__)) != lock["scoring_script_sha256"]:
        raise RuntimeError("I5 scoring script differs from frozen contract")
    for path, expected in lock["verified_inputs"].items():
        if sha(Path(path)) != expected:
            raise RuntimeError(f"input hash mismatch: {path}")
    if sha(SCORER) != lock["scorer_sha256"]:
        raise RuntimeError("accepted R13 scorer identity mismatch")
    if sha(Path(lock["downstream_contract_path"])) != lock["downstream_contract_sha256"]:
        raise RuntimeError("frozen I5 downstream contract identity mismatch")
    if Path(lock["output_path"]) != OUTPUT:
        raise RuntimeError("scoring output path differs from frozen contract")
    if sha(Path(lock["r06_attempt_receipt_path"])) != lock["r06_attempt_receipt_sha256"]:
        raise RuntimeError("preserved R06 attempt receipt identity mismatch")
    if sha(II01 / lock["prior_failed_attempt_receipt"]) != lock["prior_failed_attempt_receipt_sha256"]:
        raise RuntimeError("prior failed scoring attempt receipt identity mismatch")
    if sha(I5_DIR / "II01-I5-DOWNSTREAM-MANIFEST.json") != lock["i5_prediction_manifest_sha256"]:
        raise RuntimeError("I5 prediction manifest identity mismatch")
    if sha(I4_DIR / "II01-I4-DOWNSTREAM-MANIFEST.json") != lock["i4_prediction_manifest_sha256"]:
        raise RuntimeError("I4 baseline manifest identity mismatch")
    i4_manifest = json.loads((I4_DIR / "II01-I4-DOWNSTREAM-MANIFEST.json").read_text(encoding="utf-8"))
    i5_manifest = json.loads((I5_DIR / "II01-I5-DOWNSTREAM-MANIFEST.json").read_text(encoding="utf-8"))
    for seed in SEEDS:
        s = str(seed)
        i4_path = Path(i4_manifest["per_seed"][s]["i4_prediction_path"])
        i5_path = I5_DIR / f"seed-{seed}-continuity-alternatives.jsonl"
        if sha(i4_path) != lock["i4_prediction_files"][s]:
            raise RuntimeError(f"I4 prediction identity mismatch for seed {seed}")
        if sha(i5_path) != lock["i5_prediction_files"][s]:
            raise RuntimeError(f"I5 alternative prediction identity mismatch for seed {seed}")
        if i5_manifest["per_seed"][s]["alternative_prediction_sha256"] != lock["i5_prediction_files"][s]:
            raise RuntimeError(f"I5 manifest row identity mismatch for seed {seed}")


def aggregate(scorer, scored: list[dict]) -> dict:
    return scorer.aggregate(scored)


def metric_row(scorer, x: dict, gold: dict, source: dict, pred: dict, rank: int) -> dict:
    if pred.get("document_id") != x["document_id"]:
        raise RuntimeError("prediction/document join mismatch")
    return {"family": source["family_id"], "root": source["counterfactual_root_id"],
            "document_id": x["document_id"], "rank": rank,
            "metrics": scorer.metric_doc(x["text"], gold, pred)}


def sum_counts(scorer, rows_: list[dict], key_path: tuple[str, ...]) -> dict:
    counts = Counter()
    for row in rows_:
        item = row["metrics"]
        for key in key_path:
            item = item[key]
        for key in ("tp", "fp", "fn"):
            counts[key] += item[key]
    return {"tp": counts["tp"], "fp": counts["fp"], "fn": counts["fn"],
            "precision": counts["tp"] / (counts["tp"] + counts["fp"]) if counts["tp"] + counts["fp"] else 0.0,
            "recall": counts["tp"] / (counts["tp"] + counts["fn"]) if counts["tp"] + counts["fn"] else 0.0,
            "f1": scorer.prf(counts["tp"], counts["fp"], counts["fn"])["f1"]}


def main() -> None:
    lock = json.loads(CONTRACT.read_text(encoding="utf-8"))
    contract_check(lock)
    scorer = load_scorer()

    # Targets are first read here, after the scoring contract and predictions are sealed.
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source_rows = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(source_rows) == 640):
        raise RuntimeError("full DEV panel alignment mismatch")
    joined = {x["document_id"]: (x, y, s)
              for x, y, s in zip(inputs, targets, source_rows, strict=True)}
    if len(joined) != 640:
        raise RuntimeError("duplicate DEV document IDs")
    panel_lock = json.loads(Path(lock["downstream_contract_path"]).read_text(encoding="utf-8"))
    selected_roots = set(panel_lock["continuity_roots"])
    selected = {doc for doc, (_, _, src) in joined.items()
                if src["counterfactual_root_id"] in selected_roots}
    if len(selected_roots) != 16 or len(selected) != 64:
        raise RuntimeError("locked continuity panel must be 16 roots / 64 documents")

    by_seed_rank: dict[str, dict[str, list[dict]]] = defaultdict(lambda: defaultdict(list))
    per_doc_candidates: dict[str, dict[str, dict[int, dict]]] = defaultdict(lambda: defaultdict(dict))
    i4_manifest = json.loads((I4_DIR / "II01-I4-DOWNSTREAM-MANIFEST.json").read_text(encoding="utf-8"))
    i5_manifest = json.loads((I5_DIR / "II01-I5-DOWNSTREAM-MANIFEST.json").read_text(encoding="utf-8"))

    for seed in SEEDS:
        s = str(seed)
        i4_path = Path(i4_manifest["per_seed"][s]["i4_prediction_path"])
        i4_rows = rows(i4_path)
        i4_by_doc = {r["document_id"]: r for r in i4_rows}
        alt_path = I5_DIR / f"seed-{seed}-continuity-alternatives.jsonl"
        alt_rows = rows(alt_path)
        alt_by_doc_rank = {(r["document_id"], int(r["rank"])): r for r in alt_rows}
        if len(i4_by_doc) != 640:
            raise RuntimeError(f"I4 row count mismatch for seed {seed}")
        if len(alt_by_doc_rank) != len(alt_rows):
            raise RuntimeError(f"duplicate alternative rank row for seed {seed}")
        for doc in sorted(selected):
            x, gold, src = joined[doc]
            base = i4_by_doc[doc]
            row = metric_row(scorer, x, gold, src, base["prediction"], 1)
            by_seed_rank[s]["1"].append(row)
            per_doc_candidates[s][doc][1] = row
            for rank in (2, 3, 4):
                alt = alt_by_doc_rank.get((doc, rank))
                if alt is None:
                    continue
                alt_result = metric_row(scorer, x, gold, src, alt["prediction"], rank)
                by_seed_rank[s][str(rank)].append(alt_result)
                per_doc_candidates[s][doc][rank] = alt_result

    per_seed: dict[str, dict] = {}
    family_results: dict[str, dict] = {}
    document_rows: dict[str, dict] = {}
    oracle_rows: dict[str, list[dict]] = {}
    rank1_available_rows: dict[str, list[dict]] = {}
    for seed in SEEDS:
        s = str(seed)
        per_seed[s] = {"rank_results": {}, "rank1_matched_subsets": {}, "oracle_best_of_available_ranks_1_to_4": {}}
        family_results[s] = {}
        document_rows[s] = {}
        for rank in RANKS:
            ranked = by_seed_rank[s].get(str(rank), [])
            per_seed[s]["rank_results"][str(rank)] = aggregate(scorer, ranked)
            per_seed[s]["rank_results"][str(rank)]["documents_with_rank"] = len(ranked)
            per_seed[s]["rank_results"][str(rank)]["interpretation"] = (
                "rank 1 is the locked I4 choice; ranks 2-4 are separately scored alternatives, only where present"
            )
            docs_rank = {r["document_id"] for r in ranked}
            matched_rank1 = [r for r in by_seed_rank[s]["1"] if r["document_id"] in docs_rank]
            per_seed[s]["rank1_matched_subsets"][str(rank)] = aggregate(scorer, matched_rank1)
            per_seed[s]["rank1_matched_subsets"][str(rank)]["documents_with_rank"] = len(matched_rank1)
            family_results[s][str(rank)] = {
                family: aggregate(scorer, [r for r in ranked if r["family"] == family])
                for family in sorted({r["family"] for r in ranked})
            }
            document_rows[s][str(rank)] = [
                {"family": r["family"], "root": r["root"], "document_id": r["document_id"],
                 "complete_record": r["metrics"]["complete_record"],
                 "complete_document_exact": r["metrics"]["complete_document_exact"],
                 "coreference_pairwise": r["metrics"]["coreference_pairwise"],
                 "coreference_b_cubed": r["metrics"]["coreference_b_cubed"],
                 "relation_directed": r["metrics"]["relation_by_directionality"]["directed"],
                 "relation_symmetric": r["metrics"]["relation_by_directionality"]["symmetric"],
                 "relation_reciprocal": r["metrics"]["relation_by_directionality"]["reciprocal"],
                 "event_detection": r["metrics"]["event_detection"],
                 "role_reversal": r["metrics"]["role_reversal"],
                 "evidence_set": r["metrics"]["evidence_set"],
                 "false_merge_count": r["metrics"]["false_merge_count"]}
                for r in ranked
            ]

        # Label-informed choice is reported only as a ceiling, never as a policy.
        selected_oracle = []
        for doc in sorted(selected):
            candidates = list(per_doc_candidates[s][doc].values())
            best = max(candidates, key=lambda r: (
                r["metrics"]["complete_record"]["tp"],
                -r["metrics"]["complete_record"]["fp"],
                int(bool(r["metrics"]["complete_document_exact"])),
                -r["rank"],
            ))
            selected_oracle.append(best)
        oracle_rows[s] = selected_oracle
        rank1_available_rows[s] = by_seed_rank[s]["1"]
        oracle_summary = aggregate(scorer, selected_oracle)
        oracle_summary["documents"] = len(selected_oracle)
        oracle_summary["rank_choice_counts"] = dict(Counter(str(r["rank"]) for r in selected_oracle))
        oracle_summary["documents_with_any_candidate_true_positive_record"] = sum(
            max(r["metrics"]["complete_record"]["tp"] for r in per_doc_candidates[s][doc].values()) > 0
            for doc in selected
        )
        oracle_summary["documents_with_any_candidate_complete_document_exact"] = sum(
            any(r["metrics"]["complete_document_exact"] for r in per_doc_candidates[s][doc].values())
            for doc in selected
        )
        oracle_summary["warning"] = "Gold-informed per-document selection; unattainable operational upper bound, not a deployable selector."
        per_seed[s]["oracle_best_of_available_ranks_1_to_4"] = oracle_summary

    # Paired root bootstrap for the oracle ceiling versus rank 1; roots retain all
    # sibling documents, with seeds treated as repeated runs, not new roots.
    roots = sorted(selected_roots)
    root_seed_rows: dict[str, dict[str, dict[str, list[dict]]]] = defaultdict(lambda: defaultdict(lambda: defaultdict(list)))
    for seed in SEEDS:
        s = str(seed)
        for row in rank1_available_rows[s]:
            root_seed_rows[row["root"]][s]["rank1"].append(row)
        for row in oracle_rows[s]:
            root_seed_rows[row["root"]][s]["oracle"] .append(row)
    rng = random.Random(20261204)
    bootstrap: dict[str, dict] = {}
    for metric_name, path in (("complete_record_f1", ("complete_record",)),
                              ("coreference_pairwise_f1", ("coreference_pairwise",)),
                              ("directed_relation_f1", ("relation_by_directionality", "directed")),
                              ("complete_document_rate", ())):
        deltas = []
        for _ in range(5000):
            sample = [roots[rng.randrange(len(roots))] for _ in roots]
            seed_deltas = []
            for seed in map(str, SEEDS):
                values: dict[str, float] = {}
                for arm in ("rank1", "oracle"):
                    sampled = [row for root in sample for row in root_seed_rows[root][seed][arm]]
                    if metric_name == "complete_document_rate":
                        values[arm] = sum(bool(row["metrics"]["complete_document_exact"]) for row in sampled) / len(sampled) if sampled else 0.0
                    else:
                        values[arm] = sum_counts(scorer, sampled, path)["f1"]
                seed_deltas.append(values["oracle"] - values["rank1"])
            deltas.append(sum(seed_deltas) / len(seed_deltas))
        deltas.sort()
        bootstrap[metric_name] = {"mean_seed_averaged_delta_oracle_minus_rank1": sum(deltas) / len(deltas),
                                  "ci95_percentile": [deltas[124], deltas[4874]],
                                  "resamples": 5000, "cluster_unit": "16 continuity source roots",
                                  "seeds_are_repeated_evaluations": True}

    result = {
        "schema": "kestrel.ii01.i5-downstream-comparison.v1",
        "status": "developmental_scoring_complete",
        "development_only": True,
        "qualification": False,
        "scoring_contract_sha256": sha(CONTRACT),
        "i5_prediction_manifest_sha256": lock["i5_prediction_manifest_sha256"],
        "i4_prediction_manifest_sha256": lock["i4_prediction_manifest_sha256"],
        "target_sha256": lock["target_sha256"],
        "population": {"documents": 64, "roots": 16, "families": sorted({joined[d][2]["family_id"] for d in selected}),
                       "seeds": list(SEEDS), "seed_document_evaluations_are_repeated": True},
        "primary_comparison": "locked rank 1 versus separately scored ranks 2-4 on rank-available matched documents; oracle best-of-available is an explicitly label-informed ceiling",
        "per_seed": per_seed,
        "family_results_by_seed_and_rank": family_results,
        "document_rows_by_seed_and_rank": document_rows,
        "paired_root_bootstrap_oracle_ceiling_minus_rank1": bootstrap,
        "limitations": [
            "The 64-document Phase 0 continuity panel is previously exposed developmental data, not independent qualification.",
            "The three seeds are repeated model evaluations over the same 16 roots, not independent samples.",
            "Ranks 2-4 are scored only for documents where the frozen generation contract retained that rank; rank 1 is compared on the same available-document subset.",
            "Oracle best-of-available uses gold labels to select among hypotheses and is only a coverage ceiling, not an executable decision rule.",
            "No gold labels, targets, or task semantics were supplied during hypothesis generation or prediction.",
            "No model training, encoder forwards, score calibration, or post-result repair occurred in this scoring phase."
        ]
    }
    if OUTPUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "output": str(OUTPUT), "sha256": sha(OUTPUT),
                      "per_seed": {s: {"rank1": result["per_seed"][s]["rank_results"]["1"],
                                       "oracle": result["per_seed"][s]["oracle_best_of_available_ranks_1_to_4"]}
                                   for s in map(str, SEEDS)},
                      "bootstrap": bootstrap}, sort_keys=True))


if __name__ == "__main__":
    main()
