"""Commission 13 C13-03 (attempt a068): Shared-Fault Witness Alphabet & Perturbation Compass."""

from __future__ import annotations

import itertools as it
import json
import sys
import time
import tracemalloc
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import configure_single_thread_blas, get_host_memory_bytes, get_process_memory_bytes
from substrates.vesper.v5_contact.shared_fault_compass import (
    audit_fault_family_guarantee,
    boundary_perturbation_stranger_probe,
)


def main() -> None:
    configure_single_thread_blas()
    tracemalloc.start()
    t0 = time.process_time()

    # 1. Disjoint 3-block channel witness code (reproducing compass.py 18/18 single-block correction)
    roles = [[" 0", "0 "], ["0\t", "\t0"], ["0\u00a0", "\u20030"]]

    def encode_code(pred):
        return tuple(tuple(int(pred(s)) for s in blk) for blk in roles)

    C_codewords = [
        encode_code(str.isdecimal),
        encode_code(lambda s: s.strip().isdecimal()),
    ]

    def decode_1blk(x):
        hits = [i for i, cw in enumerate(C_codewords) if sum(u != v for u, v in zip(cw, x)) <= 1]
        return hits[0] if len(hits) == 1 else None

    single_blk_corrected = 0
    for i, cw in enumerate(C_codewords):
        for j in range(3):
            for v in it.product([0, 1], repeat=2):
                if v == cw[j]:
                    continue
                x = list(cw)
                x[j] = v
                if decode_1blk(x) == i and [k for k in range(3) if x[k] != cw[k]] == [j]:
                    single_blk_corrected += 1

    # Common upstream strip() fault applied across raw codewords corrupts ALL 3 blocks simultaneously!
    common_strip_fault_raw = encode_code(lambda s: s.strip().isdecimal())
    common_fault_misdecoded_as_1 = decode_1blk(common_strip_fault_raw) == 1

    # 2. Luz's Lock #3: Shared-Fault Cover Distance d_fault(i, j)
    # Isolated per-block fault family: d_fault = 3 > 2*1 + 0 = 2 => GUARANTEE_VALID
    isolated_faults = {"blk0": {0}, "blk1": {1}, "blk2": {2}}
    audit_isolated = audit_fault_family_guarantee(C_codewords, isolated_faults, e=1, s=0)

    # Overlapping fault family including common upstream strip(): B_strip covers {0, 1, 2}!
    # d_fault collapses to 1 <= 2*1 + 0 => MUST WITHHOLD GUARANTEE!
    overlapping_faults = {"blk0": {0}, "blk1": {1}, "blk2": {2}, "upstream_strip": {0, 1, 2}}
    audit_overlapping = audit_fault_family_guarantee(C_codewords, overlapping_faults, e=1, s=0)

    # Adding an upstream-independent sensor channel (coord 3: raw ASCII length invariance) escapes B_strip
    # -> raises d_fault from 1 to 2 (sufficient for 1-erasure s=1 under overlap: d_fault = 2 > 0 + 1)!
    C_aug = [cw + ((0,),) for cw in C_codewords]
    C_aug[1] = C_aug[1][:-1] + ((1,),)
    aug_faults = {"blk0": {0}, "blk1": {1}, "blk2": {2}, "upstream_strip": {0, 1, 2}, "raw_len_sensor": {3}}
    audit_aug_erasure = audit_fault_family_guarantee(C_aug, aug_faults, e=0, s=1)

    # 3. Active Boundary-Perturbation Stranger-Killing
    # Suppose 3 Strangers agree on every plain ASCII string "999", " 999" EXCEPT differ on boundary/interior probes
    def h_true(x: str) -> int:
        return int(x.startswith(" "))

    def h_zs(x: str) -> int:
        return int(bool(x) and x[0].isspace())

    def h_prefix_any_space(x: str) -> int:
        return int(" " in x)

    def h_interior_ascii(x: str) -> int:
        return int(x.startswith(" ") and x.isascii())

    stranger_res = boundary_perturbation_stranger_probe(
        candidates=[h_true, h_zs, h_prefix_any_space, h_interior_ascii],
        true_fn=h_true,
        probe_pool=["999", " 999", "\u00a0999", "\t 999", " 9\x859"],
    )

    cpu_s = round(time.process_time() - t0, 4)
    _, heap_peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    host_mem = get_host_memory_bytes()
    proc_mem = get_process_memory_bytes()
    avail_gib = round(host_mem["avail_phys_bytes"] / (1024.0**3), 4)
    peak_rss_gib = round(max(proc_mem["rss_bytes"], proc_mem["peak_rss_bytes"]) / (1024.0**3), 4)

    gate_ok = (
        (single_blk_corrected == 18)
        and common_fault_misdecoded_as_1
        and (audit_isolated["certified"] is True and audit_isolated["min_d_fault"] == 3)
        and (audit_overlapping["certified"] is False and audit_overlapping["min_d_fault"] == 1)
        and (audit_aug_erasure["certified"] is True and audit_aug_erasure["min_d_fault"] == 2)
        and (stranger_res["surviving_indices"] == [0])
    )

    c13_res = ROOT / "results" / "commission13"
    c13_res.mkdir(parents=True, exist_ok=True)
    summary = {
        "attempt": "a068",
        "single_block_faults_corrected": single_blk_corrected,
        "common_strip_fault_misdecoded_as_1": common_fault_misdecoded_as_1,
        "isolated_fault_audit": audit_isolated,
        "overlapping_upstream_fault_audit": audit_overlapping,
        "augmented_erasure_audit": audit_aug_erasure,
        "boundary_stranger_killing": stranger_res,
    }
    (c13_res / "C13-SHARED-FAULT-COMPASS-AUDIT.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")

    receipt = {
        "attempt": "a068",
        "track": "Commission-13 C13-03: Shared-Fault Witness Alphabet & Compass",
        "status": "PASS" if gate_ok else "FAIL",
        "scientific_qualification": "HOLD",
        "hard_gate": {
            "single_block_18_of_18": single_blk_corrected == 18,
            "overlapping_fault_withholds_guarantee": not audit_overlapping["certified"],
            "isolated_and_augmented_certified": audit_isolated["certified"] and audit_aug_erasure["certified"],
            "all_strangers_killed": stranger_res["surviving_indices"] == [0],
        },
        "summary": summary,
        "resources": {
            "cpu_seconds": cpu_s,
            "cpu_core_hours": round(cpu_s / 3600.0, 6),
            "cap_core_hours": 0.035,
            "peak_rss_gib": peak_rss_gib,
            "host_avail_ram_gib": avail_gib,
            "tracemalloc_peak_heap_bytes": int(heap_peak),
        },
    }
    (c13_res / "c13_03_shared_fault_compass_receipt.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print(
        f"C13-03 {receipt['status']} | 1blk={single_blk_corrected}/18 | d_iso={audit_isolated['min_d_fault']} ({audit_isolated['certified']}) | "
        f"d_overlap={audit_overlapping['min_d_fault']} ({audit_overlapping['guarantee_status']}) | "
        f"strangers_killed={stranger_res['strangers_killed']}/3 | CPU={cpu_s}s"
    )


if __name__ == "__main__":
    main()
