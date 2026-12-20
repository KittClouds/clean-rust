"""Wren's bench · single entry point and resource ledger.

Runs the three bench scripts in order and meters each with process_time.
Reproduce:

    set OPENBLAS_NUM_THREADS=1
    python -I run_all.py
"""
import json
import os
import sys
import time
import tracemalloc

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import wren_bench_ch23 as A
import wren_probe_diag as B
import wren_probe_diag2 as C


def metered(name, fn):
    tracemalloc.start()
    t0 = time.process_time()
    w0 = time.time()
    fn()
    cpu = time.process_time() - t0
    wall = time.time() - w0
    peak = tracemalloc.get_traced_memory()[1]
    tracemalloc.stop()
    return dict(script=name, cpu_seconds=round(cpu, 4), wall_seconds=round(wall, 4),
                cpu_core_hours=round(cpu / 3600.0, 8), peak_bytes=int(peak))


def main():
    cwd = os.getcwd()
    os.chdir(HERE)
    rows = [
        metered("wren_bench_ch23.py", A.main),
        metered("wren_probe_diag.py", B.main),
        metered("wren_probe_diag2.py", C.main),
    ]
    total_cpu = sum(r["cpu_seconds"] for r in rows)
    ledger = dict(
        bench="WREN-CH23-BENCH-V01",
        script_rows=rows,
        total_cpu_seconds=round(total_cpu, 4),
        total_cpu_core_hours=round(total_cpu / 3600.0, 8),
        peak_bytes=max(r["peak_bytes"] for r in rows),
        peak_gib=round(max(r["peak_bytes"] for r in rows) / (1024 ** 3), 4),
    )
    with open(os.path.join(HERE, "wren_bench_ledger.json"), "w", encoding="utf-8") as f:
        json.dump(ledger, f, indent=2)
    os.chdir(cwd)
    print(json.dumps(ledger, indent=2))


if __name__ == "__main__":
    main()
