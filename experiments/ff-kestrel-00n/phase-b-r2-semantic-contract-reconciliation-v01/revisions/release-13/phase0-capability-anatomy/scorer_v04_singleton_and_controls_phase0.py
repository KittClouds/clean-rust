"""Phase 0 (owner directive): scorer v04 accepted as the corrected developmental measurement.

Adds, without changing v04:
  (a) conditional singleton correctness  = correct singletons / gold singletons whose span is matched and resolved in both;
  (b) overall singleton recovery          = correct singletons / ALL gold singletons (unmatched counted as misses);
  (c) negative controls: routine perturbations of DEV gold that must move metrics in the expected direction
      (incorrect merge, incorrect split, unmatched extra mention) plus an identity-only rename that must change nothing.

Reads committed DEV gold and committed primary predictions (hash-checked against the R13 receipt). Writes a new receipt only.
"""
import copy, hashlib, importlib.util, json, random, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
RECEIPT_V03 = REL / "receipts" / "DEVELOPMENT_METRICS_R13_PRIMARY_ONLY_V01.json"

spec = importlib.util.spec_from_file_location("scorer_v04", HERE / "score_r13_v04_phase0.py")
S = importlib.util.module_from_spec(spec)
spec.loader.exec_module(S)


def rows(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def singleton_counts(gold, pred):
    """Return (conditional_correct, conditional_denominator, overall_recovered, overall_denominator)."""
    gspan = {(m["span"]["start_byte"], m["span"]["end_byte"]): m for m in gold["mentions"]}
    pspan = {(m["span"]["start_byte"], m["span"]["end_byte"]): m for m in pred["mentions"]}
    gbound = set(gspan)
    pbound = set(pspan)
    # gold singleton: resolved gold mention whose gold cluster has exactly one bound mention
    gcount = {}
    for s, m in gspan.items():
        if m["identity_status"] == "resolved" and m["entity_cluster_id"] is not None:
            gcount[m["entity_cluster_id"]] = gcount.get(m["entity_cluster_id"], 0) + 1
    cond_c = cond_d = over_c = over_d = 0
    for s, m in gspan.items():
        if m["identity_status"] != "resolved" or m["entity_cluster_id"] is None:
            continue
        if gcount.get(m["entity_cluster_id"], 0) != 1:
            continue
        over_d += 1
        p = pspan.get(s)
        pred_single = False
        if p is not None and p["identity_status"] == "resolved" and p["entity_cluster_id"] is not None:
            pred_single = sum(1 for x in pbound if pspan[x]["entity_cluster_id"] == p["entity_cluster_id"]) == 1
            cond_d += 1
            cond_c += int(pred_single)
        over_c += int(pred_single)
    return cond_c, cond_d, over_c, over_d


def perturb_merge(doc):
    """Merge two distinct resolved gold clusters: all mentions of cluster B move to cluster A."""
    out = copy.deepcopy(doc)
    cids = sorted({m["entity_cluster_id"] for m in out["mentions"] if m["identity_status"] == "resolved" and m["entity_cluster_id"]})
    if len(cids) < 2:
        return None
    a, b = cids[0], cids[1]
    for m in out["mentions"]:
        if m["entity_cluster_id"] == b:
            m["entity_cluster_id"] = a
    return out


def perturb_split(doc):
    """Split a multi-mention gold cluster: move its last mention to a fresh cluster."""
    out = copy.deepcopy(doc)
    counts = {}
    for m in out["mentions"]:
        if m["identity_status"] == "resolved" and m["entity_cluster_id"]:
            counts[m["entity_cluster_id"]] = counts.get(m["entity_cluster_id"], 0) + 1
    multi = sorted(c for c, n in counts.items() if n >= 2)
    if not multi:
        return None
    target = multi[0]
    members = [m for m in out["mentions"] if m["entity_cluster_id"] == target]
    members[-1]["entity_cluster_id"] = "CTRL_SPLIT_NEW"
    return out


def perturb_extra(doc, text):
    """Add one unmatched extra mention on a non-gold span (first word not overlapping any gold mention)."""
    out = copy.deepcopy(doc)
    covered = [(m["span"]["start_byte"], m["span"]["end_byte"]) for m in out["mentions"]]
    b = text.encode("utf-8")
    import re
    for mt in re.finditer(rb"[A-Za-z]{4,}", b):
        s, e = mt.start(), mt.end()
        if any(not (e <= cs or s >= ce) for cs, ce in covered):
            continue
        out["mentions"].append({"entity_cluster_id": "CTRL_EXTRA", "entity_type": "object", "identity_status": "resolved",
                                "mention_id": "m_ctrl_extra", "mention_kind": "nominal",
                                "span": {"start_byte": s, "end_byte": e, "text": b[s:e].decode("utf-8")}})
        return out
    return None


def _collect_cluster_ids(o, acc):
    """Every identifier under a key containing 'cluster_id' (mentions, clusters, participants, attribution, unresolved)."""
    if isinstance(o, dict):
        for k, v in o.items():
            if "cluster_id" in k:
                if isinstance(v, str):
                    acc.add(v)
                elif isinstance(v, list):
                    acc.update(x for x in v if isinstance(x, str))
            else:
                _collect_cluster_ids(v, acc)
    elif isinstance(o, list):
        for v in o:
            _collect_cluster_ids(v, acc)
    return acc


def _apply_map(o, mp):
    if isinstance(o, dict):
        new = {}
        for k, v in o.items():
            if "cluster_id" in k:
                if isinstance(v, str):
                    new[k] = mp.get(v, v)
                elif isinstance(v, list):
                    new[k] = [mp.get(x, x) if isinstance(x, str) else x for x in v]
                else:
                    new[k] = v
            else:
                new[k] = _apply_map(v, mp)
        return new
    if isinstance(o, list):
        return [_apply_map(v, mp) for v in o]
    return o


def cluster_names_renamed(doc, rng):
    """Rename every cluster identifier consistently across the whole document; partitions are unchanged."""
    ids = sorted(_collect_cluster_ids(doc, set()))
    labels = [f"Z{i:03d}" for i in range(len(ids))]
    rng.shuffle(labels)
    return _apply_map(doc, dict(zip(ids, labels)))


def aggregate_metrics(scored):
    return S.aggregate([{"family": f, "metrics": m} for f, m in scored])


def key_values(o):
    return {
        "complete_document_exact": o["complete_document_exact"],
        "false_merge_count": o["false_merge_count"],
        "coref_pairwise_precision": o["coreference_pairwise"]["precision"],
        "coref_pairwise_recall": o["coreference_pairwise"]["recall"],
        "boundary_precision": o["boundary_only"]["precision"],
        "boundary_recall": o["boundary_only"]["recall"],
        "singleton_correct": o["singleton_mentions"]["correct_singletons"],
        "singleton_gold": o["singleton_mentions"]["gold_singletons"],
        "complete_record_f1": o["complete_record"]["f1"],
    }


def run_control(name, targets, inputs, transform, rng=None):
    scored = []
    applicable = 0
    for x, y in zip(inputs, targets):
        pred = transform(y, x["text"], rng) if rng is not None else transform(y, x["text"])
        if pred is None:
            continue
        applicable += 1
        scored.append((x["family_id"] if "family_id" in x else "", S.metric_doc(x["text"], y, pred)))
    return applicable, aggregate_metrics(scored)


def gold_as_pred(y, text):
    return copy.deepcopy(y)


def main():
    targets = rows(DATA / "targets.jsonl")
    inputs = rows(DATA / "input.jsonl")
    v03 = json.loads(RECEIPT_V03.read_text(encoding="utf-8"))
    locks = v03["primary_locks"]
    out = {"schema": "ff-kestrel-00n.r13-phase0-scorer-v04-singleton-and-controls.v1",
           "scorer": {"path": "phase0-capability-anatomy/score_r13_v04_phase0.py", "sha256": sha(HERE / "score_r13_v04_phase0.py")},
           "definitions": {"conditional_singleton": "correct / gold singletons whose span is matched and resolved in both gold and prediction",
                           "overall_singleton_recovery": "correct / ALL gold singletons (unmatched counted as misses)"},
           "development_only": True, "qual_access": False, "protected_access": False}

    # (a)+(b) for every primary prediction lock
    lane_results = {}
    for lk in locks:
        lane, seed = lk["lane"], lk["seed"]
        pp = PILOT / "predictions" / lane / f"seed-{seed}" / "dev-predictions.jsonl"
        if sha(pp) != lk["prediction_sha256"]:
            raise SystemExit(f"hash mismatch {lane}/{seed}")
        preds = rows(pp)
        cc = cd = oc = od = 0
        for x, y, pr in zip(inputs, targets, preds):
            a, b, c, d = singleton_counts(y, pr["prediction"])
            cc += a; cd += b; oc += c; od += d
        lane_results[f"{lane}/{seed}"] = {
            "conditional_correct": cc, "conditional_denominator": cd,
            "conditional_singleton_correctness": (cc / cd) if cd else None,
            "overall_recovered": oc, "overall_denominator_all_gold_singletons": od,
            "overall_singleton_recovery": (oc / od) if od else None}
    out["singleton_by_lock"] = lane_results

    # (c) negative controls on DEV gold (scorer behaviour only; no model involved)
    rng = random.Random(20261130)
    controls = {}
    base_n, base = run_control("oracle", targets, inputs, lambda y, t: gold_as_pred(y, t))
    controls["oracle_gold_as_prediction"] = {"applicable_documents": base_n, "metrics": key_values(base)}

    rng2 = random.Random(20261130)
    n, m = run_control("rename", targets, inputs, lambda y, t, r: cluster_names_renamed(y, r), rng=rng2)
    controls["identity_only_rename_must_not_change"] = {"applicable_documents": n, "metrics": key_values(m),
                                                        "expected": "identical to oracle", "identical_to_oracle": key_values(m) == key_values(base)}

    n, m = run_control("merge", targets, inputs, lambda y, t: perturb_merge(y))
    controls["incorrect_merge_expected_false_merges_up_partition_down"] = {"applicable_documents": n, "metrics": key_values(m),
        "expected_direction": {"false_merge_count": "up", "complete_document_exact": "down", "coref_pairwise_precision": "down"},
        "direction_as_expected": key_values(m)["false_merge_count"] > 0 and key_values(m)["complete_document_exact"] < base["complete_document_exact"]}

    n, m = run_control("split", targets, inputs, lambda y, t: perturb_split(y))
    controls["incorrect_split_expected_coref_recall_down_no_false_merges"] = {"applicable_documents": n, "metrics": key_values(m),
        "expected_direction": {"coref_pairwise_recall": "down", "false_merge_count": "unchanged 0", "complete_document_exact": "down"},
        "direction_as_expected": key_values(m)["coref_pairwise_recall"] < base["coreference_pairwise"]["recall"] and key_values(m)["false_merge_count"] == 0}

    n, m = run_control("extra", targets, inputs, lambda y, t: perturb_extra(y, t))
    controls["unmatched_extra_mention_expected_boundary_precision_down"] = {"applicable_documents": n, "metrics": key_values(m),
        "expected_direction": {"boundary_precision": "down", "boundary_recall": "unchanged", "complete_document_exact": "down"},
        "direction_as_expected": key_values(m)["boundary_precision"] < base["boundary_only"]["precision"] and abs(key_values(m)["boundary_recall"] - base["boundary_only"]["recall"]) < 1e-12}

    out["negative_controls"] = controls
    out["all_controls_as_expected"] = all(
        [controls["identity_only_rename_must_not_change"]["identical_to_oracle"],
         controls["incorrect_merge_expected_false_merges_up_partition_down"]["direction_as_expected"],
         controls["incorrect_split_expected_coref_recall_down_no_false_merges"]["direction_as_expected"],
         controls["unmatched_extra_mention_expected_boundary_precision_down"]["direction_as_expected"]])

    dst = HERE / "receipts" / "SCORER_V04_SINGLETON_AND_NEGATIVE_CONTROLS_PHASE0_R13_V01.json"
    if dst.exists():
        raise SystemExit("refusing to overwrite")
    dst.write_text(json.dumps(out, indent=1, sort_keys=True), encoding="utf-8")
    print("wrote", dst)
    print("all_controls_as_expected:", out["all_controls_as_expected"])


if __name__ == "__main__":
    main()
