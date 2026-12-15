"""RG01 native residual forensics over frozen census outputs (read-only, offline, no GENESIS execution).

Inputs (frozen, not modified):
  outputs/pass_C.json                      instrumented per-query stage sets
  packets/v02/census_runtime_dev_v02.json  window token and byte costs, root and coordinates
  packets/v02/census_evaluator_dev_v02.json evidence quotes and their covering windows

Stage order used by the native code (verified in source):
  touched (lexical coverage) >= inventory (eligible population E) >= scored (= structural selection,
  v3_sel) >= menu >= delivered.
  Packing (pack_direct_into) iterates over the menu and admits a window only if its token count
  fits the remaining token budget and its byte length fits the remaining byte budget. The loop ends
  only when no remaining menu window fits, so an undelivered menu window with end-state room is an
  anomaly.

Outputs are written to analysis/.
"""
import json
import collections
import statistics

C = json.load(open("outputs/pass_C.json", encoding="utf-8"))
RT = json.load(open("packets/v02/census_runtime_dev_v02.json", encoding="utf-8"))
EV = json.load(open("packets/v02/census_evaluator_dev_v02.json", encoding="utf-8"))

TOKEN_BUDGET = 1500
BYTE_BUDGET = 32768
ITEM_BUDGET = 24
MENU_DEPTH = 24

win = {}
for r in RT["roots"]:
    for i, w in enumerate(r["windows"]):
        win[(r["root_id"], i)] = {
            "passage_id": w["passage_id"],
            "token_count": w["token_count"],
            "byte_len": w["byte_len"],
            "byte_start": w["byte_start"],
            "byte_end": w["byte_end"],
            "token_start": w["token_start"],
            "token_end_exclusive": w["token_end_exclusive"],
        }

queries = {}
for q in C["queries"]:
    if q["refusal"]:
        continue
    nid, form = q["qid"].split("#")
    queries[(nid, form)] = q

# Per-query native sets and budget state.
state = {}
for key, q in queries.items():
    T = {x[0] for x in q["touched"]}
    cov = {x[0]: x[1] for x in q["touched"]}
    I = set(q["inventory"])
    S = {x[0]: (x[1], x[2]) for x in q["scored"]}
    M = set(q["menu"])
    D = set(q["delivered"])
    used_tok = sum(win[(q["root"], i)]["token_count"] for i in D)
    used_bytes = sum(win[(q["root"], i)]["byte_len"] for i in D)
    state[key] = {
        "root": q["root"], "T": T, "cov": cov, "I": I, "S": S, "M": M, "D": D,
        "used_tokens": used_tok, "used_bytes": used_bytes,
        "rem_tokens": TOKEN_BUDGET - used_tok, "rem_bytes": BYTE_BUDGET - used_bytes,
        "menu_len": len(M), "scored_len": len(S), "inventory_len": len(I),
    }

# Quote evaluations.
evals = []
for n in EV["needs"]:
    for e in n["evidence_coordinates_v02"]:
        mp = e["mapping"]
        if not mp.get("quote_located"):
            continue
        W = [int(w.split("#w")[1]) for w in mp["windows"]]
        for form in ["1", "2"]:
            key = (n["need_id"], form)
            if key not in state:
                continue
            evals.append({"need_id": n["need_id"], "formulation": form, "root": n["root"],
                          "quote": e["quote"], "windows": W, "multi_window": mp["multi_window"],
                          "byte_start": mp["byte_start"], "byte_end": mp["byte_end"]})

ORDER = ["touched", "inventory", "scored", "menu", "delivered"]


def membership(st, i):
    return {
        "touched": i in st["T"],
        "inventory": i in st["I"],
        "scored": i in st["S"],
        "menu": i in st["M"],
        "delivered": i in st["D"],
    }


def first_missing(st, W):
    for stage in ORDER:
        for i in W:
            m = membership(st, i)
            if not m[stage]:
                return stage
    return None


