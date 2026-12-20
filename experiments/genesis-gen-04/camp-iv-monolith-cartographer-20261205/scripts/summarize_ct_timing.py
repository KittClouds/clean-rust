#!/usr/bin/env python3
"""Validate and summarize the frozen six-pair CT0/CT1 timing matrix."""

from __future__ import annotations

import hashlib
import json
import statistics
from datetime import datetime, timezone
from pathlib import Path

CAMPAIGN = Path(r"C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-monolith-cartographer-20261205")
OUT = Path(r"D:\genesis-monolith-cartographer-20261205\output")
LOCK_PATH = CAMPAIGN / "receipts/CT-05-TIMING-LOCK-V01.json"
DEST = CAMPAIGN / "receipts/CT-05-TIMING-SUMMARY-V01.json"


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def median_range(values: list[float]) -> dict[str, float]:
    return {"median": statistics.median(values), "minimum": min(values), "maximum": max(values)}


def load_pair(workload: str, block: int) -> tuple[dict, dict, Path, Path]:
    stem = f"b{block:02d}"
    base = OUT / "timing" / workload
    c0_path, c1_path = base / f"{stem}-ct0.json", base / f"{stem}-ct1.json"
    c0, c1 = json.loads(c0_path.read_text(encoding="utf-8")), json.loads(c1_path.read_text(encoding="utf-8"))
    return c0, c1, c0_path, c1_path


def summarize_workload(workload: str, fingerprint_key: str, expected_runs: int) -> dict:
    pairs = []
    arm_values = {"CT0": {key: [] for key in ("p50_ns", "p95_ns", "p99_ns", "build_ns")},
                  "CT1": {key: [] for key in ("p50_ns", "p95_ns", "p99_ns", "build_ns")}}
    ratio_values = {key: [] for key in ("p50", "p95", "p99")}
    files = []
    for block in range(1, 7):
        c0, c1, p0, p1 = load_pair(workload, block)
        f0, f1 = c0[fingerprint_key], c1[fingerprint_key]
        r0, r1 = c0["ranked_candidates_first_32_sha256"], c1["ranked_candidates_first_32_sha256"]
        if f0 != f1 or r0 != r1:
            raise SystemExit(f"output or ranking fingerprint mismatch: {workload} block {block}")
        block_key = "block" if workload == "scale100k" else "paired_block"
        if c0[block_key] != block or c1[block_key] != block:
            raise SystemExit(f"block identity mismatch: {workload} block {block}")
        c0_build_key = "engine_build_and_capacity_compaction_ns" if workload == "scale100k" else "build_and_compaction_ns"
        c1_build_key = c0_build_key
        arm_values["CT0"]["p50_ns"].append(float(c0["p50_ns"]))
        arm_values["CT1"]["p50_ns"].append(float(c1["p50_ns"]))
        for percentile in ("p95", "p99"):
            arm_values["CT0"][f"{percentile}_ns"].append(float(c0[f"{percentile}_ns"]))
            arm_values["CT1"][f"{percentile}_ns"].append(float(c1[f"{percentile}_ns"]))
        arm_values["CT0"]["build_ns"].append(float(c0[c0_build_key]))
        arm_values["CT1"]["build_ns"].append(float(c1[c1_build_key]))
        ratios = {key: float(c1[f"{key}_ns"]) / float(c0[f"{key}_ns"]) for key in ("p50", "p95", "p99")}
        for key, value in ratios.items():
            ratio_values[key].append(value)
        pairs.append({"block": block, "exact_fingerprint_match": True, "output_fingerprint": f0,
                      "ranked_first32_fingerprint": r0, "ratios_CT1_over_CT0": ratios})
        for arm, path in (("CT0", p0), ("CT1", p1)):
            files.append({"path": str(path), "bytes": path.stat().st_size, "sha256": digest(path), "arm": arm, "block": block})
    if len(files) != expected_runs:
        raise SystemExit(f"unexpected result count for {workload}: {len(files)}")
    ratio_summary = {key: median_range(values) for key, values in ratio_values.items()}
    margins = {"p50": 1.10, "p95": 1.10, "p99": 1.20}
    disposition = {key: ratio_summary[key]["median"] <= margins[key] for key in margins}
    arm_summary = {arm: {key: median_range(values) for key, values in fields.items()} for arm, fields in arm_values.items()}
    return {"pairs": pairs, "ratio_summary_CT1_over_CT0": ratio_summary, "frozen_margins": margins,
            "median_ratio_margin_pass": disposition, "all_exact_output_and_ranking_fingerprints": True,
            "arm_percentile_and_build_ns": arm_summary, "result_artifacts": files}


