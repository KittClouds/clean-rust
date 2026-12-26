#!/usr/bin/env python3
"""Clean-room independent oracle for PANTHEON-R4-a001 (stdlib only)."""
import json
import struct
import sys
from pathlib import Path

MASK64 = 0xFFFFFFFFFFFFFFFF
R4_ORIGIN = 0x523450414C5F4C53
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
    prev = R4_ORIGIN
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
        print("usage: verify_r4.py <run_dir>", file=sys.stderr)
        return 2
    run_dir = Path(sys.argv[1])
    summary = json.loads((run_dir / "R4-SUMMARY.json").read_text(encoding="utf-8"))
    raw = (run_dir / "r4_receipts.bin").read_bytes()

    # 1. Verify BCH64 parity checks are self-orthogonal & doubly-even (sample check)
    for m in BCH64_MASKS:
        assert bch64_syndrome(m) == 0, "BCH64 self-orthogonality broken"
        assert m.bit_count() % 4 == 0, "BCH64 not doubly even"

    # 2. Verify G1 mutual custody rescue across all 7 profiles
    g1 = summary["g1_attacks"]
    for pf in ("clean", "flip_1b", "flip_2b_1blk", "flip_6b_scattered"):
        assert g1[pf]["iso_c_exact"] == 200 and g1[pf]["iso_c_silent"] == 0
        assert g1[pf]["iso_d_exact"] == 200 and g1[pf]["iso_d_silent"] == 0
    for pf in ("wt4_miscorrect", "wt6_silent_bypass"):
        assert g1[pf]["pld_silent"] == 200, f"{pf} pld_silent={g1[pf]['pld_silent']}"
        assert g1[pf]["iso_c_caught"] == 200 and g1[pf]["iso_c_silent"] == 0
        assert g1[pf]["iso_d_exact"] == 200 and g1[pf]["iso_d_drop"] == 0 and g1[pf]["iso_d_silent"] == 0
    # On 6-block wt-6 bypass (36 flips), block 5's 50 zero-pad check bits catch it in PALADIN_LST (pld_silent=0),
    # while ISO_C catches 200/200 and ISO_D heals 200/200 (max_dist <= 36 <= 40).
    p36 = g1["wt6_6blk_36flips"]
    assert p36["iso_c_caught"] == 200 and p36["iso_c_silent"] == 0
    assert p36["iso_d_exact"] == 200 and p36["iso_d_drop"] == 0 and p36["iso_d_silent"] == 0 and p36["iso_d_max_dist"] <= 36

    # 3. Verify G2 3-tier stream dominance
    g2 = summary["g2_streams"]
    assert g2["ISO_C_3TIER_DROP"]["whole_melts"] == 0 and g2["ISO_C_3TIER_DROP"]["other15_pm"] == 1000
    assert g2["ISO_D_3TIER_HEAL"]["learned"] == 50 and g2["ISO_D_3TIER_HEAL"]["whole_melts"] == 0
    assert g2["ISO_D_3TIER_HEAL"]["drops"] == 0 and g2["ISO_D_3TIER_HEAL"]["other15_pm"] == 1000

    # 4. Verify G3 closest-pair forgery (d_H = 82)
    g3 = summary["g3_forgery"]
    assert g3["pair_dh"] == 82
    assert g3["iso_c_forgery_status"] == "OK_CLEAN"
    assert g3["iso_d_forgery_status"] == "OK_CLEAN"
    assert g3["corr42_iso_c_status"] == "DROPPED_TAMPER_CAUGHT"

    # 5. Verify receipt chain
    ok, root, cnt = verify_chain(raw)
    assert ok and cnt == summary["receipt_count"]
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
        f"tamper_missed={missed} g1_ok=True g2_ok=True g3_ok=True"
    )
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
