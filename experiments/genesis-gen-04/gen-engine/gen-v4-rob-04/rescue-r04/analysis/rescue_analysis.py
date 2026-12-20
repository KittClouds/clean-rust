"""ROB-04R mechanical analysis of the four frozen arms (offline, read-only; no GENESIS execution).

Unit of analysis: quote x formulation evaluation (78 per arm, identical keys across arms).
Stage order and first-missing definition follow RG01 residual_analysis.py:
  touched >= inventory >= scored (= selected = menu) >= delivered.
"""
import collections
import json
import os
import statistics

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "outputs")
RG01 = os.path.abspath(os.path.join(ROOT, "..", "census-w1h32"))

GEOM = {
    "w256": {
        "runtime": os.path.join(RG01, "packets", "v02", "census_runtime_dev_v02.json"),
        "evaluator": os.path.join(RG01, "packets", "v02", "census_evaluator_dev_v02.json"),
    },
    "w128": {
        "runtime": os.path.join(ROOT, "packets", "w128", "census_runtime_dev_v02.json"),
        "evaluator": os.path.join(ROOT, "packets", "w128", "census_evaluator_dev_v02.json"),
    },
}
ARMS = {
    "G00": {"geom": "w256", "budget": 1500},
    "G01": {"geom": "w256", "budget": 1536},
    "G10": {"geom": "w128", "budget": 1500},
    "G11": {"geom": "w128", "budget": 1536},
}
BYTE_BUDGET = 32768
ITEM_BUDGET = 24
ORDER = ["touched", "inventory", "scored", "menu", "delivered"]


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


# ---------------------------------------------------------------- geometry packets
GW = {}
for g, paths in GEOM.items():
    rt = load(paths["runtime"])
    ev = load(paths["evaluator"])
    win = {}
    for r in rt["roots"]:
        for i, w in enumerate(r["windows"]):
            win[(r["root_id"], i)] = w
    GW[g] = {"rt": rt, "ev": ev, "win": win, "window_tokens": rt["segmentation"]["window_tokens"]}

# ---------------------------------------------------------------- evaluations (keyed identically across geometries)
def eval_keys(g):
    out = {}
    for n in GW[g]["ev"]["needs"]:
        for qi, e in enumerate(n["evidence_coordinates_v02"]):
            mp = e["mapping"]
            if not mp.get("quote_located"):
                continue
            wins = sorted(int(w.split("#w")[1]) for w in mp["windows"])
            for form in ["1", "2"]:
                out[(n["need_id"], form, qi)] = {
                    "need_id": n["need_id"], "formulation": form, "quote_index": qi,
                    "root": n["root"], "quote_prefix": e["quote"][:70], "windows": wins,
                    "multi_window": mp["multi_window"] and len(wins) > 1,
                }
    return out


EVK = {g: eval_keys(g) for g in GEOM}
assert set(EVK["w256"].keys()) == set(EVK["w128"].keys()), "evaluation keys differ across geometries"
EVAL_KEYS = sorted(EVK["w256"].keys())
assert len(EVAL_KEYS) == 78, len(EVAL_KEYS)
QUOTES = {(k[0], k[2]) for k in EVAL_KEYS}
assert len(QUOTES) == 39, len(QUOTES)
NEEDS_ALL = {n["need_id"] for n in GW["w256"]["ev"]["needs"]}
NEEDS_EVID = {k[0] for k in EVAL_KEYS}
assert len(NEEDS_ALL) == 48 and len(NEEDS_EVID) == 36

# Quote text identical across geometries (evaluator obligations unchanged).
for k in EVAL_KEYS:
    assert EVK["w256"][k]["quote_prefix"] == EVK["w128"][k]["quote_prefix"]

# ---------------------------------------------------------------- arm states
ARM_DOC = {a: load(os.path.join(OUT, f"arm_{a}.json")) for a in ARMS}


