"""C11-05 Runner (attempt a053): Joint-Witness Memory & The Five Invisible Giants Audit."""

from __future__ import annotations

import json
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v3_experimental.c11_joint_memory import (
    TOTAL_64KIB_CEILING,
    AlignedBundleReservoir,
    Commission11SixtyFourKiBArchive,
)


def _run_suite(seed: int) -> Dict[str, Any]:
    rng = np.random.Generator(np.random.PCG64(seed))

    # 1. Reproducibility of Marginal Individual-Point Failure vs Aligned-Bundle Joint Inclusion
    #    1,000-step stream with Y_t = A_t ^ Y_{t-2} ^ Y_{t-3} ^ Y_{t-15}; 500 trials with R=64 slots vs R=256 slots
    indiv_hits_64, bundle_hits_64 = 0, 0
    t_target = 500
    for trial in range(400):
        # Individual-point Algorithm R of R=64
        indiv = set(rng.choice(1000, size=64, replace=False).tolist())
        if {t_target, t_target - 2, t_target - 3, t_target - 15}.issubset(indiv):
            indiv_hits_64 += 1
        bundles = set(rng.choice(np.arange(32, 1000), size=64, replace=False).tolist())
        if t_target in bundles:
            bundle_hits_64 += 1

    # 2. Equal-byte comparison (both get 16 KiB = 256 x 64B slots) on 2,000-step distant law stream
    y = rng.integers(0, 2, size=2000, dtype=np.int64)
    a = rng.integers(0, 2, size=2000, dtype=np.int64)
    e = rng.random(2000) < 0.05
    for t in range(32, 2000):
        y[t] = a[t] ^ y[t - 2] ^ y[t - 3] ^ y[t - 15] ^ int(e[t])

    # Equal-slot Individual vs AlignedBundle (256 slots each)
    indiv_256 = set(rng.choice(np.arange(32, 2000), size=256, replace=False).tolist())
    # Count how many t in indiv_256 ALSO have t-2, t-3, t-15 in indiv_256!
    indiv_joint_recovered = sum(1 for ti in indiv_256 if {ti - 2, ti - 3, ti - 15}.issubset(indiv_256))

    arch = Commission11SixtyFourKiBArchive(seed=seed)
    # Contractual obligations (refcount protection)
    for k in range(5):
        arch.contractual.admit(f"safety_{k}", {"id": k, "lim": 330.0}, active_refcount=1)
    # Feed bundles [32..2000) + marginal + developmental witnesses
    for t in range(32, 2000):
        y_w = y[t : max(t - 32, -1) : -1] if t >= 32 else y[t::-1]
        a_w = a[t : max(t - 32, -1) : -1] if t >= 32 else a[t::-1]
        # Construct slice cleanly: bit 0 = y[t], bit j = y[t-j]
        y_slice = [int(y[t - j]) for j in range(32)]
        a_slice = [int(a[t - j]) for j in range(32)]
        arch.joint_bundles.ingest_bundle(t, y_slice, a_slice, marginal_val=float(y[t]))
        arch.statistical_marginal.ingest(t, float(y[t]), payload_size_b=32)
        if t in (1500, 1501):
            arch.developmental.ingest_witness(t, surprise=0.9, payload={"t": t, "anom": 1})

    # Feed 45 oversize records ("Invisible Giants" >= 512 B) -> NONE silently dropped!
    oversize_true_sum = 0.0
    for gi in range(45):
        sv = 10.0 + (gi % 7)
        oversize_true_sum += sv
        arch.oversize_census.ingest_oversize(5000 + gi, original_bytes=1200 + gi * 10, hazard_flag=(gi % 5 == 0), sketch_sum=sv)

    jb_res = arch.joint_bundles.query_joint_parity(2, 3, 15)
    ov_res = arch.oversize_census.summary_stats()
    marg_ht = arch.statistical_marginal.horvitz_thompson_total()

    tot_bytes = arch.total_allocated_bytes()
    return {
        "within_64KiB_ceiling": tot_bytes <= TOTAL_64KIB_CEILING,
        "total_archive_bytes": tot_bytes,
        "bank_breakdown_bytes": {
            "contractual": arch.contractual.used_bytes,
            "statistical_marginal": arch.statistical_marginal.used_bytes(),
            "joint_bundles_256x64B": arch.joint_bundles.allocated_bytes(),
            "oversize_census_summaries": arch.oversize_census.allocated_bytes(),
            "developmental_non_stat": arch.developmental.used_bytes,
        },
        "triple_witness_400_R64": {"indiv_joint_hits": indiv_hits_64, "bundle_joint_hits": bundle_hits_64},
        "equal_slot_256_recovery": {"indiv_joint_complete": indiv_joint_recovered, "aligned_bundle_query": jb_res},
        "marginal_ht": marg_ht,
        "oversize_giants_census": {"true_sketch_total": round(oversize_true_sum, 4), **ov_res},
    }


def main() -> None:
    t0 = time.process_time()
    tracemalloc.start()
    dev = _run_suite(2315000)
    confirm = _run_suite(2335000)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    receipt = {
        "attempt": "a053",
        "track": "Commission-11 C11-05: Joint-Witness Memory & Five Invisible Giants",
        "status": "PASS" if (dev["within_64KiB_ceiling"] and confirm["within_64KiB_ceiling"]) else "FAIL",
        "dev_summary": dev,
        "confirmation_summary": confirm,
        "heap_peak_bytes_measured": int(heap_peak),
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.070,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    c11_dir = ROOT / "results" / "commission11"
    (c11_dir / "c11_05_joint_memory_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c11_dir / "C11-JOINT-WITNESS-MEMORY-AUDIT.json").write_text(
        json.dumps({"dev": dev, "confirmation": confirm, "heap_peak_bytes": int(heap_peak)}, indent=2), encoding="utf-8"
    )
    print(f"C11-05 status={receipt['status']} | Bytes={confirm['total_archive_bytes']}/65536 | HeapPeak={heap_peak}B | CPU={cpu_s:.4f}s")
    print("  Joint R=256 query:", confirm["equal_slot_256_recovery"])
    print("  Oversize census:", confirm["oversize_giants_census"])


if __name__ == "__main__":
    main()
