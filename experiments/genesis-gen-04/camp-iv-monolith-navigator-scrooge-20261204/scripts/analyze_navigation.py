from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
from statistics import mean, median


SEMANTIC_FIELDS = (
    "query_id", "query_sequence", "query_sha256", "status", "error",
    "candidate_count", "menu_ids", "packed_ids", "packing",
)
EVENT_FIELDS = (
    "operation_seq", "parent_event", "operation", "namespace", "doc", "term_id",
    "classification", "outcome", "payload_bytes_accessed", "materialized_spans",
    "materialized_occurrences",
)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def load_run(path: Path) -> dict:
    rows = [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]
    headers = [row for row in rows if row.get("record_type") == "header"]
    observations = [row for row in rows if row.get("record_type") == "observation"]
    complete = [row for row in rows if row.get("record_type") == "complete"]
    if len(headers) != 1 or len(complete) != 1:
        raise ValueError(f"{path}: expected one header and one completion row")
    payloads = [row.get("payload", {}) for row in observations]
    if len(payloads) != 36:
        raise ValueError(f"{path}: expected 36 observations, got {len(payloads)}")
    return {"path": str(path), "sha256": sha256(path), "header": headers[0],
            "observations": payloads, "complete": complete[0]}


def percentile(values: list[int], q: float) -> int | None:
    if not values:
        return None
    ordered = sorted(values)
    return ordered[max(0, math.ceil(q * len(ordered)) - 1)]


def latency_summary(run: dict) -> dict:
    values = [int(row["elapsed_ns"]) for row in run["observations"]]
    return {
        "queries": len(values),
        "mean_ns": mean(values),
        "median_ns": median(values),
        "p95_ns_nearest_rank": percentile(values, 0.95),
        "max_ns": max(values),
        "total_ns": sum(values),
    }


def nav_summary(run: dict) -> dict:
    events = [event for row in run["observations"] for event in row.get("events", [])]
    native = [row["native_counters"] for row in run["observations"]]
    return {
        "event_count": len(events),
        "native_header_visits": sum(int(x["header_visits"]) for x in native),
        "native_header_bytes": sum(int(e["header_bytes_inspected"]) for e in events),
        "payload_bytes": sum(int(x["payload_bytes"]) for x in native),
        "materialized_spans": sum(int(x["materialized_spans"]) for x in native),
        "materialized_occurrences": sum(int(x["materialized_occurrences"]) for x in native),
        "prefix_reused_events": sum(bool(e.get("navigator_reused_prefix")) for e in events),
        "headers_scanned_by_navigator": sum(int(e.get("navigator_scanned_headers", 0)) for e in events),
        "fallback_events": sum(bool(e.get("navigator_fallback")) for e in events),
        "max_cached_entries": max((int(e.get("navigator_cached_entries", 0)) for e in events), default=0),
        "max_cached_blocks": max((int(e.get("navigator_cached_blocks", 0)) for e in events), default=0),
        "max_cached_chunks": max((int(e.get("navigator_cached_chunks", 0)) for e in events), default=0),
        "max_navigator_reserved_bytes": max((int(e.get("navigator_reserved_bytes", 0)) for e in events), default=0),
        "max_workspace_bytes_observed_at_lookup": max((int(e.get("scratch_bytes_before", 0)) for e in events), default=0),
        "workspace_navigator_capacity_bytes": max((int(row.get("navigator_workspace_capacity_bytes", 0)) for row in run["observations"]), default=0),
    }


def compare(reference: dict, navigator: dict) -> dict:
    ref_rows = reference["observations"]
    nav_rows = navigator["observations"]
    query_exact = True
    event_identity_exact = True
    first_mismatch = None
    event_count = 0
    for i, (ref, nav) in enumerate(zip(ref_rows, nav_rows)):
        left = {key: ref.get(key) for key in SEMANTIC_FIELDS}
        right = {key: nav.get(key) for key in SEMANTIC_FIELDS}
        if left != right:
            query_exact = False
            first_mismatch = first_mismatch or {"query_index": i, "reference": left, "navigator": right}
        ref_events = ref.get("events", [])
        nav_events = nav.get("events", [])
        if len(ref_events) != len(nav_events):
            event_identity_exact = False
            first_mismatch = first_mismatch or {"query_index": i, "reason": "event_count", "reference": len(ref_events), "navigator": len(nav_events)}
            continue
        event_count += len(ref_events)
        for j, (re, ne) in enumerate(zip(ref_events, nav_events)):
            if any(re.get(key) != ne.get(key) for key in EVENT_FIELDS):
                event_identity_exact = False
                first_mismatch = first_mismatch or {"query_index": i, "event_index": j, "reason": "semantic_event_fields"}
    ref_metrics = nav_summary(reference)
    nav_metrics = nav_summary(navigator)
    saved_visits = ref_metrics["native_header_visits"] - nav_metrics["native_header_visits"]
    saved_bytes = ref_metrics["native_header_bytes"] - nav_metrics["native_header_bytes"]
    return {
        "schema": "genesis.monolith.navigation-comparison/v1",
        "classification": "developmental_only",
        "input_identity_equal": (
            reference["header"].get("source_sha256") == navigator["header"].get("source_sha256")
            and reference["header"].get("expected", {}).get("observation_count")
            == navigator["header"].get("expected", {}).get("observation_count")
        ),
        "reference": {"path": reference["path"], "sha256": reference["sha256"], "attempt_id": reference["header"].get("attempt_id"),
                      "workload_id": reference["header"].get("workload_id"), "latency": latency_summary(reference), "metrics": ref_metrics},
        "navigator": {"path": navigator["path"], "sha256": navigator["sha256"], "attempt_id": navigator["header"].get("attempt_id"),
                      "workload_id": navigator["header"].get("workload_id"), "latency": latency_summary(navigator), "metrics": nav_metrics},
        "exactness": {"query_output_parity": query_exact, "access_event_identity_parity": event_identity_exact,
                      "compared_queries": len(ref_rows), "compared_events": event_count, "first_mismatch": first_mismatch},
        "navigation_effect": {"reference_header_visits": ref_metrics["native_header_visits"],
                              "navigator_header_visits": nav_metrics["native_header_visits"],
                              "header_visits_saved": saved_visits,
                              "header_visit_reduction_fraction": saved_visits / ref_metrics["native_header_visits"] if ref_metrics["native_header_visits"] else None,
                              "reference_header_bytes": ref_metrics["native_header_bytes"],
                              "navigator_header_bytes": nav_metrics["native_header_bytes"],
                              "header_bytes_saved": saved_bytes,
                              "header_byte_reduction_fraction": saved_bytes / ref_metrics["native_header_bytes"] if ref_metrics["native_header_bytes"] else None},
        "limitations": ["One exposed 36-query LONGPROSE development workload; not a population qualification.",
                        "Instrumented debug execution; latency is diagnostic and not a production serving measurement.",
                        "The navigator adds bounded query-workspace memory; this is not a retained-index memory saving."],
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("reference", type=Path)
    parser.add_argument("navigator", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    ref = load_run(args.reference)
    nav = load_run(args.navigator)
    report = compare(ref, nav)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output), "sha256": sha256(args.output),
                      "query_output_parity": report["exactness"]["query_output_parity"],
                      "access_event_identity_parity": report["exactness"]["access_event_identity_parity"],
                      "navigation_effect": report["navigation_effect"],
                      "latency_reference": report["reference"]["latency"],
                      "latency_navigator": report["navigator"]["latency"],
                      "navigator_metrics": report["navigator"]["metrics"]}, indent=2))


if __name__ == "__main__":
    main()
