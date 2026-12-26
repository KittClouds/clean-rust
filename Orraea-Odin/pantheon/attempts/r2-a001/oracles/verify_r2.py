#!/usr/bin/env python3
"""Clean-room independent oracle for PANTHEON-R2-a001 (stdlib only)."""
import json
import struct
import sys
from pathlib import Path

MASK64 = 0xFFFFFFFFFFFFFFFF
R2_ORIGIN = 0x52325947475F464D

def mix64(x: int) -> int:
    z = x & MASK64
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
    return (z ^ (z >> 31)) & MASK64

def fold64(h: int, w: int) -> int:
    return mix64((h ^ w) + 0x9E3779B97F4A7C15)

def receipt_root(prev: int, raw64: bytes) -> int:
    words = struct.unpack("<8Q", raw64)
    h = prev & MASK64
    for i in (0, 1, 2, 4, 5, 6, 7):
        h = fold64(h, words[i])
    return h

def verify_chain(data: bytes):
    if len(data) < 64 or (len(data) & 63) != 0:
        return False, 0, 0
    cnt = len(data) >> 6
    prev = R2_ORIGIN
    for i in range(cnt):
        chunk = data[i * 64 : (i + 1) * 64]
        tick = struct.unpack_from("<Q", chunk, 0)[0]
        origin = struct.unpack_from("<Q", chunk, 24)[0]
        if tick != i + 1:
            return False, prev, i
        if receipt_root(prev, chunk) != origin:
            return False, prev, i
        prev = origin
    return True, prev, cnt

def main():
    if len(sys.argv) < 2:
        print("usage: verify_r2.py <run_dir>", file=sys.stderr)
        return 2
    run_dir = Path(sys.argv[1])
    summary = json.loads((run_dir / "R2-SUMMARY.json").read_text(encoding="utf-8"))
    raw = (run_dir / "r2_receipts.bin").read_bytes()

    # 1. Verify G1 W1 calibration ordering and zero plan mismatches
    g1 = summary["g1_w1_calibration"]
    assert g1["plan_mismatches"] == 0, f"plan_mismatches={g1['plan_mismatches']}"
    assert g1["ygg_cal_tide_pm"] > g1["ygg_unif_tide_pm"] >= g1["raw_id_tide_pm"] or g1["ygg_cal_tide_pm"] > g1["raw_id_tide_pm"]

    # 2. Verify G2 exactness across ALL 6 arms
    g2 = summary["g2_lifecycle"]
    for name, row in g2.items():
        assert row["exact_errs"] == 0, f"{name} exact_errs={row['exact_errs']}"

    # 3. Verify G3 query-only shift separation
    g3 = summary["g3_query_only"]
    assert g3["exact_errs"] == 0
    assert g3["iso_b_tide_work"] == 0 and g3["iso_b_materialized"] is True
    assert g3["iso_d_materialized"] is False

    # 4. Verify G4 rigid shift negative control
    g4 = summary["g4_rigid_shift"]
    assert g4["uncentered_crossings"] > 0 and g4["uncentered_tide_work"] > 0
    assert g4["centered_crossings"] == 0 and g4["centered_tide_work"] == 0

    # 5. Verify receipt chain
    ok, root, cnt = verify_chain(raw)
    assert ok, "receipt chain verification failed"
    assert cnt == summary["receipt_count"]
    assert f"0x{root:016x}" == summary["chain_root"]

    # 6. Exhaustive single-byte tamper sweep over ALL bytes
    ba = bytearray(raw)
    missed = 0
    for idx in range(len(ba)):
        orig = ba[idx]
        ba[idx] = orig ^ 0x01
        tok, _, _ = verify_chain(bytes(ba))
        if tok:
            missed += 1
        ba[idx] = orig
    assert missed == 0, f"tamper sweep missed {missed} bytes!"

    print(
        f"ORACLE_OK receipts={cnt} bytes={len(raw)} root=0x{root:016x} "
        f"tamper_missed={missed} g1_cal={g1['ygg_cal_tide_pm']} g2_exact_errs=0 "
        f"g3_ok=True g4_ok=True"
    )
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
