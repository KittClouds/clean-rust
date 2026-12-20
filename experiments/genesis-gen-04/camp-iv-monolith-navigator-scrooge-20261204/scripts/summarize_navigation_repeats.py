from __future__ import annotations

import argparse
import json
import statistics
from pathlib import Path

from analyze_navigation import compare, load_run


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pair", action="append", nargs=2, required=True,
                        metavar=("REFERENCE_JSONL", "NAVIGATOR_JSONL"))
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    comparisons = []
    pooled_reference_ns: list[int] = []
    pooled_navigator_ns: list[int] = []
    for reference_path, navigator_path in args.pair:
        reference = load_run(Path(reference_path))
        navigator = load_run(Path(navigator_path))
        result = compare(reference, navigator)
        reference_ns = [int(row["elapsed_ns"]) for row in reference["observations"]]
        navigator_ns = [int(row["elapsed_ns"]) for row in navigator["observations"]]
        paired_ratios = [n / r for r, n in zip(reference_ns, navigator_ns) if r]
        result["paired_query_latency_ratio_navigator_over_reference"] = {
            "median": statistics.median(paired_ratios),
            "navigator_faster_query_count": sum(n < r for r, n in zip(reference_ns, navigator_ns)),
            "paired_query_count": len(paired_ratios),
        }
        comparisons.append(result)
        pooled_reference_ns.extend(reference_ns)
        pooled_navigator_ns.extend(navigator_ns)

    all_exact = all(
        item["exactness"]["query_output_parity"]
        and item["exactness"]["access_event_identity_parity"]
        and item["input_identity_equal"]
        for item in comparisons
    )
    run_mean_ratios = [
        item["navigator"]["latency"]["mean_ns"] / item["reference"]["latency"]["mean_ns"]
        for item in comparisons
    ]
    report = {
        "schema": "genesis.monolith.navigation-repeat-summary/v1",
        "classification": "developmental instrumented debug workload; not serving qualification",
        "paired_runs": len(comparisons),
        "queries_per_run": 36,
        "exact_parity_all_pairs": all_exact,
        "paired_run_mean_latency_ratio_navigator_over_reference": {
            "values": run_mean_ratios,
            "median": statistics.median(run_mean_ratios),
        },
        "pooled_query_latency_ns": {
            "reference_mean": statistics.mean(pooled_reference_ns),
            "reference_median": statistics.median(pooled_reference_ns),
            "navigator_mean": statistics.mean(pooled_navigator_ns),
            "navigator_median": statistics.median(pooled_navigator_ns),
            "navigator_faster_query_count": sum(n < r for r, n in zip(pooled_reference_ns, pooled_navigator_ns)),
            "paired_query_count": min(len(pooled_reference_ns), len(pooled_navigator_ns)),
        },
        "runs": comparisons,
        "limitations": [
            "Four repeated executions of one exposed 36-query LONGPROSE workload are diagnostic, not a population-level speed claim.",
            "Instrumented debug timings include runtime and measurement overhead; use for direction only.",
            "Query-local navigator workspace is additional transient memory and is not a retained-index saving.",
        ],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("x", encoding="utf-8", newline="\n") as handle:
        json.dump(report, handle, indent=2)
        handle.write("\n")
    print(json.dumps({
        "output": str(args.output),
        "paired_runs": report["paired_runs"],
        "exact_parity_all_pairs": all_exact,
        "paired_run_mean_latency_ratio": report["paired_run_mean_latency_ratio_navigator_over_reference"]["median"],
        "pooled_query_latency_ns": report["pooled_query_latency_ns"],
    }, indent=2))


if __name__ == "__main__":
    main()
