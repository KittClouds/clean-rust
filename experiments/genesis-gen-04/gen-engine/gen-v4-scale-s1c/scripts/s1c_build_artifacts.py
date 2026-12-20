#!/usr/bin/env python3
"""GEN-V4-SCALE-S1c artifact builder.

Reads the raw outputs written by run_s1c_matrix.sh (and the 100K preflight) and writes:
  V4_SCALE_S1C_ELIGIBILITY_DECOMPOSITION_V01.json
  V4_SCALE_S1C_TRAVERSAL_DECOMPOSITION_V01.json
  V4_SCALE_S1C_REPLICATE_VARIABILITY_V01.json
  V4_SCALE_S1C_INSTRUMENTATION_OVERHEAD_V01.json
  V4_SCALE_S1C_VERIFICATION_V01.json

It writes no findings, proposal or receipt. Every number is taken from the raw files; the only
computed quantities are medians, ranges and identity checks, and each is labelled as such.
Naming: the engine's code tier 0 (cov >= floor) is reported as tier-1 candidates, and the code's
tier 1 (backfill eligible) as tier-2 eligible, matching the S1c directive wording.
"""
import json
import statistics
import sys
from pathlib import Path

BASE = Path(r"C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1c")
RAW = BASE / "raw"
S1B_FINAL = Path(r"C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine/gen-v4-scale-s1/raw/final")
REGIMES = [("moderate", 402), ("mixed", 102), ("ubiquitous", 401), ("rare", 403)]
BUILDS = ["c0", "c1", "c2"]
REPS = [0, 1, 2]
ARMS = ["A0_V3-A_K_R10", "A1_V3-AB_K_R24", "A2_exhaustive", "A3_competitive_k10", "A4_competitive_k24"]
ELIG_PARTS = [
    "elig_entry_gap",
    "elig_scan_incl_mindf_and_candidate_construction",
    "elig_pre_scoring_sort",
    "elig_inventory_and_prerank",
    "elig_cap_and_depth_truncation",
    "elig_post_pool_intent_and_revmax",
]
TRAV_PARTS = [
    "trav_group_class_empty",
    "trav_group_class_singleton_nonadditive",
    "trav_group_class_multi_nonadditive",
    "trav_group_class_additive_present",
    "trav_loop_residual_unassigned",
]
CLASSES = ["empty", "singleton_nonadditive", "multi_expansion_nonadditive", "additive_present"]
DIGEST_KEYS = ["snapshot_fnv64", "packed_fnv64", "menu_len", "candidate_count"]


def load(p):
    with open(p, encoding="utf-8") as f:
        return json.load(f)


def arm_of(doc, name):
    for a in doc["timing"]["arms"]:
        if a["arm"] == name:
            return a
    raise KeyError(name)


def med(xs):
    return statistics.median(xs) if xs else None


def spread(xs):
    if not xs:
        return None
    m = statistics.mean(xs)
    sd = statistics.stdev(xs) if len(xs) > 1 else 0.0
    return {
        "values": xs,
        "min": min(xs),
        "max": max(xs),
        "mean": m,
        "stdev": sd,
        "cv_pct": (100.0 * sd / m) if m else None,
        "range_pct_of_median": (100.0 * (max(xs) - min(xs)) / med(xs)) if med(xs) else None,
    }


def flat_s1c(s):
    out = {}
    for k, v in s["eligibility"].items():
        out[f"elig.{k}"] = v
    for k, v in s["traversal"].items():
        if k == "class_names":
            continue
        if isinstance(v, list):
            for i, x in enumerate(v):
                out[f"trav.{k}.{CLASSES[i]}"] = x
        else:
            out[f"trav.{k}"] = v
    return out


def counter_totals(doc, name):
    """Per-query counters of the C2 counting pass for one arm: totals and per-query means."""
    rows = arm_of(doc, name)["counting_pass_rows"]
    if not rows or "s1c" not in rows[0]:
        return None
    keys = list(flat_s1c(rows[0]["s1c"]).keys())
    tot = {k: 0 for k in keys}
    per_query = []
    for r in rows:
        f = flat_s1c(r["s1c"])
        per_query.append(f)
        for k in keys:
            tot[k] += f[k]
    n = len(rows)
    mean = {k: tot[k] / n for k in keys}
    # S1b coordinates from the same counting pass (for identity checks)
    s1b = []
    for r in rows:
        s1b.append(r.get("counters", {}))
    return {"queries": n, "totals": tot, "mean_per_query": mean, "per_query": per_query, "s1b_counters": s1b}


