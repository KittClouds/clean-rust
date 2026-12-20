"""Re-run every result-producing step into a fresh directory, recording wall time and peak working set.

usage: python -I -B reproduce.py <repo-root> <fresh-data-dir> <fresh-results-dir> <cargo-target-dir>
"""
import ctypes
import ctypes.wintypes as wt
import hashlib
import json
import platform
import subprocess
import sys
import time
from pathlib import Path

repo, data, res, target = (Path(a) for a in sys.argv[1:5])
camp = repo / "experiments/thist-tr01-gf-02-growing-trees-v01"
sc = camp / "scripts"
rel = target / "release"
for d in (data / "r00", data / "r01", res):
    d.mkdir(parents=True, exist_ok=True)


class Counters(ctypes.Structure):
    _fields_ = [("cb", wt.DWORD), ("PageFaultCount", wt.DWORD)] + [(n, ctypes.c_size_t) for n in (
        "PeakWorkingSetSize", "WorkingSetSize", "QuotaPeakPagedPoolUsage", "QuotaPagedPoolUsage",
        "QuotaPeakNonPagedPoolUsage", "QuotaNonPagedPoolUsage", "PagefileUsage", "PeakPagefileUsage")]


psapi = ctypes.WinDLL("psapi")
psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(Counters), wt.DWORD]


def run(name, cmd):
    t0 = time.perf_counter()
    p = subprocess.Popen([str(c) for c in cmd], stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    err = p.stderr.read()
    code = p.wait()
    c = Counters()
    c.cb = ctypes.sizeof(c)
    ok = psapi.GetProcessMemoryInfo(int(p._handle), ctypes.byref(c), c.cb)
    rec = {"step": name, "exit_code": code, "wall_seconds": round(time.perf_counter() - t0, 2),
           "peak_working_set_bytes": c.PeakWorkingSetSize if ok else None}
    print(rec, flush=True)
    if code:
        sys.stderr.write(err.decode(errors="replace")[-3000:])
        raise SystemExit(code)
    return rec


py = [sys.executable, "-I", "-B"]
steps = [
    ("r00_historical", [rel / "r00_historical.exe", repo, data / "r00"]),
    ("r00_reference", py + [sc / "r00_reference.py", repo, data / "r00", res / "R00-REFERENCE.json"]),
    ("r00d_product_manifold", [rel / "thist-tr01-r00d.exe", repo, res / "R00D-PRODUCT-MANIFOLD.json"]),
    ("r01_sweep", [rel / "r01_sweep.exe", res]),
    ("r01_math_reference", py + [sc / "r01_math_reference.py", res / "sweep.jsonl", res / "R01-MATH-REFERENCE.json"]),
    ("r01_frontier", [rel / "r01_frontier.exe", res / "R01-FRONTIER.json"]),
    ("r01_precision", [rel / "r01_precision.exe", data / "r01/precision-pairs.jsonl"]),
    ("r01_precision_reference", py + [sc / "r01_precision_reference.py", data / "r01/precision-pairs.jsonl", res / "R01-PRECISION.json"]),
    ("r01_export_real", py + [sc / "r01_export_real.py", repo, data / "r01"]),
    ("r01_real", [rel / "r01_real.exe", repo, data / "r01", res]),
]
receipts = [run(n, c) for n, c in steps]
binaries = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(rel.glob("*.exe"))}
(res / "RESOURCE-RECEIPTS.json").write_text(json.dumps({
    "host": {"cpu": platform.processor(), "os": platform.platform(), "python": sys.version.split()[0],
             "rustc": subprocess.run(["rustc", "--version"], capture_output=True, text=True).stdout.strip()},
    "steps": receipts, "binary_sha256": binaries, "gpu_used": False, "network_used": False}, indent=1), encoding="utf-8")
