#!/usr/bin/env python3
"""Summarize matched GF-06 native trial vectors without scalarizing unlike units."""
from __future__ import annotations

import hashlib
import json
import math
import pathlib
import statistics
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
STAGES = ("acquisition_ns", "construction_ns", "traversal_ns", "scoring_ns", "ranking_ns", "witness_ns", "evidence_ns")


def quantile(values, q):
    ordered = sorted(values)
    return ordered[max(0, math.ceil(q * len(ordered)) - 1)]


def load_runs():
    paths = sorted((ROOT / "results").glob("GF06-*-T??-V08.json"))
    rows = []
    for path in paths:
        run = json.loads(path.read_text(encoding="utf-8"))
        run["_path"] = path
        rows.append(run)
    if len(rows) != 90:
        raise ValueError(f"expected 90 receipts from five trials, found {len(rows)}")
    return rows


def aggregate(group):
    trial_groups = {trial: [row["costs"] for row in group if row["trial"] == trial]
                    for trial in sorted({row["trial"] for row in group})}
    stage_samples = {stage: [sum(item[stage] for item in costs) for costs in trial_groups.values()]
                     for stage in STAGES}
    totals = {field: [sum(item[field] for item in costs) for costs in trial_groups.values()]
              for field in ("logical_acquisitions", "logical_source_bytes", "sha_verified_bytes",
                            "coordinate_products", "common_factor_products", "residual_factor_products",
                            "edge_visits", "selected_edges", "evidence_bytes", "retained_result_bytes")}
    return {
        "population_generations_per_trial": len({(row["identity"]["role"], row["identity"]["generation"]) for row in group}),
        "trial_count": len(trial_groups),
        "stage_time_ns_median_p90": {stage: {"median": int(statistics.median(values)), "p90_nearest_rank": int(quantile(values, .9))}
                                      for stage, values in stage_samples.items()},
        "instrumented_sequential_stage_duration_ns": {
            "median": int(statistics.median([sum(stage_samples[s][i] for s in STAGES) for i in range(len(trial_groups))])),
            "p90_nearest_rank": int(quantile([sum(stage_samples[s][i] for s in STAGES) for i in range(len(trial_groups))], .9)),
            "interpretation": "sum of sequential Instant spans; not process wall time or CPU time"},
        "logical_acquisitions_per_trial_median": int(statistics.median(totals["logical_acquisitions"])),
        "logical_source_bytes_per_trial_median": int(statistics.median(totals["logical_source_bytes"])),
        "sha_verified_bytes_per_trial_median": int(statistics.median(totals["sha_verified_bytes"])),
        "coordinate_products_per_trial_median": int(statistics.median(totals["coordinate_products"])),
        "common_factor_products_per_trial_median": int(statistics.median(totals["common_factor_products"])),
        "residual_factor_products_per_trial_median": int(statistics.median(totals["residual_factor_products"])),
        "edge_visits_per_trial_median": int(statistics.median(totals["edge_visits"])),
        "selected_edges_per_trial_median": int(statistics.median(totals["selected_edges"])),
        "evidence_bytes_per_trial_median": int(statistics.median(totals["evidence_bytes"])),
        "retained_result_bytes_per_trial_median": int(statistics.median(totals["retained_result_bytes"])),
        "retained_source_bytes_per_trial_max": max(sum(item["retained_source_bytes"] for item in costs) for costs in trial_groups.values()),
        "modeled_peak_bytes_per_run_max": max(item["modeled_peak_bytes"] for row in group for item in [row["costs"]]),
        "mapped_bytes_per_run_max": max(item["mapped_bytes"] for row in group for item in [row["costs"]]),
        "physical_io_bytes": "unavailable",
        "cpu_time": "unavailable",
        "process_tree_memory": "unavailable; sampled only the native runner process",
        "cold_cache": "unavailable; the five repeats are warm-process runs"
    }


