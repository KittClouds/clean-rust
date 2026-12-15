"""Claims ledger: every claim in the report is tested against the raw result files.
Writes results/claims.json and docs/CLAIMS.md.  usage: python -I -B scripts/claims.py (from the campaign folder)
"""
import json, statistics as st, collections
from pathlib import Path

camp = Path.cwd()
L = lambda p: json.loads((camp / p).read_text(encoding="utf-8"))


def cells(d, arms):
    g = collections.defaultdict(lambda: collections.defaultdict(list))
    for r in d["rows"]:
        for a in r["arms"]:
            if a["arm"] in arms:
                g[(r["spec"], r["e"])][a["arm"]].append(a["ms"])
    return {k: {a: st.median(v[a]) for a in v} for k, v in g.items()}


claims = []


def claim(cid, text, source, fn):
    try:
        ok, observed = fn()
    except Exception as e:  # a claim whose evidence cannot be computed is not held
        ok, observed = False, f"evidence error: {e!r}"
    claims.append({"id": cid, "claim": text, "source": source, "observed": observed, "evidence_matches": bool(ok),
                   "verdict": "held" if ok else "rejected"})


sd, pd = L("results/s2/search-dev.json"), L("results/s2/planner-dev.json")
cen = L("results/s2/census-dev.json")
claim("C01", "Every exact arm returned the exhaustive ranking bit-for-bit, with a valid floor, on every development query.",
      "results/s2/search-dev.json, results/s2/planner-dev.json", lambda: (sd["mismatches"] == 0 and pd["mismatches"] == 0,
      {"search_dev_rows": len(sd["rows"]), "planner_dev_rows": len(pd["rows"]), "mismatches": [sd["mismatches"], pd["mismatches"]]}))


def c02():
    b = cen["by_rho_ecc"]
    low = [b[k] for k in b if float(k.split(",")[1].rstrip(")")) <= 0.75]
    high = [b[k] for k in b if float(k.split(",")[0].lstrip("[")) >= 1.0]
    wl = sum(x["ball_beats_relaxed"] * x["n"] for x in low) / sum(x["n"] for x in low)
    wh = sum(x["ball_beats_relaxed"] * x["n"] for x in high) / sum(x["n"] for x in high)
    return wl >= 0.7 and wh <= 0.1, {"ball_beats_relaxed_rho_below_0.75": wl, "ball_beats_relaxed_rho_at_least_1": wh}


claim("C02", "The single competitive ball beats the relaxed scan in at least 70 % of development queries with rho_ecc = U_k/(ecc e) below 0.75, "
      "and in at most 10 % of queries with rho_ecc of 1 or more.", "results/s2/census-dev.json", c02)


def c03():
    c = cells(sd, {"exhaustive", "relaxed"})
    ex = [c[("irr8191-diffuse-w1024", e)]["exhaustive"] / c[("irr8191-diffuse-w32", e)]["exhaustive"] for e in (1.0, 0.25, 0.05, 0.01)]
    rl = [c[("irr8191-diffuse-w1024", e)]["relaxed"] / c[("irr8191-diffuse-w32", e)]["relaxed"] for e in (1.0, 0.25, 0.05, 0.01)]
    return min(ex) >= 10 and max(rl) <= 1.6, {"exhaustive_w1024_over_w32": ex, "relaxed_w1024_over_w32": rl}


claim("C03", "Going from 32 to 1024 wells multiplies the exhaustive arm's time by at least 10 and the relaxed scan's by at most 1.6 (irr8191, all scales).",
      "results/s2/search-dev.json", c03)
claim("C04", "Real GF02 span queries sit mostly in the weak regime: the median competitive-ball fraction is above one half.",
      "results/s2/census-dev.json", lambda: (cen["by_family"]["family:real"]["ball_frac_p50"] > 0.5, cen["by_family"]["family:real"]["ball_frac_p50"]))