def arm_state(a):
    g = ARMS[a]["geom"]
    win = GW[g]["win"]
    doc = ARM_DOC[a]
    st = {}
    for q in doc["queries"]:
        if q["refusal"]:
            raise SystemExit(f"unexpected refusal {a} {q['qid']}")
        nid, form = q["qid"].split("#")
        rid = q["root"]
        T = {x[0] for x in q["touched"]}
        cov = {x[0]: x[1] for x in q["touched"]}
        I = set(q["inventory"])
        S = {x[0] for x in q["scored"]}
        sel = set(q["selected"])
        M = set(q["menu"])
        D = set(q["delivered"])
        tok = sum(win[(rid, i)]["token_count"] for i in D)
        byt = sum(win[(rid, i)]["byte_len"] for i in D)
        st[(nid, form)] = {
            "root": rid, "T": T, "cov": cov, "I": I, "S": S, "sel": sel, "M": M, "D": D,
            "delivered_tokens": tok, "delivered_bytes": byt, "delivered_items": len(D),
            "n_touched": len(T), "n_inventory": len(I), "n_scored": len(S), "n_selected": len(sel),
            "n_menu": len(M), "q": q,
        }
    assert len(st) == 96, len(st)
    return st


STATE = {a: arm_state(a) for a in ARMS}


def membership(s, i):
    return {"touched": i in s["T"], "inventory": i in s["I"], "scored": i in s["S"],
            "menu": i in s["M"], "delivered": i in s["D"]}


def evaluate(a, key):
    g = ARMS[a]["geom"]
    e = EVK[g][key]
    s = STATE[a][(key[0], key[1])]
    wins = e["windows"]
    first = None
    for stage in ORDER:
        if any(not membership(s, i)[stage] for i in wins):
            first = stage
            break
    n_del = sum(1 for i in wins if i in s["D"])
    if n_del == len(wins):
        outcome = "fully_delivered"
    elif n_del == 0:
        outcome = "entirely_missing"
    else:
        outcome = "partially_delivered"
    return {"outcome": outcome, "first_missing_stage": first, "covering_windows": len(wins),
            "covering_delivered": n_del, "fully": outcome == "fully_delivered"}


EVAL = {a: {k: evaluate(a, k) for k in EVAL_KEYS} for a in ARMS}

# Window-level basics per geometry.
geom_basics = {}
for g in GEOM:
    cov_windows = set()
    for k in EVAL_KEYS:
        for i in EVK[g][k]["windows"]:
            cov_windows.add((EVK[g][k]["root"], i))
    geom_basics[g] = {
        "windows_total": sum(len(r["windows"]) for r in GW[g]["rt"]["roots"]),
        "distinct_covering_windows": len(cov_windows),
        "window_tokens": GW[g]["window_tokens"],
        "multi_window_quote_forms": sum(1 for k in EVAL_KEYS if EVK[g][k]["multi_window"]),
    }

# ---------------------------------------------------------------- per-arm summary
def summarise(a):
    ev = EVAL[a]
    n = len(ev)
    fully = sum(1 for v in ev.values() if v["fully"])
    partial = sum(1 for v in ev.values() if v["outcome"] == "partially_delivered")
    missing = sum(1 for v in ev.values() if v["outcome"] == "entirely_missing")
    first = collections.Counter(v["first_missing_stage"] or "none" for v in ev.values())
    multi = [k for k in EVAL_KEYS if EVK[ARMS[a]["geom"]][k]["multi_window"]]
    multi_full = sum(1 for k in multi if ev[k]["fully"])
    # need x formulation completeness (quotes of the need all fully delivered)
    comp = {}
    for nid in NEEDS_EVID:
        for form in ["1", "2"]:
            keys = [k for k in EVAL_KEYS if k[0] == nid and k[1] == form]
            comp[(nid, form)] = all(ev[k]["fully"] for k in keys)
    both = sum(1 for nid in NEEDS_EVID if comp[(nid, "1")] and comp[(nid, "2")])
    f1 = sum(1 for k in EVAL_KEYS if k[1] == "1" and ev[k]["fully"])
    f2 = sum(1 for k in EVAL_KEYS if k[1] == "2" and ev[k]["fully"])
    st = STATE[a].values()
    qs = [s for s in st]
    deliv_tok = [s["delivered_tokens"] for s in qs]
    deliv_byt = [s["delivered_bytes"] for s in qs]
    return {
        "arm": a, "geometry": ARMS[a]["geom"], "budget_tokens": ARMS[a]["budget"],
        "evaluations": n, "fully_delivered": fully, "partially_delivered": partial,
        "entirely_missing": missing, "first_missing_stage": dict(first),
        "multi_window_evaluations": len(multi), "multi_window_fully_delivered": multi_full,
        "needs_with_evidence": len(NEEDS_EVID),
        "needs_complete_formulation_1": sum(1 for nid in NEEDS_EVID if comp[(nid, "1")]),
        "needs_complete_formulation_2": sum(1 for nid in NEEDS_EVID if comp[(nid, "2")]),
        "needs_complete_both_formulations": both,
        "fully_delivered_formulation_1": f1, "fully_delivered_formulation_2": f2,
        "no_evidence_needs_excluded_from_success": len(NEEDS_ALL - NEEDS_EVID),
        "mean_touched": statistics.mean(s["n_touched"] for s in qs),
        "mean_inventory": statistics.mean(s["n_inventory"] for s in qs),
        "mean_scored_selected_menu": statistics.mean(s["n_scored"] for s in qs),
        "mean_delivered_items": statistics.mean(s["delivered_items"] for s in qs),
        "mean_delivered_tokens": statistics.mean(deliv_tok),
        "max_delivered_tokens": max(deliv_tok),
        "max_delivered_bytes": max(deliv_byt),
        "delivery_utilisation_mean": statistics.mean(t / ARMS[a]["budget"] for t in deliv_tok),
    }


