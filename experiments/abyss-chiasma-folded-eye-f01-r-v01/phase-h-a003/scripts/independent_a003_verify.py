#!/usr/bin/env python3
"""Independent exact checks for the bounded A003 endpoint instrument."""
from __future__ import annotations

import argparse
import json
from fractions import Fraction
from pathlib import Path
import sys


def f32(bits: int) -> Fraction:
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xFF
    fraction = bits & 0x7FFFFF
    if exponent == 0xFF:
        raise ValueError("nonfinite input")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    if power >= 0:
        return Fraction(sign * mantissa * (1 << power), 1)
    return Fraction(sign * mantissa, 1 << -power)


def round_even(v: Fraction) -> int:
    q, r = divmod(v.numerator, v.denominator)
    twice = 2 * r
    return q + (twice > v.denominator or (twice == v.denominator and q & 1))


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
    min_normal = Fraction(1, 1 << 126)
    if a < min_normal:
        sig = round_even(a * (1 << 149))
        if sig >= 1 << 23:
            return sign | 0x00800000
        return sign | sig
    e = floor_log2(a)
    shift = e - 23
    scaled = a / (1 << shift) if shift >= 0 else a * (1 << -shift)
    sig = round_even(scaled)
    if sig >= 1 << 24:
        sig >>= 1
        e += 1
    exp = e + 127
    if exp >= 255:
        return sign | 0x7F800000
    return sign | (exp << 23) | (sig - (1 << 23))


def dot(q: list[int], x: list[int]) -> Fraction:
    if len(q) != len(x):
        raise ValueError("dimension mismatch")
    return sum((f32(a) * f32(b) for a, b in zip(q, x)), Fraction())


def signed_640(text: str) -> int:
    if len(text) != 160:
        raise ValueError("Fixed<20> hex width mismatch")
    raw = int(text, 16)
    return raw - (1 << 640) if raw >> 639 else raw


def bits_list(text: str) -> list[int]:
    return [] if text == "" else [int(part, 16) for part in text.split(",")]


def edits_list(text: str) -> list[tuple[int, int]]:
    if not text:
        return []
    return [(int(i), int(v, 16)) for i, v in (item.split(":") for item in text.split(","))]


def support_reference(m: int, salt: int) -> int:
    obs = []
    for i in range(m):
        weights = (salt, 1) if i % 2 == 0 else (-1, salt + 1)
        obs.append((i % 3, 1 if i % 2 == 0 else -1, weights))
    total = 0
    events = ((1, 2), (2, 1))
    for event, radii in enumerate(events, 1):
        for k, radius in enumerate(radii):
            value = sum(coeff * weights[k] for anchor, coeff, weights in obs if anchor < event)
            total += abs(value) * radius
    return total


def load_cases(path: Path) -> dict[tuple[str, int], tuple[list[int], list[int], list[tuple[int, int]], list[tuple[int, int]]]]:
    cases = {}
    for line in path.read_text(encoding="ascii").splitlines():
        if not line:
            continue
        pop, case, dim, qv, xv, qe, xe = line.split("|")
        key = (pop, int(case))
        q, x = bits_list(qv), bits_list(xv)
        q_edits, x_edits = edits_list(qe), edits_list(xe)
        if len(q) != int(dim) or len(x) != int(dim):
            raise AssertionError(f"input dimensions {key}")
        cases[key] = (q, x, q_edits, x_edits)
    return cases


def verify_parity(fixture: Path, output: Path) -> dict:
    cases = load_cases(fixture)
    rows = [json.loads(line) for line in output.read_text(encoding="utf-8").splitlines() if line]
    seen = set()
    failures = []
    for row in rows:
        key = (row["population"], int(row["case"]))
        if key in seen or key not in cases:
            failures.append({"case": key, "error": "duplicate or unknown candidate identity"})
            continue
        seen.add(key)
        q, x, qe, xe = cases[key]
        expected_q, expected_x = q.copy(), x.copy()
        for i, b in qe:
            expected_q[i] = b
        for i, b in xe:
            expected_x[i] = b
        before, after = dot(q, x), dot(expected_q, expected_x)
        before_units, after_units = before * (1 << 298), after * (1 << 298)
        path_units = sum(abs(f32(a2) * f32(b2) - f32(a1) * f32(b1))
                         for a1, b1, a2, b2 in zip(q, x, expected_q, expected_x)) * (1 << 298)
        actual = {
            "q": ",".join(f"{v:08x}" for v in q),
            "x": ",".join(f"{v:08x}" for v in x),
            "q_after": ",".join(f"{v:08x}" for v in expected_q),
            "x_after": ",".join(f"{v:08x}" for v in expected_x),
            "before640": f"{int(before_units) % (1 << 640):0160x}",
            "after640": f"{int(after_units) % (1 << 640):0160x}",
            "before_bits": f"{rn32(before):08x}",
            "after_bits": f"{rn32(after):08x}",
        }
        for field, expected in actual.items():
            if row.get(field) != expected:
                failures.append({"case": key, "field": field, "expected": expected, "actual": row.get(field)})
        if signed_640(row["scalar_path_bound640"]) != int(path_units):
            failures.append({"case": key, "field": "scalar_path_bound640"})
        expected_support = {str(m): support_reference(m, int(row["case"])) for m in (2, 4, 8, 16, 32)}
        if row.get("support_by_m") != expected_support:
            failures.append({"case": key, "field": "support_by_m"})
        winner = 1 if after > before else 0
        if row.get("exact_pair_winner_id") != winner:
            failures.append({"case": key, "field": "exact_pair_winner_id", "expected": winner})
        if not row.get("sparse_match") or not row.get("receipt_admitted") or row.get("E3_status") != "EXACT":
            failures.append({"case": key, "field": "candidate_status"})
        if row.get("E5_policy") != ("E0_DIRECT_EXACT" if len(q) <= 32 else "E3_SIGNED_SPARSE_640"):
            failures.append({"case": key, "field": "E5_policy"})
    missing = sorted(set(cases) - seen)
    return {"population": fixture.stem, "cases": len(cases), "candidate_rows": len(rows),
            "missing": len(missing), "mismatches": len(failures), "failures": failures[:20]}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", type=Path, required=True)
    ap.add_argument("--results", type=Path, required=True)
    ns = ap.parse_args()
    reports = []
    for pop in ("DEV", "SELECT", "STRESS"):
        reports.append(verify_parity(ns.root / "data" / f"{pop}.tsv", ns.results / f"H0-H4-PARITY-{pop}-V01.jsonl"))
    controls = json.loads((ns.results / "A003-H1-H4-CONTROLS-V02.json").read_text(encoding="utf-8"))
    controls_ok = (controls["receipt_controls"] == controls["receipt_refusals"] == 5
                   and controls["signed_zero_preserved"] is True
                   and controls["HG1_pass"] and controls["HG2_pass"] and controls["HG3_control_pass"]
                   and controls["HG4_control_pass"] and controls["stale_summary_leaks"] == 0)
    result = {"schema": "CHIASMA-F01R-A003-INDEPENDENT-VERIFY-V01", "populations": reports,
              "controls_pass": controls_ok,
              "all_parity_pass": all(r["mismatches"] == 0 and r["missing"] == 0 for r in reports),
              "qualification": "HOLD"}
    print(json.dumps(result, sort_keys=True, separators=(",", ":")))
    return 0 if result["controls_pass"] and result["all_parity_pass"] else 2


if __name__ == "__main__":
    sys.exit(main())
