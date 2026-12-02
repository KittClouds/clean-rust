"""V4-04C-01 analysis: C0 (historical text-first) vs C1 (conservative atomic) over the GEN-00 G-E v02 packet.

Reads the export written by gen-engine-c-instr (raw/C_ARMS_RAW.json), the packet, and the GEN-03
reconciliation receipt (historical baseline). Writes C_ARMS_ANALYSIS.json next to this file.
Gold fields (witness_alternatives, requires_attachment) are used ONLY here, for measurement.
Usage: python -I C_ARMS_ANALYZE.py
"""
import json
from pathlib import Path
from statistics import mean

ROOT = Path(r"C:\code land\clean-rust")
HERE = Path(__file__).resolve().parent
PACKET = ROOT / "experiments" / "genesis-gen-00" / "data" / "gen00-t1-diagnostic-ge-v02.json"
RAW = HERE / "raw" / "C_ARMS_RAW.json"
GEN03 = ROOT / "experiments" / "genesis-gen-03" / "results" / "gen03_scientific_reconciliation_v01.json"
BYTE_BUDGET = 32768
TOKEN_BUDGET = 1500
ITEM_BUDGET = 24


def load(p):
    return json.loads(p.read_text(encoding="utf-8"))


packet = load(PACKET)
raw = load(RAW)
Q = {q["query_id"]: q for q in packet["queries"]}
COST = {c[0]: {"text": c[1], "tok": c[2], "att": c[3]} for c in raw["cost_table"]}
ROWS = {r["query_id"]: r for r in raw["queries"]}
MUT = {m["query_id"]: m for m in raw["mutation_test"]}
GEN03_R1 = load(GEN03)["r1_exp3d_attachment_starvation_reconciliation"]


def arm_eval(q, menu, delivered, atts):
    """Completion, omissions and classification of one arm for one query."""
    D, A, M = set(delivered), set(atts), set(menu)
    alts = q["witness_alternatives"]
    union_gold = {s["passage_id"] for alt in alts for s in alt}
    union_att = {s["passage_id"] for alt in alts for s in alt if s["requires_attachment"]}
    per_alt = []
    for alt in alts:
        pids = [s["passage_id"] for s in alt]
        need_att = [s["passage_id"] for s in alt if s["requires_attachment"]]
        text_ok = all(p in D for p in pids)
        att_ok = all(p in A for p in need_att)
        omitted = sum(1 for p in pids if p not in D) + sum(1 for p in need_att if p in D and p not in A)
        per_alt.append({"text_complete": text_ok, "object_complete": text_ok and att_ok, "omitted_objects": omitted,
                        "in_menu": all(p in M for p in pids)})
    complete = any(a["object_complete"] for a in per_alt)
    min_omitted = min((a["omitted_objects"] for a in per_alt), default=0)
    stranded = sorted(p for p in union_att if p in D and p not in A)
    absent_gold = sorted(p for p in union_gold if p not in D)
    displaced = sorted(p for p in union_gold if p in M and p not in D)
    irrelevant_att = sorted(p for p in A if p not in union_att)
    if complete:
        boundary = None
    elif not any(a["in_menu"] for a in per_alt):
        boundary = "MENU_EVICTION"
    elif any(a["text_complete"] for a in per_alt):
        boundary = "PACKING_BUDGET_STARVATION"
    else:
        boundary = "ADMISSION_OMISSION_IN_MENU"
    bytes_used = sum(COST[p]["text"] for p in D) + sum(COST[p]["att"] for p in A)
    toks = sum(COST[p]["tok"] for p in D)
    return {"complete": complete, "min_omitted_objects": min_omitted, "stranded_text_ids": stranded,
            "absent_gold_ids": absent_gold, "gold_in_menu_not_delivered": displaced,
            "irrelevant_attachment_ids": irrelevant_att, "irrelevant_attachment_bytes": sum(COST[p]["att"] for p in irrelevant_att),
            "first_failing_boundary": boundary, "items": len(D), "bytes": bytes_used, "tokens": toks,
            "attachment_bytes": sum(COST[p]["att"] for p in A), "attachments_packed": len(A),
            "per_alt": per_alt}


