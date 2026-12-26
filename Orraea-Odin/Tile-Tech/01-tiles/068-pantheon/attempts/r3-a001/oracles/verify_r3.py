#!/usr/bin/env python3
"""Clean-room independent oracle for PANTHEON-R3-a001 (stdlib only)."""
import json
import struct
import sys
from pathlib import Path

MASK64 = 0xFFFFFFFFFFFFFFFF
R3_ORIGIN = 0x52334543485F5052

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
    prev = R3_ORIGIN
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

def probe_count(m: int) -> int:
    if m == 0: return 0
    if m == 1: return 6
    if m == 2: return 7
    r = 3
    while (1 << r) - 1 < m + r + 2:
        r += 1
    cids = []
    cand = 3
    while len(cids) < m:
        if cand & (cand - 1):
            cids.append(cand)
        cand += 1
    b0_syn = 0
    for j in range(r):
        sz = sum(1 for c in cids if (c >> j) & 1)
        if sz % 2 == 0:
            b0_syn |= 1 << j
    bad = (b0_syn == 0) or ((b0_syn & (b0_syn - 1)) == 0) or (b0_syn in cids)
    return m + 1 + r + (2 if bad else 0)

def main():
    if len(sys.argv) < 2:
        print("usage: verify_r3.py <run_dir>", file=sys.stderr)
        return 2
    run_dir = Path(sys.argv[1])
    summary = json.loads((run_dir / "R3-SUMMARY.json").read_text(encoding="utf-8"))
    raw = (run_dir / "r3_receipts.bin").read_bytes()

    # 1. Independently verify probe counts (384 vs 219)
    assert 16 * probe_count(16) == 384
    assert sum(probe_count(15 - u) for u in range(16)) == 219

    # 2. Verify G1..G4
    assert summary["g1_probe_code"]["failures"] == 0
    g2 = summary["g2_scrambled"]
    assert g2["echo_only_ok"] == 0
    assert g2["iso_a_ok"] == 40 and g2["iso_a_probes_per_graph"] == 384
    assert g2["iso_c_ok"] == 40 and g2["iso_c_probes_per_graph"] == 219
    assert g2["iso_d_ok"] == 40 and g2["iso_d_probes_per_graph"] == 219
    assert g2["greedy_ok_pairs"] == 10240 and g2["greedy_tot_pairs"] == 10240

    g3 = summary["g3_overbudget"]
    assert g3["pr_silent"] > 0 and g3["echo_audit_caught"] == g3["pr_silent"]

    g4 = summary["g4_controls"]
    assert g4["non_affine_refused"] == 10 and g4["line20_far_edge_blind"] is True

    # 3. Receipt chain + full byte-tamper sweep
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
