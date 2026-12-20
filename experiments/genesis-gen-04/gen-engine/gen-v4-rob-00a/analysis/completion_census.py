#!/usr/bin/env python3
"""ROB-00A completion pass: census at the bag-invariant and structural levels (V0, V1A, V1, V2A, V2, V4).

Uses the V2-export rows (raw/*_census_rows_v2.json) and the same gold judgments as the earlier census.
Writes raw/completion_census_summary.json.
"""
import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from quotient_census import census_level, first_failing_boundary, relevant_collision_profile  # noqa: E402

LEVELS = ["V0", "V1A", "V1", "V2A", "V2", "V4"]


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def items_for(rows_rel, judg_rel, doc_order_rel):
    rows = load(rows_rel)["rows"]
    judg = load(judg_rel)
    doc_order = load(doc_order_rel)
    doc_index = {d: i for i, d in enumerate(doc_order)}
    gold = {(j["query_id"], doc_index[j["doc_id"]]): j for j in judg}
    items = []
    for r in rows:
        g = gold[(r["qid"], r["pid"])]
        items.append({**r, "grade": g["grade"], "relation_tag": g["relation_tag"], "provenance": g["provenance"],
                      "family": g.get("family")})
    return items


def summarise(items):
    out = {}
    for lv in LEVELS:
        c = census_level(items, lv)
        prof, by_src = relevant_collision_profile(items, c["conflicting_members"])
        out[lv] = {k: v for k, v in c.items() if k != "conflicting_members"}
        out[lv]["relevant_collision_profile_by_relation_tag"] = prof
    out["first_failing_boundary_relevant"] = dict(Counter(first_failing_boundary(i) for i in items if i["grade"] > 0))
    return out


if __name__ == "__main__":
    res = {"schema": "rob00a.completion_census/v1", "levels_defined": {
        "V0": "query_tokens, group_count, touched, coverage_bits",
        "V1A": "V0 + scored, tier, strength_bits, inventory_rank (bag-invariant acquisition; D8 section 2)",
        "V1": "V0 + scored, tier, score_bits, strength_bits, inventory_rank (score_bits is order-sensitive)",
        "V2A": "V1A + winner_positions",
        "V2": "V1 + winner_positions",
        "V4": "V1 + source_type (as realised)"}}
    res["P2"] = summarise(items_for("raw/p2_census_rows_v2.json", "inputs/p2_judgments.json", "inputs/p2_doc_order.json"))
    res["S01"] = summarise(items_for("raw/s01_census_rows_v2.json", "inputs/s01_judgments.json", "inputs/s01_doc_order.json"))
    with open(os.path.join(ROOT, "raw", "completion_census_summary.json"), "w", encoding="utf-8") as f:
        json.dump(res, f, indent=1)
    for name in ["P2", "S01"]:
        print(name)
        for lv in LEVELS:
            v = res[name][lv]
            print(f"  {lv:4s} classes={v['classes']:5d} conflMass={v['conflicting_item_mass']:.4f} "
                  f"inSample={v['classification_ceiling_grade']:.4f} LOO={v['loo_class_accuracy']:.4f} "
                  f"gain={v['loo_gain_over_majority']:+.4f} singletonRel={v['relevant_singleton']}")
