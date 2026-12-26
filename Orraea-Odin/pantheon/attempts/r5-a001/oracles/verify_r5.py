#!/usr/bin/env python3
"""Clean-room independent oracle for PANTHEON-R5-a001 (stdlib only)."""
import json
import struct
import sys
from pathlib import Path

MASK64 = 0xFFFFFFFFFFFFFFFF
R5_ORIGIN = 0x52354E54545F5359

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
    prev = R5_ORIGIN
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
        print("usage: verify_r5.py <run_dir>", file=sys.stderr)
        return 2
    run_dir = Path(sys.argv[1])
    summary = json.loads((run_dir / "R5-SUMMARY.json").read_text(encoding="utf-8"))
    raw = (run_dir / "r5_receipts.bin").read_bytes()

    # 1. Verify G1 discovery matrix
    g1 = summary["g1_discovery"]
    assert g1["single_long_clean"]["ok"] == 30 and g1["single_long_clean"]["fp"] == 0
    assert g1["alias_2g_3g_trap"]["ok"] == 30 and g1["alias_2g_3g_trap"]["fp"] == 0
    assert g1["too_long_p380"]["ok"] == 30 and g1["too_long_p380"]["fp"] == 0
    assert g1["pure_poisson_1_32"]["ok"] >= 28 and g1["pure_poisson_1_16"]["ok"] >= 28

    # 2. Verify G2 CRT
    g2 = summary["g2_crt"]
    assert g2["ticks_ok"] == 122880 and g2["ticks_mismatch"] == 0 and g2["incompat_refused"] == 10

    # 3. Verify G3 streaming dominance
    g3 = summary["g3_streaming"]
    assert g3["SYMPHONIA_64_ONLY"]["f1_pm"] == 0
    assert g3["ISO_B_NTT_ONCE"]["f1_pm"] < 600
    assert g3["ISO_A_NTT_POLL"]["f1_pm"] >= 930
    assert g3["ISO_D_EVENT_GATED"]["f1_pm"] >= 930
    assert g3["ISO_D_EVENT_GATED"]["ntt_total"] <= 80  # <= 4.0 mean calls/stream

    # 4. Verify G4 jitter collapse
    g4 = summary["g4_jitter"]
    assert g4["recovered"] <= 5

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
        f"tamper_missed={missed} g1_ok=True g2_ok=True g3_ok=True g4_ok=True"
    )
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
