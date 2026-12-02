"""GEN-V4-SCALE-S0-D: stage costs, instrumentation-overhead status and hardware context.

Inputs (read-only):
  ../gen-v4-01b/raw/timing/timing_r23.json
  ../gen-v4-01b/raw/timing/timing_scale_10k_mixed_g8.json
  ../gen-v4-01b/raw/timing/timing_scale_10k_ubiquitous_g8.json
  raw/s0c_work_*.json (work counts, for the per-candidate slope)

Stage split available from the existing clean timing protocol: acquisition (acquire_score: posting traversal,
accumulation, eligibility, candidate pool, structural scoring and ordering) and end-to-end (acquisition plus menu
selection and packing). Menu-and-pack time is end_to_end minus acquire, a difference of two p50s, so it is
reported descriptively and with its noise, not as a measured stage.

Sub-stage splits inside acquisition (posting traversal vs accumulation vs eligibility vs structural scoring) were
NOT measured in this pass. They require new timers in the search core; they are reported as NOT_MEASURED.

Outputs (this directory):
  V4_SCALE_S0_STAGE_COSTS_V01.json
  V4_SCALE_S0_INSTRUMENTATION_OVERHEAD_V01.json
  V4_SCALE_S0_HARDWARE_CONTEXT_V01.json

Usage: python -I s0d_build_stage_costs.py
"""
import datetime
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
HIST = os.path.join(HERE, "..", "gen-v4-01b", "raw", "timing")
RAW = os.path.join(HERE, "raw")

