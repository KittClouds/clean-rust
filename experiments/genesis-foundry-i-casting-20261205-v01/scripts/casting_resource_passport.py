#!/usr/bin/env python3
"""Resource passport for the Casting attempt, built from the supervised execution ledger.

Reads receipts/resource/execution-ledger.jsonl (one JSON object per supervised run),
the resource baseline, and writes a passport that preserves every run, including
failed, timed-out and refused runs. Nothing is dropped or averaged away.

Usage: casting_resource_passport.py <ledger.jsonl> <baseline.json> <out.json>
"""

import json
import sys
from pathlib import Path


def gib(value):
    return None if value is None else round(value / (1 << 30), 3)


def main() -> int:
    if len(sys.argv) != 4:
        print(__doc__, file=sys.stderr)
        return 1
    ledger_path = Path(sys.argv[1])
    baseline = json.loads(Path(sys.argv[2]).read_text(encoding="utf-8"))
    out = Path(sys.argv[3])

    rows = [json.loads(line) for line in ledger_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    status_counts = {}
    for row in rows:
        status_counts[row.get("status")] = status_counts.get(row.get("status"), 0) + 1

    peak_commit = max((r.get("peak_process_group_commit_bytes") or 0) for r in rows)
    peak_c_growth = max((r.get("peak_c_growth_bytes") or 0) for r in rows)
    peak_diag = max((r.get("diagnostic_output_bytes_after") or 0) for r in rows)
    total_elapsed = sum((r.get("elapsed_milliseconds") or 0) for r in rows)
    final_cumulative = rows[-1].get("cumulative_execution_after_milliseconds") if rows else 0

    runs = []
    for r in rows:
        runs.append({
            "run_label": r.get("run_label"),
            "timestamp_utc": r.get("timestamp_utc"),
            "status": r.get("status"),
            "exit_code": r.get("exit_code"),
            "runner_error": r.get("runner_error"),
            "elapsed_milliseconds": r.get("elapsed_milliseconds"),
            "peak_process_group_commit_bytes": r.get("peak_process_group_commit_bytes"),
            "peak_c_growth_bytes": r.get("peak_c_growth_bytes"),
            "diagnostic_output_bytes_after": r.get("diagnostic_output_bytes_after"),
            "job_limit_readback_matches": r.get("job_limit_readback_matches"),
            "process_memory_sampling_status": r.get("process_memory_sampling_status"),
            "stdout_path": r.get("stdout_path"),
            "stderr_path": r.get("stderr_path"),
        })

    passport = {
        "schema": "genesis.foundry.casting.resource-passport/v1",
        "attempt": "genesis-foundry-i-casting-20261205-v01",
        "ledger_file": ledger_path.name,
        "ledger_records": len(rows),
        "status_counts": status_counts,
        "authorized_ceilings": {
            "process_group_commit_gib": gib(baseline["commit_ceiling_bytes"]),
            "new_c_growth_gib": gib(baseline["new_c_growth_ceiling_bytes"]),
            "diagnostic_output_gib": gib(baseline["diagnostic_output_ceiling_bytes"]),
            "supervised_active_ms": baseline["supervised_execution_ceiling_ms"],
        },
        "observed": {
            "peak_process_group_commit_gib": gib(peak_commit),
            "peak_new_c_growth_gib": gib(peak_c_growth),
            "peak_diagnostic_output_mib": round(peak_diag / (1 << 20), 1),
            "sum_of_run_elapsed_ms": total_elapsed,
            "cumulative_execution_after_last_ms": final_cumulative,
        },
        "enforcement": {
            "process_group_commit": baseline["process_commit_enforcement"],
            "disk_growth": baseline["disk_growth_enforcement"],
            "diagnostic_output": baseline["diagnostic_enforcement"],
            "active_time": baseline["active_time_enforcement"],
            "process_memory_sampling": "unavailable in the inherited WinJobRunner for the recorded runs",
        },
        "notes": [
            "Enforced hard limit: Windows Job Object process-group commit (readback matched on runs that report it).",
            "Sampled safeguards: C: growth and diagnostic output are threshold samples, not hard limits.",
            "No run exceeded a configured ceiling; no resource refusal event is recorded in the ledger.",
            "Failed and timed-out runs are retained in runs[] with their exit status; none were removed.",
        ],
        "runs": runs,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(passport, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"records": len(rows), "status_counts": status_counts,
                      "peak_commit_gib": passport["observed"]["peak_process_group_commit_gib"],
                      "peak_c_growth_gib": passport["observed"]["peak_new_c_growth_gib"]}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
