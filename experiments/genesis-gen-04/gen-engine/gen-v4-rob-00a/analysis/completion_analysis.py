#!/usr/bin/env python3
"""ROB-00A completion analyses: source-backed title context (H3), sufficiency (H4), 36 S01 failures.

Writes raw/completion_analysis.json. Evaluator-only oracle labels (inputs/p2b_oracle_evaluator_only.json) are
read here and nowhere else; no census key uses them.
"""
import json
import os
import re
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import completion_census as cc  # noqa: E402
from quotient_census import key_of, loo_accuracy, first_failing_boundary  # noqa: E402

STOP = {"the", "and", "for", "that", "with", "does", "did", "what", "which", "who", "how", "this", "from",
        "are", "was", "were", "has", "have", "into", "onto", "its", "their", "about", "when", "where"}


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def toks(s):
    return {t for t in re.findall(r"[a-z0-9]+", s.lower()) if len(t) >= 3 and t not in STOP}


def metrics(items, keyf):
    classes = defaultdict(list)
    for it in items:
        classes[keyf(it)].append(it)
    n = len(items)
    conf = sum(len(v) for v in classes.values() if len({m["grade"] for m in v}) > 1)
    base = Counter(m["grade"] for m in items)
    maj = min(g for g, c in base.items() if c == max(base.values()))
    loo = loo_accuracy(classes, n, maj)
    return {"classes": len(classes), "conflicting_item_mass": round(conf / n, 4),
            "classification_ceiling_grade": round(sum(max(Counter(m["grade"] for m in v).values()) for v in classes.values()) / n, 4),
            "loo_class_accuracy": round(loo, 4), "majority_baseline": round(base[maj] / n, 4),
            "loo_gain": round(loo - base[maj] / n, 4)}


def s01_items():
    its = cc.items_for("raw/s01_census_rows_v2.json", "inputs/s01_judgments.json", "inputs/s01_doc_order.json")
    worlds = load("inputs/s01_worlds.json")
    queries = {q["qid"]: q["text"] for w in worlds["worlds"] for q in w["queries"]}
    titles = {}
    for w in worlds["worlds"]:
        for pid, p in enumerate(w["passages"]):
            titles[(w["world_id"], pid)] = (p.get("title", ""), p.get("source_type"))
    for it in its:
        t, _ = titles[(it["world"], it["pid"])]
        it["title"] = t
        it["title_overlap"] = len(toks(queries[it["qid"]]) & toks(t))
        it["query_text"] = queries[it["qid"]]
    return its


def title_section(its):
    out = {}
    out["V2A"] = metrics(its, lambda it: key_of(it, "V2A"))
    out["V2A+title_overlap"] = metrics(its, lambda it: key_of(it, "V2A") + (it["title_overlap"],))
    out["V1+title_overlap"] = metrics(its, lambda it: key_of(it, "V1") + (it["title_overlap"],))
    # Injection control for the title key: unique value per item (same rule as controls)
    inj = [{**it, "query_tokens": (it["query_tokens"], f"uniq{i:05d}")} for i, it in enumerate(its)]
    out["V2A+title_overlap_injected_check"] = metrics(inj, lambda it: key_of(it, "V2A") + (it["title_overlap"],))
    rel = [it for it in its if it["grade"] > 0]
    out["relevant_title_overlap_by_grade"] = {
        str(g): {"items": sum(1 for it in its if it["grade"] == g),
                 "mean_title_overlap": round(sum(it["title_overlap"] for it in its if it["grade"] == g) / max(1, sum(1 for it in its if it["grade"] == g)), 3)}
        for g in [0, 1, 2, 3]}
    out["title_overlap_gt0_relevant"] = sum(1 for it in rel if it["title_overlap"] > 0)
    out["title_overlap_gt0_irrelevant"] = sum(1 for it in its if it["grade"] == 0 and it["title_overlap"] > 0)
    return out


