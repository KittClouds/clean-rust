"""Phase 0, step 2: capability-anatomy analysis of the committed K2 seed-101 subset diagnostic.

Reads only committed files (predictions, probabilities, descriptors, lock) plus DEV targets for scoring.
Every committed file is hash-checked against the lock before analysis. Writes one new receipt.

Stages for each gold semantic record whose participants are all resolved:
  S1 identity/mention survival : every gold participant entity maps to a node of the decoder's node set
  S2 predicate survival        : tuple-predicate probability >= 0.5 for the gold (node set, predicate)
  S3 slot-count survival       : record-count head >= number of gold records with the same anchor
  S4 cap survival             : emitted (post-cap) records >= gold multiplicity
  S5 field discrimination     : matched predicted record agrees on directionality, polarity, modality,
                                temporal state/scope, record kind, attribution and every participant role
  S6 evidence                 : evidence agrees with a gold alternative (scorer's raw/normalised rule)
  S7 assembly                 : exact record under the scorer's full-record signature
"""
import collections, hashlib, importlib.util, json, math, sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
DIAG = HERE / "diagnostics" / "K2_PRETRAINED_seed101_subset16"
RECEIPTS = HERE / "receipts"
sys.path.insert(0, str(PILOT))
from pilot_tasks import PREDICATES  # noqa: E402

