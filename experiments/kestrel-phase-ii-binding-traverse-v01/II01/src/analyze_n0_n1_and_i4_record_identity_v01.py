"""Post-hoc identity-oracle and exact-record transition analysis on locked DEV outputs.

No model execution occurs here. R13 DEV labels were previously exposed in IA05/II01;
all results are developmental diagnostics, not independent qualification.
"""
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
DATA = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
IA04_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01/runs/IA04/inference/dev/IA04-V2")
II01_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01/runs/II01")
I4_DIR = II01_HEAVY / "predictions/I4/attempt-001"
I4_MANIFEST = I4_DIR / "II01-I4-DOWNSTREAM-MANIFEST.json"
SCORER_PATH = REL / "pilot/score_r13_v02.py"
I4_LOCK = II01 / "II01-I4-DOWNSTREAM-SCORING-CONTRACT-V03.json"
OUT = II01 / "II01-N0-N1-I4-RECORD-IDENTITY-DIAGNOSTIC-V01.json"
SEEDS = (101, 202, 303)
EXPECTED = {
    "input": "4d68fff05f62024aaad0132598195c5996e18fbc0c8bf5dd1daa06f23d61bd22",
    "source_map": "8f8dba134b40701b851ef7902eccd87af74fe0aac2f26c52ba7d20eb4063f91b",
    "targets": "4226902c60ed7d67303bce051780881485025003f042221ef9639ab8ffc859b9",
    "native_101": "6d4185409de60d496ae3b9f1db81e84cb5dd5a926119b263e14ec5760b20e11b",
    "native_202": "f9d4cc386501abea3ee8ac058a5c66e81dc70f4ababd2356036cfb9fe3f88bdc",
    "native_303": "3cef8ead11ceb5f52de1014fa6873c0f865d9ceb09da9be4b8cceea1a0262906",
    "i4_101": "414459e5c131e9959b84ae53080b595dcea4738205ec41329d2aba8e00617918",
    "i4_202": "96050bfd5b315a2c96bf8a55f1c5b60e53a3448f9827e5e2dee6921ff1212e05",
    "i4_303": "50020caa8a50b56d7ceab05623f20f7b3d67d7f65b6872c62dd37a762b51d6c2",
}


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def load_scorer():
    spec = importlib.util.spec_from_file_location("r13_scorer_ii01_posthoc", SCORER_PATH)
    if spec is None or spec.loader is None:
        raise RuntimeError("unable to load pinned R13 scorer")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


def span_key(m: dict) -> tuple[int, int]:
    s = m["span"]
    return int(s["start_byte"]), int(s["end_byte"])


def pair_metrics(gold_ids: list[str], pred_ids: list[str]) -> dict:
    tp = fp = fn = 0
    n = len(gold_ids)
    for i in range(n):
        for j in range(i + 1, n):
            gs = gold_ids[i] == gold_ids[j]
            ps = pred_ids[i] == pred_ids[j]
            if gs and ps:
                tp += 1
            elif gs:
                fn += 1
            elif ps:
                fp += 1
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return {"tp": tp, "fp": fp, "fn": fn, "precision": p, "recall": r,
            "f1": 2 * p * r / (p + r) if p + r else 0.0}


def same_partition(gold_ids: list[str], pred_ids: list[str]) -> bool:
    if len(gold_ids) != len(pred_ids):
        return False
    return all((gold_ids[i] == gold_ids[j]) == (pred_ids[i] == pred_ids[j])
               for i in range(len(gold_ids)) for j in range(i + 1, len(gold_ids)))


