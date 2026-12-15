"""Geometry, formulation sensitivity, oracle feasibility and corrected stage means (offline, read-only).

Reads analysis/evidence_journey_atlas.json (written by residual_analysis.py) and the frozen packets.
Writes analysis/residual_stats.json. Does not execute GENESIS.
"""
import json
import collections
import statistics

J = json.load(open("analysis/evidence_journey_atlas.json", encoding="utf-8"))
C = json.load(open("outputs/pass_C.json", encoding="utf-8"))
RT = json.load(open("packets/v02/census_runtime_dev_v02.json", encoding="utf-8"))
EV = json.load(open("packets/v02/census_evaluator_dev_v02.json", encoding="utf-8"))

TOKEN_BUDGET = 1500
win_tok = {}
for r in RT["roots"]:
    for i, w in enumerate(r["windows"]):
        win_tok[(r["root_id"], i)] = w["token_count"]

evals = J["evaluations"]
denoms = J["denominators"]

# Denominators kept separate.
quotes_located = {(n["need_id"], e["quote"]) for n in EV["needs"] for e in n["evidence_coordinates_v02"] if e["mapping"].get("quote_located")}
needs_with_evidence = {n["need_id"] for n in EV["needs"] if any(e["mapping"].get("quote_located") for e in n["evidence_coordinates_v02"])}
needs_all = {n["need_id"] for n in EV["needs"]}

# Shared windows: windows covering more than one quote.
win_quotes = collections.defaultdict(set)
for n in EV["needs"]:
    for e in n["evidence_coordinates_v02"]:
        if not e["mapping"].get("quote_located"):
            continue
        for w in e["mapping"]["windows"]:
            root = n["root"]
            idx = int(w.split("#w")[1])
            win_quotes[(root, idx)].add((n["need_id"], e["quote"][:40]))
shared = {k: sorted(v) for k, v in win_quotes.items() if len(v) > 1}

# Formulation sensitivity at need level.
by_need = collections.defaultdict(dict)
for e in evals:
    by_need[e["need_id"]][e["formulation"]] = e
sens = collections.Counter()
for nid, forms in by_need.items():
    fully = {f: forms[f]["delivered_fully"] for f in forms}
    if set(fully.values()) == {True}:
        sens["both_formulations_delivered"] += 1
    elif set(fully.values()) == {False}:
        sens["lost_under_both_formulations"] += 1
    else:
        sens["lost_under_one_formulation_only"] += 1

# Quote-level: quote lost in one formulation, retained in the other.
qsens = collections.Counter()
quote_forms = collections.defaultdict(dict)
for e in evals:
    quote_forms[(e["need_id"], e["quote_prefix"])][e["formulation"]] = e["delivered_fully"]
for k, v in quote_forms.items():
    vals = set(v.values())
    qsens["both_delivered" if vals == {True} else "both_lost" if vals == {False} else "split_by_formulation"] += 1

# Multi-window spans.
multi = [e for e in evals if e["multi_window"]]
multi_detail = [{"need_id": e["need_id"], "formulation": e["formulation"], "windows": e["covering_windows"],
                 "delivered_fully": e["delivered_fully"], "first_missing_stage": e["first_missing_stage"],
                 "windows_membership": [w["membership"]["delivered"] for w in e["windows"]]} for e in multi]

# Oracle feasibility (upper bound, not a native policy): can the covering windows fit the budget?
oracle = []
for e in evals:
    cover_tok = sum(win_tok[(e["root"], i)] for i in e["covering_windows"])
    oracle.append({"need_id": e["need_id"], "formulation": e["formulation"], "covering_tokens": cover_tok,
                   "fits_token_budget_alone": cover_tok <= TOKEN_BUDGET, "delivered_fully": e["delivered_fully"]})
lost = [o for o in oracle if not o["delivered_fully"]]
oracle_summary = {"lost_evaluations": len(lost),
                  "lost_covering_tokens_min": min(o["covering_tokens"] for o in lost) if lost else None,
                  "lost_covering_tokens_max": max(o["covering_tokens"] for o in lost) if lost else None,
                  "lost_fit_budget_alone": sum(o["fits_token_budget_alone"] for o in lost),
                  "note": "Oracle upper bound only: covering windows of a quote fit the 1,500-token budget on their own. Not a feasible native policy; the native packer has no obligation-aware ordering."}

# Corrected stage means (documentary correction).
stage_means = {}
for k in ["touched", "inventory", "scored", "menu", "delivered"]:
    pass
ans = [q for q in C["queries"] if not q["refusal"]]
stage_means = {
    "touched": statistics.mean(len(q["touched"]) for q in ans),
    "inventory": statistics.mean(len(q["inventory"]) for q in ans),
    "scored_structural_selection": statistics.mean(len(q["scored"]) for q in ans),
    "selected": statistics.mean(len(q["selected"]) for q in ans),
    "menu": statistics.mean(len(q["menu"]) for q in ans),
    "delivered": statistics.mean(len(q["delivered"]) for q in ans),
}

out = {
    "denominators": {
        "quotes_located": len(quotes_located),
        "quote_formulation_evaluations": len(evals),
        "needs_total": len(needs_all),
        "needs_with_located_evidence": len(needs_with_evidence),
        "distinct_windows_covering_quotes": denoms["windows_touched_by_quotes"],
        "windows_shared_by_more_than_one_quote": len(shared),
    },
    "shared_windows": [{"root": k[0], "window": k[1], "quotes": v} for k, v in sorted(shared.items())],
    "need_level_formulation_sensitivity": dict(sens),
    "quote_level_formulation_sensitivity": dict(qsens),
    "multi_window_evaluations": multi_detail,
    "oracle_feasibility": oracle_summary,
    "stage_means_corrected": stage_means,
    "stage_means_correction_note": "Closeout stated touched, scored, inventory and selected had identical mean sizes. Measured means: touched %.1f, inventory %.1f, scored=selected %.1f." % (stage_means["touched"], stage_means["inventory"], stage_means["scored_structural_selection"]),
}
json.dump(out, open("analysis/residual_stats.json", "w", encoding="utf-8"), indent=1)
print(json.dumps({k: out[k] for k in ["denominators", "need_level_formulation_sensitivity", "quote_level_formulation_sensitivity", "oracle_feasibility", "stage_means_corrected"]}, indent=1))
print("shared windows:", out["shared_windows"][:6])
print("multi-window:", [(m["need_id"], m["formulation"], m["delivered_fully"], m["windows_membership"]) for m in multi_detail])