SUMMARY = {a: summarise(a) for a in ARMS}

# ---------------------------------------------------------------- paired rescue ledger vs G00
def paired(a):
    if a == "G00":
        return None
    g0, ca = EVAL["G00"], EVAL[a]
    recovered, lost, partial_gain, partial_loss = [], [], [], []
    by_root = collections.defaultdict(lambda: collections.Counter())
    by_form = collections.defaultdict(lambda: collections.Counter())
    for k in EVAL_KEYS:
        b, c = g0[k], ca[k]
        root = EVK["w256"][k]["root"]
        if not b["fully"] and c["fully"]:
            recovered.append(k)
            by_root[root]["recovered"] += 1
            by_form[k[1]]["recovered"] += 1
        if b["fully"] and not c["fully"]:
            lost.append(k)
            by_root[root]["lost"] += 1
            by_form[k[1]]["lost"] += 1
        if b["outcome"] != "fully_delivered" and c["covering_delivered"] > b["covering_delivered"]:
            partial_gain.append(k)
        if c["covering_delivered"] < b["covering_delivered"]:
            partial_loss.append(k)
    # Historical losses are the 28 G00 non-fully-delivered evaluations.
    hist = [k for k in EVAL_KEYS if not g0[k]["fully"]]
    hist_success = [k for k in EVAL_KEYS if g0[k]["fully"]]
    return {
        "arm": a,
        "historical_losses_G00": len(hist),
        "historical_losses_recovered": len(recovered),
        "historical_successes_G00": len(hist_success),
        "historical_successes_lost": len(lost),
        "gross_gains_fully_delivered": len(recovered),
        "gross_losses_fully_delivered": len(lost),
        "net_mechanical_benefit": len(recovered) - len(lost),
        "partial_coverage_increase_evaluations": len(partial_gain),
        "partial_coverage_decrease_evaluations": len(partial_loss),
        "root_distribution": {r: dict(v) for r, v in sorted(by_root.items()) if v},
        "formulation_distribution": {f: dict(v) for f, v in sorted(by_form.items())},
        "recovered_keys": [list(k) for k in recovered],
        "lost_keys": [list(k) for k in lost],
        "stage_change_counts": {
            "first_missing_before": dict(collections.Counter(g0[k]["first_missing_stage"] or "none" for k in EVAL_KEYS)),
            "first_missing_after": dict(collections.Counter(ca[k]["first_missing_stage"] or "none" for k in EVAL_KEYS)),
        },
    }


PAIRED = {a: paired(a) for a in ARMS if a != "G00"}

# ---------------------------------------------------------------- factorial (descriptive; 78 evaluations)
def fully(a):
    return sum(1 for k in EVAL_KEYS if EVAL[a][k]["fully"])


def covered_fraction(a):
    tot = sum(EVAL[a][k]["covering_windows"] for k in EVAL_KEYS)
    dl = sum(EVAL[a][k]["covering_delivered"] for k in EVAL_KEYS)
    return dl / tot


