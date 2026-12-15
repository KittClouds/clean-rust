#!/usr/bin/env python3
"""ATLAS-00 real-artifact check: stream-verify the frozen Convergence P2-header sidecars.

For each arm (CV0..CV3) and each retained run (plain and final-source-r02), this:
  1. verifies the sidecar bytes against the record count and digest the Rust writer put in its
     result JSON (independent Python digest of the same bytes);
  2. compares the two copies of each arm record by record in lockstep.
Nothing is copied or materialised. Only metadata and digests are written to the receipt.
Charged resources are recorded separately: wall time per check and peak working set of this process.
"""
from __future__ import annotations

import ctypes
from ctypes import wintypes
import hashlib
import json
from pathlib import Path
import sys
import time
from datetime import datetime, timezone

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
import atlas_stream_verify as av  # noqa: E402

OUTPUT = Path("D:/genesis-monolith-convergence-20261205/output")
RECEIPT = ROOT / "receipts" / "ATLAS-00-CONVERGENCE-SIDECAR-STREAM-VERIFY-V01.json"
ARMS = ["CV0", "CV1", "CV2", "CV3"]
RUNS = {"plain": "", "final-source-r02": "-final-source-r02"}


class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
                ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t)]


def peak_working_set_bytes() -> int:
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel32.GetCurrentProcess.restype = wintypes.HANDLE
    psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wintypes.DWORD]
    psapi.GetProcessMemoryInfo.restype = wintypes.BOOL
    counters = PROCESS_MEMORY_COUNTERS()
    counters.cb = ctypes.sizeof(counters)
    if not psapi.GetProcessMemoryInfo(kernel32.GetCurrentProcess(), ctypes.byref(counters), counters.cb):
        raise ctypes.WinError(ctypes.get_last_error(), "GetProcessMemoryInfo")
    return int(counters.PeakWorkingSetSize)


def expected_p2(json_path: Path) -> dict:
    data = json.loads(json_path.read_text(encoding="utf-8"))
    ordered = data["exact_information_atlas"]["p2_headers"]["ordered_stream"]
    return {"record_count": int(ordered["record_count"]), "records_sha256": ordered["records_sha256"],
            "source_sha256": ordered["source_sha256"], "data_bytes": int(ordered["data_bytes"])}


def main() -> int:
    started = time.monotonic()
    verify_rows = []
    compare_rows = []
    failures = 0
    for arm in ARMS:
        paths = {}
        for run, suffix in RUNS.items():
            base = OUTPUT / f"{arm}-SCALE100K-exact-capacity{suffix}.json"
            sidecar = OUTPUT / f"{arm}-SCALE100K-exact-capacity{suffix}.json.p2-headers.ig01m.bin"
            exp = expected_p2(base)
            t0 = time.monotonic()
            receipt = av.verify(sidecar, "p2", exp["source_sha256"], exp["record_count"], exp["records_sha256"])
            receipt["seconds"] = round(time.monotonic() - t0, 2)
            receipt["arm"] = arm
            receipt["run"] = run
            receipt["json_expected"] = exp
            receipt["checks"]["json_data_bytes_match"] = receipt["file_bytes"] == exp["data_bytes"]
            receipt["all_checks_passed"] = all(receipt["checks"].values())
            verify_rows.append({k: receipt[k] for k in (
                "arm", "run", "file_bytes", "seconds", "checks", "all_checks_passed", "json_expected",
                "scanned_record_count", "scanned_records_sha256")})
            failures += 0 if receipt["all_checks_passed"] else 1
            paths[run] = sidecar
            print(f"{arm} {run:17s} verify {'PASS' if receipt['all_checks_passed'] else 'FAIL'} "
                  f"records={receipt['scanned_record_count']} sha={receipt['scanned_records_sha256'][:12]}...")
        t0 = time.monotonic()
        cmp = av.compare(paths["plain"], paths["final-source-r02"], "p2")
        cmp["arm"] = arm
        cmp["seconds"] = round(time.monotonic() - t0, 2)
        compare_rows.append({k: cmp[k] for k in (
            "arm", "records_compared", "mismatch_count", "first_mismatch_index", "identical", "seconds",
            "a_scanned_records_sha256", "b_scanned_records_sha256")})
        failures += 0 if cmp["identical"] else 1
        print(f"{arm} plain vs final-source-r02 compare {'IDENTICAL' if cmp['identical'] else 'DIFFERS'} "
              f"records={cmp['records_compared']} mismatches={cmp['mismatch_count']}")

    receipt = {
        "schema": "genesis.atlas.convergence-sidecar-stream-verify/v1",
        "stage": "ATLAS-00",
        "scope": "real frozen Convergence P2-header sidecars; verification only, no re-execution",
        "verifier_path": "scripts/atlas_stream_verify.py",
        "verifier_sha256": hashlib.sha256((HERE / "atlas_stream_verify.py").read_bytes()).hexdigest(),
        "verify_rows": verify_rows,
        "compare_rows": compare_rows,
        "failures": failures,
        "all_passed": failures == 0,
        "charged": {
            "total_wall_seconds": round(time.monotonic() - started, 2),
            "peak_working_set_bytes": peak_working_set_bytes(),
            "note": "sidecars read once per check; no sidecar copies written; only this receipt is written",
        },
        "generated_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
    }
    RECEIPT.parent.mkdir(parents=True, exist_ok=True)
    RECEIPT.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"\nfailures={failures}; peak working set {receipt['charged']['peak_working_set_bytes']/2**20:.1f} MiB; "
          f"wall {receipt['charged']['total_wall_seconds']} s; receipt: {RECEIPT}")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