def oracle_feasible(q, menu=None):
    """O1 diagnostic: some gold alternative within byte, token and item budgets (and inside the menu when given)."""
    M = None if menu is None else set(menu)
    for alt in q["witness_alternatives"]:
        pids = {s["passage_id"] for s in alt}
        if M is not None and not pids <= M:
            continue
        att = {s["passage_id"] for s in alt if s["requires_attachment"]}
        b = sum(COST[p]["text"] for p in pids) + sum(COST[p]["att"] for p in att)
        t = sum(COST[p]["tok"] for p in pids)
        if b <= BYTE_BUDGET and t <= TOKEN_BUDGET and len(pids) <= ITEM_BUDGET:
            return True
    return False


cases = []
for qid, q in Q.items():
    row = ROWS[qid]
    c0 = arm_eval(q, row["menu"], row["c0_delivered"], row["c0_attachments"])
    c1 = arm_eval(q, row["c1_menu"], row["c1_delivered"], row["c1_attachments"])
    has_att = any(s["requires_attachment"] for alt in q["witness_alternatives"] for s in alt)
    cases.append({"query_id": qid, "family": q["family_id"], "has_required_attachment": has_att,
                  "menu_equal": row["menu_equal"], "oracle_feasible": oracle_feasible(q, row["menu"]),
                  "oracle_budget_only_feasible": oracle_feasible(q), "c1_oracle_feasible": oracle_feasible(q, row["c1_menu"]),
                  "c0": c0, "c1": c1,
                  "c0_delivered": row["c0_delivered"], "c1_delivered": row["c1_delivered"],
                  "c0_menu": row["menu"]})

by_id = {c["query_id"]: c for c in cases}
n = len(cases)
completed0 = [c for c in cases if c["c0"]["complete"]]
completed1 = [c for c in cases if c["c1"]["complete"]]
preserved = [c["query_id"] for c in cases if c["c0"]["complete"] and c["c1"]["complete"]]
lost = [c["query_id"] for c in cases if c["c0"]["complete"] and not c["c1"]["complete"]]
gained = [c["query_id"] for c in cases if not c["c0"]["complete"] and c["c1"]["complete"]]
fail0 = [c for c in cases if not c["c0"]["complete"]]
fail1 = [c for c in cases if not c["c1"]["complete"]]
boundary0 = {}
boundary1 = {}
for c in fail0:
    boundary0[c["c0"]["first_failing_boundary"]] = boundary0.get(c["c0"]["first_failing_boundary"], 0) + 1
for c in fail1:
    boundary1[c["c1"]["first_failing_boundary"]] = boundary1.get(c["c1"]["first_failing_boundary"], 0) + 1

# Replay fidelity against the GEN-03 receipt (historical baseline).
replay = []
for e in GEN03_R1:
    qid = e["query_id"]
    c = by_id[qid]
    menu = c["c0_menu"]
    w2 = e["witness_2_id"]
    rank = menu.index(w2) + 1 if w2 in menu else None
    replay.append({"query_id": qid, "gen03_boundary": e["first_failing_boundary"],
                   "c0_boundary": c["c0"]["first_failing_boundary"],
                   "gen03_witness2_menu_rank": e["witness_2_menu_rank_1based"], "c0_witness2_menu_rank": rank,
                   "gen03_attachments_packed": e["n_att_packed_total"], "c0_attachments_packed": c["c0"]["attachments_packed"],
                   "gen03_att_bytes": e["att_bytes_consumed_total"], "c0_att_bytes": c["c0"]["attachment_bytes"],
                   "gen03_tokens": e["tokens_consumed"], "c0_tokens": c["c0"]["tokens"],
                   "gen03_oracle_budget_feasible": e["oracle_budget_feasible"], "c0_oracle_budget_only_feasible": c["oracle_budget_only_feasible"],
                   "matches": (e["first_failing_boundary"] == c["c0"]["first_failing_boundary"]
                               and rank == e["witness_2_menu_rank_1based"]
                               and e["n_att_packed_total"] == c["c0"]["attachments_packed"]
                               and e["att_bytes_consumed_total"] == c["c0"]["attachment_bytes"]
                               and e["tokens_consumed"] == c["c0"]["tokens"]
                               and e["oracle_budget_feasible"] == c["oracle_budget_only_feasible"]),
                   "matches_boundary_with_label_map": (e["first_failing_boundary"] == "PACKING_BUDGET_STARVATION") == (c["c0"]["first_failing_boundary"] == "PACKING_BUDGET_STARVATION")
                                                      and (e["first_failing_boundary"] != "PACKING_BUDGET_STARVATION" or e["first_failing_boundary"] == "PACKING_BUDGET_STARVATION")})