def identity_rows(gold: dict, native: dict) -> dict:
    gold_by_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
    pred_by_span: dict[tuple[int, int], list[dict]] = defaultdict(list)
    for m in gold.get("mentions", []):
        gold_by_span[span_key(m)].append(m)
    for m in native.get("mentions", []):
        pred_by_span[span_key(m)].append(m)

    unique_aligned: list[tuple[dict, dict]] = []
    ambiguous_gold = ambiguous_pred = 0
    for key in set(gold_by_span) & set(pred_by_span):
        gs, ps = gold_by_span[key], pred_by_span[key]
        if len(gs) == len(ps) == 1:
            unique_aligned.append((gs[0], ps[0]))
        else:
            ambiguous_gold += len(gs)
            ambiguous_pred += len(ps)

    eligible = [(g, p) for g, p in unique_aligned
                if g.get("identity_status") == "resolved" and g.get("entity_cluster_id") is not None
                and p.get("identity_status") == "resolved" and p.get("entity_cluster_id") is not None]
    g_ids = [str(g["entity_cluster_id"]) for g, _ in eligible]
    n_ids = [str(p["entity_cluster_id"]) for _, p in eligible]
    n0 = pair_metrics(g_ids, n_ids)
    exact_docs = 0
    by_doc_eligible = len(eligible) > 0
    if by_doc_eligible and same_partition(g_ids, n_ids):
        exact_docs = 1

    aligned_status = Counter((g.get("identity_status", "missing"), p.get("identity_status", "missing"))
                             for g, p in unique_aligned)
    return {
        "prediction_mentions": len(native.get("mentions", [])),
        "gold_mentions": len(gold.get("mentions", [])),
        "unique_exact_span_aligned_occurrences": len(unique_aligned),
        "eligible_native_resolved_and_gold_resolved_occurrences": len(eligible),
        "ambiguous_span_gold_occurrences": ambiguous_gold,
        "ambiguous_span_prediction_occurrences": ambiguous_pred,
        "aligned_identity_status_cross_tab": {f"gold_{g}__native_{p}": n for (g, p), n in sorted(aligned_status.items())},
        "n0_native_partition_on_eligible_occurrences": n0,
        "n1_oracle_partition_on_same_eligible_occurrences": {
            "tp": n0["tp"] + n0["fn"], "fp": 0, "fn": 0, "precision": 1.0, "recall": 1.0, "f1": 1.0,
            "construction": "gold cluster IDs assigned only to the eligible exact-span aligned occurrences; all other occurrences excluded from this identity metric",
        },
        "n0_exact_partition_documents_on_eligible_occurrences": exact_docs,
        "eligible_document": bool(eligible),
    }


def record_matches(scorer, gold: dict, pred: dict) -> set[int]:
    _tp, _fp, _fn, _matched_pred, pairs = scorer.gold_pred_record_match(gold, pred)
    return {gi for gi, _pi in pairs}


def record_description(rec: dict) -> dict:
    return {
        "gold_record_id": rec.get("record_id"),
        "record_kind": rec.get("record_kind"),
        "predicate": rec.get("predicate"),
        "directionality": rec.get("directionality"),
        "participants": [{"role": p.get("role"), "resolution_status": p.get("resolution_status"),
                          "entity_cluster_id": p.get("entity_cluster_id"),
                          "candidate_cluster_ids": p.get("candidate_cluster_ids", [])}
                         for p in rec.get("participants", [])],
    }


