#!/usr/bin/env python3
"""ROB-00B Stage A: native residual ledger over the S01 pairs (read-only on ROB-00A observation rows).

Stages (native W1-H V3-AB on the GEN base profile; K_A = ExactLimit 150; K_R = 24; Original delivery; budget 24 items / 32768 B / 1500 tok):
  T  lexical touch                      (touched)
  E  tier eligibility                   (inventory_rank not None; cov >= floor or tier-1 gates passed)
  A  acquisition admission K_A          (rank < min(E, K_A))
  R  structural depth K_R = 24          (rank < K_R; equals scored)
  M  menu                               (in_menu; top-24 of pool; equals scored with lambda None)
  S  selected                           (Original: selected = menu)
  P  packed / delivered                 (delivered)

First failing boundary is reported in the order A(untouched) -> E -> K_A -> K_R -> M -> S -> P.
Writes raw/rob00b/native_residual_ledger.json. No evaluator-only fields are used by the native path;
this file reads judgments only to attach grades for the residual report.
"""
import json
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import completion_census as cc  # noqa: E402

FLOOR = 0.2          # coverage_floor (IncumbentConfig)
K_A = 150            # CANDIDATE_LIMIT, ExactLimit
K_R = 24             # structural depth of V3-AB


def boundary(it):
    if it["grade"] == 0:
        return None
    if not it["touched"]:
        return "A_untouched"
    if it["inventory_rank"] is None:
        return "E_ineligible"
    if it["inventory_rank"] >= K_R:
        return "R_beyond_K_R"
    if not it["in_menu"]:
        return "M_not_in_menu"
    if not it["selected"]:
        return "S_not_selected"
    if not it["delivered"]:
        return "P_lost_at_packing"
    return "delivered"


