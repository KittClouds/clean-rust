"""Working set of a process holding n separately admitted copies of the 109-definition library.

    python -I -B retention.py <forge.exe> <experiments-dir> <scratch-dir> <out.json>
"""
import ctypes
import ctypes.wintypes as w
import json
import subprocess
import sys


class Counters(ctypes.Structure):
    _fields_ = [("cb", w.DWORD), ("faults", w.DWORD)] + [(n, ctypes.c_size_t) for n in
                ("peak_ws", "ws", "qpp", "qp", "qpnp", "qnp", "pagefile", "peak_pagefile")]


def working_set(pid):
    handle = ctypes.windll.kernel32.OpenProcess(0x0410, False, pid)
    c = Counters()
    c.cb = ctypes.sizeof(c)
    assert ctypes.windll.psapi.GetProcessMemoryInfo(w.HANDLE(handle), ctypes.byref(c), c.cb)
    ctypes.windll.kernel32.CloseHandle(w.HANDLE(handle))
    return c.ws


forge, root, scratch, out = sys.argv[1:5]
ctypes.windll.kernel32.OpenProcess.restype = w.HANDLE
rows = {}
for copies in (0, 100, 500):
    p = subprocess.Popen([forge, "retention", root, scratch, str(copies)], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, text=True)
    assert p.stdout.readline().startswith("held")
    rows[copies] = working_set(p.pid)
    p.communicate("\n")
report = {"working_set_bytes": rows, "bytes_per_library": (rows[500] - rows[0]) / 500,
          "cross_check_100": (rows[100] - rows[0]) / 100}
text = json.dumps(report, indent=2)
print(text)
open(out, "w", encoding="utf-8", newline="\n").write(text + "\n")
