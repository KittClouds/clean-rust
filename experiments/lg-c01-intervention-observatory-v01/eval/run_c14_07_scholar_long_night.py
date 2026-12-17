"""Commission 14 C14-07 (attempt a081): The Scholar's Long Night (Cross-Death Discourse & Inheritance)."""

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

    c14_res = ROOT / "results" / "commission14"
    work_dir = c14_res / "scholar_long_night"
    work_dir.mkdir(parents=True, exist_ok=True)
    lex_path = ROOT / "results" / "commission13" / "C13-05-LEXICAL-STORE.json"
    worker = ROOT / "eval" / "c14_07_worker.py"

    outs = []
    for life in (1, 2, 3):
        p = subprocess.run(
            [sys.executable, str(worker), "--life", str(life), "--dir", str(work_dir), "--lex", str(lex_path)],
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
    l2, l3 = outs[1], outs[2]
    gate_ok = (
        distinct_3_pids
        and (l2["melts"] == 0)
        and (not l2["dogmatic_cling"])
        and l3["chimera_retained_exact"]
        and (l3["G_inherit"] > 0.0)
        and (l3["tombstone_fabrications"] == 0)
        and (l3["core_bytes"] <= 65536)
        and (l3["cadence_turn7"] == "RELEASE_VERIFIED")
    )

    summary = {
        "attempt": "a081",
        "os_pids": pids,
        "distinct_3_pids": distinct_3_pids,
        "lexical_store_bytes": lex_path.stat().st_size,
        "life1": outs[0],
        "life2": l2,
        "life3": l3,
    }
    (c14_res / "C14-SCHOLAR-LONG-NIGHT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a081",
        "track": "Commission-14 C14-07: The Scholar's Long Night",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "three_distinct_os_pids": distinct_3_pids,
            "zero_dogmatic_cling_and_melts": (l2["melts"] == 0) and (not l2["dogmatic_cling"]),
            "positive_priced_transfer": l3["G_inherit"] > 0.0,
            "zero_tombstone_fabrications": l3["tombstone_fabrications"] == 0,
            "core_under_64kib": l3["core_bytes"] <= 65536,
        },
        "summary": summary,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.040,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c14_res / "c14_07_scholar_long_night_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C14-07 {receipt['status']} | PIDs={pids} | G_inherit={l3['G_inherit']} | Dogmatic={l2['dogmatic_cling']} Melts={l2['melts']} | "
        f"TombFab={l3['tombstone_fabrications']} | Core={l3['core_bytes']}B | Cadence={l3['cadence_surface']!r} | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
