"""Commission 12 C12-02 (attempt a058): The Broken Chord — Packed uint4 Resonator & Composite Gate."""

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
from substrates.vesper.v4_experimental.phantasma00 import (
    PackedResonator3Factor,
    pack_uint4,
    uint4_bind,
    wake_superpose_uint4,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    D = 1024
    V = 24
    seed_base = 24200
    rng = np.random.Generator(np.random.PCG64(seed_base))

    # Build packed uint4 codebooks: each vector MUST be exact D//2 = 512 bytes
    A_q = [rng.integers(0, 16, size=D, dtype=np.uint8) for _ in range(V)]
    B_q = [rng.integers(0, 16, size=D, dtype=np.uint8) for _ in range(V)]
    C_q = [rng.integers(0, 16, size=D, dtype=np.uint8) for _ in range(V)]
    A_bytes = [pack_uint4(q) for q in A_q]
    B_bytes = [pack_uint4(q) for q in B_q]
    C_bytes = [pack_uint4(q) for q in C_q]

    resonator = PackedResonator3Factor(A_bytes, B_bytes, C_bytes, D=D)
    persisted_bytes = resonator.persisted_codebook_bytes()
    expected_bytes = 3 * V * (D // 2)
    packed_exact = persisted_bytes == expected_bytes

    # 1. Valid K in (1, 3, 12) composite superposition (LUT Wake -> uint4 Sleep)
    valid_bench: List[Dict[str, Any]] = []
    valid_false_wrong = 0
    for idx_k, K in enumerate((1, 3, 12)):
        n_trials = 20
        corr_g = abst_g = wrong_g = 0
        corr_slot = wrong_slot = 0
        for tr in range(n_trials):
            triples = [(int(rng.integers(0, V)), int(rng.integers(0, V)), int(rng.integers(0, V))) for _ in range(K)]
            terms = [uint4_bind(uint4_bind(A_q[ia], B_q[ib]), C_q[ic]) for (ia, ib, ic) in triples]
            # Wake 16-entry int16 LUT superposition + Sleep atan2 uint4 packing
            s_q = wake_superpose_uint4(terms)
            s_packed = pack_uint4(s_q)
            assert len(s_packed) == D // 2

            # Gated resonator
            rg = resonator.factor_query(s_packed, enforce_composite_gate=True, seed=seed_base + idx_k * 100 + tr)
            if rg["status"] == "CONVERGED":
                if rg["triple"] in triples:
                    corr_g += 1
                else:
                    wrong_g += 1
            else:
                abst_g += 1

            # Ungated slot-only ablation
            rs = resonator.factor_query(s_packed, enforce_composite_gate=False, seed=seed_base + idx_k * 100 + tr)
            if rs["status"] == "CONVERGED":
                if rs["triple"] in triples:
                    corr_slot += 1
                else:
                    wrong_slot += 1

        valid_false_wrong += wrong_g
        valid_bench.append({
            "K_superposed": K,
            "n_trials": n_trials,
            "composite_gated": {"correct": corr_g, "abstain": abst_g, "wrong": wrong_g},
            "slot_only_ablation": {"correct": corr_slot, "wrong": wrong_slot},
        })

    # 2. Adversarial Canceling Slot Errors & Corrupted Unrepresentable Composites
    # Construct s where out-of-codebook components + canceling half-matches split factor preference:
    # s = A[ia]*B[ib]*C[ic1] + A[ia]*B[ib]*C[ic2] + 3 random phase distractors,
    # OR A[ia]*B[ooc_1]*C[ooc_2] + A[ia]*B[ib]*C[ooc_3] + phase-inverted C:
    # Each factor finds individual attraction (min_slot_sim >= 0.14), so RESONATOR_SLOT_ONLY
    # falsely declares CONVERGED, while the Mandatory Composite Reconstruction Gate detects
    # that no single valid codebook triple cleanly explains s (comp_gap < 0.08 or comp_sim < 0.34)!
    n_adv = 25
    adv_slot_only_false_conv = 0
    adv_gated_false_conv = 0
    adv_examples: List[Dict[str, Any]] = []
    for t in range(n_adv):
        ia, ib = int(rng.integers(0, V)), int(rng.integers(0, V))
        ic1, ic2 = int(rng.integers(0, V)), int(rng.integers(0, V))
        while ic2 == ic1:
            ic2 = int(rng.integers(0, V))
        # Equal symmetric split between (ia, ib, ic1) and (ia, ib, ic2) blended with 2 random phase distractors
        # -> a and b look plausible (~0.35), c ties (~0.25 vs ~0.25 -> comp_gap ~ 0.00!), NO unique valid triple!
        r1 = rng.integers(0, 16, size=D, dtype=np.uint8)
        r2 = rng.integers(0, 16, size=D, dtype=np.uint8)
        bad_q = wake_superpose_uint4(
            [
                uint4_bind(uint4_bind(A_q[ia], B_q[ib]), C_q[ic1]),
                uint4_bind(uint4_bind(A_q[ia], B_q[ib]), C_q[ic2]),
                r1,
                r2,
            ],
            [1.0, 1.0, 0.9, 0.9],
        )
        s_packed = pack_uint4(bad_q)

        rs = resonator.factor_query(s_packed, enforce_composite_gate=False, tau_slot=0.14, seed=seed_base + 500 + t)
        rg = resonator.factor_query(s_packed, enforce_composite_gate=True, tau_slot=0.14, tau_comp=0.45, min_comp_gap=0.08, seed=seed_base + 500 + t)
        if rs["status"] == "CONVERGED":
            adv_slot_only_false_conv += 1
        if rg["status"] == "CONVERGED":
            adv_gated_false_conv += 1
        if t < 5:
            adv_examples.append({"trial": t, "slot_only": rs, "composite_gated": rg})

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = packed_exact and (valid_false_wrong == 0) and (adv_gated_false_conv == 0)

    c12_res = ROOT / "results" / "commission12"
    c12_res.mkdir(parents=True, exist_ok=True)
    report_data = {
        "attempt": "a058",
        "D": D,
        "V_per_factor": V,
        "packed_bytes_per_vector": D // 2,
        "persisted_codebook_bytes": persisted_bytes,
        "valid_superposition_sweep": valid_bench,
        "adversarial_canceling_slot_trials": n_adv,
        "adversarial_slot_only_false_convergences": adv_slot_only_false_conv,
        "adversarial_composite_gated_false_convergences": adv_gated_false_conv,
        "adversarial_examples": adv_examples,
    }
    (c12_res / "C12-UINT4-RESONATOR-AUDIT.json").write_text(json.dumps(report_data, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a058",
        "track": "Commission-12 C12-02: The Broken Chord (Packed uint4 Resonator)",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "exact_packed_d_half_bytes": packed_exact,
            "zero_wrong_valid_gated": valid_false_wrong == 0,
            "zero_false_convergences_on_canceling_slots": adv_gated_false_conv == 0,
            "slot_only_exposes_vulnerability": adv_slot_only_false_conv > 0,
        },
        "summary": report_data,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.070,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c12_res / "c12_02_uint4_resonator_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C12-02 {receipt['status']} | packed={persisted_bytes}B ({D//2}B/vec) | "
        f"adv_slot_false={adv_slot_only_false_conv}/{n_adv} | adv_gated_false={adv_gated_false_conv}/{n_adv} | "
        f"CPU={cpu_s}s | Heap={heap_peak} B"
    )
    for r in valid_bench:
        print(f"  K={r['K_superposed']:2d} | gated={r['composite_gated']} | slot_only={r['slot_only_ablation']}")


if __name__ == "__main__":
    main()