replay_c0_failures = sorted(c["query_id"] for c in fail0)
gen03_failures = sorted(e["query_id"] for e in GEN03_R1)

# Controls.
att_free = [c for c in cases if not c["has_required_attachment"]]
att_free_identical = sum(1 for c in att_free if c["c0_delivered"] == c["c1_delivered"] and c["c0"]["complete"] == c["c1"]["complete"])
att_cases = [c for c in cases if c["has_required_attachment"]]
starved0 = [c for c in att_cases if c["c0"]["first_failing_boundary"] == "PACKING_BUDGET_STARVATION"]
starved1 = [c for c in att_cases if c["c1"]["first_failing_boundary"] == "PACKING_BUDGET_STARVATION"]
completion_control = [c for c in cases if c["c0"]["complete"] and c["c1"]["complete"]]

mut_all_equal = all(all(v for k, v in m.items() if k != "query_id") for m in raw["mutation_test"])

def tot(arm, key):
    return sum(c[arm][key] for c in cases)

summary = {
    "queries": n,
    "menu_equal_all": all(c["menu_equal"] for c in cases),
    "c0_complete": len(completed0), "c1_complete": len(completed1),
    "preserved": len(preserved), "lost": len(lost), "gained": len(gained),
    "lost_ids": lost, "gained_ids": gained,
    "c0_failure_boundaries": boundary0, "c1_failure_boundaries": boundary1,
    "stranded_text_cases": {"c0": sum(1 for c in cases if c["c0"]["stranded_text_ids"]),
                            "c1": sum(1 for c in cases if c["c1"]["stranded_text_ids"])},
    "stranded_text_ids": {"c0": sum(len(c["c0"]["stranded_text_ids"]) for c in cases),
                          "c1": sum(len(c["c1"]["stranded_text_ids"]) for c in cases)},
    "min_omitted_objects_total": {"c0": tot("c0", "min_omitted_objects"), "c1": tot("c1", "min_omitted_objects")},
    "gold_in_menu_not_delivered_total": {"c0": sum(len(c["c0"]["gold_in_menu_not_delivered"]) for c in cases),
                                         "c1": sum(len(c["c1"]["gold_in_menu_not_delivered"]) for c in cases)},
    "physical": {arm: {"items_total": tot(arm, "items"), "bytes_total": tot(arm, "bytes"), "tokens_total": tot(arm, "tokens"),
                       "attachments_packed_total": tot(arm, "attachments_packed"),
                       "attachment_bytes_total": tot(arm, "attachment_bytes"),
                       "irrelevant_attachment_bytes_total": tot(arm, "irrelevant_attachment_bytes"),
                       "mean_items_per_query": round(mean(c[arm]["items"] for c in cases), 3)} for arm in ("c0", "c1")},
    "oracle_feasible_queries": sum(1 for c in cases if c["oracle_feasible"]),
    "oracle_feasible_but_c0_failed": sum(1 for c in fail0 if c["oracle_feasible"]),
    "oracle_feasible_but_c1_failed": sum(1 for c in fail1 if c["oracle_feasible"]),
    "attachment_free_queries": len(att_free), "attachment_free_identical": att_free_identical,
    "attachment_cases": len(att_cases), "c0_attachment_starvation_cases": len(starved0), "c1_attachment_starvation_cases": len(starved1),
    "gen03_replay_failures": gen03_failures, "c0_failures": replay_c0_failures,
    "gen03_replay_all_match": all(r["matches"] for r in replay),
    "completion_control_queries": len(completion_control),
    "mutation_all_equal": mut_all_equal,
    "timing": raw["timing"],
}

out = {"schema": "genesis.v4_04c01.analysis/v1", "packet": packet["packet_id"] if "packet_id" in packet else "gen00-t1-diagnostic-ge-v02",
       "summary": summary, "gen03_replay": replay, "cases": cases}
(HERE / "C_ARMS_ANALYSIS.json").write_text(json.dumps(out, indent=1), encoding="utf-8", newline="\n")
print(json.dumps({k: v for k, v in summary.items() if k != "timing"}, indent=1))
print("TIMING", json.dumps(summary["timing"]))
