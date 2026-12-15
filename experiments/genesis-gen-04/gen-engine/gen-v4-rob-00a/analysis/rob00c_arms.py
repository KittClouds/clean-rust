#!/usr/bin/env python3
"""ROB-00C arm analysis (descriptive). Reads raw/rob00c/flight_rows_v01.json (non-gold arms, produced by
rob00c_flight.rs), the ROB-00B native rows (parity), and the evaluator-only gold map (post-run scoring only).

Writes raw/rob00c/arm_results.json and prints a table.
Gold grades are joined only here, after the run. The engine never reads them for the non-gold arms.
"""
import json
import os
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
os.chdir(ROOT)

NEW = json.load(open("raw/rob00c/flight_rows_v01.json", encoding="utf-8"))["rows"]
OLD = json.load(open("raw/rob00b/flight_rows_v01.json", encoding="utf-8"))["rows"]
GOLD = json.load(open("raw/rob00b/oracle_gold_EVALUATOR_ONLY.json", encoding="utf-8"))


def grade(qid, pid):
    return int(GOLD.get(qid, {}).get(str(pid), 0))


def index(rows):
    d = {}
    for r in rows:
        d[(r["qid"], r["arm"])] = r
    return d


NI = index(NEW)
OI = index(OLD)
QIDS = sorted({r["qid"] for r in NEW})
ARMS = ["N", "N_EMPTY", "EO_OPEN", "D_COV", "D_LEX", "D_RARE", "C_REV", "C_COV_ANTI", "EO_OPEN_D_COV", "DO_REF"]

# ---- parity: N and N_EMPTY against ROB-00B N on all pairs (menu, delivered, scored, inventory) ----
parity = {}
for arm in ["N", "N_EMPTY"]:
    mism = defaultdict(int)
    n = 0
    for q in QIDS:
        a, b = NI[(q, arm)], OI[(q, "N")]
        for k in ["menu_pids", "delivered_pids", "scored_pids", "inventory_pids"]:
            if sorted(a[k]) != sorted(b[k]):
                mism[k] += 1
        n += 1
    parity[arm] = {"queries": n, "mismatched_queries_by_field": dict(mism)}

# DO_REF should reproduce ROB-00B DO exactly (same oracle ordering).
do_ref_check = {"mismatched_queries": sum(
    1 for q in QIDS if sorted(NI[(q, "DO_REF")]["delivered_pids"]) != sorted(OI[(q, "DO")]["delivered_pids"]))}


def rel_set(pids, qid):
    return {p for p in pids if grade(qid, p) > 0}


def strong_set(pids, qid):
    return {p for p in pids if grade(qid, p) >= 2}


res = {}
for arm in ARMS:
    tot = defaultdict(int)
    recovered = lost = displaced = displaced_rel = 0
    max_items = max_bytes = max_tokens = 0
    evals = 0
    for q in QIDS:
        r = NI[(q, arm)]
        n = NI[(q, "N")]
        d = set(r["delivered_pids"])
        dn = set(n["delivered_pids"])
        rel_d = rel_set(d, q)
        rel_n = rel_set(dn, q)
        tot["relevant_delivered"] += len(rel_d)
        tot["strong_delivered"] += len(strong_set(d, q))
        tot["contextual_delivered"] += len(rel_d) - len(strong_set(d, q))
        recovered += len(rel_d - rel_n)
        lost += len(rel_n - rel_d)
        sc, scn = set(r["scored_pids"]), set(n["scored_pids"])
        dropped = scn - sc
        displaced += len(dropped)
        displaced_rel += sum(1 for p in dropped if grade(q, p) > 0)
        evals += len(sc)
        max_items = max(max_items, r["items"])
        max_bytes = max(max_bytes, r["used_bytes"])
        max_tokens = max(max_tokens, r["used_tokens"])
    res[arm] = {
        "relevant_delivered": tot["relevant_delivered"],
        "strong_delivered": tot["strong_delivered"],
        "contextual_delivered": tot["contextual_delivered"],
        "recovered_vs_N": recovered,
        "lost_vs_N": lost,
        "native_scored_displaced": displaced,
        "native_scored_displaced_relevant": displaced_rel,
        "structural_evaluations": evals,
        "max_items": max_items, "max_bytes": max_bytes, "max_tokens": max_tokens,
    }

