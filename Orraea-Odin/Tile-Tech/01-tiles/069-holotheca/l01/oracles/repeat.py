"""Runs the timings three times at two sizes and keeps the median of every figure, and all runs.

    python -B repeat.py <bench.exe> <work folder> <out.json>
"""
import ctypes
import json
import os
import statistics
import subprocess
import sys
import time

EXE, WORK, OUT = sys.argv[1:4]


def load():
    """How busy the machine is over one second, in percent."""
    def read():
        t = [ctypes.c_uint64() for _ in range(3)]
        ctypes.windll.kernel32.GetSystemTimes(*map(ctypes.byref, t))
        return [x.value for x in t]
    a = read()
    time.sleep(1)
    idle, kernel, user = (y - x for x, y in zip(a, read()))
    return 100 - idle * 100 // (kernel + user)


os.makedirs(WORK, exist_ok=True)
runs = {}
for size in ("100000", "1000000"):
    for n in range(3):
        end = time.monotonic() + 20
        while (busy := load()) > 10 and time.monotonic() < end:
            pass
        path = os.path.join(WORK, f"{size}-{n + 1}.json")
        subprocess.run([EXE, WORK, path, size], check=True)
        with open(path, encoding="utf-8") as f:
            runs.setdefault(size, []).append(json.load(f) | {"load_percent_at_start": busy})
        print(size, "run", n + 1, "load at start", busy, "%", flush=True)
middle = {size: {k: int(statistics.median(r[k] for r in rs)) for k in rs[0]} for size, rs in runs.items()}
with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    json.dump(dict(median=middle, runs=runs), f, indent=1)
    f.write("\n")
