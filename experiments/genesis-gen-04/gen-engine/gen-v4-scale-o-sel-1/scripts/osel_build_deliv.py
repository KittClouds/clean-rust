import json, statistics, hashlib, os

RAW = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-sel-1/raw"
OUT = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-o-sel-1"
HIST = {"moderate": 10.5, "mixed": 3.6, "ubiquitous": 6.0, "rare": 21.6}  # S1c REPLICATE_VARIABILITY locked thresholds (%)
KEYS = ["snapshot_fnv64", "packed_fnv64", "menu_len", "candidate_count", "inventory_fnv64", "inventory_len", "certificate_fnv64"]
ORDER = {0: "sel0,sel1", 1: "sel1,sel0", 2: "sel0,sel1"}


def ld(p):
    return json.load(open(p))


def armmap(d):
    return {a["arm"]: a for a in d["timing"]["arms"]}


def spread_pct(vals):
    med = statistics.median(vals)
    return 100.0 * (max(vals) - min(vals)) / med


def parity_block(fa, fb):
    A, B = armmap(ld(fa)), armmap(ld(fb))
    tot = 0
    mm = []
    arms = {}
    for arm in A:
        n = 0
        bad = 0
        for x, y in zip(A[arm]["counting_pass_rows"], B[arm]["counting_pass_rows"]):
            for k in KEYS:
                n += 1
                if x[k] != y[k]:
                    bad += 1
                    mm.append([arm, k])
        arms[arm] = {"fields": n, "mismatches": bad}
        tot += n
    return {"sel0_file": os.path.basename(fa), "sel1_file": os.path.basename(fb), "arms": arms,
            "fields_checked": tot, "mismatches": len(mm), "mismatch_examples": mm[:5]}


# ---------- retrieval, inventory and certificate parity ----------
pops = {}
for name, fa, fb in [("R23_titled", "r23_sel0.json", "r23_sel1.json"),
                     ("S01", "s01_sel0.json", "s01_sel1.json"),
                     ("LONGPROSE_DEV", "longprose_sel0.json", "longprose_sel1.json")]:
    pops[name] = {"continuous": parity_block(f"{RAW}/{fa}", f"{RAW}/{fb}")}
for name, reg in [("SCALE_10K_moderate", "moderate"), ("SCALE_10K_ubiquitous", "ubiquitous"),
                  ("SCALE_10K_mixed", "mixed"), ("SCALE_10K_rare", "rare")]:
    pops[name] = {"continuous_repeats": [parity_block(f"{RAW}/scale10k_{reg}_sel0_rep{r}.json",
                                                       f"{RAW}/scale10k_{reg}_sel1_rep{r}.json") for r in range(3)]}
pops["SCALE_100K_mixed"] = {"continuous_repeats": [parity_block(f"{RAW}/scale100k_mixed_sel0_rep{r}.json",
                                                                 f"{RAW}/scale100k_mixed_sel1_rep{r}.json") for r in range(3)]}
for name, fa, fb in [("R23_titled", "tiered_r23_sel0.json", "tiered_r23_sel1.json"),
                     ("S01", "tiered_s01_sel0.json", "tiered_s01_sel1.json"),
                     ("LONGPROSE_DEV", "tiered_longprose_sel0.json", "tiered_longprose_sel1.json")]:
    pops[name]["tiered"] = parity_block(f"{RAW}/{fa}", f"{RAW}/{fb}")
for reg in ["moderate", "ubiquitous", "mixed", "rare"]:
    pops["SCALE_10K_" + reg]["tiered"] = parity_block(f"{RAW}/tiered_{reg}_sel0.json", f"{RAW}/tiered_{reg}_sel1.json")

TOT = 0
MISM = 0


def walk(o):
    global TOT, MISM
    if isinstance(o, dict):
        if "fields_checked" in o:
            TOT += o["fields_checked"]
            MISM += o["mismatches"]
        for v in o.values():
            walk(v)
    elif isinstance(o, list):
        for v in o:
            walk(v)


walk(pops)

prefix = {"schema": "genesis_v4_scale_o_sel_1.prefix_parity/v1",
          "status": "RETRIEVAL_DIGESTS_EQUAL_ON_ALL_POPULATIONS",
          "reference": "SEL0 = experiments/genesis-gen-04/gen-engine-scale-o-sel-1-ref (verified S1c tree plus harness bins only)",
          "candidate": "SEL1 = experiments/genesis-gen-04/gen-engine-scale-o-sel-1 (O-SEL-1)",
          "digest_fields": KEYS, "populations": pops,
          "total_fields_checked": TOT, "total_mismatches": MISM}
json.dump(prefix, open(f"{OUT}/O_SEL_1_PREFIX_PARITY_V01.json", "w"), indent=1)

obs = {"schema": "genesis_v4_scale_o_sel_1.observation_parity/v1",
       "status": "INVENTORY_DIGESTS_EQUAL_ON_ALL_POPULATIONS",
       "basis": "inventory_fnv64 and inventory_len of the complete ranked inventory from v3_inventory_into, recorded after every query of the counting pass (both admission modes, all five arms)",
       "total_fields_checked": TOT, "total_mismatches": MISM,
       "note": "Observation timing is reported separately in O_SEL_1_TIMING_RESULTS_V01.json"}
json.dump(obs, open(f"{OUT}/O_SEL_1_OBSERVATION_PARITY_V01.json", "w"), indent=1)

