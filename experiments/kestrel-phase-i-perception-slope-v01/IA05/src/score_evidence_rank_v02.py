"""Score committed IA05 evidence candidates under the frozen D4E lock."""
from __future__ import annotations

import hashlib
import importlib.util
import json
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
DATA = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01")
OUT = HEAVY / "runs/IA05/scoring/EVIDENCE-RANK"
ORACLE = HEAVY / "runs/IA05/oracle/EVIDENCE-RANK"
LOCK = PHASE / "IA05/IA05-EVIDENCE-RANK-LOCK-V01.json"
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
    spec = importlib.util.spec_from_file_location("ia05_evidence_rank_scorer", SCORER)
    if spec is None or spec.loader is None:
        raise RuntimeError("could not load accepted R13 scorer")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def candidate_rank_map(candidates: list[dict], normalize_period: bool) -> dict[tuple, int]:
    result = {}
    for candidate in candidates:
        sig = (candidate["start_byte"], candidate["end_byte"], candidate["text"])
        if normalize_period and candidate["text"].endswith("."):
            sig = (candidate["start_byte"], candidate["end_byte"] - 1, candidate["text"][:-1])
        result.setdefault(sig, candidate["rank"])
    return result


def prf(tp: int, fp: int, fn: int) -> dict:
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return {"precision": p, "recall": r, "f1": 2 * p * r / (p + r) if p + r else 0.0,
            "tp": tp, "fp": fp, "fn": fn}


