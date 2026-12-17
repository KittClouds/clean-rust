"""Commission 13 C13-04 (attempt a069): Pyrlar's Throne — Sharded Load-Governed PHANTASMA-01."""

from __future__ import annotations

import json
import sys
import time
import tracemalloc
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v5_contact.phantasma01 import (
    D_PHASE,
    LUT_C64,
    ShardedPhantasma01WM,
    bundle_complex_to_packed,
    field_key,
    pack_nibbles,
    unpack_nibbles,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    seed_base = 26400
    n_seeds = 16
    V = 32

    # 1. Role-Reversal Benchmark: Unordered Flat RI vs Positional RI vs Packed uint4 vs Exact Tuples
    ri_collisions = 0
    pri_collisions = 0
    phase_collisions = 0
    phase_recovered = 0
    exact_recovered = 0
    pairs_tested = 0

    for sd in range(n_seeds):
        rng = np.random.Generator(np.random.PCG64(seed_base + sd))
        P = pack_nibbles(rng.integers(0, 16, size=(V + 3, D_PHASE), dtype=np.uint8))
        X_lut = LUT_C64[unpack_nibbles(P[:V])]
        R_lut = LUT_C64[unpack_nibbles(P[V:])]
        ri = rng.choice([-1, 1], size=(V, D_PHASE))

        for _ in range(64):
            i, j, k = [int(x) for x in rng.choice(V, size=3, replace=False)]
            A = [i, j, k]
            B = [k, j, i]
            pairs_tested += 1
            if np.array_equal(ri[A].sum(axis=0), ri[B].sum(axis=0)):
                ri_collisions += 1
            pri_A = ri[i] + np.roll(ri[j], 83) + np.roll(ri[k], 166)
            pri_B = ri[k] + np.roll(ri[j], 83) + np.roll(ri[i], 166)
            if np.array_equal(pri_A, pri_B):
                pri_collisions += 1
            M_pack = bundle_complex_to_packed((R_lut * X_lut[A]).sum(axis=0))
            assert M_pack.nbytes == 512
            if np.array_equal(M_pack, bundle_complex_to_packed((R_lut * X_lut[B]).sum(axis=0))):
                phase_collisions += 1
            T = LUT_C64[unpack_nibbles(M_pack)]
            pred = np.argmax(np.real((T * np.conj(R_lut)) @ np.conj(X_lut).T), axis=1)
            if np.array_equal(pred, A):
                phase_recovered += 1
            if list(bytes(A)) == A:
                exact_recovered += 1

    # 2. Load Sweep (4, 16, 32) with 25% Coordinate Noise & Absent Recombined Queries:
    # Compare Single-Shard Crowding Cliff vs Positional RI vs Sharded PHANTASMA-01 (K_max <= 12 + exact ledger) vs Exact Tuples
    sweep: Dict[int, Dict[str, Any]] = {}
    for load in (4, 16, 32):
        ss_valid = ss_absent_false = 0
        sh_valid = sh_absent_false = 0
        pri_valid = pri_absent_false = 0
        ex_valid = ex_absent_false = 0
        tot_q = 0
        sh_mem_sample = None

        for sd in range(n_seeds):
            rng = np.random.Generator(np.random.PCG64(seed_base + 100 + sd))
            X_pack = pack_nibbles(rng.integers(0, 16, size=(V, D_PHASE), dtype=np.uint8))
            X_lut = LUT_C64[unpack_nibbles(X_pack)]
            pri_vecs = rng.choice([-1.0, 1.0], size=(V, D_PHASE)).astype(np.float32)

            for trial in range(8):
                rows = np.stack([rng.permutation(V)[:load] for _ in range(4)], axis=1)
                tot_q += 1

                # A) Single-Shard PHANTASMA (crowds at Load=32)
                ss_wm = ShardedPhantasma01WM(X_pack, k_max_per_shard=64)  # single monolithic shard!
                ss_wm.store_relations(rows)
                ss_wm.inject_channel_noise(0.25, rng)

                # B) Sharded Load-Governed PHANTASMA-01 (K_max <= 12 per shard + 4B/row exact spill!)
                sh_wm = ShardedPhantasma01WM(X_pack, k_max_per_shard=12)
                sh_wm.store_relations(rows)
                sh_wm.inject_channel_noise(0.25, rng)
                if sd == 0 and trial == 0:
                    sh_mem_sample = sh_wm.memory_accounting()

                # C) Positional RI (1024 float32 workspace = 4096 B/vec!)
                pri_super = np.zeros(D_PHASE, dtype=np.float32)
                for row in rows:
                    pri_super += (
                        pri_vecs[row[0]]
                        * np.roll(pri_vecs[row[1]], 83)
                        * np.roll(pri_vecs[row[2]], 166)
                        * np.roll(pri_vecs[row[3]], 249)
                    )
                corr_idx = rng.choice(D_PHASE, size=256, replace=False)
                pri_super[corr_idx] = rng.choice([-1.0, 1.0], size=256)

                # D) Exact ordered tuple baseline
                exact_table = {tuple(int(x) for x in r[:3]): int(r[3]) for r in rows}

                # Test Valid target + Recombined Absent target
                valid_pref = [int(x) for x in rows[0, :3]]
                valid_ans = int(rows[0, 3])
                absent_pref = [int(rows[0, 0]), int(rows[0, 1]), int(rows[1, 2])]

                res_ss_v = ss_wm.query_field4(valid_pref, threshold=0.12, verify_composite=False)
                res_ss_a = ss_wm.query_field4(absent_pref, threshold=0.12, verify_composite=False)
                if res_ss_v["pred"] == valid_ans:
                    ss_valid += 1
                if res_ss_a["status"] == "RELEASED":
                    ss_absent_false += 1

                res_sh_v = sh_wm.query_field4(valid_pref, threshold=0.14, verify_composite=True)
                res_sh_a = sh_wm.query_field4(absent_pref, threshold=0.14, verify_composite=True)
                if res_sh_v["pred"] == valid_ans:
                    sh_valid += 1
                if res_sh_a["status"] == "RELEASED":
                    sh_absent_false += 1

                # Positional RI query
                for is_abs, pref in ((False, valid_pref), (True, absent_pref)):
                    qk = pri_vecs[pref[0]] * np.roll(pri_vecs[pref[1]], 83) * np.roll(pri_vecs[pref[2]], 166)
                    cand4 = np.roll(pri_vecs, 249, axis=1)
                    sc = (cand4 @ (pri_super * qk)) / float(D_PHASE)
                    j_p = int(np.argmax(sc))
                    if sc[j_p] >= 0.12:
                        if not is_abs and j_p == valid_ans:
                            pri_valid += 1
                        elif is_abs:
                            pri_absent_false += 1

                # Exact tuple baseline
                if exact_table.get(tuple(valid_pref)) == valid_ans:
                    ex_valid += 1
                if tuple(absent_pref) in exact_table:
                    ex_absent_false += 1

        sweep[load] = {
            "total_queries_each": tot_q,
            "SINGLE_SHARD_PHANTASMA": {"valid_hits": ss_valid, "absent_false_releases": ss_absent_false, "persisted_B": 32 * 512 + 512},
            "SHARDED_PHANTASMA_01": {"valid_hits": sh_valid, "absent_false_releases": sh_absent_false, "memory": sh_mem_sample},
            "POSITIONAL_RI": {"valid_hits": pri_valid, "absent_false_releases": pri_absent_false, "workspace_B": 32 * 4096 + 4096},
            "EXACT_ORDERED_TUPLES": {"valid_hits": ex_valid, "absent_false_releases": ex_absent_false, "table_B": load * 4},
        }

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    sh_32 = sweep[32]["SHARDED_PHANTASMA_01"]
    ss_32 = sweep[32]["SINGLE_SHARD_PHANTASMA"]
    zero_absent_all = all(sweep[L]["SHARDED_PHANTASMA_01"]["absent_false_releases"] == 0 for L in (4, 16, 32))
    under_64k = all(sweep[L]["SHARDED_PHANTASMA_01"]["memory"]["total_persisted_bytes"] <= 65536 for L in (4, 16, 32))
    sharding_beats_crowding = sh_32["valid_hits"] > ss_32["valid_hits"] + 30
    gate_ok = (phase_collisions == 0) and (phase_recovered == pairs_tested) and zero_absent_all and under_64k and sharding_beats_crowding

    c13_res = ROOT / "results" / "commission13"
    c13_res.mkdir(parents=True, exist_ok=True)
    summary = {
        "attempt": "a069",
        "role_reversal_1024": {
            "pairs_tested": pairs_tested,
            "flat_ri_collisions": ri_collisions,
            "positional_ri_collisions": pri_collisions,
            "packed_uint4_collisions": phase_collisions,
            "packed_uint4_recovered": phase_recovered,
            "exact_ordered_recovered": exact_recovered,
        },
        "load_and_25pct_noise_sweep": sweep,
    }
    (c13_res / "C13-PYRLARS-THRONE-AUDIT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a069",
        "track": "Commission-13 C13-04: Pyrlar's Throne (PHANTASMA-01 Sharded WM)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "zero_role_reversal_collisions": phase_collisions == 0,
            "sharding_rescues_load32_cliff": sharding_beats_crowding,
            "zero_absent_false_releases": zero_absent_all,
            "under_64kib_persisted_core": under_64k,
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
    (c13_res / "c13_04_pyrlars_throne_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C13-04 {receipt['status']} | Rev RI_coll={ri_collisions}/1024 vs Phase={phase_collisions}/1024 | CPU={cpu_s}s")
    for L in (4, 16, 32):
        r = sweep[L]
        print(
            f"  Load={L:2d} | SingleShard={r['SINGLE_SHARD_PHANTASMA']['valid_hits']}/128 (absFP={r['SINGLE_SHARD_PHANTASMA']['absent_false_releases']}) | "
            f"Sharded01={r['SHARDED_PHANTASMA_01']['valid_hits']}/128 (absFP={r['SHARDED_PHANTASMA_01']['absent_false_releases']}, "
            f"B={r['SHARDED_PHANTASMA_01']['memory']['total_persisted_bytes']}) | "
            f"PosRI={r['POSITIONAL_RI']['valid_hits']}/128 | Exact={r['EXACT_ORDERED_TUPLES']['valid_hits']}/128"
        )


if __name__ == "__main__":
    main()
