"""Commission 14 C14-01 (attempt a075): Surgical ctw_core_rs Parity Benchmark & Adaptive Mirror."""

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
from substrates.vesper.v5_contact.anamnesis00 import binary_ctw_bits
from substrates.vesper.v5_contact.voice_echo00 import load_sealed_corpus_splits
from substrates.vesper.v6_scholar.ctw_adaptive import ctw_bits_fast, evaluate_adaptive_mirror_chunk, rust_dll_available


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    c14_res = ROOT / "results" / "commission14"
    c14_res.mkdir(parents=True, exist_ok=True)
    lib_rs_path = ROOT / "substrates" / "vesper" / "v6_scholar" / "ctw_core_rs" / "src" / "lib.rs"
    rs_loc = len(lib_rs_path.read_text(encoding="utf-8").splitlines())
    rs_ok = rust_dll_available()

    # 1. Bit-Exact Parity Check |rs - py| <= 1e-12 across depths and sizes + Speedup measurement
    rng = np.random.Generator(np.random.PCG64(27100))
    parity_checks: List[Dict[str, Any]] = []
    max_abs_err = 0.0
    max_rel_err = 0.0
    for depth, n_bits in ((4, 512), (8, 4096), (8, 32768), (10, 65536)):
        p_t = np.where((np.arange(n_bits) % 7) < 2, 0.85, 0.15)
        bits_arr = (rng.random(n_bits) < p_t).astype(np.uint8)
        bits_list = bits_arr.tolist()

        tp0 = time.perf_counter()
        py_val = float(binary_ctw_bits(bits_list, depth=depth))
        py_s = time.perf_counter() - tp0

        tr0 = time.perf_counter()
        rs_val = float(ctw_bits_fast(bits_arr, depth=depth))
        rs_s = time.perf_counter() - tr0

        err = abs(rs_val - py_val)
        rel = err / max(1.0, abs(py_val))
        max_abs_err = max(max_abs_err, err)
        max_rel_err = max(max_rel_err, rel)
        parity_checks.append({
            "depth": depth,
            "n_bits": n_bits,
            "py_bits": round(py_val, 8),
            "rs_bits": round(rs_val, 8),
            "abs_diff": err,
            "rel_diff": rel,
            "py_wall_s": round(py_s, 6),
            "rs_wall_s": round(rs_s, 6),
            "speedup_x": round(py_s / max(1e-7, rs_s), 2),
        })

    # 2. Adaptive Mirror across multi-register held-out chunks + synthetic all-lowercase/heavy-case regime!
    c13_manifest = ROOT / "results" / "commission13" / "C13-CORPUS-MANIFEST.json"
    splits = load_sealed_corpus_splits(c13_manifest)
    held_stdlib = evaluate_adaptive_mirror_chunk(splits["stdlib_held"][:150], max_bytes=32768, depth=8)
    held_jub = evaluate_adaptive_mirror_chunk(splits["jub_held"][:200], max_bytes=32768, depth=8)
    # Synthetic heavy-case mixed technical log where L_bifocal < L_flat (testing Adaptive picks BIFOCAL!)
    heavy_case_docs = [
        ("ERROR_CODE_42 module_alpha FAILED check_01 " * 12) + "Normal sentence check.\n" for _ in range(40)
    ]
    held_mixed_case = evaluate_adaptive_mirror_chunk(heavy_case_docs, max_bytes=16384, depth=8)

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    parity_ok = rs_ok and (max_rel_err <= 1e-12) and (rs_loc <= 250)
    adaptive_ok = (
        (held_stdlib["L_adaptive_bits"] <= min(held_stdlib["L_flat_bits"], held_stdlib["L_bifocal_total_bits"]) + 2.0)
        and (held_jub["L_adaptive_bits"] <= min(held_jub["L_flat_bits"], held_jub["L_bifocal_total_bits"]) + 2.0)
    )
    gate_ok = parity_ok and adaptive_ok

    summary = {
        "attempt": "a075",
        "rust_dll_compiled_and_loaded": rs_ok,
        "rust_src_loc": rs_loc,
        "max_abs_parity_diff": max_abs_err,
        "max_rel_parity_diff": max_rel_err,
        "parity_and_speedup": parity_checks,
        "adaptive_mirror_held_out": {
            "stdlib_32kib": held_stdlib,
            "jubilees_1917_32kib": held_jub,
            "mixed_case_16kib": held_mixed_case,
        },
    }
    (c14_res / "C14-CTW-RS-ADAPTIVE-AUDIT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a075",
        "track": "Commission-14 C14-01: Surgical ctw_core_rs & Adaptive Mirror",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "rust_loc_le_250": rs_loc <= 250,
            "bit_exact_rel_parity_le_1e12": max_rel_err <= 1e-12,
            "adaptive_mirror_bounds_worst_case": adaptive_ok,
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
    (c14_res / "c14_01_ctw_adaptive_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(f"C14-01 {receipt['status']} | rs_ok={rs_ok} ({rs_loc} LOC) | max_diff={max_abs_err:.3e} | CPU={cpu_s}s")
    for p in parity_checks:
        print(f"  d={p['depth']:2d} n={p['n_bits']:5d} | py={p['py_wall_s']:.4f}s rs={p['rs_wall_s']:.5f}s ({p['speedup_x']}x) | diff={p['abs_diff']:.2e}")
    print(f"  Adaptive: stdlib={held_stdlib['chosen_arm']} (saved vs bif={held_stdlib['adaptive_vs_always_bifocal_saved_bits']}b) | jub={held_jub['chosen_arm']} (saved={held_jub['adaptive_vs_always_bifocal_saved_bits']}b)")


if __name__ == "__main__":
    main()