def check_counter_identities(rows_flat, s1b_rows, group_count_note):
    """Per-query exact identities. Returns (checked, failures list)."""
    fails = []
    checked = 0
    refused = []
    for qi, (f, s1b) in enumerate(zip(rows_flat, s1b_rows)):
        # Refused queries (QueryTooLarge, e.g. R23 Q43) produce no acquisition: all counters are zero and
        # the engine diagnostic is not refreshed. They are excluded from identity sums, as in S1b, and counted.
        if f["elig.touched_documents_examined"] == 0 and s1b.get("P_posting_visits", 0) == 0:
            refused.append(qi)
            continue
        checked += 1
        touched = f["elig.touched_documents_examined"]
        below = f["elig.below_floor_candidates"]
        zero = f["elig.zero_coverage_rejects"]
        rmd = f["elig.tier2_reject_mindf"]
        rvis = f["elig.tier2_reject_visible"]
        t2 = f["elig.tier2_eligible"]
        t1 = f["elig.tier1_candidates"]
        mdc = f["elig.mindf_calls"]
        if touched != t1 + below:
            fails.append((qi, "touched != tier1 + below_floor"))
        if below != zero + rmd + rvis + t2:
            fails.append((qi, "below_floor != zero + reject_mindf + reject_visible + tier2"))
        if mdc != below - zero:
            fails.append((qi, "mindf_calls != below_floor - zero_coverage"))
        if f["elig.eligible_before_cap"] != t1 + t2:
            fails.append((qi, "eligible != tier1 + tier2"))
        if f["elig.inventory_records"] != f["elig.eligible_before_cap"]:
            fails.append((qi, "inventory_records != eligible_before_cap"))
        if f["elig.touched_documents_examined"] != s1b.get("T_touched_engine"):
            fails.append((qi, "touched != engine touched"))
        P = s1b.get("P_posting_visits")
        if P is not None:
            post_sum = sum(f[f"trav.postings_by_class.{c}"] for c in CLASSES)
            if post_sum != P:
                fails.append((qi, "sum postings_by_class != P_posting_visits"))
        T = s1b.get("T_touched_first")
        if T is not None:
            ft_sum = sum(f[f"trav.first_touch_by_class.{c}"] for c in CLASSES)
            if ft_sum != T or T != touched:
                fails.append((qi, "first-touch sum != T_touched_first or != touched"))
        A = s1b.get("W_additive_accumulations")
        if P is not None and A is not None:
            nonadd = sum(f[f"trav.initial_assignments_by_class.{c}"] for c in CLASSES) + sum(
                f[f"trav.replacements_by_class.{c}"] for c in CLASSES) + sum(
                f[f"trav.rejected_competitors_by_class.{c}"] for c in CLASSES) + f["trav.literal_first_skips"]
            if nonadd != P - A:
                fails.append((qi, "initial+replacements+rejected+literal != P - additive"))
        W = f["trav.active_group_width"]
        if s1b.get("groups") is not None and W != s1b["groups"]:
            fails.append((qi, "active width != S1b groups"))
        if T is not None and f["trav.winner_reset_bytes_logical"] != T * W * (4 + 4 + 8):
            fails.append((qi, "winner reset bytes != touched_first * width * 16"))
    check_counter_identities.last_refused = refused
    return checked, fails


