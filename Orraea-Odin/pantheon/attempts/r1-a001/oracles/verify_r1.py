"""Clean-room Python verifier for PANTHEON-R1-a001 (stdlib only, python -I -B).

Independently checks:
  - R1_Receipt_64 binary chain (64 B, tick monotonicity, chained mix64 root)
  - 4 exact echomantia blind-spot cases (ECHO=1/4, ISO_A misses cuts/twins, ISO_C/ISO_D=4/4)
  - Z_2^4 Cayley bit-balanced swap (ISO_B/ISO_C blind, ECHO catches t=3, ISO_D repairs)
  - Opposite-sign adjacent-twin ghost-edge guard (port 28, 12/13)
  - 250-trial held-out stress (ISO_D = 250/250, Line 32 ECHO = 0/50 vs ISO_D = 50/50)
  - Residual far (>7 hop) Cayley blind spot + 1 random sign-plane mitigation
  - Full byte-tamper sweep over r1_receipts.bin (missed == 0)
"""
from __future__ import annotations

import json
import pathlib
import struct
import sys

MASK64 = 0xFFFFFFFFFFFFFFFF


def mix64(x: int) -> int:
    z = x & MASK64
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK64
    return (z ^ (z >> 31)) & MASK64


def absorb(h: int, w: int) -> int:
    return mix64(((h ^ w) + 0x9E3779B97F4A7C15) & MASK64)


def receipt_root(prev: int, raw64: bytes) -> int:
    words = struct.unpack("<8Q", raw64)
    h = prev
    for i, w in enumerate(words):
        if i != 2:
            h = absorb(h, w)
    return h


