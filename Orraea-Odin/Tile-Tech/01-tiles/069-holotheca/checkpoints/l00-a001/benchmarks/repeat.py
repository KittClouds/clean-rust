"""Runs the benchmark three times and keeps the median of every figure, and all three runs.

    python -B repeat.py <holotheca_bench.exe> <work folder> <out.json> [runs]

Each run first waits, at most a minute, until the machine is at most 10% busy. The load it started with is written down
either way, so a noisy result can be recognised.
"""
import json
import os
import statistics
import subprocess
import sys
import time

EXE, WORK, OUT = sys.argv[1:4]
RUNS = int(sys.argv[4]) if len(sys.argv) > 4 else 3
LOAD = "(Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter \"Name='_Total'\").PercentProcessorTime"


def load():
    out = subprocess.run(["powershell", "-NoProfile", "-Command", f"$a={LOAD}; Start-Sleep 1; $b={LOAD}; [int](($a+$b)/2)"], capture_output=True, text=True, check=True)
    return int(out.stdout)


runs = []
for n in range(RUNS):
    end = time.monotonic() + 60
    busy = load()
    while busy > 10 and time.monotonic() < end:
        time.sleep(2)
        busy = load()
    path = os.path.join(WORK, f"run{n + 1}.json")
    os.makedirs(WORK, exist_ok=True)
    subprocess.run([EXE, WORK, path], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    with open(path, encoding="utf-8") as f:
        runs.append(json.load(f))
    runs[-1]["load_percent_at_start"] = busy
    print("run", n + 1, "load at start", busy, "%", flush=True)

middle = {case: {k: int(statistics.median(r[case][k] for r in runs)) for k in figures} for case, figures in runs[0].items() if isinstance(figures, dict)}
with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    json.dump(dict(median=middle, runs=runs), f, indent=1)
    f.write("\n")
