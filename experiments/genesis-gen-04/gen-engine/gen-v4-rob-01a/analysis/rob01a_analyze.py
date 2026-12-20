#!/usr/bin/env python3
"""ROB-01A post-run analysis. Joins evaluator-only labels to label-blind observations.

Usage: rob01a_analyze.py <split>

Reads:
  raw/rob01a/observations_<split>.json   (label-blind)
  raw/rob01a/export_<split>.json         (native touched, parity)
  inputs/rob01a_worlds_<split>.json      (texts, for defect re-checks)
  inputs/rob01a_labels_EVALUATOR_ONLY.json (relevance, identity, sufficiency, tags)

Writes:
  raw/rob01a/analysis_<split>.json
"""
import json
import os
import random
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob01a_observe as ob  # noqa: E402

ARMS = ["F", "I", "S", "C_PARTIAL", "C_WRONG", "C_ORDER"]
BUDGETS = ["low", "medium", "high"]


def load(p):
    return json.load(open(os.path.join(ROOT, p), encoding="utf-8"))


def main():
    split = sys.argv[1] if len(sys.argv) > 1 else "dev"
    obs = load(f"raw/rob01a/observations_{split}.json")
    exp = load(f"raw/rob01a/export_{split}.json")
    worlds_in = {w["world_id"]: w for w in load(f"inputs/rob01a_worlds_{split}.json")["worlds"]}
    labels = {w["world_id"]: w for w in load("inputs/rob01a_labels_EVALUATOR_ONLY.json")["worlds"]}

    # Per-world passage metadata from labels (used only after observation).
    agg = {a: {b: defaultdict(float) for b in BUDGETS} for a in ARMS}
    fam_agg = {a: {b: defaultdict(lambda: defaultdict(float)) for b in BUDGETS} for a in ARMS}
    # Frontier rows, per arm and budget.
    frontier_rows = []
    # Per-query detail for auditing.
    detail = []
    # Identity-class confusion: class emitted vs identity label, for inspected passages (all arms, all budgets).
    confusion = defaultdict(lambda: defaultdict(int))
    integrity_fail = []
    ledger_violations = []
    total = defaultdict(float)
    # O (uncapped reference)
    o_rows = defaultdict(float)

    for w in obs["worlds"]:
        wid = w["world_id"]
        lab = labels[wid]
        fam = w["family"]
        passages = {p["pid"]: p for p in lab["passages"]}
        ptext = worlds_in[wid]["passages"]
        for q in w["queries"]:
            qid = q["qid"]
            rel = {int(k): v for k, v in lab["relevance"][qid].items()}
            R = {p for p, g in rel.items() if g >= 1}
            strong = {p for p, g in rel.items() if g >= 2}
            touched = set(q["touched"])
            M = R - touched
            M_strong = strong - touched
            M_ctx = M - M_strong
            total["queries"] += 1
            total["relevant_pairs"] += len(R)
            total["inaccessible_relevant"] += len(M)
            total["inaccessible_strong"] += len(M_strong)
            total["inaccessible_contextual"] += len(M_ctx)
            # O reference (uncapped): all untouched segment-token passages.
            o_pids = {int(k): v for k, v in q["O_reference"].items()}
            o_rel = M & set(o_pids)
            o_rows["M_reachable_by_segment_token"] += len(o_rel)
            o_rows["M_not_reachable_by_segment_token"] += len(M - set(o_pids))
            for pid in o_rel:
                o_rows["class_" + o_pids[pid]] += 1
            detail_q = {"world": wid, "family": fam, "qid": qid, "M": sorted(M), "M_strong": sorted(M_strong)}
            arms_out = {}
            for a in ARMS:
                for b in BUDGETS:
                    r = q["arms"][a][b]
                    inspected = set(r["inspected_pids"])
                    disc = set(r["discovered_pids"])
                    newly_rel = inspected & M
                    newly_strong = inspected & M_strong
                    newly_ctx = newly_rel - newly_strong
                    unt = inspected  # every candidate is untouched by construction
                    led = r["ledger"]
                    # Ledger and cap checks.
                    cap = ob.BUDGETS[b]
                    if led["posting_units"] > cap["postings"]:
                        ledger_violations.append((wid, qid, a, b, "postings"))
                    if led["candidates_inspected"] > cap["docs"]:
                        ledger_violations.append((wid, qid, a, b, "docs"))
                    if led["source_bytes"] > cap["bytes"]:
                        ledger_violations.append((wid, qid, a, b, "bytes"))
                    if len(set(r["inspected_pids"])) != len(r["inspected_pids"]):
                        ledger_violations.append((wid, qid, a, b, "duplicate_inspection"))
                    if any(p in touched for p in inspected):
                        ledger_violations.append((wid, qid, a, b, "inspected_touched"))
                    g = agg[a][b]
                    g["queries"] += 1
                    g["M"] += len(M)
                    g["M_strong"] += len(M_strong)
                    g["NR"] += len(newly_rel)
                    g["NR_strong"] += len(newly_strong)
                    g["NR_ctx"] += len(newly_ctx)
                    g["U_new"] += len(unt)
                    g["discovered"] += len(disc)
                    g["discovered_relevant_not_inspected"] += len((disc & M) - inspected)
                    g["posting_units"] += led["posting_units"]
                    g["posting_visits"] += led["posting_visits"]
                    g["membership_probes"] += led["membership_probes"]
                    g["positional_probes"] += led["positional_probes"]
                    g["source_bytes"] += led["source_bytes"]
                    g["temp_records_peak"] = max(g.get("temp_records_peak", 0), led["temp_records_peak"])
                    g["duplicates_suppressed"] += led["duplicates_suppressed"]
                    g["budget_exhausted_queries"] += 1 if led["budget_exhausted"] else 0
                    g["dict_lookups"] += led["dict_lookups"]
                    fg = fam_agg[a][b][fam]
                    fg["NR"] += len(newly_rel)
                    fg["M"] += len(M)
                    fg["U_new"] += len(unt)
                    fg["NR_strong"] += len(newly_strong)
                    fg["M_strong"] += len(M_strong)
                    for p in inspected:
                        cls = r["classes"][str(p)]
                        ident = passages[p]["identity_to_target"]
                        confusion[(a, b, cls)][ident] += 1
                    arms_out[f"{a}|{b}"] = {"NR": len(newly_rel), "U_new": len(unt), "M": len(M)}
            detail_q["arms"] = arms_out
            detail.append(detail_q)

    # Frontier and summary tables
    def ratio(n, d):
        return None if d == 0 else round(n / d, 4)

    summary = {}
    for a in ARMS:
        summary[a] = {}
        for b in BUDGETS:
            g = agg[a][b]
            row = {
                "MAR": ratio(g["NR"], g["M"]),
                "MAR_strong": ratio(g["NR_strong"], g["M_strong"]),
                "MAR_contextual": ratio(g["NR_ctx"], g["M"] - g["M_strong"]),
                "MIP": ratio(g["NR"], g["U_new"]),
                "newly_inspected_relevant": int(g["NR"]),
                "newly_inspected_strong": int(g["NR_strong"]),
                "newly_inspected_contextual": int(g["NR_ctx"]),
                "inspected_untouched": int(g["U_new"]),
                "discovered_relevant_not_inspected": int(g["discovered_relevant_not_inspected"]),
                "inaccessible_relevant_total": int(g["M"]),
                "remaining_inaccessible": int(g["M"] - g["NR"]),
                "posting_units": int(g["posting_units"]),
                "posting_visits": int(g["posting_visits"]),
                "membership_probes": int(g["membership_probes"]),
                "positional_probes": int(g["positional_probes"]),
                "source_bytes": int(g["source_bytes"]),
                "temp_records_peak_max": int(g.get("temp_records_peak", 0)),
                "duplicates_suppressed": int(g["duplicates_suppressed"]),
                "budget_exhausted_queries": int(g["budget_exhausted_queries"]),
                "dict_lookups": int(g["dict_lookups"]),
            }
            summary[a][b] = row
            frontier_rows.append({"arm": a, "budget": b, "NR": row["newly_inspected_relevant"],
                                  "posting_units": row["posting_units"], "source_bytes": row["source_bytes"],
                                  "temp_records_peak_max": row["temp_records_peak_max"]})

    # Per-family (high budget and medium) breakdown
    per_family = {}
    for a in ARMS:
        per_family[a] = {}
        for b in BUDGETS:
            per_family[a][b] = {}
            for fam, fg in fam_agg[a][b].items():
                per_family[a][b][fam] = {"MAR": ratio(fg["NR"], fg["M"]), "NR": int(fg["NR"]), "M": int(fg["M"]),
                                         "MIP": ratio(fg["NR"], fg["U_new"])}

    # Pareto frontier (maximise NR; minimise posting_units, source_bytes, temp_records)
    def dominated(x, y):
        better_or_equal = (y["NR"] >= x["NR"] and y["posting_units"] <= x["posting_units"]
                           and y["source_bytes"] <= x["source_bytes"] and y["temp_records_peak_max"] <= x["temp_records_peak_max"])
        strictly = (y["NR"] > x["NR"] or y["posting_units"] < x["posting_units"]
                    or y["source_bytes"] < x["source_bytes"] or y["temp_records_peak_max"] < x["temp_records_peak_max"])
        return better_or_equal and strictly

    pareto = [x for x in frontier_rows if not any(dominated(x, y) for y in frontier_rows if y is not x)]

    # Confusion table: class vs identity label for inspected passages.
    conf = {f"{a}|{b}|{c}": dict(v) for (a, b, c), v in confusion.items()}

    # Sanity: O reference totals
    o_summary = dict(o_rows)

    out = {
        "schema": "rob01a.analysis/v1",
        "split": split,
        "totals": dict(total),
        "summary": summary,
        "per_family": per_family,
        "pareto_frontier": pareto,
        "identity_confusion_by_class": conf,
        "O_reference": o_summary,
        "ledger_violations": ledger_violations,
        "detail": detail,
    }
    with open(os.path.join(ROOT, "raw", "rob01a", f"analysis_{split}.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    print(f"split={split} queries={total['queries']} M={int(total['inaccessible_relevant'])} "
          f"strong={int(total['inaccessible_strong'])} ledger_violations={len(ledger_violations)}")
    for a in ARMS:
        row = summary[a]
        print(f"{a:10} " + "  ".join(
            f"{b}: NR={row[b]['newly_inspected_relevant']} MAR={row[b]['MAR']} MIP={row[b]['MIP']} "
            f"pu={row[b]['posting_units']} B={row[b]['source_bytes']}" for b in BUDGETS))
    print("O reference:", o_summary)


if __name__ == "__main__":
    main()
