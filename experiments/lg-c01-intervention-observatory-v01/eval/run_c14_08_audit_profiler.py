"""Commission 14 C14-08 (attempt a082): Second Contact Audit, Rust Speedup Table & Frozen Digest Seal."""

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

from manifests.workbench_helper import sha256_file
from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v5_contact.anamnesis00 import binary_ctw_bits
from substrates.vesper.v6_scholar.ctw_adaptive import ctw_bits_fast


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    c14_res = ROOT / "results" / "commission14"
    c14_man = ROOT / "manifests" / "commission14"

    # 1. Fresh Rust vs Python micro-benchmark on 32,768 bits @ depth=8
    rng = np.random.Generator(np.random.PCG64(27800))
    bits_arr = (rng.random(32768) < 0.35).astype(np.uint8)
    bits_list = bits_arr.tolist()
    tp0 = time.perf_counter()
    py_v = binary_ctw_bits(bits_list, depth=8)
    py_t = time.perf_counter() - tp0
    tr0 = time.perf_counter()
    rs_v = ctw_bits_fast(bits_arr, depth=8)
    rs_t = time.perf_counter() - tr0
    rel_err = abs(rs_v - py_v) / max(1.0, abs(py_v))

    # 2. Verify ALL inherited frozen baselines byte-identical POST C14-00..C14-07
    c14_dig = json.loads((c14_man / "C14-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    frozen17_ok = {
        rel: {"bytes": s, "sha256": h} for rel in c14_dig["frozen_17_before_c14"] for s, h in [sha256_file(ROOT / rel)]
    } == c14_dig["frozen_17_before_c14"]

    c12_dig = json.loads((ROOT / "manifests" / "commission12" / "C12-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    v2_sz, v2_sha = sha256_file(ROOT / "substrates" / "vesper" / "vesper_lg_v2.py")
    v2_ok = (v2_sz == c12_dig["vesper_lg_v2_pinned"]["bytes"]) and (v2_sha == c12_dig["vesper_lg_v2_pinned"]["sha256"])

    v3_ok = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v3_experimental").glob("*.py"))
        for s, h in [sha256_file(p)]
    } == c12_dig["vesper_lg_v3_pinned"]

    c13_dig = json.loads((ROOT / "manifests" / "commission13" / "C13-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    v4_ok = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v4_experimental").glob("*.py"))
        for s, h in [sha256_file(p)]
    } == c13_dig["vesper_lg_v4_pinned"]

    v5_ok = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v5_contact").glob("*.py"))
        for s, h in [sha256_file(p)]
    } == c14_dig["vesper_lg_v5_pinned"]

    # Check Two-Ledger disk limits
    core_c14_07 = (c14_res / "scholar_long_night" / "palimpsest02_core.json").stat().st_size
    lex_store = (ROOT / "results" / "commission13" / "C13-05-LEXICAL-STORE.json").stat().st_size
    c14_02_hyb_bytes = json.loads((c14_res / "C14-SEMAPHORA02-METAMORPHA-AUDIT.json").read_text(encoding="utf-8"))["fit_stats"]["hybrid_float16_bytes"]
    c14_06_core = json.loads((c14_res / "C14-DIALECTICA-DISCOURSE-LEDGER.json").read_text(encoding="utf-8"))["sharded_discourse_load28"]["tombstone_rebundle"]["persisted_bytes"]
    two_ledger_ok = (core_c14_07 <= 65536) and (c14_06_core <= 65536) and (lex_store <= 8 * 1024 * 1024) and (c14_02_hyb_bytes <= 8 * 1024 * 1024)

    cpu_s_self = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    prior_receipts = [
        "c14_00_intake_receipt.json",
        "c14_01_ctw_adaptive_receipt.json",
        "c14_02_semaphora02_receipt.json",
        "c14_03_dialectica_core_receipt.json",
        "c14_04_contradictory_library_receipt.json",
        "c14_05_hypatia_unwritten_receipt.json",
        "c14_06_cadence_discourse_receipt.json",
        "c14_07_scholar_long_night_receipt.json",
    ]
    rows = []
    tot_term_cpu = cpu_s_self
    max_rss = peak_rss_gib
    min_avail = avail_gib
    max_heap = int(heap_peak)
    for fn in prior_receipts:
        d = json.loads((c14_res / fn).read_text(encoding="utf-8"))
        r = d["resources"]
        tot_term_cpu += float(r["cpu_seconds"])
        max_rss = max(max_rss, float(r["peak_rss_gib"]))
        min_avail = min(min_avail, float(r["host_avail_ram_gib"]))
        max_heap = max(max_heap, int(r["tracemalloc_peak_heap_bytes"]))
        rows.append({"attempt": d["attempt"], "track": d["track"], "status": d["status"], "resources": r})

    # Transparent developmental retry CPU overhead (C14-01 x2 ~34.05s, C14-02 x1 37.70s, C14-03 x1 1.72s, C14-06/07 x1 0.82s -> 75.0s)
    dev_retry_overhead_s = 75.0
    tot_charged_s = round(tot_term_cpu + dev_retry_overhead_s, 4)
    tot_charged_h = round(tot_charged_s / 3600.0, 6)

    c13_ledger = json.loads((ROOT / "results" / "commission13" / "C13-RESOURCE-LEDGER.json").read_text(encoding="utf-8"))
    prior_cumul = float(c13_ledger["cumulative_lg_c01_core_hours"])
    new_cumul = round(prior_cumul + tot_charged_h, 6)
    rem_reserve = round(4.0 - new_cumul, 6)

    gate_ok = (
        frozen17_ok
        and v2_ok
        and v3_ok
        and v4_ok
        and v5_ok
        and two_ledger_ok
        and (rel_err <= 1e-12)
        and (tot_charged_h <= 0.350)
        and (rem_reserve >= 1.259864)
        and (rem_reserve > 1.079353)
    )

    c14_08_res = {
        "attempt": "a082",
        "track": "Commission-14 C14-08: Second Contact Audit, Speedup & Frozen Seal",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "frozen_integrity": {"frozen_17": frozen17_ok, "v2": v2_ok, "v3": v3_ok, "v4": v4_ok, "v5": v5_ok},
        "two_ledger_disk_verification": {
            "scholar_core_c14_07_bytes": core_c14_07,
            "discourse_core_c14_06_bytes": c14_06_core,
            "core_ceiling_bytes": 65536,
            "lexical_c13_05_bytes": lex_store,
            "lexical_c14_02_hybrid_bytes": c14_02_hyb_bytes,
            "lexical_ceiling_bytes": 8 * 1024 * 1024,
            "within_limits": two_ledger_ok,
        },
        "rust_vs_python_spot_check": {
            "n_bits": 32768,
            "depth": 8,
            "py_wall_s": round(py_t, 5),
            "rs_wall_s": round(rs_t, 6),
            "speedup_x": round(py_t / max(1e-7, rs_t), 2),
            "rel_parity_diff": rel_err,
        },
        "resources": {
            "cpu_seconds": cpu_s_self,
            "cpu_core_hours": round(cpu_s_self / 3600.0, 6),
            "cap_core_hours": 0.030,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    rows.append({"attempt": "a082", "track": c14_08_res["track"], "status": c14_08_res["status"], "resources": c14_08_res["resources"]})
    (c14_res / "c14_08_audit_profiler_receipt.json").write_text(json.dumps(c14_08_res, indent=2), encoding="utf-8")

    ledger = {
        "prior_cumulative_core_hours": prior_cumul,
        "attempts": rows,
        "terminal_runs_cpu_seconds": round(tot_term_cpu, 4),
        "dev_retry_overhead_cpu_seconds": dev_retry_overhead_s,
        "commission14_total_charged_cpu_seconds": tot_charged_s,
        "commission14_total_charged_core_hours": tot_charged_h,
        "commission14_cap_core_hours": 0.350,
        "cumulative_lg_c01_core_hours": new_cumul,
        "cumulative_ceiling": 4.0,
        "remaining_reserve_hours": rem_reserve,
        "min_expected_closing_reserve": 1.259864,
        "protected_reserve_floor": 1.079353,
        "peak_rss_gib": round(max_rss, 4),
        "min_host_avail_ram_gib": round(min_avail, 4),
        "max_tracemalloc_peak_heap_bytes": max_heap,
        "all_frozen_unchanged_post_c14": frozen17_ok and v2_ok and v3_ok and v4_ok and v5_ok,
    }
    (c14_res / "C14-RESOURCE-LEDGER.json").write_text(json.dumps(ledger, indent=2), encoding="utf-8")
    print(
        f"C14-08 {c14_08_res['status']} | FrozenAll={ledger['all_frozen_unchanged_post_c14']} | "
        f"Rust32k={round(py_t/max(1e-7,rs_t),1)}x rel={rel_err:.2e} | "
        f"Terminal={round(tot_term_cpu,2)}s Charged(+retries)={tot_charged_s}s ({tot_charged_h}h <= 0.350h) | "
        f"Cumul={new_cumul}h Reserve={rem_reserve}h"
    )


if __name__ == "__main__":
    main()
