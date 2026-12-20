"""Peak working set of the runner for one arm on one population (Windows).

    python -I peak_memory.py <out.json> <scratch-dir> <runner.exe> <experiments-dir>

Each process also prepares tasks and computes the two goal-directed reference answers per task, so
goal-mode arms share that floor.
"""
import ctypes
import ctypes.wintypes as w
import json
import subprocess
import sys


class Counters(ctypes.Structure):
    _fields_ = [("cb", w.DWORD), ("faults", w.DWORD)] + [(n, ctypes.c_size_t) for n in (
        "peak_working_set", "working_set", "peak_paged", "paged", "peak_nonpaged", "nonpaged", "pagefile",
        "peak_pagefile")]


def peak(command):
    process = subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    process.wait()
    assert process.returncode == 0, command
    c = Counters()
    c.cb = ctypes.sizeof(c)
    assert ctypes.windll.psapi.GetProcessMemoryInfo(w.HANDLE(int(process._handle)), ctypes.byref(c), c.cb)
    return c.peak_working_set


out, scratch, exe, root = sys.argv[1:5]
results = {}
for arm in ["G0", "L1-compatible", "A-B2", "A-probe-every", "A-every"]:
    for population in ["deep7", "dual7"]:
        results[f"{population}:{arm}"] = peak([exe, "stress", f"{scratch}/{population}-{arm}", "1", population, arm])
for arm in ["E0", "E1", "G0", "L1-compatible"]:
    results[f"exposed:{arm}"] = peak([exe, "arms", root, "config/exposed-populations.json",
                                      f"{scratch}/exposed-{arm}", "6", "1", arm])
json.dump(results, open(out, "w", encoding="utf-8", newline="\n"), indent=1)
for k, v in results.items():
    print(f"{k:28s} {v / 2**20:8.1f} MiB")