def main() -> None:
    if OUT.exists() and any(OUT.iterdir()):
        raise SystemExit(f"refusing to overwrite evidence-rank score: {OUT}")
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    manifest_path = ORACLE / "IA05-EVIDENCE-CANDIDATE-MANIFEST.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    if lock["status"] != "FROZEN_BEFORE_EVIDENCE_RANK_PROBE":
        raise RuntimeError("evidence-rank lock is not frozen")
    if manifest.get("status") != "candidate_scores_committed_before_evidence_scoring":
        raise RuntimeError("candidate score inventory is not committed")
    candidate_path = Path(manifest["candidate_score_file"]["path"])
    if sha(candidate_path) != manifest["candidate_score_file"]["sha256"]:
        raise RuntimeError("candidate score file hash mismatch")
    candidate_rows = rows(candidate_path)
    if len(candidate_rows) != 64:
        raise RuntimeError("candidate inventory row count mismatch")

    scorer = load_scorer()
    targets = rows(DATA / "targets.jsonl")
    inputs = rows(DATA / "input.jsonl")
    target_by_doc = {r["document_id"]: r for r in targets}
    input_by_doc = {r["document_id"]: r for r in inputs}
    if len(targets) != 640 or len(inputs) != 640:
        raise RuntimeError("DEV population mismatch")

    all_records = []
    excluded = {"unresolved_participant": 0, "evidence_missing": 0, "slot_overflow": 0,
                "not_represented_in_candidate_file": 0}
    for doc_row in candidate_rows:
        doc_id = doc_row["document_id"]
        target = target_by_doc[doc_id]
        by_index = {r["gold_record_index"]: r for r in doc_row["records"]}
        represented = set(by_index)
        for gi, gold in enumerate(target["semantic_records"]):
            if gi not in represented:
                if any(p.get("resolution_status") != "resolved" or p.get("entity_cluster_id") is None
                       for p in gold.get("participants", [])):
                    excluded["unresolved_participant"] += 1
                elif not gold.get("evidence_alternatives"):
                    excluded["evidence_missing"] += 1
                else:
                    excluded["slot_overflow"] += 1
                continue
            pred_row = by_index[gi]
            gold_node_ids = {f"c:{p['entity_cluster_id']}" for p in gold["participants"]
                             if p.get("resolution_status") == "resolved" and p.get("entity_cluster_id") is not None}
            if gold_node_ids != set(pred_row["anchor_node_ids"]) or gold["predicate"] != pred_row["predicate"]:
                raise RuntimeError(f"gold anchor mismatch {doc_id}/{gi}")
            candidates = pred_row["ranked_candidates"]
            raw_map = candidate_rank_map(candidates, False)
            normalized_map = candidate_rank_map(candidates, True)
            alternatives = gold.get("evidence_alternatives", [])
            alternative_rows = []
            for ai, alt in enumerate(alternatives):
                raw_signatures = scorer._evidence_variant_set(alt, False)
                normalized_signatures = scorer._evidence_variant_set(alt, True)
                raw_ranks = [raw_map.get(sig) for sig in raw_signatures]
                norm_ranks = [normalized_map.get(sig) for sig in normalized_signatures]
                exact_enumerated = all(rank is not None for rank in raw_ranks)
                normalized_enumerated = all(rank is not None for rank in norm_ranks)
                exact_max = max((r for r in raw_ranks if r is not None), default=None) if exact_enumerated else None
                norm_max = max((r for r in norm_ranks if r is not None), default=None) if normalized_enumerated else None
                alternative_rows.append({"alternative_index": ai, "span_count": len(alt),
                    "raw_enumerated": exact_enumerated, "normalized_enumerated": normalized_enumerated,
                    "raw_max_component_rank": exact_max, "normalized_max_component_rank": norm_max,
                    "raw_component_ranks": raw_ranks, "normalized_component_ranks": norm_ranks})
            usable = [r for r in alternative_rows if r["raw_enumerated"] or r["normalized_enumerated"]]
            best_raw = min((r["raw_max_component_rank"] for r in alternative_rows if r["raw_max_component_rank"] is not None), default=None)
            best_norm = min((r["normalized_max_component_rank"] for r in alternative_rows if r["normalized_max_component_rank"] is not None), default=None)
            top_k = {}
            for k in lock["candidate_contract"]["top_k"]:
                top_k[str(k)] = any(
                    (r["raw_max_component_rank"] is not None and r["raw_max_component_rank"] <= k) or
                    (r["normalized_max_component_rank"] is not None and r["normalized_max_component_rank"] <= k)
                    for r in alternative_rows)
            predicted_count = pred_row["predicted_evidence_count"]
            top_sigs = {(c["start_byte"], c["end_byte"], c["text"]) for c in candidates[:predicted_count]}
            top_sigs_norm = {(s[0], s[1] - 1, s[2][:-1]) if s[2].endswith(".") else s for s in top_sigs}
            selected_alt_accepted = False
            for alt in alternatives:
                gold_raw = scorer._evidence_variant_set(alt, False)
                gold_norm = scorer._evidence_variant_set(alt, True)
                if top_sigs == set(gold_raw) or top_sigs_norm == set(gold_norm) or top_sigs == set(gold_norm):
                    selected_alt_accepted = True
                    break
            count_correct = any(predicted_count == len(alt) for alt in alternatives)
            all_records.append({"document_id": doc_id, "root": pred_row["root"], "family": pred_row["family"],
                "gold_record_index": gi, "predicate": gold["predicate"], "record_slot": pred_row["record_slot"],
                "candidate_count_raw": pred_row["candidate_inventory_size_raw"],
                "candidate_count_distinct": pred_row["candidate_inventory_size_distinct"],
                "gold_alternative_count": len(alternatives), "gold_span_obligations": sum(len(a) for a in alternatives),
                "any_exact_alternative_enumerated": any(r["raw_enumerated"] for r in alternative_rows),
                "any_normalized_alternative_enumerated": any(r["normalized_enumerated"] for r in alternative_rows),
                "best_exact_alternative_max_rank": best_raw, "best_normalized_alternative_max_rank": best_norm,
                "top_k_all_spans_available": top_k, "predicted_evidence_count": predicted_count,
                "predicted_count_matches_any_gold_alternative": count_correct,
                "native_top_count_set_accepted_under_anchor": selected_alt_accepted,
                "alternative_ranks": alternative_rows})

    def aggregate(records: list[dict]) -> dict:
        n = len(records)
        result = {"anchored_gold_records": n, "alternative_count": sum(r["gold_alternative_count"] for r in records),
                  "gold_span_obligations": sum(r["gold_span_obligations"] for r in records),
                  "exact_alternative_enumeration": sum(int(r["any_exact_alternative_enumerated"]) for r in records),
                  "normalized_alternative_enumeration": sum(int(r["any_normalized_alternative_enumerated"]) for r in records),
                  "count_correct": sum(int(r["predicted_count_matches_any_gold_alternative"]) for r in records),
                  "native_top_count_set_accepted": sum(int(r["native_top_count_set_accepted_under_anchor"]) for r in records)}
        ranks = [r["best_exact_alternative_max_rank"] for r in records if r["best_exact_alternative_max_rank"] is not None]
        nranks = [r["best_normalized_alternative_max_rank"] for r in records if r["best_normalized_alternative_max_rank"] is not None]
        result["exact_best_alternative_rank"] = {"n": len(ranks), "median": sorted(ranks)[len(ranks)//2] if ranks else None,
                                                  "mean": sum(ranks) / len(ranks) if ranks else None}
        result["normalized_best_alternative_rank"] = {"n": len(nranks), "median": sorted(nranks)[len(nranks)//2] if nranks else None,
                                                       "mean": sum(nranks) / len(nranks) if nranks else None}
        result["top_k_all_spans"] = {str(k): sum(int(r["top_k_all_spans_available"][str(k)]) for r in records)
                                     for k in lock["candidate_contract"]["top_k"]}
        return result

    family_groups: dict[str, list[dict]] = defaultdict(list)
    root_groups: dict[str, list[dict]] = defaultdict(list)
    for record in all_records:
        family_groups[record["family"]].append(record)
        root_groups[record["root"]].append(record)
    result = {"schema": "kestrel.ia05.evidence-ranking-atlas.v1", "developmental_only": True,
              "lock_sha256": sha(LOCK), "candidate_manifest_sha256": sha(manifest_path),
              "candidate_score_file_sha256": sha(candidate_path), "scorer_sha256": sha(SCORER),
              "population": {"documents": 64, "source_roots": 16, "families": 8, "seed": 101,
                             "previously_exposed": True, "gold_records": 120},
              "intervention": lock["intervention"], "exclusions": excluded,
              "overall": aggregate(all_records),
              "per_family": {fam: aggregate(group) for fam, group in sorted(family_groups.items())},
              "per_root": {root: aggregate(group) for root, group in sorted(root_groups.items())},
              "records": all_records}
    OUT.mkdir(parents=True, exist_ok=True)
    output = OUT / "IA05-EVIDENCE-RANKING-ATLAS.json"
    output.write_text(json.dumps(result, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(output), "sha256": sha(output), "overall": result["overall"],
                      "exclusions": excluded}, sort_keys=True))


if __name__ == "__main__":
    main()