journey = []
ledger_scored = []
ledger_delivery = []
for ev in evals:
    key = (ev["need_id"], ev["formulation"])
    st = state[key]
    fm = first_missing(st, ev["windows"])
    wins = []
    for i in ev["windows"]:
        m = membership(st, i)
        w = win[(st["root"], i)]
        row = {
            "root": st["root"], "window_index": i, "passage_id": w["passage_id"],
            "source_byte_range": [w["byte_start"], w["byte_end"]],
            "token_count": w["token_count"], "byte_len": w["byte_len"],
            "membership": m,
            "coverage_bits_touched": st["cov"].get(i),
            "scored_score_tier": (list(st["S"][i]) if i in st["S"] else None),
        }
        if m["menu"] and not m["delivered"]:
            fits_tok = w["token_count"] <= st["rem_tokens"]
            fits_bytes = w["byte_len"] <= st["rem_bytes"]
            if not fits_tok:
                reason = "token_budget_exclusion_at_end_state"
            elif not fits_bytes:
                reason = "byte_budget_exclusion_at_end_state"
            else:
                reason = "ANOMALY_fits_at_end_state_not_delivered"
            row["delivery_exclusion"] = {"reason": reason, "token_count": w["token_count"],
                                         "remaining_tokens_at_end": st["rem_tokens"],
                                         "remaining_bytes_at_end": st["rem_bytes"]}
        if m["touched"] and not m["scored"]:
            row["scored_exclusion"] = ("not_eligible" if not m["inventory"] else "eligible_not_structurally_selected")
        wins.append(row)
    entry = {
        "need_id": ev["need_id"], "formulation": ev["formulation"], "root": ev["root"],
        "quote_prefix": ev["quote"][:70], "multi_window": ev["multi_window"],
        "covering_windows": ev["windows"], "first_missing_stage": fm,
        "delivered_fully": fm is None, "windows": wins,
        "query_context": {"menu_len": st["menu_len"], "scored_len": st["scored_len"],
                          "inventory_len": st["inventory_len"], "used_tokens": st["used_tokens"],
                          "used_bytes": st["used_bytes"], "delivered_items": len(st["D"])},
    }
    journey.append(entry)
    if fm == "scored":
        ledger_scored.append(entry)
    if fm == "delivered":
        ledger_delivery.append(entry)

json.dump({"evaluations": journey, "count": len(journey),
           "denominators": {"quotes": len({(e["need_id"], e["quote"]) for e in evals}),
                            "quote_formulation": len(evals), "windows_touched_by_quotes":
                            len({(e["root"], w) for e in evals for w in e["windows"]})}},
          open("analysis/evidence_journey_atlas.json", "w", encoding="utf-8"), indent=1)
json.dump({"scored_stage_losses": ledger_scored, "count": len(ledger_scored)},
          open("analysis/scored_stage_residuals.json", "w", encoding="utf-8"), indent=1)
json.dump({"delivery_stage_losses": ledger_delivery, "count": len(ledger_delivery)},
          open("analysis/delivery_stage_residuals.json", "w", encoding="utf-8"), indent=1)

# Summaries.
print("evaluations", len(journey), "fully delivered", sum(e["delivered_fully"] for e in journey))
print("first missing", collections.Counter(e["first_missing_stage"] for e in journey))
print("scored-stage losses", len(ledger_scored), "delivery-stage losses", len(ledger_delivery))
reasons = collections.Counter()
for e in ledger_delivery:
    for w in e["windows"]:
        if "delivery_exclusion" in w:
            reasons[w["delivery_exclusion"]["reason"]] += 1
print("delivery exclusion reasons (per window in quote)", dict(reasons))
sc = collections.Counter()
for e in ledger_scored:
    for w in e["windows"]:
        if "scored_exclusion" in w:
            sc[w["scored_exclusion"]] += 1
print("scored exclusion reasons (per window in quote)", dict(sc))
print("scored-loss queries: scored_len", collections.Counter(e["query_context"]["scored_len"] for e in ledger_scored))
print("all-query scored_len distribution", collections.Counter(s["scored_len"] for s in state.values()).most_common(6))
