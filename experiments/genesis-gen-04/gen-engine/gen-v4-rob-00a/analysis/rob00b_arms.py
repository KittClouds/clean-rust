#!/usr/bin/env python3
"""ROB-00B Stage B/C/D: analysis of the intervention flight (raw/rob00b/flight_rows_v01.json).

Reads the flight rows and the ROB-00A census rows (parity), joins grades for reporting only.
Writes raw/rob00b/arm_results.json (parity, per-arm recovery/displacement, interaction table, budgets).
Evaluator-only gold (raw/rob00b/oracle_gold_EVALUATOR_ONLY.json) is used for reporting, never by the native arm.
"""
import json
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import completion_census as cc  # noqa: E402

ARMS = ["N", "N_EMPTY", "EO_OPEN", "EO_ORACLE", "EO_ORACLE_STRONG", "DO", "DO_STRONG", "DO_ANTI", "EO_ORACLE_DO", "EO_OPEN_DO", "P_ORACLE", "DO_P", "EO_ORACLE_DO_P", "EO_OPEN_DO_P", "EO_ANTI"]


def main():
    flight = cc.load("raw/rob00b/flight_rows_v01.json")["rows"]
    census = cc.load("raw/s01_census_rows_v2.json")["rows"]
    its = cc.items_for("raw/s01_census_rows_v2.json", "inputs/s01_judgments.json", "inputs/s01_doc_order.json")
    grade = {(it["qid"], it["pid"]): it["grade"] for it in its}
    tag = {(it["qid"], it["pid"]): it["relation_tag"] for it in its}

    # ---- parity: N and N_EMPTY vs ROB-00A census rows (menu, delivered, scored, inventory) ----
    cen = {(r["qid"], r["pid"]): r for r in census}
    byarm = defaultdict(dict)  # arm -> qid -> row
    for r in flight:
        byarm[r["arm"]][r["qid"]] = r
    parity = {}
    for arm in ["N", "N_EMPTY"]:
        mism = {"menu": 0, "delivered": 0, "scored": 0, "inventory": 0}
        for qid, r in byarm[arm].items():
            for pid in range(150):
                c = cen[(qid, pid)]
                mism["menu"] += int((pid in r["menu_pids"]) != c["in_menu"])
                mism["delivered"] += int((pid in r["delivered_pids"]) != c["delivered"])
                mism["scored"] += int((pid in r["scored_pids"]) != c["scored"])
                mism["inventory"] += int((pid in r["inventory_pids"]) != (c["inventory_rank"] is not None))
        parity[arm] = {"pairs": 6000, **mism, "total_mismatches": sum(mism.values())}

    # ---- per-arm delivery, recovery and displacement against N (relevant pairs) ----
    def rel_delivered(arm, g):
        n = 0
        for qid, r in byarm[arm].items():
            for pid in r["delivered_pids"]:
                if grade.get((qid, pid), 0) == g or (g == 1 and grade.get((qid, pid), 0) >= 1):
                    n += 1
        return n

    def counts(arm):
        d = {"strong": 0, "contextual": 0, "relevant": 0, "delivered_all": 0}
        for qid, r in byarm[arm].items():
            for pid in r["delivered_pids"]:
                d["delivered_all"] += 1
                gr = grade.get((qid, pid), 0)
                if gr >= 2:
                    d["strong"] += 1
                elif gr == 1:
                    d["contextual"] += 1
        d["relevant"] = d["strong"] + d["contextual"]
        return d

    summary = {}
    for arm in ARMS:
        if arm not in byarm:
            continue
        base_del = {(q, p) for q, r in byarm["N"].items() for p in r["delivered_pids"]}
        base_scored = {(q, p) for q, r in byarm["N"].items() for p in r["scored_pids"]}
        arm_del = {(q, p) for q, r in byarm[arm].items() for p in r["delivered_pids"]}
        arm_scored = {(q, p) for q, r in byarm[arm].items() for p in r["scored_pids"]}
        rec = [k for k in arm_del - base_del if grade.get(k, 0) >= 1]
        lost = [k for k in base_del - arm_del if grade.get(k, 0) >= 1]
        new_rel_by_grade = Counter("strong" if grade[k] >= 2 else "contextual" for k in rec)
        lost_by_grade = Counter("strong" if grade[k] >= 2 else "contextual" for k in lost)
        displaced_scored = base_scored - arm_scored
        newly_scored = arm_scored - base_scored
        bytes_used = [r["used_bytes"] for r in byarm[arm].values()]
        toks_used = [r["used_tokens"] for r in byarm[arm].values()]
        summary[arm] = {
            **counts(arm),
            "recovered_relevant": len(rec), "recovered_by_grade": dict(new_rel_by_grade),
            "lost_relevant": len(lost), "lost_by_grade": dict(lost_by_grade),
            "net_relevant_delta": len(rec) - len(lost),
            "native_scored_displaced": len(displaced_scored),
            "displaced_relevant_scored": sum(1 for k in displaced_scored if grade.get(k, 0) >= 1),
            "newly_scored": len(newly_scored),
            "newly_scored_relevant": sum(1 for k in newly_scored if grade.get(k, 0) >= 1),
            "structural_evaluations_total": sum(r["structural_evaluations"] for r in byarm[arm].values()),
            "structural_evaluations_native": sum(r["structural_evaluations"] for r in byarm["N"].values()),
            "touched_ineligible_offered": sum(r["touched_ineligible_offered"] for r in byarm[arm].values()) // 1 if arm in ("EO_OPEN", "EO_ORACLE", "EO_ORACLE_STRONG", "EO_ORACLE_DO", "EO_OPEN_DO") else 0,
            "touched_ineligible_admitted": sum(r["touched_ineligible_admitted"] for r in byarm[arm].values()),
            "items_delivered_total": sum(len(r["delivered_pids"]) for r in byarm[arm].values()),
            "max_bytes_used": max(bytes_used), "max_tokens_used": max(toks_used),
            "max_items_delivered_query": max(len(r["delivered_pids"]) for r in byarm[arm].values()),
        }

    # ---- relevant pairs recovered per arm: which pairs ----
    rec_pairs = {}
    for arm in ARMS:
        if arm not in byarm or arm == "N":
            continue
        base_del = {(q, p) for q, r in byarm["N"].items() for p in r["delivered_pids"]}
        arm_del = {(q, p) for q, r in byarm[arm].items() for p in r["delivered_pids"]}
        rec_pairs[arm] = sorted(f"{q}|P{p}|g{grade[(q,p)]}|{tag[(q,p)]}" for (q, p) in (arm_del - base_del) if grade.get((q, p), 0) >= 1)

    # ---- interaction table: I(E,D) = V(E+D) - V(E) - V(D) + V(N) on relevant delivered (strong, contextual, all) ----
    def V(arm, key):
        return summary[arm][key]

    interaction = {}
    for key in ["strong", "contextual", "relevant"]:
        interaction[key] = {
            "EO_ORACLE x DO_P": V("EO_ORACLE_DO_P", key) - V("EO_ORACLE", key) - V("DO_P", key) + V("N", key),
            "EO_OPEN x DO_P": V("EO_OPEN_DO_P", key) - V("EO_OPEN", key) - V("DO_P", key) + V("N", key),
            "DO x P": V("DO_P", key) - V("DO", key) - V("P_ORACLE", key) + V("N", key),
        }
    interaction["note"] = "I(i,j) = V(i,j) - V(i) - V(j) + V(native); V = relevant pairs delivered. DO_P includes the P oracle; "

    # ---- relevant pairs by first failing boundary: which boundary each arm reaches ----
    native_fail = [(q, p) for (q, p), g in grade.items() if g >= 1 and (p not in byarm["N"][q]["delivered_pids"])]
    per_pair_reach = {}
    for (q, p) in native_fail:
        per_pair_reach[f"{q}|P{p}|g{grade[(q,p)]}|{tag[(q,p)]}"] = {
            arm: (p in byarm[arm][q]["delivered_pids"]) for arm in ARMS if arm in byarm
        }

    out = {"schema": "rob00b.arm_results/v1", "parity_vs_rob00a_census": parity,
           "summary_by_arm": summary, "recovered_pairs_by_arm": rec_pairs,
           "interaction_table": interaction, "native_failed_relevant_pairs": len(native_fail),
           "per_native_failure_delivery_by_arm": per_pair_reach}
    with open(os.path.join(ROOT, "raw", "rob00b", "arm_results.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1)
    print(json.dumps({"parity": parity}, indent=1))
    for arm, s in summary.items():
        print(arm, {k: s[k] for k in ["strong", "contextual", "relevant", "recovered_relevant", "lost_relevant", "recovered_by_grade", "lost_by_grade", "native_scored_displaced", "displaced_relevant_scored", "newly_scored_relevant"]})
    print(json.dumps(interaction, indent=1))


if __name__ == "__main__":
    main()
