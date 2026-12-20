#!/usr/bin/env python3
"""Extract the matched economics record for the Casting attempt from raw measurement JSON.

Every number in the economics, activation and staging reports is taken from this
extract, which is itself generated from the raw measurement records. The script does
not compute any value that the raw records do not contain, except percentile and
ratio arithmetic that is stated in the output.

Usage: casting_economics_extract.py <attempt-root> <out.json>
"""

import json
import math
import sys
from pathlib import Path

POPULATIONS = ["s01", "longprose", "scale100k"]
RUNS = {"earlier": "measurements", "staging": "measurements/staging-v01"}


def percentile(values, q):
    ordered = sorted(values)
    if not ordered:
        return None
    rank = max(1, math.ceil(q / 100.0 * len(ordered)))
    return ordered[rank - 1]


def describe(path: Path, treatment: str):
    raw = json.loads(path.read_text(encoding="utf-8"))
    fresh = raw.get("fresh_process_open") or {}
    queries = fresh.get("query_results") or raw.get("query_results") or []
    elapsed = [q["elapsed_ns"] for q in queries]
    mem = {k: fresh.get(k) for k in (
        "memory_before_read", "memory_after_read", "memory_after_open",
        "memory_after_queries", "memory_after_input_release")}
    mem_summary = {}
    for name, block in mem.items():
        if block:
            mem_summary[name] = {
                "private_bytes": block.get("private_bytes"),
                "working_set_bytes": block.get("working_set_bytes"),
                "peak_working_set_bytes": block.get("peak_working_set_bytes"),
            }
    sections = raw.get("artifact_sections") or {}
    return {
        "treatment": treatment,
        "file": path.name,
        "population": raw.get("population"),
        "generation_id": raw.get("generation_id"),
        "compiled_format_version": raw.get("compiled_format_version"),
        "artifact_bytes": raw.get("artifact_bytes"),
        "artifact_sha256": raw.get("artifact_sha256"),
        "document_count": raw.get("document_count"),
        "sections": sections or None,
        "builder_calls_during_open": fresh.get("builder_calls_during_open"),
        "fresh_process_exact_query_parity": raw.get("fresh_process_exact_query_parity"),
        "query_result_digest": raw.get("query_result_digest"),
        "build_ns": raw.get("build_ns"),
        "build_allocator": raw.get("build_allocator"),
        "snapshot_write_sync_ns": raw.get("snapshot_write_sync_ns"),
        "snapshot_write_allocator": raw.get("snapshot_write_allocator"),
        "open_ns": fresh.get("open_ns"),
        "read_ns": fresh.get("read_ns"),
        "memory": mem_summary,
        "query_count": len(elapsed),
        "query_elapsed_ns": elapsed,
        "query_p50_ns": percentile(elapsed, 50),
        "query_p95_ns": percentile(elapsed, 95),
        "query_p99_ns": percentile(elapsed, 99),
        "query_method": "nearest-rank percentile over query_results[].elapsed_ns",
        "index_allocation_components_after_open": raw.get("index_allocation_anatomy_after"),
    }


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1
    root = Path(sys.argv[1])
    out = Path(sys.argv[2])
    records = []
    for run_label, rel in RUNS.items():
        for pop in POPULATIONS:
            for fmt, ext in (("v1", ".json"), ("v2", ".json")):
                path = root / rel / f"{pop}-{fmt}{ext}"
                if not path.exists():
                    continue
                rec = describe(path, fmt)
                rec["run"] = run_label
                rec["artifact_file"] = str(Path(rel) / (f"{pop}-{fmt}.gnr" if fmt == "v1" else f"{pop}-{fmt}.gnrf"))
                records.append(rec)
    receipt = {
        "schema": "genesis.foundry.casting.economics-extract/v1",
        "attempt": "genesis-foundry-i-casting-20261205-v01",
        "record_count": len(records),
        "records": records,
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    for rec in records:
        print(rec["run"], rec["population"], rec["treatment"], rec["artifact_bytes"],
              "open_ms=%.2f" % ((rec["open_ns"] or 0) / 1e6),
              "p50_us=%.1f" % ((rec["query_p50_ns"] or 0) / 1e3),
              "parity=%s" % rec["fresh_process_exact_query_parity"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