REGIMES = [
    ("R23_title_stripped_index", "timing_r23.json", "s0c_work_r23.json", 60),
    ("SCALE_10K_MIXED_G8", "timing_scale_10k_mixed_g8.json", "s0c_work_10k_mixed_g8.json", 200),
    ("SCALE_10K_UBIQUITOUS_G8", "timing_scale_10k_ubiquitous_g8.json", "s0c_work_10k_ubiquitous_g8.json", 200),
]


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def main():
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    stage = {"schema": "genesis_v4_scale_s0.stage_costs/v1", "generated_utc": now,
             "protocol": "historical clean timing protocol (V4-01B timing harness, no instrumentation), read from raw JSON; not re-run in S0-D",
             "classification": "SINGLE_HOST_DESCRIPTIVE",
             "stage_definitions": {
                 "acquisition": "acquire_score: posting traversal, winner accumulation, eligibility, pool cap, structural scoring, ordering",
                 "menu_and_pack": "select_menu + pack, derived as end_to_end minus acquisition (difference of p50s)"},
             "regimes": {}}
    overhead = {"schema": "genesis_v4_scale_s0.instrumentation_overhead/v1", "generated_utc": now,
                "status": "NOT_MEASURED",
                "reason": ("No timing run was performed under the S0 work-counter build. The counters were verified for "
                           "behavioural equivalence (observed and unobserved runs produce identical identities and score bits), "
                           "not for elapsed-time overhead."),
                "not_claimed": "zero overhead of the counter build or of any monomorphised observation path"}
    for label, tfile, wfile, nq in REGIMES:
        t = load(os.path.join(HIST, tfile))["timing"]
        w = load(os.path.join(RAW, wfile))
        mean_scored = {}
        for arm in w["arms"]:
            rows = [r for r in arm["rows"] if not r.get("refusal")]
            mean_scored[arm["arm"]] = sum(r["candidate_count"] for r in rows) / max(1, len(rows))
        arms = {}
        base = None
        for a in t["arms"]:
            acq = a["acquire"]
            e2e = a["end_to_end"]
            name = a["arm"]
            if name.startswith("A0"):
                base = a
            arms[name] = {
                "warm_acquire_us": {"p50": acq["p50_us"], "p95": acq["p95_us"], "p99": acq["p99_us"], "mean": acq["mean_us"], "n": acq["n"]},
                "warm_end_to_end_us": {"p50": e2e["p50_us"], "p95": e2e["p95_us"], "p99": e2e["p99_us"], "mean": e2e["mean_us"], "n": e2e["n"]},
                "menu_and_pack_p50_us_derived": e2e["p50_us"] - acq["p50_us"],
                "menu_and_pack_share_of_p50": (e2e["p50_us"] - acq["p50_us"]) / e2e["p50_us"] if e2e["p50_us"] else None,
                "cold_first_query_us": a["cold_first_query_us"],
                "steady_alloc_calls_per_sweep": a["steady_alloc_calls_per_sweep"],
                "steady_alloc_bytes_per_sweep": a["steady_alloc_bytes_per_sweep"],
                "allocs_per_query": a["steady_alloc_calls_per_sweep"] / nq,
                "alloc_bytes_per_query": a["steady_alloc_bytes_per_sweep"] / nq,
                "structurally_scored_per_sweep": a["structurally_scored_per_sweep"],
                "structurally_scored_mean_per_query": a["structurally_scored_per_sweep"] / nq,
                "structurally_scored_mean_per_query_from_work_probe": mean_scored.get(name),
                "work_counts_source": wfile,
            }
        # per-candidate slope of acquisition p50 against mean structural evaluations, relative to A0
        slopes = {}
        if base is not None:
            for name, v in arms.items():
                if name.startswith("A0"):
                    continue
                dscore = (v["structurally_scored_mean_per_query"] or 0) - (arms[base["arm"]]["structurally_scored_mean_per_query"] or 0)
                dacq = v["warm_acquire_us"]["p50"] - arms[base["arm"]]["warm_acquire_us"]["p50"]
                slopes[name] = {"delta_acquire_p50_us_vs_A0": dacq,
                                "delta_mean_structural_evaluations_vs_A0": dscore,
                                "slope_us_per_structural_evaluation": (dacq / dscore) if dscore else None,
                                "note": "descriptive difference of p50 and mean counts; not a fitted cost model"}
        stage["regimes"][label] = {"timing_source": tfile, "queries": t["queries"], "repeats": t["repeats"],
                                   "sweeps_per_repeat": t["sweeps_per_repeat"], "arms": arms,
                                   "per_candidate_slopes_vs_A0": slopes}
    stage["not_measured"] = ["sub-stage split inside acquisition (posting traversal, accumulation, eligibility, structural scoring)",
                             "pack-only and select-only timers", "per-posting timing (excluded by design)",
                             "delivery-phase breakdown under matched budgets"]
    stage["caveat"] = ("The R23 timing harness indexed a title-stripped corpus (see S0-A). R23 latencies describe that variant. "
                       "The 10K regimes are generator corpora with empty titles, consistent with their harness.")
    with open(os.path.join(HERE, "V4_SCALE_S0_STAGE_COSTS_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(stage, f, indent=2)
        f.write("\n")
    with open(os.path.join(HERE, "V4_SCALE_S0_INSTRUMENTATION_OVERHEAD_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(overhead, f, indent=2)
        f.write("\n")

    hw = {"schema": "genesis_v4_scale_s0.hardware_context/v1", "generated_utc": now,
          "measured_environment": {
              "cpu": "AMD Ryzen 7 5800X3D 8-Core Processor (8 cores, 16 logical processors)",
              "cpu_max_clock_mhz": 3401,
              "cache_reported_by_os": {"L2_kib_total_reported": 4096, "L3_kib_reported": 98304},
              "ram_bytes": 34239672320,
              "os": "Microsoft Windows 11 Pro 10.0.26300",
              "toolchain": "rustc 1.96.0 (ac68faa20 2026-05-25), cargo 1.96.0; profile release opt-level=3, lto=thin, codegen-units=1",
              "thread_configuration": "single-threaded timing; no explicit affinity or priority set by the harness",
              "process_limits": "not measured; no container limits observed by the harness"},
          "hardware_counters": {"cache_misses": "NOT_MEASURED", "branch_mispredictions": "NOT_MEASURED",
                                "retired_instructions": "NOT_MEASURED", "cycles": "NOT_MEASURED",
                                "memory_traffic": "NOT_MEASURED"},
          "reasoning_limits": [
              "The 5800X3D L3 is 96 MiB. The dense winner payload at 100K documents is 51.2 MB, and the full scratch is 54.7 MB. Both fit in L3 in total size. Per-query working sets were not measured, so cache residency per query is not established.",
              "Retained allocation (requested live bytes) is not RSS and is not a bandwidth measurement.",
              "DRAM bandwidth saturation is not inferred from size or latency."]}
    with open(os.path.join(HERE, "V4_SCALE_S0_HARDWARE_CONTEXT_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(hw, f, indent=2)
        f.write("\n")
    for label in stage["regimes"]:
        arms = stage["regimes"][label]["arms"]
        print(label, {k: round(v["menu_and_pack_share_of_p50"], 3) for k, v in arms.items() if v["menu_and_pack_share_of_p50"] is not None})


if __name__ == "__main__":
    main()
