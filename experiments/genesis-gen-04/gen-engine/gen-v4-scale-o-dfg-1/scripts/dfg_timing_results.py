import json, statistics, os

RAW = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-dfg-1/raw"
OUT = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-dfg-1"
HIST = {"moderate": 10.5, "mixed": 3.6, "ubiquitous": 6.0, "rare": 21.6}
ORDERS = {0: ["dfg0", "dfg1a", "dfg1b"], 1: ["dfg1a", "dfg1b", "dfg0"], 2: ["dfg1b", "dfg0", "dfg1a"]}


def ld(p):
    return json.load(open(os.path.join(RAW, p)))


def armmap(d):
    return {a["arm"]: a for a in d["timing"]["arms"]}


def spread(vals):
    return 100.0 * (max(vals) - min(vals)) / statistics.median(vals)


def stat(d, field, sub):
    a = armmap(d)
    return statistics.mean(a[k][field][sub] for k in a)


def disposition(red_list, ref_vals, new_vals, thr):
    med = statistics.median(red_list)
    pos = sum(v > 0 for v in red_list)
    neg = sum(v < 0 for v in red_list)
    rs = spread(ref_vals)
    ns = spread(new_vals)
    if thr is None:
        thr = rs
    if med > thr and pos >= 2:
        disp = "RESOLVED_IMPROVEMENT"
    elif med < -thr and neg >= 2 and ns <= thr:
        disp = "RESOLVED_REGRESSION"
    elif ns > thr and abs(med) > thr:
        disp = "MEASUREMENT_INCONCLUSIVE"
    else:
        disp = "NO_RESOLVABLE_IMPROVEMENT"
    return {"median_reduction_pct": med, "positive_repeats": pos, "negative_repeats": neg,
            "reference_spread_pct": rs, "candidate_spread_pct": ns, "threshold_pct": thr, "disposition": disp}


def regime_block(prefix, thr, cand):
    reps = {}
    for r in range(3):
        for b in ["dfg0", "dfg1a", "dfg1b"]:
            reps.setdefault(b, []).append(ld(f"timing_{prefix}_{b}_rep{r}.json"))
    res = {"per_repeat_order": {r: ORDERS[r] for r in range(3)}, "arms": {}}
    p50 = {}
    e2e = {}
    for b in ["dfg0", "dfg1a", "dfg1b"]:
        p50[b] = [stat(reps[b][r], "acquire", "p50_us") for r in range(3)]
        e2e[b] = [stat(reps[b][r], "end_to_end", "p50_us") for r in range(3)]
        res["arms"][b] = {"acquire_p50_mean_arms_us": p50[b], "end_to_end_p50_mean_arms_us": e2e[b],
                          "acquire_p95_mean_arms_us": [stat(reps[b][r], "acquire", "p95_us") for r in range(3)],
                          "acquire_p99_mean_arms_us": [stat(reps[b][r], "acquire", "p99_us") for r in range(3)]}
    for cb in cand:
        red = [100 * (p50["dfg0"][r] - p50[cb][r]) / p50["dfg0"][r] for r in range(3)]
        e2ered = [100 * (e2e["dfg0"][r] - e2e[cb][r]) / e2e["dfg0"][r] for r in range(3)]
        res[f"{cb}_vs_dfg0"] = disposition(red, p50["dfg0"], p50[cb], thr)
        res[f"{cb}_vs_dfg0"]["per_repeat_reduction_pct"] = red
        res[f"{cb}_vs_dfg0"]["end_to_end_median_reduction_pct"] = statistics.median(e2ered)
    # direct DFG-1B versus DFG-1A (paired; reference variability disclosed separately)
    red_ba = [100 * (p50["dfg1a"][r] - p50["dfg1b"][r]) / p50["dfg1a"][r] for r in range(3)]
    res["dfg1b_vs_dfg1a"] = disposition(red_ba, p50["dfg1a"], p50["dfg1b"], thr)
    res["dfg1b_vs_dfg1a"]["per_repeat_reduction_pct"] = red_ba
    return res


result = {"schema": "genesis_v4_scale_o_dfg_1.timing_results/v1",
          "protocol": "Pre-registered O-MDF-1 decision rule, reused unchanged. Three process repeats per build with rotated build order; five sweeps per process; statistic = mean over five arms of per-arm acquisition p50. Reduction is (reference minus candidate) over reference; positive means faster. Query preparation is inside acquisition timing.",
          "regimes": {}}
for name, pref, thr, cand in [("10k_mixed", "mixed", HIST["mixed"], ["dfg1a", "dfg1b"]),
                              ("10k_moderate", "moderate", HIST["moderate"], ["dfg1a", "dfg1b"]),
                              ("10k_ubiquitous", "ubiquitous", HIST["ubiquitous"], ["dfg1a", "dfg1b"]),
                              ("10k_rare", "rare", HIST["rare"], ["dfg1a", "dfg1b"]),
                              ("100k_mixed", "100k_mixed", None, ["dfg1a", "dfg1b"])]:
    result["regimes"][name] = regime_block(pref, thr, cand)
json.dump(result, open(os.path.join(OUT, "O_DFG_1_TIMING_RESULTS_V01.json"), "w"), indent=1)
for k, v in result["regimes"].items():
    for c in ["dfg1a", "dfg1b"]:
        d = v[f"{c}_vs_dfg0"]
        print(k, c, "vs dfg0:", d["disposition"], round(d["median_reduction_pct"], 2), "pos", d["positive_repeats"], "neg", d["negative_repeats"],
              "ref_sp", round(d["reference_spread_pct"], 1), "cand_sp", round(d["candidate_spread_pct"], 1), "e2e_med", round(d["end_to_end_median_reduction_pct"], 2))
    d = v["dfg1b_vs_dfg1a"]
    print(k, "1B vs 1A:", d["disposition"], round(d["median_reduction_pct"], 2), "pos", d["positive_repeats"], "neg", d["negative_repeats"])
