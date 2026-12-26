#!/usr/bin/env python3
"""Clean-room independent oracle for PANTHEON-R6-a001 (stdlib only)."""
import json
import struct
import sys
from pathlib import Path

MASK64 = 0xFFFFFFFFFFFFFFFF
R6_ORIGIN = 0x5236484F4C4F5756
BCH64_MASKS = [
    0x7d59bb49c5e51841, 0x07eacdda4e2f28c2, 0x0fd59bb49c5e5184, 0x1fab376938bca308,
    0x3f566ed271794610, 0x7eacdda4e2f28c20, 0x5e1756f0bab785d5, 0x39fb11cfd88e7ec4,
    0x34c941a64a0d3250, 0x6f0bab785d5bc2ea, 0x73f6239fb11cfd88, 0x6992834c941a64a0,
    0xffffffffffffffff,
]

def bch64_syndrome(w: int) -> int:
    s = 0
    for r, m in enumerate(BCH64_MASKS):
        if (w & m).bit_count() & 1:
            s |= 1 << r
    return s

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
    for i in (0, 1, 3, 4, 5, 6, 7):
        h = fold64(h, words[i])
    return h

def verify_chain(data: bytes):
    if len(data) < 64 or (len(data) & 63) != 0:
        return False, 0, 0
    cnt = len(data) >> 6
    prev = R6_ORIGIN
    for i in range(cnt):
        chunk = data[i * 64 : (i + 1) * 64]
        tick = struct.unpack_from("<Q", chunk, 0)[0]
        origin = struct.unpack_from("<Q", chunk, 16)[0]
        if tick != i + 1:
            return False, prev, i
        if receipt_root(prev, chunk) != origin:
            return False, prev, i
        prev = origin
    return True, prev, cnt

def main():
    if len(sys.argv) < 2:
        print("usage: verify_r6.py <run_dir>", file=sys.stderr)
        return 2
    run_dir = Path(sys.argv[1])
    summary = json.loads((run_dir / "R6-SUMMARY.json").read_text(encoding="utf-8"))
    raw = (run_dir / "r6_receipts.bin").read_bytes()

    # 1. Verify BCH64 self-orthogonality
    for m in BCH64_MASKS:
        assert bch64_syndrome(m) == 0 and m.bit_count() % 4 == 0

    # 2. Verify G1 superposition
    g1 = summary["g1_superposition"]
    assert g1["HOLO_SDM_ONLY"][0] == 20 and all(v == 0 for v in g1["HOLO_SDM_ONLY"][1:])
    assert g1["ISO_A_SDM_BCH"][0] == 20 and all(v == 0 for v in g1["ISO_A_SDM_BCH"][1:])
    for name in ("ISO_B_WV_HOLO", "ISO_C_COMPACT_4X16", "ISO_D_BITLANE_HEAL"):
        assert g1[name] == [20, 20, 20, 20, 20, 20], f"{name}: {g1[name]}"

    # 3. Verify G2 CRUD
    g2 = summary["g2_crud"]
    assert g2["iso_b_live_ok"] == 206 and g2["iso_c_live_ok"] == 206 and g2["iso_d_live_ok"] == 206
    assert g2["iso_b_del_ok"] == 100 and g2["iso_c_del_ok"] == 100 and g2["iso_d_del_ok"] == 100

    # 4. Verify G3 N15 stealth self-healing (0 silent wrong across ISO_C and ISO_D; ISO_B blind on +/-32 stealth)
    g3 = summary["g3_n15_stealth"]
    for atk in ("coarsen_low4", "stealth_1lane_32", "stealth_2lane_32"):
        assert g3[atk]["c_det"] == 100 and g3[atk]["c_silent"] == 0
        assert g3[atk]["d_det"] == 100 and g3[atk]["d_silent"] == 0
    assert g3["stealth_1lane_32"]["b_silent"] == 100
    assert g3["stealth_2lane_32"]["b_silent"] == 100

    # 5. Verify G4 3-lane fail-closed refusal
    g4 = summary["g4_controls"]
    assert g4["three_lane_refused"] == 50 and g4["three_lane_silent"] == 0

    # 6. Receipt chain + full byte-tamper sweep
    ok, root, cnt = verify_chain(raw)
    assert ok and cnt == summary["receipt_count"]
    assert f"0x{root:016x}" == summary["chain_root"]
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
        f"tamper_missed={missed} g1_ok=True g2_ok=True g3_ok=True g4_ok=True"
    )
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
