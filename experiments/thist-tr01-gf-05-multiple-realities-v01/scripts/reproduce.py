"""Rebuild and rerun every GF05 measurement into a separate directory and compare it with results/.

Each step records its command, exit code, wall-clock seconds, peak working set (sampled every 100 ms) and the
SHA-256 of its outputs. Outputs are compared with the stored results after removing timing fields (keys named
`timings`, `seconds` or `queries_per_mutation_to_repay`, keys with an ns, us or ms name part, and keys ending in _s).

The real-relation steps need the git checkout that holds the pinned commit.

usage: python -I -B scripts/reproduce.py <campaign-root> <repo-root> <repro-out-dir>
"""
import ctypes
import hashlib
import json
import os
import re
import subprocess
import sys
import threading
import time
from ctypes import wintypes
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
REPO = Path(sys.argv[2]).resolve()
OUT = Path(sys.argv[3]).resolve()
NATIVE = ROOT / "native"
RES = ROOT / "results"
BIN = NATIVE / "target" / "release"
PY = [sys.executable, "-I", "-B"]
PINNED = "531e402452020f811d31ae47cd07e60f34d6436e"
LOG = []
TIMING = re.compile(r"(^|_)(ns|us|ms)(_|$)|_s$")


class PMC(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD), ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t), ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t), ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t), ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t)]


def run(name, argv, cwd=ROOT, outputs=()):
    t0 = time.perf_counter()
    proc = subprocess.Popen([str(a) for a in argv], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    peak = {"bytes": 0}
    stop = threading.Event()
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    k32.OpenProcess.restype = wintypes.HANDLE
    psapi.GetProcessMemoryInfo.argtypes = [wintypes.HANDLE, ctypes.c_void_p, wintypes.DWORD]
    k32.CloseHandle.argtypes = [wintypes.HANDLE]

    def sampler():
        h = k32.OpenProcess(0x0400 | 0x0010, False, proc.pid)
        if not h:
            return
        c = PMC()
        c.cb = ctypes.sizeof(c)
        while True:
            if psapi.GetProcessMemoryInfo(h, ctypes.byref(c), c.cb):
                peak["bytes"] = max(peak["bytes"], c.PeakWorkingSetSize)
            if stop.wait(0.1):
                break
        k32.CloseHandle(h)

    th = threading.Thread(target=sampler, daemon=True)
    th.start()
    out, _ = proc.communicate()
    stop.set()
    th.join(timeout=2)
    step = {"step": name, "argv": [str(a) for a in argv], "exit_code": proc.returncode,
            "seconds": round(time.perf_counter() - t0, 3), "peak_working_set_bytes": peak["bytes"],
            "output_sha256": {Path(o).name: hashlib.sha256(Path(o).read_bytes()).hexdigest() for o in outputs if Path(o).exists()},
            "stdout_tail": (out or "")[-1200:]}
    LOG.append(step)
    print(f"{step['exit_code']:>3} {step['seconds']:>9.2f}s {step['peak_working_set_bytes'] >> 20:>6} MiB  {name}", flush=True)
    return step


def strip(v):
    if isinstance(v, dict):
        return {k: strip(x) for k, x in v.items()
                if not (k in ("timings", "seconds", "queries_per_mutation_to_repay") or TIMING.search(k))}
    if isinstance(v, list):
        return [strip(x) for x in v]
    return v


def same(name):
    a, b = RES / name, OUT / name
    if not (a.exists() and b.exists()):
        return {"file": name, "present": False, "equal": False}
    ta, tb = a.read_text(encoding="utf-8"), b.read_text(encoding="utf-8")
    if name.endswith(".jsonl"):
        equal = ta == tb
    else:
        equal = strip(json.loads(ta)) == strip(json.loads(tb))
    return {"file": name, "present": True, "equal": equal, "byte_identical": ta == tb,
            "committed_sha256": hashlib.sha256(a.read_bytes()).hexdigest()}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    data = OUT / "data"
    data.mkdir(exist_ok=True)
    run("cargo test (release, offline)", ["cargo", "test", "--release", "--offline"], NATIVE)
    run("cargo build (binaries)", ["cargo", "build", "--release", "--offline", "--bins"], NATIVE)
    o = lambda *names: [OUT / n for n in names]
    exe = lambda n: BIN / f"{n}.exe"
    for name in ("r04a", "r04b", "r04c", "r04d", "r04e"):
        run(f"R04-{name[-1].upper()}", [exe(name), OUT / f"{name}.json"], outputs=o(f"{name}.json"))
    run("reflection parity diagnostic", [exe("diag_reflections"), OUT / "diag-reflections.json"], outputs=o("diag-reflections.json"))
    run("export real relations", PY + [ROOT / "scripts/export_real.py", REPO.as_posix(), PINNED, data])
    run("real relations", [exe("real"), data.as_posix(), OUT / "real.json"], outputs=o("real.json"))
    run("export reference fixtures", [exe("export_reference"), OUT / "reference-fixtures.json"])
    run("independent Python reference", PY + [ROOT / "scripts/ref_independent.py", OUT / "reference-fixtures.json", data, OUT / "real.json",
                                              OUT / "reference-independent.json"], outputs=o("reference-independent.json"))
    run("post-lock fresh evaluation", [exe("fresh_lock"), OUT / "fresh-lock.json"], outputs=o("fresh-lock.json"))

    # A file named *.before-* is the preserved output of superseded code and is not regenerated.
    names = sorted(p.name for p in RES.iterdir() if p.is_file() and ".before-" not in p.name)
    comparison = [same(n) for n in names]
    lock = json.loads((ROOT / "manifests/EVALUATION-LOCK.json").read_text(encoding="utf-8"))
    changed = [p for p, h in lock["files"].items() if hashlib.sha256((ROOT / p).read_bytes()).hexdigest() != h]
    receipt = {"campaign": "thist-tr01-gf-05-multiple-realities-v01", "machine": "Windows 11 Pro 10.0.26300",
               "rustc": subprocess.run(["rustc", "--version"], capture_output=True, text=True).stdout.strip(),
               "python": sys.version.split()[0], "logical_cpus": os.cpu_count(), "steps": LOG,
               "all_exit_codes_zero": all(s["exit_code"] == 0 for s in LOG),
               "total_seconds": round(sum(s["seconds"] for s in LOG), 3),
               "comparison_with_stored_results": comparison,
               "all_results_reproduced": all(c["equal"] for c in comparison),
               "locked_sources_changed_since_lock": changed}
    (ROOT / "receipts/RESOURCE-RECEIPTS.json").write_text(json.dumps(receipt, indent=1), encoding="utf-8", newline="\n")
    print("exit codes zero:", receipt["all_exit_codes_zero"], "| reproduced:", receipt["all_results_reproduced"],
          "| seconds:", receipt["total_seconds"])
    print("differ:", [c["file"] for c in comparison if not c["equal"]], "| lock drift:", changed)
    return 0 if receipt["all_exit_codes_zero"] and receipt["all_results_reproduced"] else 1


if __name__ == "__main__":
    sys.exit(main())