def main():
    out = {}
    # ---- load the 10K matrix: arm-level data keyed by (regime, build, rep) ----
    data = {}
    for regime, seed in REGIMES:
        for b in BUILDS:
            for r in REPS:
                p = RAW / f"scale10k_{regime}_{b}_rep{r}.json"
                if not p.exists():
                    sys.exit(f"missing {p}")
                data[(regime, b, r)] = load(p)

    # ---- eligibility decomposition ----
    elig = {"schema": "genesis_v4_scale_s1c.eligibility_decomposition/v1",
            "classification": "SINGLE_HOST_DESCRIPTIVE",
            "wall_time_attribution": "combined eligibility stage; min-df not separately timed (directive section 3)",
            "regimes": {}}
    trav = {"schema": "genesis_v4_scale_s1c.traversal_decomposition/v1",
            "classification": "SINGLE_HOST_DESCRIPTIVE",
            "logical_bytes_model": "winner slot = f32 score + f32 qual + WinnerKind (8 B); other per-document reset = doc_stamp 4 + touched 4 + lexical 4 + cov_weight 4 + doc_final_scores 8 (+8 when acquisition counters are active). Logical, layout-derived; not allocator or cache measurements.",
            "regimes": {}}
    for regime, seed in REGIMES:
        ed = {}
        td = {}
        for an in ARMS:
            # counters: C2 counting pass, rep 0 (deterministic; rep identity checked in verification)
            c2 = load(RAW / f"scale10k_{regime}_c2_rep0.json")
            ct = counter_totals(c2, an)
            # timing parts: C1 across reps
            parts_e = {p: [] for p in ELIG_PARTS}
            share_e = {p: [] for p in ELIG_PARTS}
            parts_t = {p: [] for p in TRAV_PARTS}
            share_t = {p: [] for p in TRAV_PARTS}
            acq_c1 = []
            for r in REPS:
                a = arm_of(data[(regime, "c1", r)], an)
                acq_c1.append(a["acquire_by_repeat"][0]["acquire"]["p50_us"])
                se = a["s1c_eligibility_parts_us"]
                st = a["s1c_traversal_parts_us"]
                for p in ELIG_PARTS:
                    parts_e[p].append(se[p]["p50_us"])
                    share_e[p].append(se[f"{p}_paired_share_of_acquire"]["p50_us"])
                for p in TRAV_PARTS:
                    parts_t[p].append(st[p]["p50_us"])
                    share_t[p].append(st[f"{p}_paired_share_of_acquire"]["p50_us"])
            ed[an] = {
                "timing_C1_per_repeat": {
                    "acquire_p50_us": spread(acq_c1),
                    "parts_p50_us": {p: spread(parts_e[p]) for p in ELIG_PARTS},
                    "parts_paired_share_p50": {p: spread(share_e[p]) for p in ELIG_PARTS},
                    "identity_mismatch_samples": [arm_of(data[(regime, "c1", r)], an)["s1c_eligibility_parts_us"]["identity_mismatch_samples_vs_s1b_stage"] for r in REPS],
                },
                "work_counters_C2": {k: ct["totals"][k] for k in ct["totals"] if k.startswith("elig.")} if ct else None,
                "work_counters_C2_mean_per_query": {k: ct["mean_per_query"][k] for k in ct["mean_per_query"] if k.startswith("elig.")} if ct else None,
            }
            td[an] = {
                "timing_C1_per_repeat": {
                    "parts_p50_us": {p: spread(parts_t[p]) for p in TRAV_PARTS},
                    "parts_paired_share_p50": {p: spread(share_t[p]) for p in TRAV_PARTS},
                    "negative_residual_samples": [arm_of(data[(regime, "c1", r)], an)["s1c_traversal_parts_us"]["negative_residual_samples"] for r in REPS],
                },
                "work_counters_C2_totals": {k: ct["totals"][k] for k in ct["totals"] if k.startswith("trav.")} if ct else None,
                "work_counters_C2_mean_per_query": {k: ct["mean_per_query"][k] for k in ct["mean_per_query"] if k.startswith("trav.")} if ct else None,
            }
        elig["regimes"][regime] = {"seed": seed, "arms": ed}
        trav["regimes"][regime] = {"seed": seed, "arms": td}
    out["eligibility"] = elig
    out["traversal"] = trav

    # ---- replicate variability (repeat-level, not pooled) ----
    rv = {"schema": "genesis_v4_scale_s1c.replicate_variability/v1",
          "protocol": "three process-level repeats per build; each repeat = five sweeps over 200 queries; build and arm order rotated",
          "regimes": {}}
    for regime, seed in REGIMES:
        rv["regimes"][regime] = {}
        for an in ARMS:
            rv["regimes"][regime][an] = {}
            for b in BUILDS:
                p50 = [arm_of(data[(regime, b, r)], an)["acquire_by_repeat"][0]["acquire"]["p50_us"] for r in REPS]
                p95 = [arm_of(data[(regime, b, r)], an)["acquire_by_repeat"][0]["acquire"]["p95_us"] for r in REPS]
                mean = [arm_of(data[(regime, b, r)], an)["acquire_by_repeat"][0]["acquire"]["mean_us"] for r in REPS]
                rv["regimes"][regime][an][b] = {"acquire_p50_us": spread(p50), "acquire_p95_us": spread(p95), "acquire_mean_us": spread(mean)}
    out["replicates"] = rv

    # ---- instrumentation overhead (paired by repeat index; build order rotates) ----
    ov = {"schema": "genesis_v4_scale_s1c.instrumentation_overhead/v1",
          "definition": "per repeat r and arm: (build acquire p50 / C0 acquire p50 at the same repeat - 1) x 100",
          "caveat": "C1 stage marks and group-class clocks are inside the timed path; C2 adds no clock reads but counter increments are inside the timed path too",
          "regimes": {}}
    for regime, seed in REGIMES:
        ov["regimes"][regime] = {}
        for an in ARMS:
            ov["regimes"][regime][an] = {}
            base = [arm_of(data[(regime, "c0", r)], an)["acquire_by_repeat"][0]["acquire"]["p50_us"] for r in REPS]
            for b in ["c1", "c2"]:
                cur = [arm_of(data[(regime, b, r)], an)["acquire_by_repeat"][0]["acquire"]["p50_us"] for r in REPS]
                pct = [100.0 * (c / b0 - 1.0) for c, b0 in zip(cur, base)]
                ov["regimes"][regime][an][b] = {"overhead_pct_per_repeat": pct, "overhead_pct_median": med(pct),
                                                 "c0_p50_us": base, "build_p50_us": cur}
    out["overhead"] = ov

    # ---- verification ----
    vf = {"schema": "genesis_v4_scale_s1c.verification/v1", "checks": {}, "regimes": {}}
    all_ok = True
    for regime, seed in REGIMES:
        rr = {}
        for an in ARMS:
            ref = arm_of(data[(regime, "c0", 0)], an)["counting_pass_rows"]
            entry = {"parity_vs_c0_rep0": {}, "identity_failures": None}
            for b in BUILDS:
                for r in REPS:
                    rows = arm_of(data[(regime, b, r)], an)["counting_pass_rows"]
                    mism = sum(1 for x, y in zip(ref, rows) if any(x[k] != y[k] for k in DIGEST_KEYS))
                    entry["parity_vs_c0_rep0"][f"{b}_rep{r}"] = {"rows": len(rows), "mismatched_rows": mism}
                    if mism or len(rows) != len(ref):
                        all_ok = False
            # S1b C0 cross-check (same corpus, same seed, pre-S1c tree)
            s1b_p = S1B_FINAL / f"scale10k_{regime}_c0.json"
            if s1b_p.exists():
                s1b_rows = arm_of(load(s1b_p), an)["counting_pass_rows"]
                mism = sum(1 for x, y in zip(ref, s1b_rows) if any(x[k] != y[k] for k in DIGEST_KEYS))
                entry["parity_vs_S1b_C0"] = {"rows": len(s1b_rows), "mismatched_rows": mism}
                if mism:
                    all_ok = False
            # identity checks on C2 counters
            c2 = arm_of(data[(regime, "c2", 0)], an)
            ct = counter_totals(data[(regime, "c2", 0)], an)
            checked, fails = check_counter_identities(ct["per_query"], ct["s1b_counters"], None)
            entry["identity_failures"] = {"queries_checked": checked, "refused_excluded_indices": check_counter_identities.last_refused, "failures": fails[:10], "failure_count": len(fails)}
            if fails:
                all_ok = False
            # determinism of C2 counters across repeats
            same = True
            for r in [1, 2]:
                ct_r = counter_totals(data[(regime, "c2", r)], an)
                if ct_r["totals"] != ct["totals"]:
                    same = False
            entry["c2_counters_identical_across_repeats"] = same
            if not same:
                all_ok = False
            # identity of C1 eligibility partition (must be zero)
            for r in REPS:
                a = arm_of(data[(regime, "c1", r)], an)
                if a["s1c_eligibility_parts_us"]["identity_mismatch_samples_vs_s1b_stage"] != 0:
                    all_ok = False
                if a["s1c_traversal_parts_us"]["negative_residual_samples"] != 0:
                    all_ok = False
            rr[an] = entry
        vf["regimes"][regime] = rr
    vf["all_checks_passed"] = all_ok
    vf["not_run_here"] = [
        "reset-sensitivity diagnostic (optional; omitted, see findings)",
        "cargo test suite and gen_golden historical verification (run separately, see verification notes)",
        "hardware counters (NOT_MEASURED)",
    ]
    out["verification"] = vf

    names = {
        "eligibility": "V4_SCALE_S1C_ELIGIBILITY_DECOMPOSITION_V01.json",
        "traversal": "V4_SCALE_S1C_TRAVERSAL_DECOMPOSITION_V01.json",
        "replicates": "V4_SCALE_S1C_REPLICATE_VARIABILITY_V01.json",
        "overhead": "V4_SCALE_S1C_INSTRUMENTATION_OVERHEAD_V01.json",
        "verification": "V4_SCALE_S1C_VERIFICATION_V01.json",
    }
    for k, fn in names.items():
        with open(BASE / fn, "w", encoding="utf-8", newline="\n") as f:
            json.dump(out[k], f, indent=2)
        print("wrote", BASE / fn)
    print("ALL_CHECKS_PASSED", all_ok)


if __name__ == "__main__":
    main()