F = {a: fully(a) for a in ARMS}
factorial = {
    "fully_delivered_counts": F,
    "capacity_effect_at_w256": F["G01"] - F["G00"],
    "capacity_effect_at_w128": F["G11"] - F["G10"],
    "geometry_effect_at_1500": F["G10"] - F["G00"],
    "geometry_effect_at_1536": F["G11"] - F["G01"],
    "geometry_capacity_interaction": (F["G11"] - F["G10"]) - (F["G01"] - F["G00"]),
    "covering_window_delivery_fraction": {a: covered_fraction(a) for a in ARMS},
    "note": "Descriptive developmental comparisons on the exposed 78 evaluations. Not independent generalisation evidence. G01 changes budget and therefore the packer's normalised cost, so it is not a pure capacity intervention.",
}

# ---------------------------------------------------------------- oracle (offline, uses designated coordinates)
def oracle(a):
    g = ARMS[a]["geom"]
    rt = GW[g]["win"]
    budget = ARMS[a]["budget"]
    per_quote_menu = per_quote_unconstrained = per_quote_inventory = 0
    joint = {"menu": 0, "inventory": 0, "unconstrained": 0}
    needs_seen = set()
    rows = []
    for nid in sorted(NEEDS_EVID):
        for form in ["1", "2"]:
            s = STATE[a][(nid, form)]
            root = s["root"]
            quotes = [k for k in EVAL_KEYS if k[0] == nid and k[1] == form]

            def feas(wins, constraint_set):
                tok = sum(rt[(root, i)]["token_count"] for i in wins)
                byt = sum(rt[(root, i)]["byte_len"] for i in wins)
                return (tok <= budget and byt <= BYTE_BUDGET and len(wins) <= ITEM_BUDGET
                        and (constraint_set is None or all(i in constraint_set for i in wins)))

            qf_menu = qf_un = qf_inv = 0
            for k in quotes:
                wins = EVK[g][k]["windows"]
                if feas(wins, s["M"]):
                    per_quote_menu += 1
                    qf_menu += 1
                if feas(wins, s["I"]):
                    per_quote_inventory += 1
                    qf_inv += 1
                if feas(wins, None):
                    per_quote_unconstrained += 1
                    qf_un += 1
            union = sorted({i for k in quotes for i in EVK[g][k]["windows"]})
            j_menu = feas(union, s["M"])
            j_inv = feas(union, s["I"])
            j_un = feas(union, None)
            joint["menu"] += int(j_menu)
            joint["inventory"] += int(j_inv)
            joint["unconstrained"] += int(j_un)
            achieved = sum(1 for k in quotes if EVAL[a][k]["fully"])
            rows.append({"need_id": nid, "formulation": form, "quotes": len(quotes), "achieved_fully_delivered_quotes": achieved,
                         "union_windows": len(union), "union_tokens": sum(rt[(root, i)]["token_count"] for i in union),
                         "joint_feasible_menu": j_menu, "joint_feasible_inventory": j_inv, "joint_feasible_unconstrained": j_un})
    nq = len(EVAL_KEYS)
    return {
        "arm": a,
        "quote_form_evaluations": nq,
        "individually_feasible_menu_constrained": per_quote_menu,
        "individually_feasible_inventory_constrained": per_quote_inventory,
        "individually_feasible_unconstrained": per_quote_unconstrained,
        "native_achieved_fully_delivered": fully(a),
        "joint_feasible_need_formulation_queries_menu": joint["menu"],
        "joint_feasible_need_formulation_queries_inventory": joint["inventory"],
        "joint_feasible_need_formulation_queries_unconstrained": joint["unconstrained"],
        "need_formulation_queries": len(rows),
        "rows": rows,
        "note": "Oracle upper bound computed offline from designated coordinates and frozen menus. Joint feasibility = union of covering windows fits the arm's token and byte budgets and item limit, and lies within the menu (or inventory, or unconstrained). Not a feasible native policy.",
    }


ORACLE = {a: oracle(a) for a in ARMS}

