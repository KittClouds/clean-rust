"""Rebuild and rerun every GF04 measurement into a separate directory and compare it with results/.

Each step records its command, exit code, wall-clock seconds, peak working set (sampled every 100 ms) and the
SHA-256 of its outputs. Outputs are compared with the committed results after removing timing fields (keys named
`timings` or `lookup_cost`, `seconds`, and keys ending in _ns, _us, _ms or _s).

usage: python -I -B scripts/reproduce.py <campaign-root> <gf02-data-root> <repro-out-dir>
"""
import ctypes
import hashlib
import json
import os
import subprocess
import sys
import threading
import time
from ctypes import wintypes
from pathlib import Path

ROOT = Path(sys.argv[1]).resolve()
DATA = Path(sys.argv[2])
OUT = Path(sys.argv[3]).resolve()
NATIVE = ROOT / "native"
RES = ROOT / "results"
BIN = NATIVE / "target" / "release"
PY = [sys.executable, "-I", "-B"]
LOG = []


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
                if not (k in ("timings", "lookup_cost", "seconds") or k.endswith(("_ns", "_us", "_ms", "_s")))}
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
    run("cargo test (release, offline)", ["cargo", "test", "--release", "--offline"], NATIVE)
    run("cargo build (binaries)", ["cargo", "build", "--release", "--offline", "--bins"], NATIVE)
    o = lambda *names: [OUT / n for n in names]
    exe = lambda n: BIN / f"{n}.exe"
    run("R03-A anatomy and oracle", [exe("anatomy"), OUT], outputs=o("anatomy.json"))
    run("R03-B algebraic cone", [exe("cone_reference"), OUT], outputs=o("cone-reference.json", "cone-points.jsonl"))
    run("R03-B 90-digit angular reference", PY + [ROOT / "scripts/ref_angular.py", OUT / "cone-points.jsonl", OUT / "angular-reference.json"],
        outputs=o("angular-reference.json"))
    run("R03-C construction atlas", [exe("construction_atlas"), OUT], outputs=o("construction-atlas.json", "distance-first-edges.json"))
    run("R03-C 400-digit distance-first reference", PY + [ROOT / "scripts/ref_distance_first.py", OUT / "distance-first-edges.json",
                                                          OUT / "distance-first-reference.json"], outputs=o("distance-first-reference.json"))
    run("R03-D transport atlas", [exe("transport_atlas"), OUT], outputs=o("transport-atlas.json"))
    run("R03-E relation study", [exe("relation_study"), OUT, (DATA / "r01/h0-tree.json").as_posix()], outputs=o("relation-study.json"))
    for label, sample in (("h0", "0"), ("h0scale", "2000000")):
        run(f"real tree {label}", [exe("real_order"), (DATA / f"r01/{label}-tree.json").as_posix(), label, sample, OUT],
            outputs=o(f"real-{label}.json", f"real-{label}-p2-sample.json"))
        run(f"real tree {label} 120-digit distance-first check",
            PY + [ROOT / "scripts/ref_distance_first.py", OUT / f"real-{label}-p2-sample.json", OUT / f"real-{label}-p2-reference.json", "120"],
            outputs=o(f"real-{label}-p2-reference.json"))
    run("post-lock fresh fixtures", [exe("fresh_lock"), OUT], outputs=o("fresh-lock.json"))

    names = sorted(p.name for p in RES.iterdir() if p.is_file())
    comparison = [same(n) for n in names]
    lock = json.loads((ROOT / "manifests/EVALUATION-LOCK.json").read_text(encoding="utf-8"))
    changed = [p for p, h in lock["source_sha256"].items() if hashlib.sha256((ROOT / p).read_bytes()).hexdigest() != h]
    receipt = {"campaign": "thist-tr01-gf-04-geometry-of-order-v01", "machine": "Windows 11 Pro 10.0.26300",
               "rustc": subprocess.run(["rustc", "--version"], capture_output=True, text=True).stdout.strip(),
               "python": sys.version.split()[0], "logical_cpus": os.cpu_count(), "steps": LOG,
               "all_exit_codes_zero": all(s["exit_code"] == 0 for s in LOG),
               "total_seconds": round(sum(s["seconds"] for s in LOG), 3),
               "comparison_with_committed_results": comparison,
               "all_results_reproduced": all(c["equal"] for c in comparison),
               "locked_sources_changed_since_lock": changed}
    (ROOT / "receipts/RESOURCE-RECEIPTS.json").write_text(json.dumps(receipt, indent=1), encoding="utf-8", newline="\n")
    print("exit codes zero:", receipt["all_exit_codes_zero"], "| reproduced:", receipt["all_results_reproduced"],
          "| seconds:", receipt["total_seconds"])
    print("differ:", [c["file"] for c in comparison if not c["equal"]], "| lock drift:", changed)
    return 0 if receipt["all_exit_codes_zero"] and receipt["all_results_reproduced"] else 1


if __name__ == "__main__":
    sys.exit(main())
