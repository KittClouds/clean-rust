"""Peak working set of the runner for one arm on one population (Windows).

    python -I -B peak_memory.py <out.json> <scratch-dir> <grimoire-forge.exe> <experiments-dir>

Every process prepares the tasks and computes the inherited reference answers, and confirms its
survivors both through K0 and through the certified body, so all arms share that floor.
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
for population in ["forge-deep6", "forge-deep7", "forge-wide7"]:
    for arm in ["G0", "G1", "S0", "S1", "F0", "SLall"]:
        results[f"{population}:{arm}"] = peak([exe, "arms", root, f"{scratch}/{population}-{arm}", population, "1", arm])
json.dump(results, open(out, "w", encoding="utf-8", newline="\n"), indent=1)
for k, v in results.items():
    print(f"{k:28s} {v / 2**20:8.1f} MiB")
