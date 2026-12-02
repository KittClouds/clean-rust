"""Replay read-only CLI inputs and record byte equality and fresh-process cost."""
import argparse
import ctypes
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import subprocess
import time

PROJECT = Path(__file__).resolve().parents[1]

if os.name == "nt":
    from ctypes import wintypes

    class MemoryCounters(ctypes.Structure):
        _fields_ = [
            ("cb", wintypes.DWORD),
            ("PageFaultCount", wintypes.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t),
            ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
            ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t),
            ("PeakPagefileUsage", ctypes.c_size_t),
        ]

    memory_info = ctypes.WinDLL("psapi").GetProcessMemoryInfo
    memory_info.argtypes = [wintypes.HANDLE, ctypes.POINTER(MemoryCounters), wintypes.DWORD]
    memory_info.restype = wintypes.BOOL


def run(binary, request):
    start = time.perf_counter_ns()
    with subprocess.Popen(
        [str(binary), "compare", str(PROJECT / request)],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    ) as child:
        output, error = child.communicate()
        elapsed = (time.perf_counter_ns() - start) / 1e6
        if child.returncode:
            raise RuntimeError(error.decode("utf-8", errors="replace"))
        peak = None
        if os.name == "nt":
            counters = MemoryCounters()
            counters.cb = ctypes.sizeof(counters)
            if memory_info(int(child._handle), ctypes.byref(counters), counters.cb):
                peak = counters.PeakWorkingSetSize
    return output, elapsed, peak


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path)
    parser.add_argument("--original-v00", type=Path, required=True)
    parser.add_argument("--original-v01", type=Path, required=True)
    parser.add_argument("--runs", type=int, default=30)
    args = parser.parse_args()
    if args.runs < 2:
        parser.error("at least two measured runs are required")
    suffix = ".exe" if os.name == "nt" else ""
    target = args.target / "release"
    old_runs = (
        (args.original_v00, "wtns", (
            "examples/cutover.json", "examples/insufficient.json", "examples/bank-v5-dev-probe.json",
        )),
        (args.original_v01, "wtns-markdown", (
            "examples/cutover.json", "wtns01/bank-v5.json", "wtns002/demo/request.json",
        )),
    )
    original_replay = []
    for old, new_name, requests in old_runs:
        for request in requests:
            expected = run(old, request)[0]
            actual = run(target / (new_name + suffix), request)[0]
            if expected != actual:
                raise RuntimeError(f"{new_name} changed bytes on {request}")
            original_replay.append({
                "entry_point": new_name, "request": request,
                "output_sha256": hashlib.sha256(actual).hexdigest(),
            })
    measurements = []
    contextual = target / ("wtns-context" + suffix)
    for request in ("examples/cutover.json", "wtns002/demo/request.json", "wtns01/bank-v5.json"):
        expected, cold_ms, _ = run(contextual, request)
        document = json.loads(expected)
        decision = document["resolved"]["decision"]
        samples, peaks = [], []
        for _ in range(args.runs):
            actual, elapsed, peak = run(contextual, request)
            if expected != actual:
                raise RuntimeError(f"contextual replay changed bytes on {request}")
            samples.append(elapsed)
            if peak is not None:
                peaks.append(peak)
        samples.sort()
        measurements.append({
            "request": request, "outcome": decision["outcome"],
            "current_state": decision["current_state"],
            "spans": len(document["trace"]["spans"]),
            "interpretations": len(document["trace"]["interpretations"]),
            "unresolved_spans": len(decision["unread_spans"]),
            "output_bytes": len(expected), "output_sha256": hashlib.sha256(expected).hexdigest(),
            "first_process_ms": round(cold_ms, 3),
            "p50_ms": round(statistics.median(samples), 3),
            "p95_ms": round(samples[math.ceil(len(samples) * .95) - 1], 3),
            "peak_working_set_bytes": max(peaks, default=None),
        })
    print(json.dumps({
        "schema": "wtns.contextual-replay.v1",
        "method": "fresh processes, stdout capture, file cache not cleared",
        "binary_sha256": hashlib.sha256(contextual.read_bytes()).hexdigest(),
        "runs_per_contextual_request": args.runs,
        "byte_exact_original_replay": original_replay,
        "byte_exact_contextual_replay": measurements,
    }, indent=2))


if __name__ == "__main__":
    main()
