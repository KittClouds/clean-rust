"""Scores the frozen AD-DF-03 prediction ledger (PREDICTIONS-FROZEN-AD3.md). Thresholds are frozen; do not edit after the freeze.

    python -B analysis3/check_predictions3.py --screen a.json[,b.json] --contrast c.json --rename r.json
           --resume p1.json,p2.json,... --calibration cal.json --out out.json
"""
import json
import math
import pathlib
import statistics
import sys
from collections import defaultdict

T975 = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262, 10: 2.228, 12: 2.179,
        15: 2.131, 19: 2.093, 20: 2.086, 30: 2.042}
DELTA_MAIN, DELTA_RES = 0.05, 0.25


def tcrit(df):
    for k in sorted(T975):
        if df <= k:
            return T975[k]
    return 1.96


def ci(xs):
    n = len(xs)
    m = statistics.fmean(xs)
    if n < 2:
        return m, m, m
    h = tcrit(n - 1) * statistics.stdev(xs) / math.sqrt(n)
    return m, m - h, m + h


def load(paths):
    rows = []
    for p in paths:
        rows += json.load(open(p, encoding="utf-8"))["rows"]
    return rows


def main(a):
    opt = lambda k: a[a.index(k) + 1] if k in a else None  # noqa: E731
    rows = load(opt("--screen").split(","))
    g = defaultdict(list)
    for r in rows:
        g[(r["V"], r["kind"])].append(r)
    res = {}

    def P(name, ok, detail):
        res[name] = {"pass": bool(ok), "detail": detail}

    def arr(rs, key, part):
        return [r["paired"][key][part]["mean"] for r in rs]

    # F1 soundness
    P("F1 every arm sound", all(x["unsound"] == 0 for r in rows for x in r["arms"].values()), {"arms_checked": sum(len(r["arms"]) for r in rows)})
    # F2 calibration and renaming
    cal = json.load(open(opt("--calibration"), encoding="utf-8"))
    ren = json.load(open(opt("--rename"), encoding="utf-8"))["rows"]
    cal_ok = all(v["size_agrees"] == v["hits"] for k, v in cal.items() if k.startswith("calibration"))
    P("F2 local comparator exact and renaming-invariant", cal_ok and all(sum(r["size_differences"].values()) == 0 for r in ren),
      {"calibration": {k: (v["hits"], v["size_agrees"]) for k, v in cal.items() if k.startswith("calibration")},
       "rename_rows": len(ren), "size_differences": sum(sum(r["size_differences"].values()) for r in ren)})
    # F3 resume
    resumes = [json.load(open(p, encoding="utf-8")) for p in (opt("--resume") or "").split(",") if p]
    P("F3 resume equals uninterrupted replay", resumes and all(all(r["resume_test"][k] for k in ("digests_equal", "acq_equal", "gaps_equal", "laws_equal", "stats_equal")) for r in resumes),
      {"resume_tests": len(resumes)})
    # F4 headroom: advantage over census on the main denominator
    d4 = {}
    ok4 = True
    for (V, kind), rs in sorted(g.items()):
        m, lo, hi = ci(arr(rs, "exp@480 vs census", "main"))
        d4[f"V{V}/{kind}"] = round(m, 4)
        ok4 &= (m <= 0.05) if kind == "natural" else (m >= 0.04)
    P("F4 main-denominator headroom (natural <= 0.05, gap-rich >= 0.04)", ok4, d4)
    # F5 resistant advantage over census
    d5 = {f"V{V}/{kind}": round(ci(arr(rs, "exp@480 vs census", "resistant"))[0], 3) for (V, kind), rs in sorted(g.items())}
    P("F5 resistant advantage over census >= 0.25", all(v >= 0.25 for v in d5.values()), d5)
    # F6 equal-budget offline: no advantage
    d6, ok6 = {}, True
    for (V, kind), rs in sorted(g.items()):
        mm, _, _ = ci(arr(rs, "exp@480 vs offline@480", "main"))
        rm, rlo, rhi = ci(arr(rs, "exp@480 vs offline@480", "resistant"))
        d6[f"V{V}/{kind}"] = (round(mm, 4), [round(rlo, 3), round(rhi, 3)])
        ok6 &= abs(mm) <= 0.03 and not (rlo > DELTA_RES)
    P("F6 no advantage over equal-budget offline discovery (|main| <= 0.03, resistant lower bound <= 0.25)", ok6, d6)
    # F7 inference at least as good
    d7, ok7 = {}, True
    for (V, kind), rs in sorted(g.items()):
        mm = ci(arr(rs, "exp@480 vs inference", "main"))[0]
        rm = ci(arr(rs, "exp@480 vs inference", "resistant"))[0]
        d7[f"V{V}/{kind}"] = (round(mm, 4), round(rm, 3))
        ok7 &= mm <= 0.02 and rm <= 0.0
    P("F7 inference-time local improver is at least as good (main <= 0.02, resistant <= 0)", ok7, d7)
    # F8 no second generation
    P("F8 no second-generation acquisition by parent rewrites", all(r["causal"]["second_generation"] == 0 for r in rows),
      {"max": max(r["causal"]["second_generation"] for r in rows)})
    # F9 acquisition-time dependency (budgeted rediscovery)
    d9, ok9 = {}, True
    for (V, kind), rs in sorted(g.items()):
        if kind != "gaprich":
            continue
        mm = ci(arr(rs, "exp@480 vs exp-gap-without-learned", "main"))[0]
        rm = ci(arr(rs, "exp@480 vs exp-gap-without-learned", "resistant"))[0]
        d9[f"V{V}/{kind}"] = (round(mm, 4), round(rm, 3))
        ok9 &= mm >= 0.01 and rm >= 0.5
    P("F9 learned rewrites matter during acquisition under the budget (gap-rich: main >= 0.01, resistant >= 0.5)", ok9, d9)
    # F10 diagnostics
    d10, ok10 = {}, True
    for (V, kind), rs in sorted(g.items()):
        nc = ci(arr(rs, "exp@480 vs exp-nocensus", "main"))[0]
        wh = ci(arr(rs, "exp@480 vs exp-whole", "resistant"))[0]
        rw = ci(arr(rs, "exp@480 vs exp-raw", "resistant"))[0]
        d10[f"V{V}/{kind}"] = (round(nc, 3), round(wh, 3), round(rw, 3))
        ok10 &= (nc >= 2.0 if kind == "gaprich" else nc >= 0.0) and wh >= 0.25 and rw >= 0.0
    P("F10 diagnostics ordering (no-census worse; whole-pair worse by >= 0.25 resistant; raw-pair not better)", ok10, d10)
    # F11 contrast
    con = defaultdict(list)
    for r in json.load(open(opt("--contrast"), encoding="utf-8"))["rows"]:
        con[r["V"]].append(r)
    d11, ok11 = {}, True
    for V, rs in sorted(con.items()):
        D = ci([r["D"] for r in rs])
        G = ci([r["D_vs_generic_offline"] for r in rs])
        d11[f"V{V}"] = {"D": [round(x, 3) for x in D], "D_vs_generic": [round(x, 3) for x in G]}
        ok11 &= D[0] >= 1.0 and D[1] > 0.5 and abs(G[0]) <= 0.5 and G[1] <= 0.0 <= G[2]
    P("F11 history-specific capability (D >= 1.0, lower > 0.5) without advantage over generic offline (|mean| <= 0.5, interval contains 0)", ok11, d11)
    # F12 lifecycle crossover vs inference (wall seconds)
    d12, ok12 = {}, True
    for (V, kind), rs in sorted(g.items()):
        H = "480"
        acq = statistics.fmean(r["acq_exp"]["cpu"] for r in rs)
        e = statistics.fmean(r["arms"][f"exp@{H}"]["run_cpu_main"] for r in rs)
        i = statistics.fmean(r["arms"]["inference"]["run_cpu_main"] for r in rs)
        n_t = 9 * 40  # nine families x 40 targets in the main denominator
        x = (acq / ((i - e) / n_t)) if i > e else None
        d12[f"V{V}/{kind}"] = None if x is None else round(x)
        if kind == "natural":
            ok12 &= x is not None and x < 50_000
    P("F12 natural-history acquisition amortises against inference-time search within 50,000 targets (wall clock)", ok12, d12)
    # F13 horizon
    d13, ok13 = {}, True
    for (V, kind), rs in sorted(g.items()):
        diffs = [r["arms"]["exp@120"]["resistant_mean"] - r["arms"]["exp@480"]["resistant_mean"] for r in rs]
        d13[f"V{V}/{kind}"] = (round(statistics.fmean(diffs), 3), sum(x >= 0 for x in diffs) / len(diffs))
        ok13 &= statistics.fmean(diffs) >= 0 and sum(x >= 0 for x in diffs) / len(diffs) >= 0.9
    P("F13 experience does not degrade with horizon (resistant size at 480 <= at 120 in >= 90% of histories)", ok13, d13)
    # F14 overlap
    o_e = max(statistics.fmean(r["overlap_mean"]["exact"] for r in rs) for rs in g.values())
    o_r = max(statistics.fmean(r["overlap_mean"]["renaming"] for r in rs) for rs in g.values())
    P("F14 exact overlap <= 0.01 and renaming overlap <= 0.05 (group means)", o_e <= 0.01 and o_r <= 0.05, {"exact": round(o_e, 4), "renaming": round(o_r, 4)})
    # F15 resources
    peak = max(r["snapshots"]["480"]["peak_rss_bytes"] for r in rows)
    slow = max(r["history_seconds"] for r in rows)
    P("F15 within caps (history <= 300 s, peak RSS <= 2 GB)", slow <= 300 and peak <= 2e9, {"max_history_seconds": slow, "peak_rss_mb": round(peak / 1e6)})
    # F16 claim: advantage over census AND strongest matched non-experience method at the frozen margins
    d16, any_claim = {}, False
    for (V, kind), rs in sorted(g.items()):
        lows = []
        for B in ("census", "inference", "offline@480"):
            lows.append(ci(arr(rs, f"exp@480 vs {B}", "main"))[1])
        claim = all(l > DELTA_MAIN for l in lows)
        d16[f"V{V}/{kind}"] = {"t95_lower_bounds": [round(x, 4) for x in lows], "claim": claim}
        any_claim |= claim
    P("F16 the frozen experience-advantage claim is NOT supported in any group", not any_claim, d16)
    out = {"passed": sum(v["pass"] for v in res.values()), "total": len(res), "predictions": res,
           "margins": {"main": DELTA_MAIN, "resistant": DELTA_RES}}
    pathlib.Path(opt("--out")).write_text(json.dumps(out, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    for k, v in res.items():
        print("PASS" if v["pass"] else "FAIL", k, json.dumps(v["detail"], default=str)[:230])
    print(out["passed"], "/", out["total"])


if __name__ == "__main__":
    main(sys.argv)