def main():
    runs = load_runs()
    strategies = sorted({row["strategy"] for row in runs})
    report = {"schema": "gf06.complete-cost-frontier.v1", "trials": 5,
              "trial_semantics": "five same-process sequential repeats; OS cold-cache control unavailable",
              "run_receipts": len(runs), "population_generations": 6,
              "resource_observations": json.loads((ROOT / "results" / "PROCESS-OBSERVATION-V08.json").read_text(encoding="utf-8")),
              "source_population": {}, "strategy_frontier": {}, "by_role": {},
              "comparison": {}, "units_are_not_summed": True,
              "physical_io_and_process_tree_memory": "unavailable"}
    manifest = json.loads((ROOT / "data" / "fixtures" / "POPULATION-MANIFEST-GF06-V01.json").read_text(encoding="utf-8"))
    binaries = [item for item in manifest["populations"] if item["generation"] in (0, 1)]
    report["source_population"] = {"retained_binary_snapshots": len(binaries),
        "retained_source_bytes_total": sum(item["bytes"] for item in binaries),
        "source_sha256": {item["source_snapshot_id"]: item["sha256"] for item in binaries},
        "overlapping_generations_in_campaign_storage": True}

    for strategy in strategies:
        group = [row for row in runs if row["strategy"] == strategy]
        report["strategy_frontier"][strategy] = aggregate(group)
        for role in ("DEV", "SELECT", "STRESS"):
            role_group = [row for row in group if row["identity"]["role"] == role]
            report["by_role"].setdefault(role, {})[strategy] = aggregate(role_group)

    comp = []
    comparison_rows = json.loads((ROOT / "results" / "GF06-INTEGRATED-COMPARISON-V08.json").read_text(encoding="utf-8"))
    for trial in range(1, 6):
        values = [row for row in runs if row["trial"] == trial]
        index = {(row["identity"]["role"], row["identity"]["generation"], row["strategy"]): row for row in values}
        independent = [row for row in values if row["strategy"] == "independent-exact"]
        shared = [row for row in values if row["strategy"] == "single-acquisition-independent-exact-scores"]
        common = [row for row in values if row["strategy"] == "single-acquisition-exact-common-factor"]
        direct_products = sum(row["costs"]["coordinate_products"] for row in shared)
        common_products = sum(row["costs"]["coordinate_products"] for row in common)
        stage_sums = {}
        for strategy in strategies:
            matching = [row["costs"] for row in values if row["strategy"] == strategy]
            stage_sums[strategy] = {stage: sum(item[stage] for item in matching) for stage in STAGES}
            stage_sums[strategy]["instrumented_sequential_stage_duration_ns"] = sum(stage_sums[strategy][stage] for stage in STAGES)
        shared_stage_ns = stage_sums["single-acquisition-independent-exact-scores"]["instrumented_sequential_stage_duration_ns"]
        common_stage_ns = stage_sums["single-acquisition-exact-common-factor"]["instrumented_sequential_stage_duration_ns"]
        parity_rows = [row for row in comparison_rows if row["trial"] == trial]
        comp.append({"trial": trial, "parity_all_six": len(parity_rows) == 6 and all(row["exact_parity"] for row in parity_rows),
            "stage_sums_ns_by_strategy": stage_sums,
            "common_factor_stage_time_delta_vs_shared_scan_ns": common_stage_ns - shared_stage_ns,
            "common_factor_stage_time_reduction_vs_shared_scan": (shared_stage_ns-common_stage_ns)/shared_stage_ns if shared_stage_ns else 0.0,
            "independent_acquisitions": sum(row["costs"]["logical_acquisitions"] for row in independent),
            "shared_scan_acquisitions": sum(row["costs"]["logical_acquisitions"] for row in shared),
            "common_factor_acquisitions": sum(row["costs"]["logical_acquisitions"] for row in common),
            "independent_logical_source_bytes": sum(row["costs"]["logical_source_bytes"] for row in independent),
            "shared_scan_logical_source_bytes": sum(row["costs"]["logical_source_bytes"] for row in shared),
            "common_factor_logical_source_bytes": sum(row["costs"]["logical_source_bytes"] for row in common),
            "common_factor_coordinate_product_reduction_vs_shared_exact_scan":
                (direct_products-common_products)/direct_products if direct_products else 0.0,
            "common_factor_full_output_parity": all(
                index[(row["identity"]["role"], row["identity"]["generation"], "single-acquisition-exact-common-factor")]["canonical_sha256"]
                == row["canonical_sha256"] for row in shared)})
    report["comparison"] = {"per_trial": comp,
        "acquisition_ratio_independent_to_shared": 4.0,
        "coordinate_savings_are_not_runtime_claims": True}

    output = ROOT / "results" / "GF06-COMPLETE-COST-FRONTIER-V04.json"
    output.write_text(json.dumps(report, sort_keys=True, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"receipt_sha256": hashlib.sha256(output.read_bytes()).hexdigest(),
                      "fixture_snapshots": len(binaries), "source_bytes": report["source_population"]["retained_source_bytes_total"],
                      "strategies": len(strategies)}))


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print(f"COST FRONTIER FAILURE: {exc}", file=sys.stderr)
        raise