spec = importlib.util.spec_from_file_location("scorer_v04", HERE / "score_r13_v04_phase0.py")
S = importlib.util.module_from_spec(spec)
spec.loader.exec_module(S)


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def jl(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def ece(probs, labels, bins=10):
    probs = np.asarray(probs, float); labels = np.asarray(labels, float)
    if len(probs) == 0:
        return None
    edges = np.linspace(0, 1, bins + 1)
    total = 0.0
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (probs >= lo) & ((probs < hi) if hi < 1 else (probs <= hi))
        if m.any():
            total += m.sum() / len(probs) * abs(probs[m].mean() - labels[m].mean())
    return float(total)


def auc(probs, labels):
    probs = np.asarray(probs, float); labels = np.asarray(labels, bool)
    pos, neg = labels.sum(), (~labels).sum()
    if pos == 0 or neg == 0:
        return None
    try:
        from scipy.stats import rankdata
        ranks = rankdata(probs)
    except Exception:
        order = np.argsort(probs, kind="mergesort")
        ranks = np.empty(len(probs)); ranks[order] = np.arange(1, len(probs) + 1)
    return float((ranks[labels].sum() - pos * (pos + 1) / 2) / (pos * neg))


def rate(n, d):
    return None if not d else n / d


def analyse_mode(mode, lock, targets, inputs):
    mdir = DIAG / mode
    preds = jl(mdir / "predictions.jsonl")
    desc = json.loads((mdir / "descriptors.json").read_text(encoding="utf-8"))
    probs_npz = np.load(mdir / "tuple_probabilities.npz")
    assert len(preds) == len(desc) == 64

    funnel = collections.Counter()
    fam_funnel = collections.defaultdict(collections.Counter)
    field_ok = collections.Counter()
    cal_p, cal_l = [], []
    rec_conf, rec_exact = [], []
    count_rows = []
    per_doc_metrics = []
    unresolved_part_records = 0
    arity_over4 = 0
    emitted_total = 0
    emitted_exact = 0
    mapped_sizes = []
    field_ok_exact = collections.Counter()  # matched records whose every participant identity block is exact
    entity_fail_reason = collections.Counter()
    singles_total = singles_exact = 0
    cap_activated = 0
    cap_dropped_total = 0

    for row, dmeta in zip(preds, desc):
        d = dmeta["document_index"]
        gold = targets[d]
        pred = row["prediction"]
        text = inputs[d]["text"]
        fam = dmeta["family"]
        order = dmeta["node_order"]
        ordi = {n: i for i, n in enumerate(order)}
        nodes = {n["node_id"]: n for n in dmeta["nodes"]}
        probs = probs_npz[f"doc_{d}"]
        tk = {tuple(k): i for i, k in enumerate(dmeta["tuple_keys"])}
        count_map = {(tuple(k), pid): c for k, pid, c in dmeta["count_by"]}
        emitted = [(tuple(k), pid, slot, score) for k, pid, slot, score in dmeta["emitted"]]
        per_doc_metrics.append({"family": fam, "metrics": S.metric_doc(text, gold, pred)})

        # ----- node mapping: gold entity -> decoder node -----
        mapping = {}
        if mode == "gold_upstream":
            for c in gold["entity_clusters"]:
                if "c:" + c["entity_cluster_id"] in nodes:
                    mapping[c["entity_cluster_id"]] = "c:" + c["entity_cluster_id"]
        else:
            members = collections.defaultdict(set)
            for m in gold["mentions"]:
                if m["identity_status"] == "resolved":
                    members[m["entity_cluster_id"]].add((m["span"]["start_byte"], m["span"]["end_byte"]))
            for e, mem in members.items():
                best = None
                for nid, n in nodes.items():
                    if n["kind"] != "cluster":
                        continue
                    ov = len(mem & {tuple(x) for x in n["members"]})
                    if ov > 0 and (best is None or ov > best[0] or (ov == best[0] and nid < best[1])):
                        best = (ov, nid)
                if best:
                    mapping[e] = best[1]

        cap_activated += int(bool(row["diagnostics"].get("candidate_entity_cap_activated", False)))
        cap_dropped_total += int(row["diagnostics"].get("candidate_record_cap_dropped", 0))

        # gold member spans per resolved entity
        gold_members = collections.defaultdict(set)
        gold_mention_by_span = {}
        for m in gold["mentions"]:
            if m["identity_status"] == "resolved":
                gold_members[m["entity_cluster_id"]].add((m["span"]["start_byte"], m["span"]["end_byte"]))
            gold_mention_by_span[(m["span"]["start_byte"], m["span"]["end_byte"])] = m
        pred_span_info = {}
        for m in pred["mentions"]:
            pred_span_info[(m["span"]["start_byte"], m["span"]["end_byte"])] = m

        # honest singleton denominator: every resolved gold entity with exactly one mention
        for e, mem in gold_members.items():
            if len(mem) == 1:
                singles_total += 1
                if e in mapping:
                    node = nodes[mapping[e]]
                    if {tuple(x) for x in node["members"]} == mem:
                        singles_exact += 1

        # identity-exact test per gold entity: node members equal gold members (span sets)
        exact_block = {}
        for e in mapping:
            node = nodes[mapping[e]]
            exact_block[e] = {tuple(x) for x in node["members"]} == gold_members[e]

        # native mode: why did a gold entity fail to map?
        if mode == "native":
            for e, mem in gold_members.items():
                if e in mapping:
                    continue
                present = [s for s in mem if s in pred_span_info]
                if not present:
                    entity_fail_reason["mention_missing_all_spans" if len(mem) > 0 else "none"] += 1
                elif len(present) < len(mem):
                    entity_fail_reason["mention_missing_some_spans"] += 1
                elif any(pred_span_info[s]["identity_status"] == "unresolved" for s in present):
                    entity_fail_reason["all_spans_present_but_marked_unresolved"] += 1
                else:
                    entity_fail_reason["all_spans_present_resolved_but_no_overlapping_node"] += 1

        # ----- gold anchors -----
        groups = collections.defaultdict(list)  # anchor -> gold records
        gold_pairs = []
        for g in gold["semantic_records"]:
            if any(p["resolution_status"] != "resolved" for p in g["participants"]):
                unresolved_part_records += 1
                continue
            ents = [p["entity_cluster_id"] for p in g["participants"]]
            pid = PREDICATES.index(g["predicate"])
            if len(set(ents)) > 4:
                arity_over4 += 1
            if any(e not in mapping for e in ents):
                funnel["gold_record_total"] += 1
                funnel["S1_fail_identity_or_mention"] += 1
                fam_funnel[fam]["gold_record_total"] += 1
                fam_funnel[fam]["S1_fail_identity_or_mention"] += 1
                continue
            nodes_for = tuple(sorted({mapping[e] for e in ents}, key=lambda n: ordi.get(n, 1e9)))
            groups[(nodes_for, pid)].append(g)
            mapped_sizes.append(len(nodes_for))
        # every gold record whose anchor is mapped
        pred_by_anchor = collections.defaultdict(list)
        for r_idx, (k, pid, slot, score) in enumerate(emitted):
            pred_by_anchor[(k, pid)].append(r_idx)
        positives = set()
        for (nodes_for, pid), golds in groups.items():
            positives.add((nodes_for, pid))
            m = len(golds)
            fam_funnel[fam]["gold_record_total"] += m
            funnel["gold_record_total"] += m
            i_t = tk.get(nodes_for)
            if i_t is None:
                funnel["S2_fail_tuple_not_enumerated"] += m
                fam_funnel[fam]["S2_fail_tuple_not_enumerated"] += m
                continue
            p_pred = float(probs[i_t, pid])
            if p_pred < 0.5:
                funnel["S2_fail_predicate_below_0.5"] += m
                fam_funnel[fam]["S2_fail_predicate_below_0.5"] += m
                continue
            count_pred = count_map.get((nodes_for, pid), 0)
            count_rows.append((count_pred, m))
            if count_pred < m:
                funnel["S3_fail_slot_count"] += m
                fam_funnel[fam]["S3_fail_slot_count"] += m
                continue
            pr_idx = pred_by_anchor.get((nodes_for, pid), [])
            if len(pr_idx) < m:
                funnel["S4_fail_cap_or_emission"] += m
                fam_funnel[fam]["S4_fail_cap_or_emission"] += m
                continue
            # greedy one-to-one matching by scorer's record-pair cost
            avail = list(pr_idx)
            for g in golds:
                best = None
                for ri in avail:
                    p = pred["semantic_records"][ri]
                    c = S._record_pair_cost(gold, g, pred, p)
                    if best is None or c < best[0]:
                        best = (c, ri)
                avail.remove(best[1])
                p = pred["semantic_records"][best[1]]
                fields = {
                    "directionality": g["directionality"] == p["directionality"],
                    "polarity": g["polarity"] == p["polarity"],
                    "modality": g["modality"] == p["modality"],
                    "temporal_state": g["temporal_state"] == p["temporal_state"],
                    "temporal_scope": g["temporal_scope"] == p["temporal_scope"],
                    "record_kind": g["record_kind"] == p["record_kind"],
                    "attribution": S.attribution_sig(gold, g) == S.attribution_sig(pred, p),
                    "participant_roles": S._role_map(gold, g) == S._role_map(pred, p),
                }
                for k_, v_ in fields.items():
                    field_ok[(k_, bool(v_))] += 1
                record_identity_exact = all(exact_block.get(e, False) for e in ents)
                if record_identity_exact:
                    for k_, v_ in fields.items():
                        field_ok_exact[(k_, bool(v_))] += 1
                all_fields = all(fields.values())
                ev = S._evidence_variant_set(p["evidence_alternatives"][0])
                evn = S._evidence_variant_set(p["evidence_alternatives"][0], True)
                raw_alts, norm_alts = S.evidence_alts(g), S.evidence_alts(g, True)
                ev_ok = (ev in raw_alts) or (evn in raw_alts) or (ev in norm_alts) or (evn in norm_alts)
                ps = S.full_record_sig(pred, p, ev)
                psn = S.full_record_sig(pred, p, evn)
                exact = any(S.full_record_sig(gold, g, alt) in (ps, psn) for alt in S.evidence_alts(g, True))
                field_ok[("evidence_ok", bool(ev_ok))] += 1
                if not all_fields:
                    funnel["S5_fail_field_or_role"] += 1
                    fam_funnel[fam]["S5_fail_field_or_role"] += 1
                elif not ev_ok:
                    funnel["S6_fail_evidence"] += 1
                    fam_funnel[fam]["S6_fail_evidence"] += 1
                elif not exact:
                    funnel["S7_fail_assembly_signature"] += 1
                    fam_funnel[fam]["S7_fail_assembly_signature"] += 1
                else:
                    funnel["S7_exact_record"] += 1
                    fam_funnel[fam]["S7_exact_record"] += 1

        # calibration over all tuple-predicate pairs (labels from gold anchors; never used for inference)
        inv = {(tuple(k), pid): None for k in dmeta["tuple_keys"] for pid in range(len(PREDICATES))}
        for i, k in enumerate(dmeta["tuple_keys"]):
            for pid in range(len(PREDICATES)):
                cal_p.append(float(probs[i, pid]))
                cal_l.append(((tuple(k)), pid) in positives)
        # record-level calibration: each emitted record vs exact match to a gold record with same anchor
        gold_exact_sigs = collections.defaultdict(set)
        for g in gold["semantic_records"]:
            if any(p["resolution_status"] != "resolved" for p in g["participants"]):
                continue
        for r_idx, (k, pid, slot, score) in enumerate(emitted):
            emitted_total += 1
            p = pred["semantic_records"][r_idx]
            ev = S._evidence_variant_set(p["evidence_alternatives"][0])
            evn = S._evidence_variant_set(p["evidence_alternatives"][0], True)
            ps, psn = S.full_record_sig(pred, p, ev), S.full_record_sig(pred, p, evn)
            hit = False
            for g in gold["semantic_records"]:
                if any(p2["resolution_status"] != "resolved" for p2 in g["participants"]):
                    continue
                if (tuple(sorted({mapping.get(x["entity_cluster_id"], "?") for x in g["participants"]}, key=lambda n: ordi.get(n, 1e9))), PREDICATES.index(g["predicate"])) != (k, pid):
                    continue
                if any(S.full_record_sig(gold, g, alt) in (ps, psn) for alt in S.evidence_alts(g, True)):
                    hit = True
                    break
            emitted_exact += int(hit)
            rec_conf.append(float(score)); rec_exact.append(hit)

        mapped_fraction = None

    # ----- aggregate -----
    total = funnel["gold_record_total"]
    stages = ["S1_fail_identity_or_mention", "S2_fail_tuple_not_enumerated", "S2_fail_predicate_below_0.5", "S3_fail_slot_count",
              "S4_fail_cap_or_emission", "S5_fail_field_or_role", "S6_fail_evidence", "S7_fail_assembly_signature", "S7_exact_record"]
    stage_table = {s: funnel[s] for s in stages}
    survivors = {"after_S1": total - funnel["S1_fail_identity_or_mention"]}
    survivors["after_S2"] = survivors["after_S1"] - funnel["S2_fail_tuple_not_enumerated"] - funnel["S2_fail_predicate_below_0.5"]
    survivors["after_S3"] = survivors["after_S2"] - funnel["S3_fail_slot_count"]
    survivors["after_S4"] = survivors["after_S3"] - funnel["S4_fail_cap_or_emission"]
    survivors["after_S5"] = survivors["after_S4"] - funnel["S5_fail_field_or_role"]
    survivors["after_S6"] = survivors["after_S5"] - funnel["S6_fail_evidence"]
    survivors["exact"] = funnel["S7_exact_record"]
    overall = S.aggregate(per_doc_metrics)
    fam_table = {}
    for f, c in sorted(fam_funnel.items()):
        fam_table[f] = {k: c[k] for k in ["gold_record_total"] + stages}
    cal_summary = {
        "pairs": len(cal_p), "positive_pairs": int(sum(cal_l)),
        "brier": float(np.mean((np.asarray(cal_p) - np.asarray(cal_l, float)) ** 2)),
        "ece_10_bins": ece(cal_p, cal_l), "auc": auc(cal_p, cal_l),
        "mean_prob_positive": float(np.mean(np.asarray(cal_p)[np.asarray(cal_l, bool)])) if any(cal_l) else None,
        "mean_prob_negative": float(np.mean(np.asarray(cal_p)[~np.asarray(cal_l, bool)])) if not all(cal_l) else None,
    }
    rec_cal = {"emitted_records": emitted_total, "exact_emitted": emitted_exact,
               "ece_10_bins": ece(rec_conf, rec_exact), "auc": auc(rec_conf, rec_exact)}
    count_acc = collections.Counter()
    for cp, m in count_rows:
        count_acc["correct" if cp == m else ("over" if cp > m else "under")] += 1
    field_table = {}
    field_table_exact = {}
    for k in ["directionality", "polarity", "modality", "temporal_state", "temporal_scope", "record_kind", "attribution", "participant_roles", "evidence_ok"]:
        ok, bad = field_ok[(k, True)], field_ok[(k, False)]
        field_table[k] = {"correct": ok, "denominator": ok + bad, "accuracy": rate(ok, ok + bad)}
        ok2, bad2 = field_ok_exact[(k, True)], field_ok_exact[(k, False)]
        field_table_exact[k] = {"correct": ok2, "denominator": ok2 + bad2, "accuracy": rate(ok2, ok2 + bad2)}
    return {
        "mode": mode, "documents": len(preds), "gold_records_resolved_anchor_total": total,
        "gold_records_with_unresolved_participant_excluded": unresolved_part_records,
        "gold_records_with_more_than_4_entities": arity_over4,
        "mean_mapped_anchor_arity": float(np.mean(mapped_sizes)) if mapped_sizes else None,
        "stage_failure_and_exact_counts": stage_table,
        "survivors_after_each_stage": survivors,
        "conditional_survival": {"S1_identity_mention": rate(survivors["after_S1"], total),
                                 "S2_predicate": rate(survivors["after_S2"], survivors["after_S1"]),
                                 "S3_slot_count": rate(survivors["after_S3"], survivors["after_S2"]),
                                 "S4_cap_emission": rate(survivors["after_S4"], survivors["after_S3"]),
                                 "S5_field_and_roles_given_emitted": rate(survivors["after_S5"], survivors["after_S4"]),
                                 "S6_evidence_given_fields": rate(survivors["after_S6"], survivors["after_S5"]),
                                 "S7_assembly_given_evidence": rate(survivors["exact"], survivors["after_S6"])},
        "field_discrimination_on_matched_predicted_records": field_table,
        "field_discrimination_restricted_to_identity_exact_records": field_table_exact,
        "native_entity_identity_failure_reasons": dict(entity_fail_reason),
        "gold_singletons_all_resolved_entities": {"total": singles_total, "exactly_recovered_as_singleton_block": singles_exact,
                                                  "recall": rate(singles_exact, singles_total)},
        "candidate_caps": {"documents_with_entity_cap_activated": cap_activated, "record_candidates_dropped_by_cap_total": cap_dropped_total},
        "count_head_vs_gold_multiplicity_on_predicate_positive_anchors": dict(count_acc),
        "tuple_predicate_calibration": cal_summary,
        "emitted_record_calibration_by_predicate_probability": rec_cal,
        "family_funnel": fam_table,
        "end_to_end_scorer_v04_on_this_subset": {
            "complete_document_exact": overall["complete_document_exact"],
            "boundary_f1": overall["boundary_only"]["f1"], "span_f1": overall["mention_span_type"]["f1"],
            "coref_pairwise_f1": overall["coreference_pairwise"]["f1"], "event_f1": overall["event_detection"]["f1"],
            "relation_directed_f1": overall["relation_directed"]["f1"], "complete_record_f1": overall["complete_record"]["f1"],
            "singleton_correct": overall["singleton_mentions"]["correct_singletons"],
            "singleton_gold_matched_denominator": overall["singleton_mentions"]["gold_singletons"],
            "false_merges": overall["false_merge_count"], "unsupported_predicted_records": overall["evidence_set"]["unsupported_predicted_records"],
        },
    }


def main():
    lock = json.loads((DIAG / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    for mode in ("native", "gold_upstream"):
        if sha(DIAG / mode / "predictions.jsonl") != lock[f"{mode}_predictions_sha256"]:
            raise SystemExit(f"{mode} predictions hash mismatch")
        if sha(DIAG / mode / "tuple_probabilities.npz") != lock[f"{mode}_tuple_probabilities_sha256"]:
            raise SystemExit(f"{mode} probability hash mismatch")
        if sha(DIAG / mode / "descriptors.json") != lock[f"{mode}_descriptors_sha256"]:
            raise SystemExit(f"{mode} descriptor hash mismatch")
    targets = jl(DATA / "targets.jsonl")
    inputs = jl(DATA / "input.jsonl")
    res = {"schema": "ff-kestrel-00n.r13-phase0-k2-seed101-anatomy.v1",
           "lock_sha256": sha(DIAG / "PHASE0_DIAGNOSTIC_LOCK.json"),
           "scorer": {"path": "phase0-capability-anatomy/score_r13_v04_phase0.py", "sha256": sha(HERE / "score_r13_v04_phase0.py")},
           "development_only": True, "qual_access": False, "protected_access": False,
           "predictions_committed_before_this_analysis": True,
           "modes": {}}
    for mode in ("native", "gold_upstream"):
        res["modes"][mode] = analyse_mode(mode, lock, targets, inputs)
    out = RECEIPTS / "K2_SEED101_CAPABILITY_ANATOMY_PHASE0_R13_V01.json"
    if out.exists():
        raise SystemExit("refusing to overwrite")
    out.write_text(json.dumps(res, indent=1, sort_keys=True), encoding="utf-8")
    print("wrote", out)


if __name__ == "__main__":
    main()
