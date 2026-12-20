"""Summarize the full successor receipt and compare deterministic incumbent metrics."""

import hashlib
import json
from pathlib import Path
import statistics
import sys


def read(path):
    data = path.read_bytes()
    return json.loads(data), hashlib.sha256(data).hexdigest()


def compare(baseline_path, successor_path):
    baseline, baseline_hash = read(baseline_path)
    successor, successor_hash = read(successor_path)
    identity_fields = (
        "workload_freeze_id", "workload_source_sha256", "total_cases_executed",
        "total_sessions_ingested", "unique_session_embeddings_computed",
        "plug_ep", "plug_model_id", "plug_space_id",
    )
    mismatches = [
        field for field in identity_fields if baseline[field] != successor[field]
    ]
    if not successor["gold_firewall_verified"]:
        mismatches.append("gold_firewall_verified")
    previous = {arm["arm_id"]: arm for arm in baseline["arms"]}
    current = {arm["arm_id"]: arm for arm in successor["arms"]}
    if previous.keys() != current.keys():
        mismatches.append("arm_roster")
    for arm_id in sorted(previous.keys() & current.keys()):
        for field, value in previous[arm_id].items():
            if field not in {"query_p50_us", "query_p95_us", "query_mean_us"}:
                if current[arm_id].get(field) != value:
                    mismatches.append(f"{arm_id}.{field}")
    if baseline["paired_d_vs_e_summary"] != successor["paired_d_vs_e_summary"]:
        mismatches.append("paired_d_vs_e_summary")
    fb = successor["first_breath"]
    complete = [case for case in fb["cases"] if case["status"] == "complete"]
    shadow_status = {}
    for case in complete:
        status = case["chrysalis_shadow"]["status"]
        shadow_status[status] = shadow_status.get(status, 0) + 1
    medians = {
        phase: statistics.median(case["microseconds"][phase] for case in complete)
        for phase in (complete[0]["microseconds"] if complete else ())
    }
    return {
        "baseline_sha256": baseline_hash,
        "successor_sha256": successor_hash,
        "baseline_mismatches": mismatches,
        "first_breath_completed": len(complete),
        "first_breath_expected": successor["total_cases_executed"],
        "max_case_sessions": fb["max_case_sessions"],
        "first_breath_verified_resolutions": sum(case["verified_resolutions"] for case in complete),
        "first_breath_document_encoder_calls": sum(case["document_encoder_calls"] for case in complete),
        "first_breath_query_encoder_calls": sum(case["query_encoder_calls"] for case in complete),
        "first_breath_metrics": fb["metrics"],
        "first_breath_phase_median_us": medians,
        "chrysalis_shadow_status": shadow_status,
    }


if __name__ == "__main__":
    baseline, successor, output = map(Path, sys.argv[1:])
    result = compare(baseline, successor)
    with output.open("x", encoding="utf-8") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    if result["baseline_mismatches"] or result["first_breath_completed"] != result["first_breath_expected"]:
        sys.exit("Comparison has regressions or incomplete cases. See the comparison receipt.")