def main():
    its = cc.items_for("raw/s01_census_rows_v2.json", "inputs/s01_judgments.json", "inputs/s01_doc_order.json")
    worlds = cc.load("inputs/s01_worlds.json")
    qtext = {q["qid"]: q["text"] for w in worlds["worlds"] for q in w["queries"]}
    title = {}
    for w in worlds["worlds"]:
        for pid, p in enumerate(w["passages"]):
            title[(w["world_id"], pid)] = p.get("title", "")

    # ---- internal consistency checks (native path) ----
    checks = {}
    checks["scored_eq_rank_lt_KR"] = all(bool(it["scored"]) == (it["inventory_rank"] is not None and it["inventory_rank"] < K_R) for it in its)
    checks["menu_eq_scored"] = all(bool(it["in_menu"]) == bool(it["scored"]) for it in its)
    checks["selected_eq_menu"] = all(bool(it["selected"]) == bool(it["in_menu"]) for it in its)
    checks["delivered_subset_menu"] = all((not it["delivered"]) or it["in_menu"] for it in its)
    checks["eligible_implies_touched"] = all((it["inventory_rank"] is None) or it["touched"] for it in its)
    checks["scored_implies_eligible"] = all((not it["scored"]) or it["inventory_rank"] is not None for it in its)
    # touched but ineligible must have coverage below the floor (tier 0 requires cov >= floor)
    tin = [it for it in its if it["touched"] and it["inventory_rank"] is None]
    checks["touched_ineligible_cov_below_floor"] = all(float(_f32(it["coverage_bits"])) < FLOOR for it in tin)
    checks["max_eligible_per_query"] = max(Counter(it["qid"] for it in its if it["inventory_rank"] is not None).values())
    checks["K_A_binding_queries"] = sum(1 for c in Counter(it["qid"] for it in its if it["inventory_rank"] is not None).values() if c > K_A)

    # ---- per-pair ledger ----
    pairs = []
    for it in its:
        b = boundary(it)
        pairs.append({
            "qid": it["qid"], "pid": it["pid"], "world": it["world"], "grade": it["grade"],
            "relation_tag": it["relation_tag"], "source_type": it["source_type"],
            "title": title[(it["world"], it["pid"])],
            "T": bool(it["touched"]),
            "cov_bits": it["coverage_bits"],
            "E": it["inventory_rank"] is not None,
            "inventory_rank": it["inventory_rank"],
            "A": it["inventory_rank"] is not None and it["inventory_rank"] < K_A,
            "R": bool(it["scored"]),
            "M": bool(it["in_menu"]),
            "S": bool(it["selected"]),
            "P": bool(it["delivered"]),
            "tier": it["tier"],
            "first_failing_boundary": b,
        })

    # ---- per-query ledger ----
    per_q = defaultdict(lambda: Counter())
    for p in pairs:
        q = per_q[p["qid"]]
        q["pairs"] += 1
        q["touched"] += p["T"]
        q["eligible"] += p["E"]
        q["scored"] += p["R"]
        q["delivered"] += p["P"]
        if p["grade"] > 0:
            q["relevant"] += 1
            q["relevant_delivered"] += p["P"]
    queries = {qid: {k: int(v) for k, v in c.items()} for qid, c in sorted(per_q.items())}
    for qid in queries:
        queries[qid]["relevant_failed"] = queries[qid]["relevant"] - queries[qid]["relevant_delivered"]
        queries[qid]["eligible_beyond_K_R"] = queries[qid]["eligible"] - queries[qid]["scored"]

    rel = [p for p in pairs if p["grade"] > 0]
    strong = [p for p in rel if p["grade"] >= 2]
    ctx = [p for p in rel if p["grade"] == 1]
    summary = {
        "relevant": len(rel), "strong": len(strong), "contextual": len(ctx),
        "delivered_relevant": sum(p["P"] for p in rel),
        "delivered_strong": sum(p["P"] for p in strong),
        "delivered_contextual": sum(p["P"] for p in ctx),
        "boundary_counts_all_relevant": dict(Counter(p["first_failing_boundary"] for p in rel)),
        "boundary_counts_strong": dict(Counter(p["first_failing_boundary"] for p in strong)),
        "boundary_counts_contextual": dict(Counter(p["first_failing_boundary"] for p in ctx)),
        "untouched_relevant": sum(1 for p in rel if not p["T"]),
        "touched_not_scored_relevant": sum(1 for p in rel if p["T"] and not p["R"]),
        "touched_not_scored_with_E_fail": sum(1 for p in rel if p["T"] and not p["E"]),
        "touched_not_scored_with_R_cut": sum(1 for p in rel if p["E"] and not p["R"]),
        "scored_not_delivered_relevant": sum(1 for p in rel if p["R"] and not p["P"]),
        "queries_with_relevant_failures": sum(1 for q in queries.values() if q["relevant_failed"] > 0),
        "queries_with_eligible_beyond_K_R": sum(1 for q in queries.values() if q["eligible_beyond_K_R"] > 0),
        "max_delivered_per_query": max(q["delivered"] for q in queries.values()),
        "queries": len(queries),
    }
    out = {"schema": "rob00b.native_residual_ledger/v1",
           "native_identity": {"arm": "V3-AB", "admission": "Continuous gamma=0.25", "K_A": f"ExactLimit({K_A})",
                               "K_R": K_R, "delivery": "Original", "budget": {"items": 24, "bytes": 32768, "tokens": 1500},
                               "base_profile": "FrozenProfile::Gen (acq_v01 gen_acq_v02 base)",
                               "menu_lambda": 0.25, "pack_alpha": 0.10, "pack_beta": 0.25,
                               "packer": "M01 cost-normalised density greedy (pack_direct_into, alpha/beta branch)",
                               "note": "menu set equals scored set because menu_depth 24 >= pool size 24; order is M01 marginal"},
           "consistency_checks": checks,
           "summary": summary, "per_query": queries,
           "relevant_failures": [{k: p[k] for k in ["qid", "pid", "grade", "relation_tag", "title", "source_type", "cov_bits", "inventory_rank", "first_failing_boundary"]}
                                 for p in rel if p["first_failing_boundary"] != "delivered"],
           "pairs": pairs}
    os.makedirs(os.path.join(ROOT, "raw", "rob00b"), exist_ok=True)
    with open(os.path.join(ROOT, "raw", "rob00b", "native_residual_ledger.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1)
    print(json.dumps({"checks": checks, "summary": summary}, indent=1))


def _f32(bits):
    import struct
    if bits is None:
        return float("nan")
    return struct.unpack("<f", struct.pack("<I", int(bits)))[0]


if __name__ == "__main__":
    main()