def main() -> None:
    if DEST.exists():
        raise SystemExit(f"refusing to overwrite existing summary: {DEST}")
    json.loads(LOCK_PATH.read_text(encoding="utf-8"))
    workloads = {
        "SCALE100K": summarize_workload("scale100k", "output_sha256", 12),
        "LONGPROSE": summarize_workload("longprose", "menu_and_delivery_sha256", 12),
    }
    ledger = [json.loads(line) for line in (OUT / "supervisor-ledger.jsonl").read_text(encoding="utf-8").splitlines() if line.strip()]
    supervised = []
    for item in workloads.values():
        for artifact in item["result_artifacts"]:
            result_path = Path(str(artifact["path"]))
            log_path = OUT / "timing" / "logs" / f"{result_path.parent.name}-{result_path.stem}.log"
            if not log_path.is_file():
                raise SystemExit(f"missing execution log: {log_path}")
            expected = str(log_path)
            match = next((entry for entry in ledger if expected in " ".join(str(v) for v in entry["command"])), None)
            if match is None or match["exit_code"] != 0 or match["job_memory_limit_readback_bytes"] != 4294967296:
                raise SystemExit(f"missing or failed supervised timing receipt for {expected}")
            supervised.append({"log_path": expected, "log_bytes": log_path.stat().st_size, "log_sha256": digest(log_path),
                               "exit_code": match["exit_code"], "wall_seconds": match["wall_seconds"],
                               "job_peak_commit_bytes": match["job_peak_commit_bytes"], "cumulative_seconds_after": match["cumulative_seconds_after"],
                               "disk_growth_peak_sampled_bytes": match["disk_growth_peak_sampled_bytes"],
                               "output_growth_peak_sampled_bytes": match["output_growth_peak_sampled_bytes"]})

    lock_bytes = LOCK_PATH.stat().st_size
    result = {
        "schema": "genesis.monolith.cartographer-clean-timing-summary/v1",
        "classification": "developmental_descriptive_comparison",
        "created_utc": datetime.now(timezone.utc).isoformat(),
        "timing_lock": {"path": str(LOCK_PATH), "sha256": digest(LOCK_PATH), "bytes": lock_bytes},
        "workloads": workloads,
        "interpretation": {
            "SCALE100K": "exact outputs; evaluate paired latency ratios against frozen margins; no protected inputs",
            "LONGPROSE": "exact outputs; evaluate paired latency ratios against frozen margins; exposed development workload",
            "scope_limit": "Six paired blocks are descriptive, not inferential or production qualification. No post-outcome tuning or repeats were performed.",
        },
        "supervised_timing_receipts": supervised,
        "supervised_timing_run_count": len(supervised),
        "cumulative_supervised_seconds_at_last_timing_run": max(float(row["cumulative_seconds_after"]) for row in supervised),
    }
    DEST.parent.mkdir(parents=True, exist_ok=True)
    data = (json.dumps(result, indent=2, ensure_ascii=False) + "\n").encode("utf-8")
    with DEST.open("xb") as handle:
        handle.write(data)
    print(json.dumps({"path": str(DEST), "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest(),
                      "timing_lock_sha256": digest(LOCK_PATH), "pairs": 12, "supervised_runs": len(supervised)}))


if __name__ == "__main__":
    main()