def main() -> None:
    if OUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUT}")
    lock = json.loads(I4_LOCK.read_text(encoding="utf-8"))
    manifest = json.loads(I4_MANIFEST.read_text(encoding="utf-8"))
    verify_files = {
        "input": DATA / "input.jsonl", "source_map": DATA / "source_map.jsonl",
        "targets": DATA / "targets.jsonl",
    }
    for key, path in verify_files.items():
        if sha(path) != EXPECTED[key] or (key == "targets" and EXPECTED[key] != lock["target_sha256"]):
            raise RuntimeError(f"R13 {key} hash mismatch")
    if sha(I4_MANIFEST) != lock["i4_prediction_manifest_sha256"]:
        raise RuntimeError("I4 prediction manifest hash mismatch")
    for seed in SEEDS:
        native_path = IA04_HEAVY / f"seed-{seed}/dev-predictions.jsonl"
        i4_path = I4_DIR / f"seed-{seed}-i4-predictions.jsonl"
        if sha(native_path) != EXPECTED[f"native_{seed}"]:
            raise RuntimeError(f"native prediction hash mismatch for seed {seed}")
        if sha(i4_path) != EXPECTED[f"i4_{seed}"] or sha(i4_path) != manifest["per_seed"][str(seed)]["i4_prediction_sha256"]:
            raise RuntimeError(f"I4 prediction hash mismatch for seed {seed}")

    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    sources = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise RuntimeError("expected 640 aligned DEV documents")
    ids = [r["document_id"] for r in inputs]
    if ids != [r["document_id"] for r in targets] or ids != [r["document_id"] for r in sources] or len(set(ids)) != 640:
        raise RuntimeError("DEV document alignment or uniqueness failure")
    source_by_doc = {r["document_id"]: r for r in sources}
    input_by_doc = {r["document_id"]: r for r in inputs}
    target_by_doc = {r["document_id"]: r for r in targets}
    scorer = load_scorer()

    result = {
        "schema": "kestrel.ii01.n0-n1-i4-record-identity-posthoc.v1",
        "status": "developmental_posthoc_diagnostic_complete",
        "development_only": True,
        "qualification": False,
        "no_model_execution": True,
        "labels_previously_exposed": True,
        "population": {"documents": 640, "source_roots": 160, "families": 8, "gold_mentions": 3620,
                       "gold_records_per_seed": 1200, "seeds": list(SEEDS), "seeds_are_repeats": True},
        "contracts": {"II01_execution_contract_v03_sha256": sha(II01 / "II01-EXECUTION-CONTRACT-V03.json"),
                      "I4_scoring_contract_v03_sha256": sha(I4_LOCK),
                      "R13_scorer_sha256": sha(SCORER_PATH)},
        "inputs": {**{k: {"path": str(v), "sha256": sha(v)} for k, v in verify_files.items()},
                   "I4_manifest": {"path": str(I4_MANIFEST), "sha256": sha(I4_MANIFEST)},
                   "native_predictions": {}, "i4_predictions": {}},
        "N0_vs_N1": {"definition": "Same locked IA04-V2 mention inventory. Exact unique byte-span alignment only. Score identity only on mentions native-resolved and gold-resolved; N1 assigns gold partition on that same subset. This is an oracle upper-bound diagnostic, not a callable policy.",
                     "per_seed": {}, "root_bootstrap": {}},
        "I4_exact_record_transitions": {"definition": "Accepted R13 scorer exact record matcher; compare gold record IDs matched by I0_NATIVE versus I4_EXACT for each document.",
                                        "per_seed": {}, "gained_records": [], "lost_records": []},
        "limitations": ["All rows come from the previously exposed 640-document DEV panel.",
                        "N1 identity metrics are conditional on exact-span aligned occurrences that are resolved in both native and gold annotations; they exclude missed/extra mentions and unresolved identities.",
                        "N1 is perfect on that subset by construction and does not establish that the native system can obtain or consume those identities.",
                        "I4 was selected after DEV-guided identity analysis; record transitions are descriptive, not confirmatory."]
    }

    per_root = {}
    for seed in SEEDS:
        native_path = IA04_HEAVY / f"seed-{seed}/dev-predictions.jsonl"
        i4_path = I4_DIR / f"seed-{seed}-i4-predictions.jsonl"
        native_rows = rows(native_path)
        i4_rows = rows(i4_path)
        if len(native_rows) != 640 or len(i4_rows) != 640:
            raise RuntimeError(f"prediction row count mismatch for seed {seed}")
        for name, path in (("native_predictions", native_path), ("i4_predictions", i4_path)):
            result["inputs"][name][str(seed)] = {"path": str(path), "sha256": sha(path)}
        native_by_doc = {r["document_id"]: r["prediction"] for r in native_rows}
        i4_by_doc = {r["document_id"]: r["prediction"] for r in i4_rows}
        if set(native_by_doc) != set(ids) or set(i4_by_doc) != set(ids):
            raise RuntimeError(f"prediction document IDs mismatch for seed {seed}")

        seed_identity = {"documents": 640, "eligible_documents": 0, "prediction_mentions": 0,
                         "gold_mentions": 0, "unique_exact_span_aligned_occurrences": 0,
                         "eligible_occurrences": 0, "ambiguous_span_gold_occurrences": 0,
                         "ambiguous_span_prediction_occurrences": 0,
                         "n0": Counter(), "n1": Counter(), "n0_exact_partition_documents": 0,
                         "status_cross_tab": Counter(), "per_root": {}}
        n0_tp = n0_fp = n0_fn = 0
        n1_tp = 0
        for doc in ids:
            gold = target_by_doc[doc]
            native = native_by_doc[doc]
            ident = identity_rows(gold, native)
            seed_identity["prediction_mentions"] += ident["prediction_mentions"]
            seed_identity["gold_mentions"] += ident["gold_mentions"]
            seed_identity["unique_exact_span_aligned_occurrences"] += ident["unique_exact_span_aligned_occurrences"]
            seed_identity["eligible_occurrences"] += ident["eligible_native_resolved_and_gold_resolved_occurrences"]
            seed_identity["ambiguous_span_gold_occurrences"] += ident["ambiguous_span_gold_occurrences"]
            seed_identity["ambiguous_span_prediction_occurrences"] += ident["ambiguous_span_prediction_occurrences"]
            seed_identity["eligible_documents"] += int(ident["eligible_document"])
            seed_identity["n0_exact_partition_documents"] += ident["n0_exact_partition_documents_on_eligible_occurrences"]
            seed_identity["status_cross_tab"].update(ident["aligned_identity_status_cross_tab"])
            n0 = ident["n0_native_partition_on_eligible_occurrences"]
            n1 = ident["n1_oracle_partition_on_same_eligible_occurrences"]
            n0_tp += n0["tp"]; n0_fp += n0["fp"]; n0_fn += n0["fn"]
            n1_tp += n1["tp"]
            root = source_by_doc[doc]["counterfactual_root_id"]
            row = seed_identity["per_root"].setdefault(root, {"tp": 0, "fp": 0, "fn": 0, "n1_tp": 0})
            row["tp"] += n0["tp"]; row["fp"] += n0["fp"]; row["fn"] += n0["fn"]; row["n1_tp"] += n1["tp"]

            native_gold = record_matches(scorer, gold, native)
            i4_gold = record_matches(scorer, gold, i4_by_doc[doc])
            gained = i4_gold - native_gold
            lost = native_gold - i4_gold
            for direction, indexes in (("gained", gained), ("lost", lost)):
                for gi in sorted(indexes):
                    desc = record_description(gold["semantic_records"][gi])
                    result["I4_exact_record_transitions"][f"{direction}_records"].append({
                        "seed": seed, "document_id": doc,
                        "family": source_by_doc[doc].get("family_id"),
                        "root": root, **desc})

        def calc(tp, fp, fn):
            p = tp / (tp + fp) if tp + fp else 0.0
            r = tp / (tp + fn) if tp + fn else 0.0
            return {"tp": tp, "fp": fp, "fn": fn, "precision": p, "recall": r,
                    "f1": 2*p*r/(p+r) if p+r else 0.0}
        result["N0_vs_N1"]["per_seed"][str(seed)] = {
            "documents": 640, "eligible_documents": seed_identity["eligible_documents"],
            "prediction_mentions": seed_identity["prediction_mentions"], "gold_mentions": seed_identity["gold_mentions"],
            "unique_exact_span_aligned_occurrences": seed_identity["unique_exact_span_aligned_occurrences"],
            "eligible_occurrences": seed_identity["eligible_occurrences"],
            "ambiguous_span_gold_occurrences": seed_identity["ambiguous_span_gold_occurrences"],
            "ambiguous_span_prediction_occurrences": seed_identity["ambiguous_span_prediction_occurrences"],
            "aligned_identity_status_cross_tab": dict(seed_identity["status_cross_tab"]),
            "N0_native_partition": calc(n0_tp, n0_fp, n0_fn),
            "N1_gold_partition_oracle_same_occurrences": calc(n1_tp, 0, 0),
            "N0_exact_partition_documents_on_eligible_occurrences": seed_identity["n0_exact_partition_documents"],
            "eligible_documents_exact_partition_denominator": seed_identity["eligible_documents"],
        }
        per_root[str(seed)] = seed_identity["per_root"]

        # I4 exact record matcher transitions are recorded by gold record ID, not aggregate counts alone.
        gained_count = sum(1 for r in result["I4_exact_record_transitions"]["gained_records"] if r["seed"] == seed)
        lost_count = sum(1 for r in result["I4_exact_record_transitions"]["lost_records"] if r["seed"] == seed)
        result["I4_exact_record_transitions"]["per_seed"][str(seed)] = {
            "native_exact_gold_records": None, "i4_exact_gold_records": None,
            "gained_gold_record_ids": gained_count, "lost_gold_record_ids": lost_count,
            "note": "Counts of distinct gold record IDs newly matched or no longer matched; aggregate TP totals can remain unchanged when gains and losses offset."}

    # Root-cluster paired bootstrap of N1-N0 pairwise F1; three seeds are averaged within each draw.
    roots = sorted({root for seed in per_root.values() for root in seed})
    rng = random.Random(451101)
    deltas = []
    for _ in range(5000):
        sample = [roots[rng.randrange(len(roots))] for _ in roots]
        seed_delta = []
        for seed in map(str, SEEDS):
            c = Counter()
            oracle_tp = 0
            for root in sample:
                row = per_root[seed][root]
                c.update({"tp": row["tp"], "fp": row["fp"], "fn": row["fn"]})
                oracle_tp += row["n1_tp"]
            n0 = pair_metrics_from_counts(c["tp"], c["fp"], c["fn"])
            n1 = pair_metrics_from_counts(oracle_tp, 0, 0)
            seed_delta.append(n1["f1"] - n0["f1"])
        deltas.append(sum(seed_delta) / len(seed_delta))
    deltas.sort()
    result["N0_vs_N1"]["root_bootstrap"] = {
        "mean_seed_averaged_f1_delta_N1_minus_N0": sum(deltas)/len(deltas),
        "ci95_percentile": [deltas[124], deltas[4874]], "resamples": 5000,
        "roots": len(roots), "seed_repeats_averaged_within_draw": True}

    # Populate exact native and I4 gold-record TP totals from the row-level transition sets.
    # Because targets have 1,200 records per seed, these identities reconstruct each count exactly.
    for seed in SEEDS:
        gains = result["I4_exact_record_transitions"]["per_seed"][str(seed)]["gained_gold_record_ids"]
        losses = result["I4_exact_record_transitions"]["per_seed"][str(seed)]["lost_gold_record_ids"]
        # Use authoritative existing aggregate counts from the completed V03 score file.
        existing = II01_HEAVY / "scores/II01-I4-DOWNSTREAM-COMPARISON-V03.json"
        score = json.loads(existing.read_text(encoding="utf-8"))
        native_tp = score["per_seed"][str(seed)]["I0_NATIVE"]["complete_record"]["tp"]
        i4_tp = score["per_seed"][str(seed)]["I4_EXACT"]["complete_record"]["tp"]
        result["I4_exact_record_transitions"]["per_seed"][str(seed)].update({
            "native_exact_gold_records": native_tp, "i4_exact_gold_records": i4_tp,
            "gained_gold_record_ids": gains, "lost_gold_record_ids": losses,
            "identity_set_transition_check": native_tp - losses + gains == i4_tp})

    OUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "output": str(OUT), "sha256": sha(OUT),
                      "N0_vs_N1": result["N0_vs_N1"]["per_seed"],
                      "bootstrap": result["N0_vs_N1"]["root_bootstrap"],
                      "I4_transitions": result["I4_exact_record_transitions"]["per_seed"],
                      "gained_record_ids": result["I4_exact_record_transitions"]["gained_records"],
                      "lost_record_ids": result["I4_exact_record_transitions"]["lost_records"]}, sort_keys=True))


def pair_metrics_from_counts(tp: int, fp: int, fn: int) -> dict:
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return {"tp": tp, "fp": fp, "fn": fn, "precision": p, "recall": r,
            "f1": 2*p*r/(p+r) if p+r else 0.0}


if __name__ == "__main__":
    main()
