#!/usr/bin/env python3
"""Clean-room Python Fraction/RN32 independent verifier for folded_ocellus (FO-G5)."""
from __future__ import annotations

import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path


def f32_fraction(bits: int) -> Fraction:
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xFF
    fraction = bits & 0x7FFFFF
    if exponent == 0xFF:
        raise ValueError("nonfinite f32 bits")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    return Fraction(sign * mantissa * (1 << max(power, 0)), 1 << max(-power, 0))


def round_even(value: Fraction) -> int:
    q, r = divmod(value.numerator, value.denominator)
    twice = r * 2
    return q + int(twice > value.denominator or (twice == value.denominator and (q & 1)))


def floor_log2(value: Fraction) -> int:
    exp = value.numerator.bit_length() - value.denominator.bit_length()
    if exp >= 0:
        if value.numerator < value.denominator << exp:
            exp -= 1
    elif value.numerator << -exp < value.denominator:
        exp -= 1
    return exp


def rn32(value: Fraction) -> int:
    if value == 0:
        return 0
    sign = 0x80000000 if value < 0 else 0
    mag = abs(value)
    if mag < Fraction(1, 1 << 126):
        sig = round_even(mag * (1 << 149))
        return sign | (0x00800000 if sig >= (1 << 23) else sig)
    exp = floor_log2(mag)
    shift = exp - 23
    scaled = mag / (1 << shift) if shift >= 0 else mag * (1 << -shift)
    sig = round_even(scaled)
    if sig >= (1 << 24):
        sig >>= 1
        exp += 1
    enc_exp = exp + 127
    if enc_exp >= 255:
        return sign | 0x7F800000
    return sign | (enc_exp << 23) | (sig - (1 << 23))


def fixed640(value: Fraction) -> str:
    scaled = value * (1 << 298)
    assert scaled.denominator == 1
    n = scaled.numerator
    assert -(1 << 639) <= n < (1 << 639)
    return f"{n % (1 << 640):0160x}"


def exact_dot(q: list[int], x: list[int]) -> Fraction:
    return sum((f32_fraction(a) * f32_fraction(b) for a, b in zip(q, x)), Fraction())


def parse_bits(s: str) -> list[int]:
    return [] if not s else [int(p, 16) for p in s.split(",")]