fbq, fbc = L("results/s3/fb-quick.json"), L("results/confirm/fb.json")
claim("C05", "The First Breath angle interval held on every audited row (development quick set and confirmation) and the FOX live payload scores equal the "
      "GF07 re-encoding bit-for-bit.", "results/s3/fb-quick.json, results/confirm/fb.json",
      lambda: (sum(s["row_violations"] for s in fbq["specs"] + fbc["specs"]) == 0 and all(
          s["live_payload_check"]["bitwise_equal"] == s["live_payload_check"]["rows_compared"] for s in fbq["specs"] + fbc["specs"] if s["live_payload_check"]),
          {"row_checks": sum(s["row_checks"] for s in fbq["specs"] + fbc["specs"]), "violations": sum(s["row_violations"] for s in fbq["specs"] + fbc["specs"])}))


def c06():
    c = cells(fbc, {"relaxed", "fb_frontier128"})
    mid = c[("bin8191-diffuse-w32", 0.05)]["fb_frontier128"] / c[("bin8191-diffuse-w32", 0.05)]["relaxed"]
    fox = [c[("fox-resource-w32", e)]["fb_frontier128"] / c[("fox-resource-w32", e)]["relaxed"] for e in (1.0, 0.25, 0.05, 0.01)]
    return mid < 0.6 and min(fox) >= 1.0, {"bin8191_diffuse_e0.05": mid, "fox_all_scales": fox}


claim("C06", "The First Breath frontier pays only in the middle regime: on bin8191 diffuse at e = 0.05 it takes under 0.6 of the relaxed scan's time "
      "(confirmation), while on FOX it is never faster than the relaxed scan.", "results/confirm/fb.json", c06)
scd = L("results/s3/scope-dev.json")


def c07():
    r = [a["recall"] for row in scd["rows"] if row["frac"] == 0.001 for a in row["arms"] if a["arm"] == "fb_postfilter512"]
    return st.mean(r) < 0.5, {"mean_recall_postfilter512_at_0.1pct": st.mean(r), "n": len(r)}


claim("C07", "Post-filtering a First Breath top-512 by an admitted scope of 0.1 % loses more than half of the exact top-10 on average.", "results/s3/scope-dev.json", c07)


def c08():
    t = collections.defaultdict(list)
    for row in scd["rows"]:
        for a in row["arms"]:
            if a["arm"] == "scoped_relaxed":
                t[row["frac"]].append(a["ms"])
    return st.median(t[0.001]) <= 0.1 * st.median(t[0.5]), {f: st.median(v) for f, v in t.items()}


claim("C08", "The exact scoped scan's cost follows the admitted set: at 0.1 % admitted its median time is at most a tenth of its time at 50 %.", "results/s3/scope-dev.json", c08)
ty, tyc = L("results/s4/typed-dev.json"), L("results/confirm/typed.json")
claim("C09", "Admissible A* over the typed product graph settles fewer states than Dijkstra for every automaton and agrees on every typed distance "
      "(development and confirmation).", "results/s4/typed-dev.json, results/confirm/typed.json",
      lambda: (all(a["astar_states"] < a["dijkstra_states"] and a["distance_agreement"] == a["tasks"] for a in ty["typed"]["automata"] + tyc["typed"]["automata"]),
               [(a["automaton"], a["astar_over_dijkstra"]) for a in ty["typed"]["automata"] + tyc["typed"]["automata"]]))
claim("C10", "Using semantic similarity as authority (a beam that refuses intermediates below cosine 0.3) loses more than half of the planted bridge targets "
      "for every automaton.", "results/s4/typed-dev.json, results/confirm/typed.json",
      lambda: (all(a["beam_bridge_found"] < 0.5 * a["beam_bridge_wanted"] for a in ty["typed"]["automata"] + tyc["typed"]["automata"]),
               [(a["automaton"], a["beam_bridge_found"], a["beam_bridge_wanted"]) for a in ty["typed"]["automata"] + tyc["typed"]["automata"]]))


