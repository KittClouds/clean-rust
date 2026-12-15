"""Peak working set of one rung V acquisition process (Windows).

    python -I -B dv_memory.py <out.json> <scratch-dir> <grimoire-forge.exe> <experiments-dir> <history,...>

One process per history file runs every acquisition arm, so each figure is the largest arm's, not one
arm's alone.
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


out, scratch, exe, root, histories = sys.argv[1:6]
results = {h: peak([exe, "acquire", root, scratch, h]) for h in histories.split(",")}
with open(out, "w", encoding="utf-8") as handle:
    json.dump(results, handle, indent=1)
print(json.dumps(results))
