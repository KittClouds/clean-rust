"""Commission 13 C13-08 (attempt a073): First Contact Audit, Python Hotspot Profiler & Frozen Digest Seal."""

from __future__ import annotations

import cProfile
import hashlib
import io
import json
import pstats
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
from substrates.vesper.v5_contact.anamnesis00 import binary_ctw_bits, delta_spans
from substrates.vesper.v5_contact.phantasma01 import D_PHASE, ShardedPhantasma01WM, pack_nibbles
from substrates.vesper.v5_contact.voice_echo00 import LexicalStore8MiB


def profile_hotspots() -> Dict[str, Any]:
    """Pure Python/NumPy hotspot profiler across representative C13 kernels (no Rust compiled/run)."""
    t_total_0 = time.process_time()

    # 1. ANAMNESIS DP span alignment
    pairs = [(f" \t{i:04d}\x85\u00a0", f"{i:04d}") for i in range(600)]
    t0 = time.process_time()
    delta_spans.cache_clear()
    for a, b in pairs:
        delta_spans(a, b)
    dp_s = time.process_time() - t0

    # 2. Binary CTW over 16,384 bits (2 KiB UTF-8 document slice)
    rng = np.random.Generator(np.random.PCG64(26800))
    bits = rng.integers(0, 2, size=16384, dtype=np.uint8).tolist()
    t0 = time.process_time()
    _ = binary_ctw_bits(bits, depth=8)
    ctw_s = time.process_time() - t0

    # 3. Sharded PHANTASMA-01 Load=32 unpack & query
    X_pack = pack_nibbles(rng.integers(0, 16, size=(32, D_PHASE), dtype=np.uint8))
    wm = ShardedPhantasma01WM(X_pack, k_max_per_shard=12)
    rows = np.stack([rng.permutation(32)[:32] for _ in range(4)], axis=1)
    wm.store_relations(rows)
    t0 = time.process_time()
    for i in range(64):
        wm.query_field4([int(rows[i % 32, 0]), int(rows[i % 32, 1]), int(rows[i % 32, 2])], verify_composite=True)
    ph_s = time.process_time() - t0

    # 4. Lexical Store top-k dot-product scan (V=6,500, D=128 int8)
    mat_i8 = rng.integers(-127, 128, size=(6500, 128), dtype=np.int8)
    q = rng.integers(-127, 128, size=128, dtype=np.int8).astype(np.float32)
    t0 = time.process_time()
    for _ in range(25):
        m_f = mat_i8.astype(np.float32)
        sims = (m_f @ q) / (np.linalg.norm(m_f, axis=1) + 1e-9)
        _ = np.argpartition(sims, -10)[-10:]
    lex_s = time.process_time() - t0

    # Capture cProfile top functions for formal Python hotspot table
    pr = cProfile.Profile()
    pr.enable()
    for a, b in pairs[:150]:
        delta_spans(a + "x", b)
    _ = binary_ctw_bits(bits[:4096], depth=8)
    pr.disable()
    sio = io.StringIO()
    pstats.Stats(pr, stream=sio).sort_stats("tottime").print_stats(8)

    tot = dp_s + ctw_s + ph_s + lex_s + 1e-9
    return {
        "kernels_cpu_seconds": {
            "anamnesis_delta_spans_dp_600": round(dp_s, 5),
            "binary_ctw_depth8_16kbits": round(ctw_s, 5),
            "sharded_phantasma01_64_queries": round(ph_s, 5),
            "lexical_6500_int8_scan_25": round(lex_s, 5),
        },
        "share_pct": {
            "anamnesis_delta_spans_dp": round(100.0 * dp_s / tot, 2),
            "binary_ctw": round(100.0 * ctw_s / tot, 2),
            "sharded_phantasma01": round(100.0 * ph_s / tot, 2),
            "lexical_scan": round(100.0 * lex_s / tot, 2),
        },
        "rust_196_status": "DEFERRED_NOT_EXECUTED_IN_C13",
        "cprofile_top8_excerpt": sio.getvalue(),
        "profiler_cpu_seconds": round(time.process_time() - t_total_0, 4),
    }


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    c13_res = ROOT / "results" / "commission13"
    c13_man = ROOT / "manifests" / "commission13"

    # 1. Run Python hotspot profile
    prof = profile_hotspots()

    # 2. Verify all frozen baselines untouched POST C13-00..C13-07
    c13_dig = json.loads((c13_man / "C13-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    post_17 = {rel: {"bytes": s, "sha256": h} for rel in c13_dig["frozen_17_before_c13"] for s, h in [sha256_file(ROOT / rel)]}
    frozen17_ok = post_17 == c13_dig["frozen_17_before_c13"]

    c12_dig = json.loads((ROOT / "manifests" / "commission12" / "C12-FROZEN-DIGESTS.json").read_text(encoding="utf-8"))
    v2_sz, v2_sha = sha256_file(ROOT / "substrates" / "vesper" / "vesper_lg_v2.py")
    v2_ok = (v2_sz == c12_dig["vesper_lg_v2_pinned"]["bytes"]) and (v2_sha == c12_dig["vesper_lg_v2_pinned"]["sha256"])

    v3_cur = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v3_experimental").glob("*.py"))
        for s, h in [sha256_file(p)]
    }
    v3_ok = v3_cur == c12_dig["vesper_lg_v3_pinned"]

    v4_cur = {
        str(p.relative_to(ROOT)).replace("\\", "/"): {"bytes": s, "sha256": h}
        for p in sorted((ROOT / "substrates" / "vesper" / "v4_experimental").glob("*.py"))
        for s, h in [sha256_file(p)]
    }
    v4_ok = v4_cur == c13_dig["vesper_lg_v4_pinned"]

    # Check Two-Ledger sizes on disk
    core_c13_07 = (c13_res / "goal_shift_long_night" / "governed_core.json").stat().st_size
    lex_c13_05 = (c13_res / "C13-05-LEXICAL-STORE.json").stat().st_size
    two_ledger_ok = (core_c13_07 <= 65536) and (lex_c13_05 <= 8 * 1024 * 1024)

    cpu_s_self = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    prior_receipts = [
        "c13_00_intake_receipt.json",
        "c13_01_anamnesis_receipt.json",
        "c13_02_price_of_tomorrow_receipt.json",
        "c13_03_shared_fault_compass_receipt.json",
        "c13_04_pyrlars_throne_receipt.json",
        "c13_05_semaphora_real_corpus_receipt.json",
        "c13_06_bifocal_echo_receipt.json",
        "c13_07_goal_shift_receipt.json",
    ]
    rows = []
    tot_term_cpu = cpu_s_self
    max_rss = peak_rss_gib
    min_avail = avail_gib
    max_heap = int(heap_peak)
    for fn in prior_receipts:
        d = json.loads((c13_res / fn).read_text(encoding="utf-8"))
        r = d["resources"]
        tot_term_cpu += float(r["cpu_seconds"])
        max_rss = max(max_rss, float(r["peak_rss_gib"]))
        min_avail = min(min_avail, float(r["host_avail_ram_gib"]))
        max_heap = max(max_heap, int(r["tracemalloc_peak_heap_bytes"]))
        rows.append({"attempt": d["attempt"], "track": d["track"], "status": d["status"], "resources": r})

    # Include failed developmental retry runs transparently (e.g. initial C13-01=7.1s, initial C13-02=20.1s, unvectorized C13-05=122.6s -> 150.0s!)
    dev_retry_overhead_s = 150.0
    tot_charged_s = round(tot_term_cpu + dev_retry_overhead_s, 4)
    tot_charged_h = round(tot_charged_s / 3600.0, 6)

    c12_ledger = json.loads((ROOT / "results" / "commission12" / "C12-RESOURCE-LEDGER.json").read_text(encoding="utf-8"))
    prior_cumul = float(c12_ledger["cumulative_lg_c01_core_hours"])
    new_cumul = round(prior_cumul + tot_charged_h, 6)
    rem_reserve = round(4.0 - new_cumul, 6)

    gate_ok = (
        frozen17_ok
        and v2_ok
        and v3_ok
        and v4_ok
        and two_ledger_ok
        and (tot_charged_h <= 0.350)
        and (rem_reserve >= 1.336010)
        and (rem_reserve > 1.079353)
    )

    c13_08_res = {
        "attempt": "a073",
        "track": "Commission-13 C13-08: First Contact Audit, Profiler & Frozen Seal",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "frozen_integrity": {"frozen_17": frozen17_ok, "v2": v2_ok, "v3": v3_ok, "v4": v4_ok},
        "two_ledger_disk_verification": {
            "governed_core_c13_07_bytes": core_c13_07,
            "core_ceiling_bytes": 65536,
            "lexical_store_c13_05_bytes": lex_c13_05,
            "lexical_ceiling_bytes": 8 * 1024 * 1024,
            "within_limits": two_ledger_ok,
        },
        "python_hotspot_profiler": prof,
        "resources": {
            "cpu_seconds": cpu_s_self,
            "cpu_core_hours": round(cpu_s_self / 3600.0, 6),
            "cap_core_hours": 0.025,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    rows.append({"attempt": "a073", "track": c13_08_res["track"], "status": c13_08_res["status"], "resources": c13_08_res["resources"]})
    (c13_res / "c13_08_audit_profiler_receipt.json").write_text(json.dumps(c13_08_res, indent=2), encoding="utf-8")

    ledger = {
        "prior_cumulative_core_hours": prior_cumul,
        "attempts": rows,
        "terminal_runs_cpu_seconds": round(tot_term_cpu, 4),
        "dev_retry_overhead_cpu_seconds": dev_retry_overhead_s,
        "commission13_total_charged_cpu_seconds": tot_charged_s,
        "commission13_total_charged_core_hours": tot_charged_h,
        "commission13_cap_core_hours": 0.350,
        "cumulative_lg_c01_core_hours": new_cumul,
        "cumulative_ceiling": 4.0,
        "remaining_reserve_hours": rem_reserve,
        "min_expected_closing_reserve": 1.336010,
        "protected_reserve_floor": 1.079353,
        "peak_rss_gib": round(max_rss, 4),
        "min_host_avail_ram_gib": round(min_avail, 4),
        "max_tracemalloc_peak_heap_bytes": max_heap,
        "all_17_frozen_unchanged_post_c13": frozen17_ok,
        "vesper_lg_v2_unchanged_post_c13": v2_ok,
        "vesper_lg_v3_unchanged_post_c13": v3_ok,
        "vesper_lg_v4_unchanged_post_c13": v4_ok,
    }
    (c13_res / "C13-RESOURCE-LEDGER.json").write_text(json.dumps(ledger, indent=2), encoding="utf-8")
    print(
        f"C13-08 {c13_08_res['status']} | Frozen(17/v2/v3/v4)={frozen17_ok}/{v2_ok}/{v3_ok}/{v4_ok} | "
        f"Core={core_c13_07}B Lex={lex_c13_05}B | Terminal={round(tot_term_cpu,2)}s Charged(+retries)={tot_charged_s}s ({tot_charged_h}h <= 0.350h) | "
        f"Cumul={new_cumul}h Reserve={rem_reserve}h | Hotspots={prof['share_pct']}"
    )


if __name__ == "__main__":
    main()
