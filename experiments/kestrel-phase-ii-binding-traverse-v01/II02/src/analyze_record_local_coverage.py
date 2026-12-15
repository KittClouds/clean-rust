"""Post-score record-local coverage analysis for the locked II01 I5 menus.

Developmental only: this consumes the already-exposed R13 DEV targets and
committed target-free I5 hypotheses. It performs no model inference or fitting.
"""
from __future__ import annotations

import gzip
import hashlib
import json
from collections import defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
DATA = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13/pilot/dataset-r13-unique-train-full-dev/dev"
II02 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II02"
II01_HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
OUTPUT = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II02\scores\II02-RECORD-LOCAL-BINDING-COVERAGE-V01.json")
SEEDS = (101, 202, 303)
KS = (1, 2, 4)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def load_jsonl(path: Path) -> list[dict]:
    with path.open("r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def pair_rows(path: Path) -> list[dict]:
    with gzip.open(path, "rt", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def label_map_from_doc_hypothesis(hyp: dict, resolved_indices: list[int]) -> dict[int, int]:
    labels = hyp["partition_labels"]
    if len(labels) != len(resolved_indices):
        raise ValueError("document hypothesis label count differs from resolved inventory")
    return dict(zip(resolved_indices, labels, strict=True))


def record_exact(label_map: dict[int, object], cluster_occurrences: dict[str, list[int]]) -> bool:
    occurrences = [(cluster, i) for cluster, ids in cluster_occurrences.items() for i in ids]
    if not occurrences or any(not ids for ids in cluster_occurrences.values()):
        return False
    if any(i not in label_map for _, i in occurrences):
        return False
    for pos, (cluster_a, i) in enumerate(occurrences):
        for cluster_b, j in occurrences[pos + 1:]:
            if (label_map[i] == label_map[j]) != (cluster_a == cluster_b):
                return False
    return True


def family_record() -> dict:
    return {"records": 0, "fully_resolved_records": 0, "all_participant_occurrences_present": 0,
            "local_component_topk": {str(k): 0 for k in KS},
            "global_document_topk": {str(k): 0 for k in KS},
            "same_gold_entity_cut_across_components": 0,
            "records_with_unresolved_gold_participant": 0}


def analyze_record(target: dict, gold_record: dict, pair: dict, hyp: dict) -> dict:
    gold_mentions = target["mentions"]
    span_to_gold: dict[tuple[int, int], list[dict]] = defaultdict(list)
    for m in gold_mentions:
        if m.get("identity_status") == "resolved" and m.get("entity_cluster_id") is not None:
            span_to_gold[(m["span"]["start_byte"], m["span"]["end_byte"])].append(m)

    pred_to_gold_cluster: dict[int, str] = {}
    occurrence_present: dict[str, list[int]] = defaultdict(list)
    for idx, m in enumerate(pair["mentions"]):
        key = (m["span"]["start_byte"], m["span"]["end_byte"])
        aligned = span_to_gold.get(key, [])
        if len(aligned) == 1 and m.get("identity_status") == "resolved":
            cluster = aligned[0]["entity_cluster_id"]
            pred_to_gold_cluster[idx] = cluster
            occurrence_present[cluster].append(idx)

    participants = gold_record["participants"]
    resolved_clusters = sorted({p["entity_cluster_id"] for p in participants
                                if p.get("resolution_status") == "resolved" and p.get("entity_cluster_id") is not None})
    has_unresolved = any(p.get("resolution_status") != "resolved" or p.get("entity_cluster_id") is None
                         for p in participants)
    cluster_occurrences = {c: occurrence_present.get(c, []) for c in resolved_clusters}
    fully_resolved = bool(resolved_clusters) and not has_unresolved
    all_present = bool(resolved_clusters) and all(cluster_occurrences[c] for c in resolved_clusters)
    all_gold_mentions_present = all_present
    for c in resolved_clusters:
        target_spans = [(m["span"]["start_byte"], m["span"]["end_byte"])
                        for m in gold_mentions if m.get("identity_status") == "resolved" and m.get("entity_cluster_id") == c]
        unique_target_spans = [s for s in target_spans if len(span_to_gold.get(s, [])) == 1]
        matched_spans = {(pair["mentions"][i]["span"]["start_byte"], pair["mentions"][i]["span"]["end_byte"])
                         for i in cluster_occurrences[c]}
        if not unique_target_spans or not set(unique_target_spans).issubset(matched_spans):
            all_gold_mentions_present = False

    comp_for_occ: dict[int, int] = {}
    comp_rows = {}
    for comp in hyp["components"]:
        cid = comp["component_id"]
        comp_rows[cid] = comp
        for i in comp["occurrence_indices"]:
            comp_for_occ[i] = cid
    participating_occurrences = [i for ids in cluster_occurrences.values() for i in ids]
    comps = sorted({comp_for_occ[i] for i in participating_occurrences if i in comp_for_occ})
    cut = any(len({comp_for_occ[i] for i in cluster_occurrences[c] if i in comp_for_occ}) > 1
              for c in resolved_clusters)

    local_ok = {str(k): False for k in KS}
    if all_present and not cut:
        per_comp_ok = {k: True for k in KS}
        for cid in comps:
            comp = comp_rows[cid]
            relevant = {i: next(c for c, ids in cluster_occurrences.items() if i in ids)
                        for i in comp["occurrence_indices"] if i in participating_occurrences}
            for k in KS:
                supported = False
                for alt in comp["hypotheses"][:k]:
                    labels = {}
                    for gi, group in enumerate(alt["groups"]):
                        for i in group:
                            labels[i] = gi
                    if record_exact(labels, {c: [i for i, cc in relevant.items() if cc == c]
                                             for c in set(relevant.values())}):
                        supported = True
                        break
                per_comp_ok[k] = per_comp_ok[k] and supported
        local_ok = {str(k): bool(per_comp_ok[k]) for k in KS}

    global_ok = {str(k): False for k in KS}
    if all_present:
        for k in KS:
            for candidate in hyp["document_hypotheses"][:k]:
                labels = label_map_from_doc_hypothesis(candidate, hyp["resolved_mention_indices"])
                if record_exact(labels, cluster_occurrences):
                    global_ok[str(k)] = True
                    break
    return {"record_id": gold_record["record_id"], "predicate": gold_record["predicate"],
            "record_kind": gold_record.get("record_kind"), "resolved_participant_clusters": resolved_clusters,
            "unresolved_gold_participant": has_unresolved, "fully_resolved_record": fully_resolved,
            "all_resolved_participants_have_occurrence": all_present,
            "all_resolved_participant_mentions_present": all_gold_mentions_present,
            "same_entity_occurrences_cross_components": cut,
            "local_component_topk_exact": local_ok, "global_document_topk_exact": global_ok,
            "gold_record_id": gold_record["record_id"]}


def main() -> None:
    if OUTPUT.exists():
        raise FileExistsError(f"refusing to overwrite {OUTPUT}")
    inputs = load_jsonl(DATA / "input.jsonl")
    targets = load_jsonl(DATA / "targets.jsonl")
    sources = load_jsonl(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(sources) == 640):
        raise ValueError("locked DEV line counts differ")
    by_doc = {x["document_id"]: (y, s) for x, y, s in zip(inputs, targets, sources, strict=True)}
    all_rows = []
    seed_summary = {}
    family_summary = {}
    for seed in SEEDS:
        pair_path = II01_HEAVY / f"predictions/IA04-V2/attempt-003/seed-{seed}-pairwise.jsonl.gz"
        hyp_path = II01_HEAVY / f"predictions/I5/attempt-001/seed-{seed}-hypotheses.jsonl"
        pair_list = pair_rows(pair_path)
        hyp_list = load_jsonl(hyp_path)
        if len(pair_list) != 640 or len(hyp_list) != 640:
            raise ValueError(f"seed {seed} has a non-640 row count")
        fam_acc = defaultdict(family_record)
        total = family_record()
        for p, h in zip(pair_list, hyp_list, strict=True):
            if p["document_id"] != h["document_id"] or p["document_id"] not in by_doc:
                raise ValueError(f"document alignment failure in seed {seed}")
            target, source = by_doc[p["document_id"]]
            for rec in target["semantic_records"]:
                row = analyze_record(target, rec, p, h)
                row.update({"seed": seed, "family": source["family_id"],
                            "root": source["counterfactual_root_id"], "document_id": p["document_id"]})
                all_rows.append(row)
                for bucket in (total, fam_acc[source["family_id"]]):
                    bucket["records"] += 1
                    bucket["fully_resolved_records"] += int(row["fully_resolved_record"])
                    bucket["all_participant_occurrences_present"] += int(row["all_resolved_participants_have_occurrence"])
                    bucket["records_with_unresolved_gold_participant"] += int(row["unresolved_gold_participant"])
                    bucket["same_gold_entity_cut_across_components"] += int(row["same_entity_occurrences_cross_components"])
                    for k in KS:
                        bucket["local_component_topk"][str(k)] += int(row["local_component_topk_exact"][str(k)])
                        bucket["global_document_topk"][str(k)] += int(row["global_document_topk_exact"][str(k)])
        seed_summary[str(seed)] = total
        family_summary[str(seed)] = dict(fam_acc)
    result = {
        "schema": "kestrel.ii02.record-local-binding-coverage.v1",
        "status": "developmental_post_score_analysis_complete",
        "development_only": True,
        "exposure": "R13 DEV targets were previously exposed by the committed N1-R score replay; no independent qualification claim is permitted.",
        "source_hashes": {"input": sha(DATA / "input.jsonl"), "targets": sha(DATA / "targets.jsonl"),
                          "source_map": sha(DATA / "source_map.jsonl"),
                          "i5_manifest": sha(II01_HEAVY / "predictions/I5/attempt-001/II01-I5-HYPOTHESIS-MANIFEST.json")},
        "population": {"documents_per_seed": 640, "roots": 160, "families": 8,
                       "gold_records_per_seed": 1200, "seeds_repeated_not_independent": True},
        "method": "For each gold record, exact-span align predicted resolved occurrences to resolved gold mentions, then test whether a retained partition gives all available resolved participant occurrences the correct within-entity and between-entity equivalence pattern. Local coverage permits independent combination of relevant component alternatives; global coverage tests the locked top-K whole-document hypotheses. Unresolved participants are reported and excluded from strict resolved-identity coverage.",
        "seeds": seed_summary, "families": family_summary,
        "rows": all_rows,
        "limitations": ["Menus were generated target-free but this coverage analysis is post-score and consumes exposed DEV labels.",
                        "This is identity-partition support only; it does not establish predicate, role, attribute, attribution, evidence, or complete-record correctness.",
                        "Gold participants with unresolved identity are not assigned a manufactured resolved identity."]}
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(json.dumps({"path": str(OUTPUT), "sha256": sha(OUTPUT), "bytes": OUTPUT.stat().st_size,
                      "records": len(all_rows), "seeds": seed_summary}, separators=(",", ":")))


if __name__ == "__main__":
    main()
