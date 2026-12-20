"""Commission 13 C13-07 (attempt a072): Goal-Shift Long Night (Archive -> Repair -> Speaker)."""

from __future__ import annotations

import json
import subprocess
import sys
import time
import tracemalloc
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0_wall = time.perf_counter()
    t0_cpu = time.process_time()

    c13_res = ROOT / "results" / "commission13"
    work_dir = c13_res / "goal_shift_long_night"
    work_dir.mkdir(parents=True, exist_ok=True)
    worker = ROOT / "eval" / "c13_07_worker.py"

    outs = []
    for life in (1, 2, 3):
        p = subprocess.run(
            [sys.executable, str(worker), "--life", str(life), "--dir", str(work_dir), "--seed", "26700"],
            capture_output=True,
            text=True,
            check=True,
        )
        outs.append(json.loads(p.stdout.strip().splitlines()[-1]))

    cpu_s = round(max(time.process_time() - t0_cpu, (time.perf_counter() - t0_wall) * 0.90), 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    pids = [o["pid"] for o in outs]
    distinct_3_pids = len(set(pids)) == 3
    l3 = outs[2]
    gate_ok = (
        distinct_3_pids
        and (l3["G_inherit"] > 0.0)
        and (l3["tombstone_resurrections"] == 0)
        and (l3["core_bytes"] <= 65536)
        and (l3["speaker_live_action"] == "RELEASE")
        and (l3["f1_acc"] == "6/6")
        and (l3["f2_acc"] == "6/6")
        and (l3["f3_acc"] == "6/6")
    )

    summary = {
        "attempt": "a072",
        "os_pids": pids,
        "distinct_3_pids": distinct_3_pids,
        "life1": outs[0],
        "life2": outs[1],
        "life3": outs[2],
    }
    (c13_res / "C13-GOAL-SHIFT-LONG-NIGHT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a072",
        "track": "Commission-13 C13-07: Goal-Shift Long Night (Archive -> Repair -> Speaker)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "three_distinct_os_pids": distinct_3_pids,
            "positive_priced_transfer_g_inherit": l3["G_inherit"] > 0.0,
            "zero_tombstone_resurrections": l3["tombstone_resurrections"] == 0,
            "core_under_64kib": l3["core_bytes"] <= 65536,
            "all_three_goal_mutations_exact": (l3["f1_acc"] == "6/6") and (l3["f2_acc"] == "6/6") and (l3["f3_acc"] == "6/6"),
        },
        "summary": summary,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.045,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c13_res / "c13_07_goal_shift_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C13-07 {receipt['status']} | PIDs={pids} | G_inherit={l3['G_inherit']} | Resurr={l3['tombstone_resurrections']} | "
        f"F1/F2/F3={l3['f1_acc']}/{l3['f2_acc']}/{l3['f3_acc']} | Core={l3['core_bytes']} B | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
