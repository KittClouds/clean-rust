#!/usr/bin/env python3
"""Independent exhaustive-corner and core-count verifier for E0 evidence."""
from __future__ import annotations

import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path


def parse_floats(text: str) -> list[float]:
    return [float(value) for value in text.split(",")]


def expected_generators(dimension: int) -> list[float]:
    return [((i * 17 + dimension * 3) % 31 - 15) / 64 for i in range(dimension)]


def expected_support_vectors(dimension: int) -> tuple[list[float], list[float]]:
    coefficients = [(i % 9 - 4) / 8 for i in range(dimension)]
    radii = [(i % 5 + 1) / 16 for i in range(dimension)]
    return coefficients, radii


def verify(path: Path) -> dict[str, object]:
    raw = path.read_bytes()
    lines = raw.decode("ascii").splitlines()
    zonotopes: dict[int, tuple[list[float], float]] = {}
    supports: dict[int, tuple[list[float], list[float], float]] = {}
    summaries = [line.split("\t") for line in lines if line.startswith("CORE\t")]
    errors: list[str] = []
    for fields in (line.split("\t") for line in lines if line.startswith("ZONOTOPE\t")):
        if len(fields) != 4:
            errors.append(f"malformed zonotope record: {fields[:2]}")
            continue
        dimension = int(fields[1])
        generators, lower = parse_floats(fields[2]), float(fields[3])
        if len(generators) != dimension or generators != expected_generators(dimension):
            errors.append(f"dimension {dimension}: generator vector mismatch")
        zonotopes[dimension] = generators, lower
    for fields in (line.split("\t") for line in lines if line.startswith("SUPPORT\t")):
        if len(fields) != 5:
            errors.append(f"malformed support record: {fields[:2]}")
            continue
        dimension = int(fields[1])
        coefficients, radii, upper = parse_floats(fields[2]), parse_floats(fields[3]), float(fields[4])
        expected_coefficients, expected_radii = expected_support_vectors(dimension)
        if coefficients != expected_coefficients or radii != expected_radii:
            errors.append(f"dimension {dimension}: support fixture mismatch")
        supports[dimension] = coefficients, radii, upper
    expected_dimensions = {2, 4, 8, 16, 32}
    if set(zonotopes) != expected_dimensions or set(supports) != expected_dimensions:
        errors.append("expected exactly five zonotope and support dimensions")
    enumerated_corners = 0
    corner_violations = 0
    for dimension, (generators, lower) in zonotopes.items():
        exact_generators = [Fraction.from_float(value) for value in generators]
        exact_lower = Fraction.from_float(lower)
        if dimension <= 16:
            minimum: Fraction | None = None
            for mask in range(1 << dimension):
                value = sum((g if (mask >> i) & 1 else -g for i, g in enumerate(exact_generators)), Fraction())
                minimum = value if minimum is None else min(minimum, value)
                enumerated_corners += 1
            if minimum is None or exact_lower > minimum:
                corner_violations += 1
                errors.append(f"dimension {dimension}: lower bound exceeds an exhaustively enumerated corner")
        else:
            exact_floor = -sum((abs(value) for value in exact_generators), Fraction())
            if exact_lower > exact_floor:
                corner_violations += 1
                errors.append("dimension 32: analytic corner floor violated")
    exact_support_cases = 0
    support_violations = 0
    for dimension, (coefficients, radii, upper) in supports.items():
        exact = sum(
            (abs(Fraction.from_float(c)) * Fraction.from_float(r) for c, r in zip(coefficients, radii)),
            Fraction(),
        )
        if Fraction.from_float(upper) < exact:
            support_violations += 1
            errors.append(f"dimension {dimension}: rectangular support underbounds exact rational support")
        exact_support_cases += 1
    expected_summary = [
        "CORE", "1", "58310", "0", "1", "1", "1", "1", "1",
        "65812", "0", "0", "256", "1024", "1280", "1280", "1", "32", "32", "32", "32",
    ]
    if len(summaries) != 1 or summaries[0] != expected_summary:
        errors.append("Odin core summary does not match the frozen E0 gate counts")
    return {
        "schema": "ORRAEA-EYES-E0-GEOMETRY-PYTHON-VERIFY-V01",
        "candidate_path": str(path),
        "candidate_sha256": hashlib.sha256(raw).hexdigest().upper(),
        "dimensions": sorted(expected_dimensions),
        "exhaustively_enumerated_corners": enumerated_corners,
        "corner_violations": corner_violations,
        "support_cases_checked_exactly": exact_support_cases,
        "support_violations": support_violations,
        "endpoint_and_farkas_counters_present": len(summaries) == 1,
        "mismatch_count": len(errors),
        "errors": errors,
        "pass": not errors and enumerated_corners == 65_812 and exact_support_cases == 5,
        "oracle": "exact Python Fraction corner enumeration for dimensions through 16 and exact rational support verification through 32",
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--candidate", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    report = verify(args.candidate)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(report, separators=(",", ":")))
    return 0 if report["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
