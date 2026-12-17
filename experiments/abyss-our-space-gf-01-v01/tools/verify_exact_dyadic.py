#!/usr/bin/env python3
"""Independent exact rational check for the Rust binary64-product accumulator."""

from __future__ import annotations

import argparse
import json
from fractions import Fraction
from pathlib import Path


def exact_scaled_hex(left: list[float], right: list[float], scale_exponent: int) -> str:
    total = sum(
        (Fraction.from_float(a) * Fraction.from_float(b) for a, b in zip(left, right)),
        Fraction(0),
    )
    scaled = total * (1 << -scale_exponent)
    if scaled.denominator != 1:
        raise AssertionError("exact result is not integral at the declared dyadic scale")
    integer = scaled.numerator
    return ("-" if integer < 0 else "") + format(abs(integer), "x")


def verify(input_path: Path, output_path: Path) -> dict[str, object]:
    payload = json.loads(input_path.read_text(encoding="utf-8"))
    if payload.get("schema") != "abyss.gf01.exact-dyadic.v1":
        raise AssertionError("unexpected exact-dyadic receipt schema")
    exponent = payload.get("scale_exponent")
    if exponent != -2148:
        raise AssertionError(f"unexpected dyadic scale: {exponent!r}")
    cases = payload.get("cases")
    if not isinstance(cases, list) or not cases:
        raise AssertionError("receipt contains no exact controls")

    outcomes = []
    for case in cases:
        if len(case["left"]) != len(case["right"]):
            raise AssertionError(f"dimension mismatch in {case.get('name')}")
        expected = exact_scaled_hex(case["left"], case["right"], exponent)
        observed = case["scaled_integer_hex"]
        if observed != expected:
            raise AssertionError(
                f"{case['name']}: Rust={observed}, independent Fraction={expected}"
            )
        outcomes.append({"name": case["name"], "match": True, "hex_digits": len(expected.lstrip("-"))})

    receipt = {
        "schema": "abyss.gf01.independent-dyadic-receipt.v1",
        "oracle": "Python fractions.Fraction.from_float exact rational arithmetic",
        "scale_exponent": exponent,
        "cases_checked": len(cases),
        "mismatches": 0,
        "cases": outcomes,
        "status": "pass",
    }
    output_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    return receipt


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print(json.dumps(verify(args.input, args.output), sort_keys=True))


if __name__ == "__main__":
    main()
