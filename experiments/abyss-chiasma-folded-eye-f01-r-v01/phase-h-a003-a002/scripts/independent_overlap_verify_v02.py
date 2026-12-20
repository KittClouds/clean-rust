#!/usr/bin/env python3
"""Independent Fraction check for the four-epoch, six-arm overlap control."""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from fractions import Fraction
from pathlib import Path


def f32(bits: int) -> Fraction:
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xFF
    fraction = bits & 0x7FFFFF
    if exponent == 0xFF:
        raise ValueError("nonfinite overlap input")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    return Fraction(sign * mantissa * (1 << power), 1) if power >= 0 else Fraction(sign * mantissa, 1 << -power)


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
        sig = round_even(a * (1 << 149))
        return sign | (0x00800000 if sig >= (1 << 23) else sig)
    e = floor_log2(a)
    shift = e - 23
    sig = round_even(a / (1 << shift) if shift >= 0 else a * (1 << -shift))
    if sig >= (1 << 24):
        sig >>= 1
        e += 1
    exp = e + 127
    return sign | 0x7F800000 if exp >= 255 else sign | (exp << 23) | (sig - (1 << 23))


def dot(q: list[int], x: list[int]) -> Fraction:
    return sum((f32(a) * f32(b) for a, b in zip(q, x)), Fraction())


def wire_digest(row: int, case_id: int, dim: int, epoch: int, q_edits: list[tuple[int, int]], x_edits: list[tuple[int, int]], after: int) -> str:
    frame = bytearray(b"CHIA2R\0\0")
    frame += struct.pack("<QQQIIIQQQI", 71, 9, 3, row, case_id, dim, epoch, epoch + 1, 0, after)
    for edits in (q_edits, x_edits):
        frame += struct.pack("<I", len(edits))
        for index, bits in edits:
            frame += struct.pack("<II", index, bits)
    return hashlib.sha256(frame).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--fixture", required=True, type=Path)
    ap.add_argument("--output", required=True, type=Path)
    ap.add_argument("--binary", required=True, type=Path)
    ap.add_argument("--population", required=True)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    rows = []
    for line in args.fixture.read_text(encoding="utf-8").splitlines():
        if not line:
            continue
        pop, case_id, dim, q_text, x_text, _, _ = line.split("|")
        if pop == args.population:
            rows.append((int(case_id), int(dim), [int(v, 16) for v in q_text.split(",")], [int(v, 16) for v in x_text.split(",")]))
    if len(rows) != 48:
        raise SystemExit("expected 48 frozen population rows")
    # Match Rust Iterator::max_by_key: equal maxima select the last item.
    max_dim = max(row[1] for row in rows)
    base_row = max(i for i, row in enumerate(rows) if row[1] == max_dim)
    case_id, dim, q, x = rows[base_row]
    lines = args.output.read_text(encoding="utf-8").splitlines()
    arm_names = {"E0_DIRECT_EXACT", "E1_SCALAR_ALLOWANCE", "E2_ASYNC_RELATIONAL", "E3_SIGNED_SPARSE_640", "E4_HYBRID_PORTFOLIO", "E5_ADAPTIVE_REBASE"}
    seen: set[tuple[int, str]] = set()
    errors: list[dict[str, object]] = []
    q_now, x_now = q.copy(), x.copy()
    score_now = dot(q_now, x_now)
    for epoch in range(4):
        qi, xi = epoch % dim, (epoch + 1) % dim
        q_new = 0xBF800000 if q_now[qi] == 0x3F800000 else 0x3F800000
        x_new = 0x3F800000 if x_now[xi] == 0xBF800000 else 0xBF800000
        q_next, x_next = q_now.copy(), x_now.copy()
        q_next[qi], x_next[xi] = q_new, x_new
        next_score = dot(q_next, x_next)
        expected_before, expected_after = f"{rn32(score_now):08x}", f"{rn32(next_score):08x}"
        q_edits, x_edits = [(qi, q_new)], [(xi, x_new)]
        expected_digest = wire_digest(base_row, case_id, dim, epoch, q_edits, x_edits, int(expected_after, 16))
        for line_no, line in enumerate(lines, 1):
            if not line.startswith("A002_OVERLAP_ARM "):
                continue
            record = json.loads(line[len("A002_OVERLAP_ARM "):])
            if int(record["from_epoch"]) != epoch:
                continue
            arm = record["arm"]
            key = (epoch, arm)
            if arm not in arm_names or key in seen:
                errors.append({"line": line_no, "error": "unknown or duplicate overlap arm"})
                continue
            seen.add(key)
            checks = {
                "case": int(record["case"]) == case_id,
                "dimension": int(record["dimension"]) == dim,
                "population": record["population"] == args.population,
                "to_epoch": int(record["to_epoch"]) == epoch + 1,
                "eyes": int(record["eyes"]) == 4 and int(record["delivered_outputs"]) == 4,
                "before_bits": record["before_bits"] == expected_before,
                "after_bits": record["after_bits"] == expected_after,
                "winner_id": int(record["winner_id"]) == (1 if next_score > score_now else 0),
                "receipt_sha256": record["receipt_sha256"] == expected_digest,
                "parity": bool(record["parity"]),
            }
            if not all(checks.values()):
                errors.append({"line": line_no, "epoch": epoch, "arm": arm, "failed_checks": [k for k, ok in checks.items() if not ok]})
        q_now, x_now, score_now = q_next, x_next, next_score

    summary_lines = [json.loads(line[len("A002_OVERLAP_SUMMARY "):]) for line in lines if line.startswith("A002_OVERLAP_SUMMARY ")]
    if len(summary_lines) != 1:
        errors.append({"error": "expected one overlap summary"})
        summary = {}
    else:
        summary = summary_lines[0]
        if not (summary.get("revoked_midstream") is True and summary.get("readmitted_epoch") == 4
                and summary.get("pinned_generations_survived_gc") is True
                and summary.get("garbage_collection_deferred_until_release") is True
                and summary.get("payload_bytes_after_release_gc", 0) < summary.get("payload_bytes_before_gc", 0)):
            errors.append({"error": "overlap retention or recovery summary failed"})
    expected = {(epoch, arm) for epoch in range(4) for arm in arm_names}
    missing = sorted([[e, a] for e, a in expected - seen])
    result = {
        "schema": "CHIASMA-A003-A002-INDEPENDENT-OVERLAP-V02",
        "population": args.population,
        "case": case_id,
        "dimension": dim,
        "binary_sha256": hashlib.sha256(args.binary.read_bytes()).hexdigest(),
        "output_sha256": hashlib.sha256(args.output.read_bytes()).hexdigest(),
        "arm_epoch_outputs_checked": len(seen),
        "expected_arm_epoch_outputs": 24,
        "missing": missing,
        "errors": errors,
        "summary": summary,
        "pass": len(seen) == 24 and not missing and not errors,
        "oracle": "independent Fraction score and RN32 reconstruction plus CHIA2R stream-frame digest recomputation",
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
