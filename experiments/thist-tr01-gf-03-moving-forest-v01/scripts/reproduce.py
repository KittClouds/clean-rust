"""Reproduce every GF03 measurement from the committed sources and the external GF02 data.

Steps (in order): cargo test; build the binaries; v1 fixtures (mpmath, 200 digits); v1 observer atlas;
v2 fixtures (exact rational reference); rapidity atlas; interval and adaptive study; real-tree aggregate
distortion (H0 and H0-SCALE); frame anatomy; lazy relocation study; mutation lifecycle; SO+ gauge.

Each step records its command, exit code, wall-clock seconds, peak working set (sampled every 100 ms on Windows),
and the SHA-256 of every output file. Timing fields differ between runs; all other outputs must match a prior run.

usage: python -I -B scripts/reproduce.py <campaign-root> <gf02-data-root> <cargo-target-dir> [--skip-slow]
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
TARGET = Path(sys.argv[3]).resolve()
SKIP_SLOW = "--skip-slow" in sys.argv
NATIVE = ROOT / "native"
RES = ROOT / "results"
REC = ROOT / "receipts"
BIN = TARGET / "release"
PY = [sys.executable, "-I", "-B"]
ENV = dict(os.environ, CARGO_TARGET_DIR=str(TARGET))


class PMC(ctypes.Structure):
    _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD), ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t), ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t), ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t), ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t)]


def run(name, argv, cwd, outputs=()):
    """Run one step, sampling the peak working set of the child process while it runs."""
    t0 = time.perf_counter()
    proc = subprocess.Popen(argv, cwd=cwd, env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    peak = {"bytes": 0}
    stop = threading.Event()
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    PROC_QUERY = 0x0400 | 0x0010

    def sampler():
        h = k32.OpenProcess(PROC_QUERY, False, proc.pid)
        if not h:
            return
        c = PMC()
        c.cb = ctypes.sizeof(c)
        while not stop.is_set():
            if psapi.GetProcessMemoryInfo(h, ctypes.byref(c), c.cb):
                peak["bytes"] = max(peak["bytes"], c.PeakWorkingSetSize)
            time.sleep(0.1)
        k32.CloseHandle(h)

    th = threading.Thread(target=sampler, daemon=True)
    th.start()
    out, _ = proc.communicate()
    stop.set()
    th.join(timeout=2)
    secs = time.perf_counter() - t0
    hashes = {}
    for o in outputs:
        p = Path(o)
        if p.exists():
            hashes[str(p.relative_to(ROOT)).replace("\\", "/")] = hashlib.sha256(p.read_bytes()).hexdigest()
    return {"step": name, "argv": [str(a) for a in argv], "exit_code": proc.returncode, "seconds": round(secs, 3),
            "peak_working_set_bytes": peak["bytes"], "output_sha256": hashes,
            "stdout_tail": out[-1500:] if out else ""}


def main():
    REC.mkdir(parents=True, exist_ok=True)
    steps = []
    steps.append(run("cargo test (release, offline)", ["cargo", "test", "--release", "--offline"], NATIVE))
    steps.append(run("cargo build (binaries)", ["cargo", "build", "--release", "--offline", "--bins"], NATIVE))
    steps.append(run("v1 fixtures (mpmath 200 digits)", PY + [str(ROOT / "scripts/make_fixtures.py"), str(RES / "fixtures.json")], ROOT,
                     [RES / "fixtures.json"]))
    steps.append(run("v1 observer atlas", [str(BIN / "observer_atlas.exe"), str(RES / "fixtures.json"), str(RES / "observer-atlas.jsonl"),
                                           str(RES / "observer-atlas-summary.json")], ROOT,
                     [RES / "observer-atlas.jsonl", RES / "observer-atlas-summary.json"]))
    steps.append(run("v2 fixtures (exact rational reference)", PY + [str(ROOT / "scripts/make_fixtures_v2.py"), str(RES / "fixtures.json"),
                                                                     str(RES / "fixtures-v2.json")], ROOT, [RES / "fixtures-v2.json"]))
    steps.append(run("rapidity atlas v2", [str(BIN / "rapidity_atlas.exe"), str(RES / "fixtures-v2.json"), str(RES / "rapidity-atlas-v2.jsonl"),
                                           str(RES / "rapidity-atlas-v2-summary.json")], ROOT,
                     [RES / "rapidity-atlas-v2.jsonl", RES / "rapidity-atlas-v2-summary.json"]))
    steps.append(run("interval and adaptive precision", PY + [str(ROOT / "scripts/interval_adaptive.py"), str(RES / "fixtures-v2.json"),
                                                              str(RES / "interval-adaptive-v2.jsonl"), str(RES / "interval-adaptive-v2-summary.json")],
                     ROOT, [RES / "interval-adaptive-v2.jsonl", RES / "interval-adaptive-v2-summary.json"]))
    h0 = DATA / "r01" / "h0-tree.json"
    h0s = DATA / "r01" / "h0scale-tree.json"
    steps.append(run("real tree aggregate distortion H0", [str(BIN / "real_forest.exe"), str(h0), str(RES / "REAL-FOREST-H0-DIM8-TAU2.json"),
                                                           "1.4615164302533956", "0.6842208402861552"], ROOT,
                     [RES / "REAL-FOREST-H0-DIM8-TAU2.json"]))
    steps.append(run("real tree aggregate distortion H0-SCALE", [str(BIN / "real_forest.exe"), str(h0s), str(RES / "REAL-FOREST-H0SCALE-DIM8-TAU2.json"),
                                                                 "1.7184079630029918", "0.5819339886277396"], ROOT,
                     [RES / "REAL-FOREST-H0SCALE-DIM8-TAU2.json"]))
    steps.append(run("frame anatomy", [str(BIN / "frame_anatomy.exe"), str(h0s), str(RES / "FRAME-ANATOMY.json")], ROOT,
                     [RES / "FRAME-ANATOMY.json"]))
    steps.append(run("SO+ gauge on the real tree", [str(BIN / "so_plus_gauge.exe"), str(h0s), str(RES / "SO-PLUS-GAUGE.json")], ROOT,
                     [RES / "SO-PLUS-GAUGE.json"]))
    if not SKIP_SLOW:
        steps.append(run("lazy relocation study", [str(BIN / "lazy_study.exe"), str(h0s), str(RES / "LAZY-RELOCATION-STUDY.json")], ROOT,
                         [RES / "LAZY-RELOCATION-STUDY.json"]))
        steps.append(run("mutation lifecycle (K=500)", [str(BIN / "mutation_lifecycle.exe"), str(h0s), str(RES / "MUTATION-LIFECYCLE.json"), "500"],
                         ROOT, [RES / "MUTATION-LIFECYCLE.json"]))
    receipt = {
        "campaign": "thist-tr01-gf-03-moving-forest-v01",
        "machine": "Windows 11 Pro 10.0.26300", "rustc": "1.96.0", "python": sys.version.split()[0],
        "external_data_root": str(DATA), "cargo_target_dir": str(TARGET),
        "slow_steps_skipped": SKIP_SLOW, "steps": steps,
        "all_exit_codes_zero": all(s["exit_code"] == 0 for s in steps),
        "total_seconds": round(sum(s["seconds"] for s in steps), 3),
        "note": "Timing fields (seconds, peak_working_set_bytes) vary between runs; output hashes of deterministic steps must not.",
    }
    (REC / "RESOURCE-RECEIPTS.json").write_text(json.dumps(receipt, indent=1), encoding="utf-8", newline="\n")
    print(json.dumps({k: v for k, v in receipt.items() if k != "steps"}, indent=1))
    for s in steps:
        print(f"{s['exit_code']:>3} {s['seconds']:>9.2f}s  {s['step']}")
    return 0 if receipt["all_exit_codes_zero"] else 1


if __name__ == "__main__":
    sys.exit(main())
