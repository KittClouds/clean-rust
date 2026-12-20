#!/usr/bin/env python3
"""GEN-V4-SCALE-S1c 100K mixed preflight summary: rotated process repeats, three per build, five sweeps.
Writes V4_SCALE_S1C_100K_PREFLIGHT_SUMMARY_V01.json. Descriptive; not an overhead baseline claim."""
import json, statistics
from pathlib import Path
BASE = Path(r"C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1c")
RAW = BASE / "raw"
ARMS = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"]
ELIG = ["elig_entry_gap", "elig_scan_incl_mindf_and_candidate_construction", "elig_pre_scoring_sort",
        "elig_inventory_and_prerank", "elig_cap_and_depth_truncation", "elig_post_pool_intent_and_revmax"]
TRAV = ["trav_group_class_empty", "trav_group_class_singleton_nonadditive", "trav_group_class_multi_nonadditive",
        "trav_group_class_additive_present", "trav_loop_residual_unassigned"]
def arm(doc, name):
    return next(a for a in doc["timing"]["arms"] if a["arm"] == name)
out = {"schema": "genesis_v4_scale_s1c.100k_preflight_summary/v1", "regime": "mixed", "docs": 100000,
       "protocol": "three process repeats per build, one repeat x five sweeps each, rotated build and arm order",
       "classification": "RESOURCE_PREFLIGHT_DESCRIPTIVE", "arms": {}}
docs = {}
for b in ["c0", "c1", "c2"]:
    for r in range(3):
        docs[(b, r)] = json.loads((RAW / f"scale100k_mixed_{b}_rep{r}.json").read_text(encoding="utf-8"))
for an in ARMS:
    e = {}
    for b in ["c0", "c1", "c2"]:
        p50 = [arm(docs[(b, r)], an)["acquire_by_repeat"][0]["acquire"]["p50_us"] for r in range(3)]
        e[b] = {"acquire_p50_us_per_repeat": p50, "median": statistics.median(p50)}
    base = e["c0"]["acquire_p50_us_per_repeat"]
    for b in ["c1", "c2"]:
        cur = e[b]["acquire_p50_us_per_repeat"]
        e[b]["overhead_pct_per_repeat"] = [100 * (c / x - 1) for c, x in zip(cur, base)]
    if an == "A2_exhaustive":
        e["c1_parts_share_p50_per_repeat"] = {}
        for p in ELIG + TRAV:
            src = ELIG if p in ELIG else TRAV
            vals = []
            for r in range(3):
                a = arm(docs[("c1", r)], an)
                key = "s1c_eligibility_parts_us" if p in ELIG else "s1c_traversal_parts_us"
                vals.append(a[key][f"{p}_paired_share_of_acquire"]["p50_us"])
            e["c1_parts_share_p50_per_repeat"][p] = vals
        ct = arm(docs[("c2", 0)], an)["counting_pass_rows"]
        m = statistics.mean
        e["c2_mean_per_query"] = {
            "touched": m(r["s1c"]["eligibility"]["touched_documents_examined"] for r in ct),
            "mindf_calls": m(r["s1c"]["eligibility"]["mindf_calls"] for r in ct),
            "eligible_before_cap": m(r["s1c"]["eligibility"]["eligible_before_cap"] for r in ct),
            "winner_reset_bytes_logical": m(r["s1c"]["traversal"]["winner_reset_bytes_logical"] for r in ct),
        }
    out["arms"][an] = e
    print(an, {b: [round(x) for x in e[b]["acquire_p50_us_per_repeat"]] for b in ["c0", "c1", "c2"]})
out["digest_check_all_builds_equal"] = len({arm(docs[(b, r)], "A2_exhaustive")["counting_pass_rows"][0]["snapshot_fnv64"] for b in ["c0","c1","c2"] for r in range(3)}) == 1
out["input_passage_digest"] = docs[("c0", 0)]["input"]["passage_digest_fnv64"]
with open(BASE / "V4_SCALE_S1C_100K_PREFLIGHT_SUMMARY_V01.json", "w", encoding="utf-8", newline="\n") as f:
    json.dump(out, f, indent=2)
print("digests_equal", out["digest_check_all_builds_equal"])