def parse_edits(s: str) -> list[tuple[int, int]]:
    return [] if not s else [(int(i), int(v, 16)) for i, v in (p.split(":") for p in s.split(","))]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fixture-dir", required=True)
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    fix_dir = Path(args.fixture_dir)
    man = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    cand = json.loads(Path(args.candidate).read_text(encoding="utf-8"))

    # Verify manifest SHA-256 bindings of frozen F01-R TSV fixtures
    pop_meta = {p["population"]: p for p in man["populations"]}
    expected_map: dict[tuple[str, int], dict[str, str]] = {}
    for pop in ("DEV", "SELECT", "STRESS"):
        p = fix_dir / f"{pop}.tsv"
        raw = p.read_bytes()
        sha = hashlib.sha256(raw).hexdigest().lower()
        assert sha == pop_meta[pop]["native_fixture_sha256"].lower(), f"{pop} fixture SHA mismatch"
        assert len(raw) == pop_meta[pop]["native_fixture_bytes"], f"{pop} fixture byte mismatch"
        for line in raw.decode("utf-8").splitlines():
            if not line:
                continue
            sp, cid_s, dim_s, qt, xt, qet, xet = line.split("|")
            cid = int(cid_s)
            q0, x0 = parse_bits(qt), parse_bits(xt)
            q1, x1 = q0.copy(), x0.copy()
            for idx, val in parse_edits(qet):
                q1[idx] = val
            for idx, val in parse_edits(xet):
                x1[idx] = val
            b = exact_dot(q0, x0)
            a = exact_dot(q1, x1)
            expected_map[(pop, cid)] = {
                "dim": int(dim_s),
                "b640": fixed640(b),
                "brn32": f"{rn32(b):08x}",
                "a640": fixed640(a),
                "arn32": f"{rn32(a):08x}",
            }

    errors: list[str] = []
    exact_fast = 0
    exact_esc = 0
    rn_fast = 0
    rn_esc = 0
    rows = cand["f01r_rows"]
    if len(rows) != 144:
        errors.append(f"Expected 144 rows, got {len(rows)}")
    for r in rows:
        key = (r["pop"], r["case"])
        exp = expected_map.get(key)
        if exp is None:
            errors.append(f"Missing expected row {key}")
            continue
        for fld in ("dim", "b640", "brn32", "a640", "arn32"):
            if r[fld] != exp[fld]:
                errors.append(f"Mismatch on {key}.{fld}: got={r[fld]} exp={exp[fld]}")
        exact_esc += int(bool(r["besc"])) + int(bool(r["aesc"]))
        exact_fast += int(not r["besc"]) + int(not r["aesc"])
        rn_esc += int(bool(r["brnesc"])) + int(bool(r["arnesc"]))
        rn_fast += int(not r["brnesc"]) + int(not r["arnesc"])

    # Verify FO-G1 controls independently
    g1 = cand["fo_g1_controls"]
    spike_exact = exact_dot([0x612D_78EC, 0x3F80_0000, 0xE12D_78EC, 0], [0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0])
    # Compute exact spike from float32(1e20) directly:
    import struct
    sp_bits = struct.unpack("<I", struct.pack("<f", 1.0e20))[0]
    sp_neg = sp_bits ^ 0x8000_0000
    spike_exact = exact_dot([sp_bits, 0x3F80_0000, sp_neg, 0], [0x3F80_0000, 0x3F80_0000, 0x3F80_0000, 0])
    if not g1["spike_escalated"] or g1["spike_640"] != fixed640(spike_exact) or g1["spike_rn32"] != f"{rn32(spike_exact):08x}":
        errors.append("FO-G1 spike control failed")
    sub_exact = exact_dot([1, 1], [0x3F80_0000, 0x3F80_0000])
    if not g1["subnormal_escalated"] or g1["subnormal_640"] != fixed640(sub_exact) or g1["subnormal_rn32"] != f"{rn32(sub_exact):08x}":
        errors.append("FO-G1 subnormal control failed")
    if not g1["signed_zero_flux_distinct"]:
        errors.append("FO-G1 signed-zero flux identity failed")

    # Verify FO-G2, FO-G3, FO-G4 assertions
    g2 = cand["fo_g2_canaries"]
    if not (g2["drift_caught_by_affine"] and g2["omitted_missed_by_affine"] and g2["omitted_caught_by_gauss"]):
        errors.append("FO-G2 canary honesty failed")
    g3 = cand["fo_g3_portfolio"]
    if not (
        g3["endpoint_cases"] == 50000
        and g3["endpoint_contained"] == 50000
        and g3["score_only_refused"]
        and g3["return_zero_exact"]
        and g3["trail_subsets"] == 10000
        and g3["trail_contained"] == 10000
        and g3["trail_quiet_certified"]
        and g3["binade_guard_caught"]
        and g3["lens_upstream_blocked"]
        and g3["lens_downstream_blocked"]
    ):
        errors.append("FO-G3 portfolio checks failed")
    g4 = cand["fo_g4_dialect"]
    if not (g4["ocellus_kind"] == "Folded_Motion" and g4["tie_identity"] == "Confirmed_Tie" and g4["nb2_g1_verified_in_tests"]):
        errors.append("FO-G4 dialect checks failed")

    report = {
        "schema": "FOLDED-OCELLUS-A001-ORACLE-VERIFY-V01",
        "pass": len(errors) == 0,
        "rows_checked": len(rows),
        "mismatch_count": len(errors),
        "errors": errors,
        "exact_mode_half_evals": {"fast": exact_fast, "escalated": exact_esc, "escalation_rate": round(exact_esc / max(exact_fast + exact_esc, 1), 6)},
        "rn32_fast_mode_half_evals": {"fast": rn_fast, "escalated": rn_esc, "escalation_rate": round(rn_esc / max(rn_fast + rn_esc, 1), 6)},
        "oracle": "Clean-room Python Fraction exact dyadic products, signed 640-bit encoding, and RN32 ties-to-even",
    }
    Path(args.out).write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2))
    return 0 if not errors else 1


if __name__ == "__main__":
    raise SystemExit(main())
