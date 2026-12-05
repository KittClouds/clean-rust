import json, statistics, os

RAW = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-mdf-1/raw"
OUT = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-mdf-1"
HIST = {"moderate": 10.5, "mixed": 3.6, "ubiquitous": 6.0, "rare": 21.6}
ORDER = {0: "mdf0,mdf1", 1: "mdf1,mdf0", 2: "mdf0,mdf1"}


def ld(p):
    return json.load(open(os.path.join(RAW, p)))


def armmap(d):
    return {a["arm"]: a for a in d["timing"]["arms"]}


def spread(vals):
    return 100.0 * (max(vals) - min(vals)) / statistics.median(vals)


def regime(prefix, thr):
    reps = []
    for r in range(3):
        a = armmap(ld(f"timing_{prefix}_mdf0_rep{r}.json"))
        b = armmap(ld(f"timing_{prefix}_mdf1_rep{r}.json"))
        ref = statistics.mean(a[k]["acquire"]["p50_us"] for k in a)
        new = statistics.mean(b[k]["acquire"]["p50_us"] for k in b)
        e2e_ref = statistics.mean(a[k]["end_to_end"]["p50_us"] for k in a)
        e2e_new = statistics.mean(b[k]["end_to_end"]["p50_us"] for k in b)
        reps.append({
            "repeat": r, "order": ORDER[r],
            "mdf0_mean_arm_acquire_p50_us": ref, "mdf1_mean_arm_acquire_p50_us": new,
            "acquire_reduction_pct": 100 * (ref - new) / ref,
            "mdf0_mean_arm_e2e_p50_us": e2e_ref, "mdf1_mean_arm_e2e_p50_us": e2e_new,
            "e2e_reduction_pct": 100 * (e2e_ref - e2e_new) / e2e_ref,
            "acquire_p95_reduction_pct_mean_arms": 100 * (statistics.mean(a[k]["acquire"]["p95_us"] for k in a) - statistics.mean(b[k]["acquire"]["p95_us"] for k in b)) / statistics.mean(a[k]["acquire"]["p95_us"] for k in a),
            "acquire_p99_reduction_pct_mean_arms": 100 * (statistics.mean(a[k]["acquire"]["p99_us"] for k in a) - statistics.mean(b[k]["acquire"]["p99_us"] for k in b)) / statistics.mean(a[k]["acquire"]["p99_us"] for k in a),
            "per_arm_acquire_p50_us": {"mdf0": {k: a[k]["acquire"]["p50_us"] for k in a}, "mdf1": {k: b[k]["acquire"]["p50_us"] for k in b}},
        })
    red = [x["acquire_reduction_pct"] for x in reps]
    refs = [x["mdf0_mean_arm_acquire_p50_us"] for x in reps]
    news = [x["mdf1_mean_arm_acquire_p50_us"] for x in reps]
    med = statistics.median(red)
    pos = sum(v > 0 for v in red)
    neg = sum(v < 0 for v in red)
    ref_sp = spread(refs)
    new_sp = spread(news)
    if thr is None:
        thr_used = ref_sp
        thr_note = "no locked value; contemporaneous MDF-0 spread"
    else:
        thr_used = thr
        thr_note = "S1c locked value"
    if med > thr_used and pos >= 2:
        disp = "RESOLVED_IMPROVEMENT"
    elif med < -thr_used and neg >= 2 and new_sp <= thr_used:
        disp = "RESOLVED_REGRESSION"
    elif new_sp > thr_used and abs(med) > thr_used:
        disp = "MEASUREMENT_INCONCLUSIVE"
    else:
        disp = "NO_RESOLVABLE_IMPROVEMENT"
    return {"repeats": reps, "acquire_reduction_median_pct": med, "repeats_positive": pos, "repeats_negative": neg,
            "mdf0_spread_pct": ref_sp, "mdf1_spread_pct": new_sp, "threshold_pct": thr_used, "threshold_note": thr_note,
            "disposition": disp,
            "e2e_reduction_median_pct": statistics.median(x["e2e_reduction_pct"] for x in reps)}


result = {"schema": "genesis_v4_scale_o_mdf_1.timing_results/v1",
          "protocol": "Pre-registered in O_MDF_1_LOCK_V01.md. Three process repeats per build with rotated build order and arm rotation; five sweeps per process; statistic = mean over five arms of per-arm acquisition p50.",
          "regimes": {}}
for name, pref, thr in [("10k_moderate", "moderate", HIST["moderate"]), ("10k_ubiquitous", "ubiquitous", HIST["ubiquitous"]),
                        ("10k_mixed", "mixed", HIST["mixed"]), ("10k_rare", "rare", HIST["rare"]),
                        ("100k_mixed", "100k_mixed", None)]:
    result["regimes"][name] = regime(pref, thr)
json.dump(result, open(os.path.join(OUT, "O_MDF_1_TIMING_RESULTS_V01.json"), "w"), indent=1)
for k, v in result["regimes"].items():
    print(k, v["disposition"], "median_acq_red", round(v["acquire_reduction_median_pct"], 2), "e2e_med", round(v["e2e_reduction_median_pct"], 2),
          "thr", round(v["threshold_pct"], 2), "mdf0_sp", round(v["mdf0_spread_pct"], 2), "mdf1_sp", round(v["mdf1_spread_pct"], 2),
          "pos", v["repeats_positive"], "neg", v["repeats_negative"])
    print("   repeats", [round(x["acquire_reduction_pct"], 2) for x in v["repeats"]])