# per query, native relevant delivered counts for reporting
per_query_gain = {}
for arm in ARMS:
    per_query_gain[arm] = {}
    for q in QIDS:
        a = len(rel_set(NI[(q, arm)]["delivered_pids"], q))
        b = len(rel_set(NI[(q, "N")]["delivered_pids"], q))
        if a != b:
            per_query_gain[arm][q] = a - b

# interaction I(E,D) = V(E,D) - V(E) - V(D) + V(N), with V = relevant delivered (total)
V = {k: v["relevant_delivered"] for k, v in res.items()}
interaction = {
    "I(EO_OPEN, D_COV)": V["EO_OPEN_D_COV"] - V["EO_OPEN"] - V["D_COV"] + V["N"],
}

# Pairwise recovered/lost sets for the non-gold depth keys (overlap diagnostic)
def rec_set(arm):
    out = set()
    for q in QIDS:
        out |= {(q, p) for p in rel_set(NI[(q, arm)]["delivered_pids"], q) - rel_set(NI[(q, "N")]["delivered_pids"], q)}
    return out


overlap = {}
for a in ["D_COV", "D_LEX", "D_RARE"]:
    overlap[a] = {
        "recovered_pairs": sorted(f"{q}|P{p}|g{grade(q,p)}" for q, p in rec_set(a)),
    }
oracle_pairs = rec_set("DO_REF")
overlap["D_COV_within_DO_REF_recovered"] = len(rec_set("D_COV") & oracle_pairs)
overlap["D_LEX_within_DO_REF_recovered"] = len(rec_set("D_LEX") & oracle_pairs)
overlap["D_RARE_within_DO_REF_recovered"] = len(rec_set("D_RARE") & oracle_pairs)

# Budget / integrity
integrity = {
    "parity_vs_ROB00B_native": parity,
    "DO_REF_vs_ROB00B_DO_mismatched_queries": do_ref_check["mismatched_queries"],
}

out = {
    "schema": "rob00c.arm_results/v1",
    "note": "Descriptive. S01 is developmental. Gold joined after the run only. Non-gold arms never read grades.",
    "arms": res,
    "interaction": interaction,
    "per_query_relevant_change_vs_N": per_query_gain,
    "overlap": overlap,
    "integrity": integrity,
}
os.makedirs("raw/rob00c", exist_ok=True)
with open("raw/rob00c/arm_results.json", "w", encoding="utf-8") as f:
    json.dump(out, f, indent=1, sort_keys=True)

print(f"{'arm':16} {'rel':>4} {'str':>4} {'ctx':>4} {'+rec':>5} {'-lost':>5} {'disp':>5} {'dispRel':>7} {'evals':>6} {'items':>5} {'bytes':>6} {'tok':>5}")
for arm in ARMS:
    v = res[arm]
    print(f"{arm:16} {v['relevant_delivered']:>4} {v['strong_delivered']:>4} {v['contextual_delivered']:>4} "
          f"{v['recovered_vs_N']:>5} {v['lost_vs_N']:>5} {v['native_scored_displaced']:>5} {v['native_scored_displaced_relevant']:>7} "
          f"{v['structural_evaluations']:>6} {v['max_items']:>5} {v['max_bytes']:>6} {v['max_tokens']:>5}")
print("interaction", interaction)
print("parity", json.dumps(parity))
print("DO_REF mismatched queries vs ROB-00B DO:", do_ref_check["mismatched_queries"])
print("overlap with DO_REF recovered:", {k: v for k, v in overlap.items() if k.endswith("recovered")})
