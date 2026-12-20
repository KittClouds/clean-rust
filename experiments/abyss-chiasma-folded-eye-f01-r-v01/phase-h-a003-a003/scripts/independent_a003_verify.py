#!/usr/bin/env python3
"""Clean-room Fraction, exact fixed-score, and wire-frame verifier for A003."""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from fractions import Fraction
from pathlib import Path


def f32_fraction(bits: int) -> Fraction:
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xFF
    fraction = bits & 0x7FFFFF
    if exponent == 0xFF:
        raise ValueError("nonfinite fixture input")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    if power >= 0:
        return Fraction(sign * mantissa * (1 << power), 1)
    return Fraction(sign * mantissa, 1 << -power)


def round_even(v: Fraction) -> int:
    q, r = divmod(v.numerator, v.denominator)
    twice = 2 * r
    return q + int(twice > v.denominator or (twice == v.denominator and q & 1))


def floor_log2(v: Fraction) -> int:
    e = v.numerator.bit_length() - v.denominator.bit_length()
    if e >= 0:
        if v.numerator < (v.denominator << e):
            e -= 1
    elif (v.numerator << -e) < v.denominator:
        e -= 1
    return e


def rn32(v: Fraction) -> int:
    if v == 0:
        return 0
    sign = 0x80000000 if v < 0 else 0
    a = abs(v)
    if a < Fraction(1, 1 << 126):
        significand = round_even(a * (1 << 149))
        return sign | (0x00800000 if significand >= (1 << 23) else significand)
    exponent = floor_log2(a)
    shift = exponent - 23
    scaled = a / (1 << shift) if shift >= 0 else a * (1 << -shift)
    significand = round_even(scaled)
    if significand >= (1 << 24):
        significand >>= 1
        exponent += 1
    encoded_exponent = exponent + 127
    if encoded_exponent >= 255:
        return sign | 0x7F800000
    return sign | (encoded_exponent << 23) | (significand - (1 << 23))


def exact_dot(q: list[int], x: list[int]) -> Fraction:
    if len(q) != len(x):
        raise ValueError("dimension mismatch")
    return sum((f32_fraction(a) * f32_fraction(b) for a, b in zip(q, x)), Fraction())


def fixed640(v: Fraction) -> str:
    scaled = v * (1 << 298)
    if scaled.denominator != 1:
        raise AssertionError("binary32 dot product escaped the exact 2^-298 grid")
    integer = scaled.numerator
    if not -(1 << 639) <= integer < (1 << 639):
        raise AssertionError("exact dot product exceeded signed 640-bit range")
    return f"{integer % (1 << 640):0160x}"


def parse_bits(text: str) -> list[int]:
    return [] if not text else [int(part, 16) for part in text.split(",")]


def parse_edits(text: str) -> list[tuple[int, int]]:
    return [] if not text else [(int(i), int(v, 16)) for i, v in (part.split(":") for part in text.split(","))]