def sufficiency_section():
    its = cc.items_for("raw/p2b_census_rows_v2.json", "inputs/p2b_judgments.json", "inputs/p2b_doc_order.json")
    oracle = load("inputs/p2b_oracle_evaluator_only.json")
    for it in its:
        it["oracle"] = oracle[f"{it['qid']}|P{it['pid']}"]
    out = {}
    for lv, keyf in [("V1A", lambda it: key_of(it, "V1A")), ("V2A", lambda it: key_of(it, "V2A")), ("V1", lambda it: key_of(it, "V1"))]:
        classes = defaultdict(list)
        for it in its:
            classes[keyf(it)].append(it)
        resid = [it for v in classes.values() if len({m["grade"] for m in v}) > 1 for it in v]
        under = [it for it in resid if it["oracle"] == "underdetermined"]
        out[lv] = {"residual_conflict_items": len(resid),
                   "underdetermined_in_residual": len(under),
                   "underdetermined_share_of_residual": round(len(under) / len(resid), 4) if resid else None,
                   "underdetermined_items_total": sum(1 for it in its if it["oracle"] == "underdetermined")}
    prem = [it for it in its if it["family"] == "premise_withheld"]
    out["premise_family_by_oracle_and_grade"] = {f"{o}|g{g}": sum(1 for it in prem if it["oracle"] == o and it["grade"] == g)
                                              for o in ["determined", "underdetermined"] for g in [0, 1, 3]}
    return out


def failures_section(its):
    rel = [it for it in its if it["grade"] > 0]
    fail = [it for it in rel if first_failing_boundary(it) != "delivered"]
    out = {"relevant_pairs": len(rel), "failures": len(fail),
           "by_boundary": dict(Counter(first_failing_boundary(it) for it in fail))}
    out["by_relation_tag"] = dict(Counter(it["relation_tag"] for it in fail))
    out["by_grade"] = dict(Counter(it["grade"] for it in fail))
    out["by_source_type"] = dict(Counter(it["source_type"] for it in fail))
    out["by_query"] = dict(Counter(it["qid"] for it in fail).most_common())
    out["queries_with_failures"] = len({it["qid"] for it in fail})
    out["relevant_pairs_by_relation_tag"] = dict(Counter(it["relation_tag"] for it in rel))
    out["failure_rate_by_tag"] = {t: round(out["by_relation_tag"].get(t, 0) / c, 3)
                                  for t, c in out["relevant_pairs_by_relation_tag"].items()}
    out["title_overlap_of_failures"] = dict(Counter(it["title_overlap"] for it in fail))
    out["title_overlap_of_delivered_relevant"] = dict(Counter(it["title_overlap"] for it in rel if first_failing_boundary(it) == "delivered"))
    # Which failures are in a conflicting V2A class (collision) versus a singleton class
    classes = defaultdict(list)
    for it in its:
        classes[key_of(it, "V2A")].append(it)
    conf_ids = {id(m) for v in classes.values() if len({x["grade"] for x in v}) > 1 for m in v}
    out["failures_in_conflicting_V2A_class"] = sum(1 for it in fail if id(it) in conf_ids)
    out["failures_in_singleton_V2A_class"] = sum(1 for it in fail if len(classes[key_of(it, "V2A")]) == 1)
    out["failure_list"] = [{"qid": it["qid"], "pid": it["pid"], "grade": it["grade"], "tag": it["relation_tag"],
                            "boundary": first_failing_boundary(it), "title_overlap": it["title_overlap"],
                            "source_type": it["source_type"], "touched": it["touched"], "scored": it["scored"]}
                           for it in fail]
    return out


if __name__ == "__main__":
    s01 = s01_items()
    res = {"schema": "rob00a.completion_analysis/v1",
           "H3_title_context_S01": title_section(s01),
           "H4_sufficiency_P2B_evaluator_only": sufficiency_section(),
           "S01_36_failures": failures_section(s01)}
    with open(os.path.join(ROOT, "raw", "completion_analysis.json"), "w", encoding="utf-8") as f:
        json.dump(res, f, indent=1)
    print(json.dumps({k: v for k, v in res["H3_title_context_S01"].items() if k != "relevant_title_overlap_by_grade"}, indent=1))
    print(json.dumps(res["H4_sufficiency_P2B_evaluator_only"], indent=1))
    f = res["S01_36_failures"]
    print(json.dumps({k: v for k, v in f.items() if k != "failure_list"}, indent=1))