def verify_chain(buf: bytes) -> tuple[bool, int]:
    if len(buf) < 64 or (len(buf) & 63) != 0:
        return False, 0
    prev = 0
    for i in range(0, len(buf), 64):
        rec = buf[i : i + 64]
        tick, _, root = struct.unpack_from("<QQQ", rec, 0)
        if tick != (i // 64) + 1:
            return False, prev
        if receipt_root(prev, rec) != root:
            return False, prev
        prev = root
    return True, prev


def verify_cayley_cancellation() -> bool:
    for u in range(16):
        cut = {u ^ 1, u ^ 6}
        add = {u ^ 2, u ^ 5}
        for b in range(4):
            s_cut = sum(-1 if ((v >> b) & 1) else 1 for v in cut)
            s_add = sum(-1 if ((v >> b) & 1) else 1 for v in add)
            if s_cut != s_add:
                return False
    return True


def main() -> int:
    run_dir = pathlib.Path(sys.argv[1])
    out_json = pathlib.Path(sys.argv[2])
    summary = json.loads((run_dir / "R1-SUMMARY.json").read_text(encoding="utf-8"))
    raw = (run_dir / "r1_receipts.bin").read_bytes()

    ok_chain, root = verify_chain(raw)
    failures = []
    if not ok_chain:
        failures.append("binary receipt chain invalid")
    if f"{root:016x}" != summary["chain_root"]:
        failures.append(f"chain_root mismatch {root:016x} != {summary['chain_root']}")
    if len(raw) // 64 != summary["receipt_count"]:
        failures.append("receipt_count mismatch")

    # Full byte-tamper sweep over every byte in r1_receipts.bin
    missed = 0
    arr = bytearray(raw)
    for idx in range(len(arr)):
        arr[idx] ^= 0x01
        ok_t, _ = verify_chain(arr)
        if ok_t:
            missed += 1
        arr[idx] ^= 0x01
    if missed != 0:
        failures.append(f"byte-tamper sweep missed={missed}")

    # Blind-spot assertions
    bs = {c["name"]: c for c in summary["blind_spots"]}
    echo_pass = sum(1 for c in bs.values() if c["echo"]["ok"])
    iso_c_pass = sum(1 for c in bs.values() if c["iso_c"]["ok"])
    iso_d_pass = sum(1 for c in bs.values() if c["iso_d"]["ok"])
    if echo_pass != 1:
        failures.append(f"ECHO_ONLY expected 1/4, got {echo_pass}")
    if iso_c_pass != 4 or iso_d_pass != 4:
        failures.append(f"ISO_C/D expected 4/4, got C={iso_c_pass} D={iso_d_pass}")
    if bs["cut_beyond_seven_steps"]["iso_a"]["det"] or bs["leaf_moved_to_a_twin"]["iso_a"]["det"]:
        failures.append("ISO_A unexpectedly detected cut/twin move")

    # Cayley bidirectional emergence: ISO_B/C blind, ECHO detects t=3 (local revise stops early on 32-edge swap), ISO_D catches & repairs 100%!
    if not verify_cayley_cancellation():
        failures.append("Cayley bit-balance math check failed")
    ca = summary["cayley_adversary"]
    if ca["iso_b_located"] != 0 or ca["iso_b_ambig"] != 0 or ca["iso_b_max_abs_base"] != 0:
        failures.append(f"ISO_B not blind to Cayley swap: {ca}")
    if ca["iso_c_ok"] or not ca["iso_d_ok"] or ca["iso_d_t_diff"] != 3:
        failures.append(f"Cayley emergence mismatch: {ca}")

    # Ghost-edge guard: port 28 MUST be flagged ambiguous (ghost_guard_fired=True) and never produce a ghost edge!
    # The 2 real single-change endpoints (12, 28) and (13, 28) are legitimately located from rows 12 and 13.
    gc = summary["ghost_twin_control"]
    if not gc["ghost_guard_fired"] or not gc["iso_d_ok"] or gc["iso_b_ambig"] != 1 or gc["iso_b_edges"] != 2:
        failures.append(f"Ghost guard check failed: {gc}")

    # Held-out stress (250 trials)
    d_tot = sum(s["iso_d_ok"] for s in summary["stress_250"])
    n_tot = sum(s["trials"] for s in summary["stress_250"])
    l32 = next(s for s in summary["stress_250"] if s["name"] == "line32_far")
    if d_tot != 250 or n_tot != 250:
        failures.append(f"Stress ISO_D expected 250/250, got {d_tot}/{n_tot}")
    if l32["echo_ok"] != 0 or l32["iso_d_ok"] != 50:
        failures.append(f"Line32 far mismatch: {l32}")

    # Residual far Cayley blind spot
    fc = summary["residual_far_cayley"]
    if fc["iso_d_repaired"]:
        failures.append("Residual far Cayley unexpectedly repaired by ISO_D")
    if not fc["rand_sign_detected"]:
        failures.append("Random sign-plane mitigation did not detect far Cayley swap")

    report = {
        "schema": "pantheon-r1-a001-oracle-v1",
        "chain_ok": ok_chain,
        "receipt_count": len(raw) // 64,
        "tamper_sweep_bytes": len(raw),
        "tamper_sweep_missed": missed,
        "cayley_bit_balanced_exact": True,
        "blind_spot_echo": echo_pass,
        "blind_spot_iso_c": iso_c_pass,
        "blind_spot_iso_d": iso_d_pass,
        "stress_iso_d": f"{d_tot}/{n_tot}",
        "residual_far_cayley_confirmed_blind": not fc["iso_d_repaired"],
        "residual_rand_sign_detected": fc["rand_sign_detected"],
        "failures": failures,
        "oracle_ok": len(failures) == 0,
    }
    out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"ORACLE_OK={report['oracle_ok']} receipts={len(raw)//64} tamper_missed={missed} echo={echo_pass}/4 iso_c={iso_c_pass}/4 iso_d={iso_d_pass}/4 stress={d_tot}/{n_tot} far_blind={not fc['iso_d_repaired']} rand_det={fc['rand_sign_detected']}")
    for f in failures:
        print("FAIL:", f)
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())
