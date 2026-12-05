#!/usr/bin/env python3
"""ROB-00B findings: A-boundary discovery (reconstructed, text-only), Q29 historical reconciliation.

Reads raw/rob00b/native_residual_ledger.json, raw/rob00b/arm_results.json, the S01 worlds and judgments.
Text-derived fields never use relevance judgments; grades are joined afterwards for reporting only.
Writes raw/rob00b/a_boundary_discovery.json and raw/rob00b/q29_reconciliation.json.
"""
import json
import os
import re
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import completion_census as cc  # noqa: E402

HIST_WITNESSES = ["DOC-001", "DOC-016", "DOC-021", "DOC-022", "DOC-026", "DOC-031"]
T2A_OBSERVED_RELEVANT = HIST_WITNESSES + ["DOC-068", "DOC-121"]  # V4-07R-T2a section 3.4 and 3.3

STOP = {"the", "and", "for", "that", "with", "does", "did", "what", "which", "who", "how", "this", "from",
        "are", "was", "were", "has", "have", "into", "onto", "its", "their", "about", "when", "where", "in",
        "on", "of", "to", "a", "an", "is", "by", "at", "it", "be", "or"}


def toks(s):
    return [t for t in re.findall(r"[a-z0-9]+", s.lower()) if t not in STOP]


def compact(s):
    return re.sub(r"[^a-z0-9]", "", s.lower())


def main():
    led = cc.load("raw/rob00b/native_residual_ledger.json")
    arms = cc.load("raw/rob00b/arm_results.json")
    W = cc.load("inputs/s01_worlds.json")["worlds"][0]
    order = cc.load("inputs/s01_doc_order.json")
    qtext = {q["qid"]: q["text"] for q in W["queries"]}
    P = W["passages"]
    pairs = {(p["qid"], p["pid"]): p for p in led["pairs"]}

    # ---- A boundary: 15 untouched relevant pairs; text-only overlap descriptors ----
    A = [p for p in led["pairs"] if p["grade"] > 0 and not p["T"]]
    a_rows = []
    for p in A:
        qt = qtext[p["qid"]]
        pt = P[p["pid"]]
        ptxt = pt.get("title", "") + " " + pt.get("text", "")
        qtk, ptk = set(toks(qt)), set(toks(ptxt))
        shared = sorted(qtk & ptk)
        # query compound spans (hyphenated / dotted / underscored / CamelCase-like identifiers in the query)
        spans = re.findall(r"[A-Za-z0-9]+(?:[-._][A-Za-z0-9]+)+", qt)
        span_compact_hit = [s for s in spans if compact(s) and compact(s) in compact(ptxt)]
        span_partial = [s for s in spans if any(len(x) >= 2 and x.lower() in ptxt.lower() for x in re.split(r"[-._]", s))]
        a_rows.append({
            "qid": p["qid"], "pid": p["pid"], "doc_id": order[p["pid"]], "grade": p["grade"],
            "relation_tag": p["relation_tag"], "title": p["title"],
            "query": qt, "query_spans": spans,
            "shared_content_tokens": shared,
            "span_compact_match": span_compact_hit,
            "span_partial_match": span_partial,
            "t2a_observed": order[p["pid"]] in T2A_OBSERVED_RELEVANT,
        })
    discovery = {
        "untouched_relevant": len(A),
        "strong": sum(1 for r in a_rows if r["grade"] >= 2),
        "contextual": sum(1 for r in a_rows if r["grade"] == 1),
        "with_any_shared_content_token": sum(1 for r in a_rows if r["shared_content_tokens"]),
        "with_compact_span_match": sum(1 for r in a_rows if r["span_compact_match"]),
        "with_partial_span_match": sum(1 for r in a_rows if r["span_partial_match"]),
        "t2a_observed_subset": sum(1 for r in a_rows if r["t2a_observed"]),
        "t2a_observed_strong": sum(1 for r in a_rows if r["t2a_observed"] and r["grade"] >= 2),
        "t2a_observed_contextual": sum(1 for r in a_rows if r["t2a_observed"] and r["grade"] == 1),
        "not_observed_by_t2a": [f"{r['qid']}|{r['doc_id']}|g{r['grade']}" for r in a_rows if not r["t2a_observed"]],
        "by_relation_tag": dict(Counter(r["relation_tag"] for r in a_rows)),
    }
    out_a = {"schema": "rob00b.a_boundary_discovery/v1",
             "note": "Text-only descriptors (token and span overlap between query and passage). Relevance grades are joined for reporting only. Native scoring cannot replay untouched documents (no winner state).",
             "summary": discovery, "rows": a_rows}
    with open(os.path.join(ROOT, "raw", "rob00b", "a_boundary_discovery.json"), "w", encoding="utf-8") as f:
        json.dump(out_a, f, indent=1)

    # ---- Q29 reconciliation ----
    q29 = [p for p in led["pairs"] if p["qid"] == "Q29" and p["grade"] > 0]
    arm = arms["per_native_failure_delivery_by_arm"]
    rows = []
    for p in q29:
        key = f"Q29|P{p['pid']}|g{p['grade']}|{p['relation_tag']}"
        rows.append({
            "doc_id": order[p["pid"]], "pid": p["pid"], "grade": p["grade"], "relation_tag": p["relation_tag"],
            "native_first_failing_boundary": p["first_failing_boundary"],
            "touched": p["T"], "cov_bits": p["cov_bits"], "eligible": p["E"], "inventory_rank": p["inventory_rank"],
            "named_in_t2a_witnesses": order[p["pid"]] in HIST_WITNESSES,
            "t2a_observed": order[p["pid"]] in T2A_OBSERVED_RELEVANT,
            "delivered_by_arm": {a: bool(arm[key][a]) for a in arm[key]} if key in arm else None,
        })
    named = [r for r in rows if r["named_in_t2a_witnesses"]]
    rec = {"schema": "rob00b.q29_reconciliation/v1",
           "query": qtext["Q29"],
           "relevant_pairs": len(q29),
           "native_failures": sum(1 for r in rows if r["native_first_failing_boundary"] != "delivered"),
           "named_t2a_witnesses_native_boundary": {r["doc_id"]: r["native_first_failing_boundary"] for r in named},
           "named_t2a_witnesses_all_untouched": all(r["native_first_failing_boundary"] == "A_untouched" for r in named),
           "non_named_q29_failures": [{"doc_id": r["doc_id"], "grade": r["grade"], "boundary": r["native_first_failing_boundary"],
                                       "cov_bits": r["cov_bits"]} for r in rows if not r["named_in_t2a_witnesses"] and r["native_first_failing_boundary"] != "delivered"],
           "rows": rows,
           "t2a_consistency": "T2a POSTING_UNREACHABLE for the six named witnesses = native touched==False in ROB-00B (same native V3-AB path, GEN-ACQ v02 base)."}
    with open(os.path.join(ROOT, "raw", "rob00b", "q29_reconciliation.json"), "w", encoding="utf-8") as f:
        json.dump(rec, f, indent=1)

    print(json.dumps({k: v for k, v in discovery.items() if k != "not_observed_by_t2a"}, indent=1))
    print("not observed by T2a:", discovery["not_observed_by_t2a"])
    print(json.dumps({k: v for k, v in rec.items() if k != "rows"}, indent=1))


if __name__ == "__main__":
    main()
