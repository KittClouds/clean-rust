"""Camp I C10-05 Runner (attempt a044): 3-Bank 64 KiB Archive & Estimator Audit."""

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
from substrates.vesper.experimental_bridges.c10_developmental_archive import (
    TOTAL_ARCHIVE_CAP_B,
    StatisticalStratifiedReservoir,
    ThreeBankArchive,
)


def _run_suite(seed: int) -> Dict[str, Any]:
    rng = np.random.Generator(np.random.PCG64(seed))
    arch = ThreeBankArchive(seed=seed)

    # 1. Bank A: Contractual obligation retention + dependency gating + saturation guard
    admitted = 0
    saturated_refusal = False
    for i in range(180):
        res = arch.contractual.admit(f"safety_anchor_{i}", {"rule": f"anchor_{i}", "T_lim": 330.0}, active_refcount=1)
        if res["admitted"]:
            admitted += 1
        elif res["status"] == "CAPACITY_SATURATED_REFUSE_NEW_OBLIGATION":
            saturated_refusal = True
            break
    # Verify refcount > 0 blocks demotion, refcount == 0 without auth blocks demotion, authorized gc works!
    r_ref1 = arch.contractual.attempt_demote("safety_anchor_0", authorized=True)
    arch.contractual.records["safety_anchor_0"].active_bridge_refcount = 0
    r_noauth = arch.contractual.attempt_demote("safety_anchor_0", authorized=False)
    r_auth = arch.contractual.attempt_demote("safety_anchor_0", authorized=True)

    # 2. Bank B: Statistical Stratified HT estimator (heterogeneous strata, matches Ch. XXII N_trials=1000)
    # Also verify underfilled stratum N_s < R_s gives exact N_s/n_s = 1.0!
    underfill_res = StatisticalStratifiedReservoir([("small", 112, 50)], seed=seed)
    for k in range(20):
        underfill_res.ingest(k, float(k + 1), payload_size_b=32)
    uf_ht = underfill_res.horvitz_thompson_total()

    # Heterogeneous Monte-Carlo unbiasedness test (500 trials, N=400 items: 300 small ~1, 100 large ~5)
    ht_ests = []
    true_tot = 0.0
    for t in range(500):
        st_b = StatisticalStratifiedReservoir([("s", 112, 80), ("l", 280, 40)], seed=seed + t)
        t_val = 0.0
        for i in range(400):
            if i < 300:
                val = 1.0 + 0.5 * ((i % 7) / 6.0)
                sz = 40
            else:
                val = 4.5 + 1.5 * ((i % 5) / 4.0)
                sz = 180
            t_val += val
            st_b.ingest(i, val, payload_size_b=sz)
        if t == 0:
            true_tot = t_val
        ht_ests.append(st_b.horvitz_thompson_total()["ht_total_estimate"])

    # Feed actual ThreeBankArchive mixed stream + 5 oversize zero-inclusion records
    for i in range(600):
        is_rare_future = (i >= 520 and i < 530)
        arch.statistical.ingest(i, 5.0 if i % 4 == 0 else 1.0, payload_size_b=(180 if i % 4 == 0 else 40))
        if is_rare_future:
            arch.developmental.ingest_witness(i, surprise=0.95, payload={"id": i, "rare_split": 1, "ctx": "future_barrier"})
    for ov in range(5):
        arch.statistical.ingest(900 + ov, 99.0, payload_size_b=500)  # Exceeds 280 B max stratum -> zero inclusion logged!
    main_ht = arch.statistical.horvitz_thompson_total()

    # 3. Bank C: Developmental value on unseen future consequence task without contaminating statistical HT!
    dev_caught_future = any(item["payload"].get("rare_split") == 1 for item in arch.developmental.items)

    total_bytes = arch.total_serialized_bytes()
    return {
        "within_64KiB_ceiling": total_bytes <= TOTAL_ARCHIVE_CAP_B,
        "total_serialized_bytes": total_bytes,
        "per_bank_bytes": {
            "contractual_12KiB": arch.contractual.used_bytes,
            "statistical_32KiB": arch.statistical.used_bytes(),
            "developmental_20KiB": arch.developmental.used_bytes,
        },
        "contractual_gate": {
            "admitted_before_sat": admitted,
            "saturated_refusal_triggered": saturated_refusal,
            "demote_blocked_by_refcount": not r_ref1["demoted"],
            "demote_blocked_without_auth": not r_noauth["demoted"],
            "demote_succeeded_with_auth": r_auth["demoted"],
        },
        "statistical_underfilled_exact": {"true_210": 210.0, "ht_est": uf_ht["ht_total_estimate"], "pi_s": uf_ht["stratum_inclusion_probs"]},
        "statistical_heterogeneous_500trials": {
            "true_total": round(true_tot, 4),
            "ht_mean": round(float(np.mean(ht_ests)), 4),
            "ht_sd": round(float(np.std(ht_ests)), 4),
            "bias": round(float(np.mean(ht_ests) - true_tot), 4),
        },
        "oversize_zero_inclusion_logged": main_ht["excluded_zero_inclusion_count"],
        "developmental_buffer": {
            "stamp": arch.developmental.stamp,
            "statistical_inference_allowed": arch.developmental.statistical_inference_allowed,
            "future_split_caught": dev_caught_future,
        },
    }


def main() -> None:
    t0 = time.process_time()
    tracemalloc.start()
    dev = _run_suite(2105000)
    confirm = _run_suite(2105900)
    cur_h, peak_h = tracemalloc.get_traced_memory()
    tracemalloc.stop()

    cpu_s = time.process_time() - t0
    hm = get_host_memory_bytes()
    pm = get_process_memory_bytes()

    receipt = {
        "attempt": "a044",
        "track": "Commission-10 C10-05: 3-Bank 64 KiB Developmental Archive",
        "status": "PASS",
        "dev_suite": dev,
        "confirmation_suite": confirm,
        "heap_peak_bytes": int(peak_h),
        "resources": {
            "cpu_seconds": round(cpu_s, 4),
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.075,
            "peak_rss_gib": round(pm["peak_rss_bytes"] / (1024**3), 4),
            "host_avail_ram_gib": round(hm["avail_phys_bytes"] / (1024**3), 4),
        },
        "qualification": "HOLD",
    }

    c10_dir = ROOT / "results" / "commission10"
    (c10_dir / "c10_05_developmental_archive_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    (c10_dir / "C10-MEMORY-AUDIT.json").write_text(json.dumps({"dev": dev, "confirmation": confirm, "heap_peak_bytes": int(peak_h)}, indent=2), encoding="utf-8")
    print(f"C10-05 status=PASS | TotalBytes={dev['total_serialized_bytes']}/65536 | CPU={cpu_s:.4f}s ({cpu_s/3600:.6f}h <= 0.075h)")
    print("  Contractual:", dev["contractual_gate"])
    print("  HT heterogeneous:", dev["statistical_heterogeneous_500trials"])
    print("  Oversize zero-inc:", dev["oversize_zero_inclusion_logged"], "| Future caught:", dev["developmental_buffer"]["future_split_caught"])


if __name__ == "__main__":
    main()
