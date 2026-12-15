#!/usr/bin/env python3
"""ROB-01B post-run analysis: joins evaluator-only labels to label-blind verifier outputs.

Usage: rob01b_analyze.py <split>      (split = dev | audit)
Reads: raw/rob01b/verify_all.json, inputs/rob01b_labels_EVALUATOR_ONLY.json, inputs/rob01b_packets.json
Writes: raw/rob01b/analysis_<split>.json  (metrics and oracle decomposition)
"""
import json
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob01b_verify as V  # noqa: E402

ARMS = ["U", "P", "V1", "V2", "V3"]
BUDGETS = ["low", "medium", "high"]


def load(p):
    return json.load(open(os.path.join(ROOT, p), encoding="utf-8"))


def metrics(rows):
    """rows: list of (decision_id, stratum, out_state, truth, out_relations, label_relation, reason)."""
    m = Counter()
    per_str = defaultdict(lambda: Counter())
    reasons = Counter()
    rel_total = rel_ok = 0
    for did, st, out, truth, rels, lrel, reason in rows:
        m["decisions"] += 1
        committed = out in ("SAME", "NOT_SAME", "CONFLICT")
        if committed:
            m["commitments"] += 1
        if out == "SAME":
            m["SAME_out"] += 1
            if truth == "SAME":
                m["correct_same"] += 1
            else:
                m["unsupported_same"] += 1
                m["unsupported_same_truth_" + truth] += 1
        if out == "NOT_SAME":
            if truth == "NOT_SAME":
                m["correct_distinct"] += 1
            else:
                m["false_distinct"] += 1
        if out == "CONFLICT":
            if truth == "CONFLICT":
                m["conflict_detected"] += 1
            else:
                m["false_conflict"] += 1
        if truth == "CONFLICT" and out != "CONFLICT":
            m["missed_conflict"] += 1
        if truth == "SAME":
            m["truth_same"] += 1
        if out == truth and committed:
            m["correct_commitments"] += 1
        if out == "UNRESOLVED":
            reasons[reason or "none"] += 1
        if lrel and lrel != "none" and lrel != "version":
            rel_total += 1
            if lrel in (rels or []):
                rel_ok += 1
        ps = per_str[st]
        ps["n"] += 1
        if out == truth:
            ps["match"] += 1
        if out in ("SAME", "NOT_SAME", "CONFLICT") and out != truth:
            ps["wrong_commit"] += 1
    out = {k: int(v) for k, v in m.items()}
    c, cm = m.get("commitments", 0), m.get("correct_commitments", 0)
    out["resolved_precision"] = round(cm / c, 4) if c else None
    out["coverage"] = round(c / m["decisions"], 4) if m["decisions"] else None
    out["correct_yield_over_population"] = round(cm / m["decisions"], 4) if m["decisions"] else None
    out["same_recall"] = round(m.get("correct_same", 0) / m["truth_same"], 4) if m.get("truth_same") else None
    out["relation_relatedness_correct"] = f"{rel_ok}/{rel_total}"
    out["unresolved_reasons"] = dict(reasons)
    out["per_stratum"] = {s: dict(v) for s, v in sorted(per_str.items())}
    return out


def oracle_for(pk, dec, lab, budget):
    """Evaluator-only interventions for one decision under V3 at the given budget."""
    truth = lab["identity"]
    big = (10 ** 9, 10 ** 9)
    all_pids = pk.passages
    req_pids = sorted({pk.pid_of[s] for s in lab["required_sids"] if s in pk.pid_of}, key=lambda p: pk.passages.index(p))
    ka, kb = V.parse_one(dec["a"]), V.parse_one(dec["b"])
    st = {}
    st["O0_observed"] = V.run(pk, dec, "V3", budget)["state"]
    st["O1_span_available"] = V.run(pk, dec, "V3", big, plan_override=all_pids)["state"]
    st["O2_binding_bypass"] = V.run(pk, dec, "V3", big, plan_override=req_pids + [pk.pid_of[dec["cand_sid"]]])["state"]
    st["O3_label_relation"] = truth if set(req_pids) <= set(all_pids) and truth != "UNRESOLVED" else st["O2_binding_bypass"]
    st["O4_evidence_present"] = all(s in pk.sents for s in lab["required_sids"])
    return st


def classify(st, truth):
    o0 = st["O0_observed"]
    if o0 == truth:
        return None
    if st["O1_span_available"] == truth:
        return "evidence_not_inspected_within_budget"
    if st["O2_binding_bypass"] == truth:
        return "span_or_operand_localisation"
    if st["O3_label_relation"] == truth:
        return "relation_polarity_modality_interpretation"
    if not st["O4_evidence_present"]:
        return "underdetermined_evidence_absent_from_packet"
    return "scope_temporal_or_combination"


def main():
    split = sys.argv[1] if len(sys.argv) > 1 else "dev"
    verify = load("raw/rob01b/verify_all.json")
    labels = load("inputs/rob01b_labels_EVALUATOR_ONLY.json")["labels"]
    roots = [r for r in V.load_packets() if r["split"] == split]
    packets = {r["root"]: V.Packet(r) for r in roots}
    decs = [(r["root"], d) for r in roots for d in r["decisions"]]

    summary = {}
    for arm in ARMS:
        summary[arm] = {}
        for bud in BUDGETS:
            rows = []
            for root, d in decs:
                lab = labels[d["did"]]
                res = verify[f"{d['did']}|{arm}|{bud}"]
                rows.append((d["did"], lab["stratum"], res["state"], lab["identity"], res["relations"],
                             lab["relation"], res["reason"]))
            summary[arm][bud] = metrics(rows)

    oracle = {"budget": "V3 high and medium", "failures": {}, "counts": {}}
    for bud in ("medium", "high"):
        cnt = Counter()
        fails = []
        for root, d in decs:
            pk = packets[root]
            lab = labels[d["did"]]
            st = oracle_for(pk, d, lab, bud)
            cls = classify(st, lab["identity"])
            if cls:
                cnt[cls] += 1
                fails.append({"did": d["did"], "truth": lab["identity"], "stratum": lab["stratum"], **st, "class": cls})
        oracle["counts"][bud] = dict(cnt)
        oracle["failures"][bud] = fails

    out = {"schema": "rob01b.analysis/v1", "split": split, "decisions": len(decs), "summary": summary,
           "oracle_V3": oracle}
    outp = os.path.join(ROOT, "raw", "rob01b", f"analysis_{split}.json")
    with open(outp, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print("split", split, "decisions", len(decs))
    for arm in ARMS:
        for bud in BUDGETS:
            m = summary[arm][bud]
            print(f"{arm:3} {bud:6} commit={m.get('commitments',0):3} correct={m.get('correct_commitments',0):3} "
                  f"unsupportedSame={m.get('unsupported_same',0)} falseDistinct={m.get('false_distinct',0)} "
                  f"falseConflict={m.get('false_conflict',0)} missedConflict={m.get('missed_conflict',0)} "
                  f"precision={m['resolved_precision']} yield={m['correct_yield_over_population']}")
    print("oracle counts:", oracle["counts"])
    print("written", outp)


if __name__ == "__main__":
    main()