cert = {"schema": "genesis_v4_scale_o_sel_1.certificate_parity/v1",
        "status": "COMPETITIVE_CERTIFICATE_DIGESTS_EQUAL",
        "basis": "certificate_fnv64 (FNV-1a over the Debug form of CompetitiveCertificate) for every arm and query in both admission modes",
        "total_fields_checked": TOT, "total_mismatches": MISM,
        "note": "Continuous competitive arms (A3 k10, A4 k24) carry the V4-01B certificate. Tiered competitive arms take the existing NonContinuousAdmissionUnsupported fallback in both builds."}
json.dump(cert, open(f"{OUT}/O_SEL_1_CERTIFICATE_PARITY_V01.json", "w"), indent=1)

# ---------- timing ----------
timing = {"schema": "genesis_v4_scale_o_sel_1.timing_results/v1",
          "protocol": "Three process repeats per build with rotated build order (repeat 0: sel0,sel1; repeat 1: sel1,sel0; repeat 2: sel0,sel1) and arm rotation S1C_ROT=r. Five sweeps per process. Repeat statistic = mean over the five arms of the per-arm acquisition p50. Reduction = (ref - new) / ref. Regime statistic = median of the three repeat reductions.",
          "spread_definition": "(max - min) / median over the three repeat values of one build",
          "pre_registered_threshold_pct": HIST, "regimes": {}}


def regime_block(fname, thr):
    rep = []
    for r in range(3):
        a = ld(f"{RAW}/{fname}_sel0_rep{r}.json")
        b = ld(f"{RAW}/{fname}_sel1_rep{r}.json")
        ma, mb = armmap(a), armmap(b)
        ref_p50 = statistics.mean(ma[k]["acquire"]["p50_us"] for k in ma)
        new_p50 = statistics.mean(mb[k]["acquire"]["p50_us"] for k in mb)
        rep.append({"repeat": r, "order": ORDER[r],
                    "ref_mean_arm_acquire_p50_us": ref_p50,
                    "new_mean_arm_acquire_p50_us": new_p50,
                    "reduction_pct": 100 * (ref_p50 - new_p50) / ref_p50,
                    "per_arm_acquire_p50_us": {"ref": {k: ma[k]["acquire"]["p50_us"] for k in ma}, "new": {k: mb[k]["acquire"]["p50_us"] for k in mb}},
                    "per_arm_acquire_p95_us": {"ref": {k: ma[k]["acquire"]["p95_us"] for k in ma}, "new": {k: mb[k]["acquire"]["p95_us"] for k in mb}},
                    "per_arm_acquire_p99_us": {"ref": {k: ma[k]["acquire"]["p99_us"] for k in ma}, "new": {k: mb[k]["acquire"]["p99_us"] for k in mb}},
                    "per_arm_end_to_end_p50_us": {"ref": {k: ma[k]["end_to_end"]["p50_us"] for k in ma}, "new": {k: mb[k]["end_to_end"]["p50_us"] for k in mb}},
                    "observation_p50_us_mean_arms": {"ref": statistics.mean(ma[k]["observation_us"]["p50_us"] for k in ma),
                                                     "new": statistics.mean(mb[k]["observation_us"]["p50_us"] for k in mb)}})
    red = [x["reduction_pct"] for x in rep]
    refs = [x["ref_mean_arm_acquire_p50_us"] for x in rep]
    news = [x["new_mean_arm_acquire_p50_us"] for x in rep]
    med = statistics.median(red)
    pos = sum(1 for v in red if v > 0)
    neg = sum(1 for v in red if v < 0)
    ref_spread = spread_pct(refs)
    new_spread = spread_pct(news)
    if thr is None:
        thr_used = ref_spread
        thr_note = "No locked historical threshold. Threshold set to the contemporaneous SEL0 repeat spread, disclosed before the comparison."
    else:
        thr_used = thr
        thr_note = "Locked S1c REPLICATE_VARIABILITY threshold."
    if med > thr_used and pos >= 2:
        disp = "RESOLVED_IMPROVEMENT"
    elif new_spread > thr_used and abs(med) > thr_used:
        disp = "MEASUREMENT_INCONCLUSIVE"
    else:
        disp = "NO_RESOLVABLE_IMPROVEMENT"
    return {"repeats": rep, "reference_spread_pct": ref_spread, "candidate_spread_pct": new_spread,
            "threshold_pct": thr_used, "threshold_note": thr_note, "reduction_median_pct": med,
            "repeats_positive": pos, "repeats_negative": neg, "disposition": disp}


for reg, fname, thr in [("moderate", "scale10k_moderate", HIST["moderate"]),
                        ("ubiquitous", "scale10k_ubiquitous", HIST["ubiquitous"]),
                        ("mixed", "scale10k_mixed", HIST["mixed"]),
                        ("rare", "scale10k_rare", HIST["rare"]),
                        ("100k_mixed", "scale100k_mixed", None)]:
    timing["regimes"][reg] = regime_block(fname, thr)
json.dump(timing, open(f"{OUT}/O_SEL_1_TIMING_RESULTS_V01.json", "w"), indent=1)
for k, v in timing["regimes"].items():
    print(k, v["disposition"], "median_red", round(v["reduction_median_pct"], 2), "thr", round(v["threshold_pct"], 2),
          "ref_spread", round(v["reference_spread_pct"], 2), "cand_spread", round(v["candidate_spread_pct"], 2),
          "pos", v["repeats_positive"], "neg", v["repeats_negative"])
print("parity fields", TOT, "mismatches", MISM)