def task_means(d):
    agg = collections.defaultdict(list)
    for q in d["tasks"]["queries"]:
        if q["abstention"]:
            continue
        for c in q["conds"]:
            if c["cond"] != "union3_organs_check" and c["score"]["doc_recall10"] is not None:
                agg[(c["cond"], c["e"])].append(c["score"]["doc_recall10"])
    return {f"{k[0]}@{k[1]}": st.mean(v) for k, v in agg.items()}


def c11():
    m = task_means(ty)
    base = m["unanchored@0.0"]
    gain = max(v - base for k, v in m.items())
    return gain <= 0.05, {"doc_recall10": m, "best_gain_over_unanchored": gain}


claim("C11", "On the 24 non-abstention GF02 development queries, recruited and multi-hypothesis anchors raise document recall@10 by at most 0.05 over "
      "semantic order alone (structure adds little here; n = 24, no inference).", "results/s4/typed-dev.json", c11)
claim("C12", "The component union over three recruited hypotheses computed through the certified search organs equals the direct union in every check.",
      "results/s4/typed-dev.json", lambda: (all(c["equal_to_direct"] for q in ty["tasks"]["queries"] for c in q["conds"] if c["cond"] == "union3_organs_check"),
                                            sum(1 for q in ty["tasks"]["queries"] for c in q["conds"] if c["cond"] == "union3_organs_check")))
claim("C13", "Occurrences crowd: an occurrence top-10 holds a median of fewer than 10 distinct documents on the development queries.",
      "results/s4/typed-dev.json", lambda: (st.median(c["distinct_docs_in_occurrence_top10"] for c in ty["crowding"]) < 10,
                                            st.median(c["distinct_docs_in_occurrence_top10"] for c in ty["crowding"])))
pc = L("results/confirm/persist.json")


def c14():
    s = pc["stale_outsider"]["steps"]
    a0, b0 = s[0]["truth"][0][0], s[0]["floor"]
    b1, last = s[1]["truth_floor"], s[2]
    ok = abs(a0 - 1.079444) < 1e-5 and abs(b0 - 3.605551) < 1e-5 and abs(b1 - 2.098889) < 1e-5 and abs(last["truth_floor"] - 2.6) < 1e-6 \
        and last["truth"][0][1] == 1 and last["frontier_ok"] and not last["stale_ok"]
    return ok, {"A": a0, "B": b0, "B_after_remote_decrease": b1, "A_after_removal": last["truth_floor"], "frontier_ok": last["frontier_ok"], "stale_ok": last["stale_ok"]}


claim("C14", "The stale-outsider sequence reproduces: A = 1.079444 wins over B = 3.605551; a remote decrease takes B to 2.098889; after A's well is removed "
      "(A = 2.6) B wins; the outsider frontier returns B and the stale control returns A.", "results/confirm/persist.json", c14)


def c15():
    eng = lambda r, n: next(x for x in r["engines"] if x["engine"] == n)
    bad = sum(eng(r, n)["wrong_reads"] + eng(r, n)["floor_violations"] for r in pc["lifecycle"] for n in ("stateless", "immune", "frontier"))
    stale = sum(eng(r, "frontier_stale")["wrong_reads"] for r in pc["lifecycle"])
    latest = sum(eng(r, "immune_latest")["wrong_reads"] for r in pc["lifecycle"])
    return bad == 0 and stale > 0 and latest > 0, {"core_wrong_or_floor": bad, "stale_wrong": stale, "latest_only_wrong": latest, "cells": len(pc["lifecycle"])}


claim("C15", "In the confirmation lifecycle runs the stateless, immune and frontier engines returned no wrong read and no invalid floor, while both broken "
      "engines (stale frontier, latest-entry-only reader) returned wrong rankings.", "results/confirm/persist.json", c15)


ph = L("results/posthoc/motion-a008.json")


def kinds():
    agg = collections.defaultdict(lambda: [0, 0])
    for m in ph["motion"]:
        for k, v in m["by_kind"].items():
            agg[k][0] += v["moves"]
            agg[k][1] += v["reused"]
    return agg


