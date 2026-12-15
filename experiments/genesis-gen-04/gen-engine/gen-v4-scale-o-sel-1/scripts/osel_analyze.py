import json, glob, statistics
RAW = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-sel-1/raw"
REG = {"moderate": 0.105, "mixed": 0.036, "ubiquitous": 0.060, "rare": 0.216}
KEYS = ["snapshot_fnv64","packed_fnv64","menu_len","candidate_count","inventory_fnv64","inventory_len","certificate_fnv64"]
def load(p):
    return json.load(open(p))
def rows(d):
    return {a["arm"]: a["counting_pass_rows"] for a in d["timing"]["arms"]}
def parity(pa, pb):
    A, B = rows(load(pa)), rows(load(pb))
    n = 0; mm = 0
    for arm in A:
        for x, y in zip(A[arm], B[arm]):
            for k in KEYS:
                n += 1
                mm += x[k] != y[k]
    return n, mm
def pooled_acq_p50(d):
    # mean over arms of the per-arm acquisition p50 (per process repeat)
    return statistics.mean(a["acquire"]["p50_us"] for a in d["timing"]["arms"])
def repeat_p50(d):
    return statistics.mean(a["acquire"]["p50_us"] for a in d["timing"]["arms"])
def obs_p50(d):
    return statistics.mean(a["observation_us"]["p50_us"] for a in d["timing"]["arms"])
def arm_p50s(d):
    return {a["arm"]: a["acquire"]["p50_us"] for a in d["timing"]["arms"]}
out = {}
for regime in ["moderate", "ubiquitous", "mixed", "rare", "100k_mixed"]:
    tag = "100k_mixed" if regime == "100k_mixed" else f"10k_{regime}"
    fname = "scale100k_mixed" if regime == "100k_mixed" else f"scale10k_{regime}"
    reps = {}
    tot = 0; mm = 0
    for r in range(3):
        a = load(f"{RAW}/{fname}_sel0_rep{r}.json")
        b = load(f"{RAW}/{fname}_sel1_rep{r}.json")
        n, m = parity(f"{RAW}/{fname}_sel0_rep{r}.json", f"{RAW}/{fname}_sel1_rep{r}.json")
        tot += n; mm += m
        ref, new = repeat_p50(a), repeat_p50(b)
        reps[r] = {"ref_mean_arm_p50_us": ref, "new_mean_arm_p50_us": new,
                   "reduction_pct": 100 * (ref - new) / ref,
                   "ref_obs_p50_us": obs_p50(a), "new_obs_p50_us": obs_p50(b),
                   "ref_arms": arm_p50s(a), "new_arms": arm_p50s(b)}
    signs = [reps[r]["reduction_pct"] > 0 for r in range(3)]
    thr = REG.get(regime)
    out[tag] = {"parity_fields": tot, "parity_mismatches": mm, "repeats": reps,
                "reduction_pct_median": statistics.median(reps[r]["reduction_pct"] for r in range(3)),
                "positive_repeats": sum(signs), "threshold_pct": thr * 100 if thr else None}
json.dump(out, open("C:/Users/shuga/AppData/Local/Temp/osel_analysis.json", "w"), indent=1)
for k, v in out.items():
    print(k, "parity", v["parity_fields"], "mismatch", v["parity_mismatches"],
          "median_red%", round(v["reduction_pct"] if False else v["reduction_pct_median"], 2),
          "pos_reps", v["positive_repeats"], "thr%", v["threshold_pct"])
    for r, x in v["repeats"].items():
        print("   rep", r, "ref", round(x["ref_mean_arm_p50_us"], 2), "new", round(x["new_mean_arm_p50_us"], 2),
              "red%", round(x["reduction_pct"], 2), "obs ref/new", round(x["ref_obs_p50_us"], 2), round(x["new_obs_p50_us"], 2))