def expected_wire_digest(row: int, case_id: int, dim: int, q_edits: list[tuple[int, int]], x_edits: list[tuple[int, int]], after_bits: int) -> str:
    frame = bytearray(b"CHIA2R\0\0")
    frame += struct.pack("<QQQIIIQQQI", 71, 9, 3, row, case_id, dim, 0, 1, 0, after_bits)
    for edits in (q_edits, x_edits):
        frame += struct.pack("<I", len(edits))
        for index, bits in edits:
            frame += struct.pack("<II", index, bits)
    return hashlib.sha256(frame).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fixture", required=True, type=Path)
    ap.add_argument("--output", required=True, type=Path, help="captured stdout.log from the candidate binary")
    ap.add_argument("--binary", required=True, type=Path)
    ap.add_argument("--population", required=True)
    ap.add_argument("--stratum", required=True)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    fixture_bytes = args.fixture.read_bytes()
    cases = []
    for line in fixture_bytes.decode("utf-8").splitlines():
        if not line:
            continue
        pop, case_id, dim, q_text, x_text, qe_text, xe_text = line.split("|")
        if pop != args.population:
            continue
        q, x = parse_bits(q_text), parse_bits(x_text)
        qe, xe = parse_edits(qe_text), parse_edits(xe_text)
        if len(q) != int(dim) or len(x) != int(dim):
            raise SystemExit("fixture dimension mismatch")
        q2, x2 = q.copy(), x.copy()
        for i, value in qe:
            q2[i] = value
        for i, value in xe:
            x2[i] = value
        cases.append({"id": int(case_id), "dim": int(dim), "q": q, "x": x, "q2": q2, "x2": x2, "qe": qe, "xe": xe})
    if len(cases) != 48:
        raise SystemExit(f"expected 48 frozen {args.population} cases, got {len(cases)}")

    arms = {"E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E2_ASYNC_RELATIONAL", "E3_SIGNED_SPARSE_640", "E4_HYBRID_PORTFOLIO", "E5_ADAPTIVE_REBASE"}
    seen: set[tuple[str, int]] = set()
    mismatches: list[dict[str, object]] = []
    checked = 0
    for line_number, line in enumerate(args.output.read_text(encoding="utf-8").splitlines(), 1):
        if not line.startswith("A003_RESULT "):
            continue
        record = json.loads(line[len("A003_RESULT "):])
        arm = record["arm"]
        case_id = int(record["case"])
        key = (arm, case_id)
        if arm not in arms or key in seen:
            mismatches.append({"line": line_number, "error": "unknown or duplicate output identity", "key": list(key)})
            continue
        seen.add(key)
        case = next((c for c in cases if c["id"] == case_id), None)
        if case is None:
            mismatches.append({"line": line_number, "error": "case id absent from frozen fixture", "case": case_id})
            continue
        before = exact_dot(case["q"], case["x"])
        after = exact_dot(case["q2"], case["x2"])
        expected_before = f"{rn32(before):08x}"
        expected_after = f"{rn32(after):08x}"
        expected_winner = 1 if after > before else 0
        expected_digest = expected_wire_digest(int(record["row"]), case_id, case["dim"], case["qe"], case["xe"], int(expected_after, 16))
        checks = {
            "schema": record["schema"] == "CHIASMA-A003-A003-RESULT-V01",
            "population": record["population"] == args.population,
            "dimension": int(record["dimension"]) == case["dim"],
            "before_bits": record["before_bits"] == expected_before,
            "after_bits": record["after_bits"] == expected_after,
            "before_fixed": record["before_fixed"] == fixed640(before),
            "after_fixed": record["after_fixed"] == fixed640(after),
            "winner_id": int(record["winner_id"]) == expected_winner,
            "tie_rule": record["tie_rule"] == "lower_id_wins",
            "fanout_outputs": int(record["fanout_outputs"]) >= 1,
            "receipt_sha256": record["receipt_sha256"] == expected_digest,
        }
        if arm == "E2_ASYNC_RELATIONAL":
            checks.update({
                "missing_latent_anchor_falls_back": bool(record["fallback"]),
                "missing_latent_anchor_selects_direct": record["selected_path"] == "E0_DIRECT_EXACT",
                "missing_latent_anchor_is_directly_certified": record["status"] == "CERTIFIED_DIRECT",
            })
        if record["fallback"]:
            checks.update({
                "fallback_selects_exact_direct_path": record["selected_path"] == "E0_DIRECT_EXACT",
                "fallback_status_is_direct": record["status"] == "CERTIFIED_DIRECT",
            })
        checked += 1
        if not all(checks.values()):
            mismatches.append({"line": line_number, "case": case_id, "arm": arm, "failed_checks": [k for k, ok in checks.items() if not ok], "checks": checks})

    expected_keys = {(arm, c["id"]) for arm in arms for c in cases}
    missing = sorted([list(k) for k in expected_keys - seen])
    binary_hash = hashlib.sha256(args.binary.read_bytes()).hexdigest()
    result = {
        "schema": "CHIASMA-A003-A003-INDEPENDENT-PARITY-V01",
        "population": args.population,
        "stratum": args.stratum,
        "fixture_sha256": hashlib.sha256(fixture_bytes).hexdigest(),
        "binary_sha256": binary_hash,
        "output_sha256": hashlib.sha256(args.output.read_bytes()).hexdigest(),
        "candidate_rows_checked": checked,
        "expected_rows": 48 * len(arms),
        "missing_outputs": missing,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches,
        "pass": checked == 48 * len(arms) and not missing and not mismatches,
        "oracle": "independent Python Fraction decoding of binary32 inputs, exact 2^-298 fixed-score encoding, exact RN32 ties-to-even, and independent CHIA2R frame digest reconstruction",
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(result, stream, indent=2, sort_keys=True)
        stream.write("\n")
        stream.flush()
    print(json.dumps(result, separators=(",", ":")))
    return 0 if result["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