def c16():
    k = kinds()
    share = k["structural"][1] / k["structural"][0]
    return share > 0.2, {"structural_moves": k["structural"], "share": share}


claim("C16", "A certified ranking survives a one-edge structural move of the query in more than 20 % of moves (as first read from the confirmation; "
      "tested on the post-hoc move-kind split).", "results/posthoc/motion-a008.json", c16)


def c21():
    k = kinds()
    bad = sum(m["wrong"] + m["floor_violations"] for m in ph["motion"])
    ok = bad == 0 and k["structural"][1] == 0 and k["both"][1] == 0 and k["semantic"][1] <= 0.01 * k["semantic"][0] and k["null"][1] == k["null"][0]
    return ok, {k2: v for k2, v in k.items()} | {"wrong_or_floor": bad}


claim("C21", "Query-motion reuse is sound but almost never fires: post hoc, no one-edge or combined move and under 1 % of semantic moves kept the certificate; "
      "only null moves were reused.", "results/posthoc/motion-a008.json", c21)
claim("C17", "The Search Study II companion archive replays: identical work counters and controls; U differs by at most 7 ulp in 27 of 320 rows.",
      "results/s0/companion-replay/replay-compare.txt",
      lambda: ((t := (camp / "results/s0/companion-replay/replay-compare.txt").read_text()).find("non-timing fields differing 27 fields ['U']") >= 0 and "max ulps in U 7.0" in t, t.strip()))
gt = L("results/s0/gf06-timing.json")["summary"]
claim("C18", "GF06's 9-50x is the per-edit serve ratio of immunity over the front-built lower-bound cache on n = 100k central and mixed loads; the lifecycle "
      "ratio on the same loads is 5-8x.", "results/s0/gf06-timing.json",
      lambda: (9 <= gt["immune_over_lower_front_serve_n100k_central_mixed"][0] and gt["immune_over_lower_front_serve_n100k_central_mixed"][1] <= 51
               and 5 <= gt["immune_over_lower_front_lifecycle_n100k_central_mixed"][0] and gt["immune_over_lower_front_lifecycle_n100k_central_mixed"][1] <= 8,
               {k: gt[k] for k in ("immune_over_lower_front_serve_n100k_central_mixed", "immune_over_lower_front_lifecycle_n100k_central_mixed")}))
og = L("results/s0/origin-spans.json")
claim("C19", "The 444 spans GF06 refused are exactly the depth-0 spans whose hybrid rows have Poincaré radius 0; their canonical anchors are unit vectors.",
      "results/s0/origin-spans.json", lambda: (og["hybrid_zero_rows"] == og["poincare_radius_zero"] == og["depth_zero"] == 444 and og["zero_rows_equal_depth_zero"]
                                               and og["canonical_zero_rows"] == 0 and og["canonical_norm_over_origin_spans"]["min"] > 0.9999999,
                                               {k: og[k] for k in ("hybrid_zero_rows", "depth_zero", "canonical_zero_rows", "canonical_norm_over_origin_spans")}))
vd = L("results/confirm/verdict.json")
claim("C20", "All seven frozen confirmation criteria passed.", "results/confirm/verdict.json", lambda: (vd["all_passed"], vd["criteria"]))

(camp / "results/claims.json").write_text(json.dumps(claims, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
md = ["# GF07 · claims ledger", "", "Generated by `scripts/claims.py` from the raw result files. A claim is held only if its check passes on the data;",
      "otherwise it is recorded as rejected and stays in the ledger.", "", "| id | verdict | claim | source |", "|---|---|---|---|"]
md += [f"| {c['id']} | {c['verdict']} | {c['claim']} | `{c['source']}` |" for c in claims]
md += ["", "Observed values are in `results/claims.json`."]
(camp / "docs/CLAIMS.md").write_text("\n".join(md) + "\n", encoding="utf-8", newline="\n")
print(sum(c["evidence_matches"] for c in claims), "/", len(claims), "held")
for c in claims:
    print(c["id"], c["verdict"], json.dumps(c["observed"], default=str)[:220])