# ---------------------------------------------------------------- resource economics (descriptive, single run)
def resources(a):
    doc = ARM_DOC[a]
    builds = doc["builds"]
    build_ns = [int(b["build_ns"]) for b in builds]
    retained = [b["alloc_after"]["live_bytes"] - b["alloc_before"]["live_bytes"] for b in builds]
    q = doc["queries"]
    acq = [int(x["ns_acquire"]) for x in q]
    sp = [int(x["ns_select_pack"]) for x in q]
    ob = [int(x["ns_observe"]) for x in q]
    return {
        "arm": a,
        "passages_total": sum(b["passages"] for b in builds),
        "index_build_ms_total": sum(build_ns) / 1e6,
        "index_live_bytes_retained_per_root_mean": statistics.mean(retained),
        "index_live_bytes_retained_total_sum_of_roots": sum(retained),
        "query_acquire_ms_mean": statistics.mean(acq) / 1e6,
        "query_select_pack_ms_mean": statistics.mean(sp) / 1e6,
        "observation_ms_mean": statistics.mean(ob) / 1e6,
        "touched_mean": SUMMARY[a]["mean_touched"],
        "inventory_mean": SUMMARY[a]["mean_inventory"],
        "structural_selection_mean": SUMMARY[a]["mean_scored_selected_menu"],
        "delivered_items_mean": SUMMARY[a]["mean_delivered_items"],
        "delivered_tokens_mean": SUMMARY[a]["mean_delivered_tokens"],
        "delivery_utilisation_mean": SUMMARY[a]["delivery_utilisation_mean"],
        "limitations": [
            "single unisolated run per arm; timings are descriptive",
            "counting allocator present in every arm (constant, unisolated overhead)",
            "private and resident memory unavailable",
            "index size is measured as allocator live-byte delta per root build, not serialised size",
        ],
    }


RESOURCES = {a: resources(a) for a in ARMS}

# ---------------------------------------------------------------- negative-data ledger (all arms)
ledger = []
for a in ARMS:
    for k in EVAL_KEYS:
        c = EVAL[a][k]
        if not c["fully"]:
            ledger.append({"arm": a, "need_id": k[0], "formulation": k[1], "quote_index": k[2],
                           "root": EVK[ARMS[a]["geom"]][k]["root"], "outcome": c["outcome"],
                           "first_missing_stage": c["first_missing_stage"],
                           "covering_windows": c["covering_windows"], "covering_delivered": c["covering_delivered"],
                           "in_G00_historical_loss": not EVAL["G00"][k]["fully"]})

# ---------------------------------------------------------------- write
os.makedirs(OUT, exist_ok=True)
def dump(name, obj):
    with open(os.path.join(OUT, name), "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=1, default=str)


dump("arm_summary.json", {"geometry_basics": geom_basics, "arms": SUMMARY})
dump("evidence_journey_comparison.json", {a: {f"{k[0]}#{k[1]}#q{k[2]}": v for k, v in EVAL[a].items()} for a in ARMS})
dump("paired_rescue_ledger.json", PAIRED)
dump("factorial_analysis.json", factorial)
dump("oracle_feasibility.json", ORACLE)
dump("resource_economics.json", RESOURCES)
dump("negative_data_ledger_rescue.json", {"rows": ledger, "count": len(ledger)})

print(json.dumps({"geometry_basics": geom_basics}, indent=1))
for a in ARMS:
    s = SUMMARY[a]
    print(a, "fully", s["fully_delivered"], "partial", s["partially_delivered"], "missing", s["entirely_missing"],
          "first", s["first_missing_stage"], "both-form needs", s["needs_complete_both_formulations"],
          "multi", s["multi_window_fully_delivered"], "/", s["multi_window_evaluations"])
for a in PAIRED:
    p = PAIRED[a]
    print(a, "recovered", p["historical_losses_recovered"], "/", p["historical_losses_G00"],
          "lost", p["historical_successes_lost"], "net", p["net_mechanical_benefit"])
print("factorial", json.dumps(factorial, indent=1))
for a in ARMS:
    o = ORACLE[a]
    print(a, "oracle indiv menu", o["individually_feasible_menu_constrained"], "joint menu", o["joint_feasible_need_formulation_queries_menu"],
          "joint unconstrained", o["joint_feasible_need_formulation_queries_unconstrained"], "achieved", o["native_achieved_fully_delivered"])
