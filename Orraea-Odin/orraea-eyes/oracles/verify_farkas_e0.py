#!/usr/bin/env python3
"""Independent integer-arithmetic verifier for the seeded E0 Farkas corpus."""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path


def next_u32(state: int) -> tuple[int, int]:
    value = state
    value ^= (value << 13) & 0xFFFFFFFF
    value ^= value >> 17
    value ^= (value << 5) & 0xFFFFFFFF
    value &= 0xFFFFFFFF
    return value, value


def seeded_case(case_id: int, dimension: int) -> tuple[list[int], ...]:
    state = ((case_id + 1) ^ 0xF4A52026) & 0xFFFFFFFF

    def take() -> int:
        nonlocal state
        state, value = next_u32(state)
        return value

    left_hi = [-2 - take() % 251]
    left_lo = [left_hi[0] - 1 - take() % 7]
    right_lo = [2 + take() % 251]
    right_hi = [right_lo[0] + 1 + take() % 7]
    objective = [1]
    for _ in range(1, dimension):
        lo = take() % 5 - 2
        left_lo.append(lo)
        left_hi.append(lo + 1 + take() % 4)
        lo = take() % 5 - 2
        right_lo.append(lo)
        right_hi.append(lo + 1 + take() % 4)
        objective.append(take() % 5 - 2)
    return left_lo, left_hi, right_lo, right_hi, objective


def box_constraints(lo: list[int], hi: list[int]) -> tuple[list[list[int]], list[int]]:
    dimension = len(lo)
    rows: list[list[int]] = []
    bounds: list[int] = []
    for axis in range(dimension):
        positive = [0] * dimension
        positive[axis] = 1
        negative = [0] * dimension
        negative[axis] = -1
        rows.extend((positive, negative))
        bounds.extend((hi[axis], -lo[axis]))
    return rows, bounds


def check_farkas(
    rows: list[list[int]],
    bounds: list[int],
    multipliers: list[int],
    kind: str,
    target: list[int] | None = None,
    declared_bound: int | None = None,
) -> bool:
    if len(rows) != len(bounds) or len(bounds) != len(multipliers) or any(value < 0 for value in multipliers):
        return False
    dimension = len(rows[0])
    combined = [sum(multipliers[i] * rows[i][j] for i in range(len(rows))) for j in range(dimension)]
    rhs = sum(multipliers[i] * bounds[i] for i in range(len(rows)))
    if kind == "empty":
        return all(value == 0 for value in combined) and rhs < 0
    assert target is not None
    assert declared_bound is not None
    return combined == target and rhs <= declared_bound


def parse_ints(text: str) -> list[int]:
    return [int(item) for item in text.split(",")]


def verify(path: Path) -> dict[str, object]:
    raw = path.read_bytes()
    lines = raw.decode("ascii").splitlines()
    rows = [line.split("\t") for line in lines if line.startswith("FARKAS_ROW\t")]
    endings = [line.split("\t") for line in lines if line.startswith("FARKAS_END\t")]
    errors: list[str] = []
    if len(rows) != 256 or len(endings) != 1:
        errors.append("expected 256 data rows and one terminal summary")
    valid_count = 0
    refusal_count = 0
    seen: set[int] = set()
    for row_number, fields in enumerate(rows):
        if len(fields) != 17:
            errors.append(f"row {row_number}: expected 17 tab fields, got {len(fields)}")
            continue
        _, case_text, dimension_text, left_lo_text, left_hi_text, right_lo_text, right_hi_text, objective_text, left_empty_text, left_empty_bound_text, right_empty_text, right_empty_bound_text, left_support_text, left_support_bound_text, right_support_text, right_support_bound_text, refusal_text = fields
        case_id, dimension = int(case_text), int(dimension_text)
        if case_id != row_number or dimension != (2 if case_id % 2 == 0 else 4):
            errors.append(f"row {row_number}: noncanonical case identity or dimension")
            continue
        seen.add(case_id)
        left_lo, left_hi = parse_ints(left_lo_text), parse_ints(left_hi_text)
        right_lo, right_hi = parse_ints(right_lo_text), parse_ints(right_hi_text)
        objective = parse_ints(objective_text)
        expected = seeded_case(case_id, dimension)
        if (left_lo, left_hi, right_lo, right_hi, objective) != expected:
            errors.append(f"case {case_id}: seeded fixture mismatch")
        if not (left_hi[0] < -1 and right_lo[0] > 1):
            errors.append(f"case {case_id}: component is not separated from the query cube")
        left_rows, left_bounds = box_constraints(left_lo, left_hi)
        right_rows, right_bounds = box_constraints(right_lo, right_hi)
        cube_lo, cube_hi = [-1] * dimension, [1] * dimension
        cube_rows, cube_bounds = box_constraints(cube_lo, cube_hi)
        left_empty_rows, left_empty_bounds = left_rows + cube_rows, left_bounds + cube_bounds
        right_empty_rows, right_empty_bounds = right_rows + cube_rows, right_bounds + cube_bounds
        left_empty, right_empty = parse_ints(left_empty_text), parse_ints(right_empty_text)
        left_support, right_support = parse_ints(left_support_text), parse_ints(right_support_text)
        left_support_bound = int(left_support_bound_text)
        right_support_bound = int(right_support_bound_text)
        left_empty_ok = check_farkas(left_empty_rows, left_empty_bounds, left_empty, "empty")
        right_empty_ok = check_farkas(right_empty_rows, right_empty_bounds, right_empty, "empty")
        left_support_ok = check_farkas(left_rows, left_bounds, left_support, "support", objective, left_support_bound)
        right_support_ok = check_farkas(right_rows, right_bounds, right_support, "support", objective, right_support_bound)
        valid_count += sum((left_empty_ok, right_empty_ok, left_support_ok, right_support_ok))
        if not all((left_empty_ok, right_empty_ok, left_support_ok, right_support_ok)):
            errors.append(f"case {case_id}: one or more valid certificates failed exact verification")
        left_hull_lo, right_hull_hi = min(left_lo[0], right_lo[0]), max(left_hi[0], right_hi[0])
        if not (left_hull_lo <= 1 and right_hull_hi >= -1):
            errors.append(f"case {case_id}: hull-control geometry changed")
        refusal_flags = [int(value) for value in refusal_text.split(",")]
        refusal_count += sum(refusal_flags)
        if refusal_flags != [1, 1, 1, 1, 1]:
            errors.append(f"case {case_id}: corrupted certificate refusal vector {refusal_flags}")
        exact_supports = [
            sum(objective[j] * (left_hi[j] if objective[j] >= 0 else left_lo[j]) for j in range(dimension)),
            sum(objective[j] * (right_hi[j] if objective[j] >= 0 else right_lo[j]) for j in range(dimension)),
        ]
        if left_support_bound != exact_supports[0] or right_support_bound != exact_supports[1]:
            errors.append(f"case {case_id}: support bounds do not equal exact box optima")
    terminal = endings[0] if len(endings) == 1 else []
    if terminal != ["FARKAS_END", "256", "1024", "1280", "1280"]:
        errors.append(f"terminal count mismatch: {terminal}")
    return {
        "schema": "ORRAEA-EYES-E0-FARKAS-PYTHON-VERIFY-V01",
        "candidate_path": str(path),
        "candidate_sha256": hashlib.sha256(raw).hexdigest().upper(),
        "seed": "case_id xor 0xF4A52026 with xorshift32",
        "cases": len(seen),
        "valid_certificates_exactly_verified": valid_count,
        "corrupted_certificates_refused": refusal_count,
        "mismatch_count": len(errors),
        "errors": errors,
        "pass": not errors and valid_count == 1024 and refusal_count == 1280,
        "oracle": "independent Python integer reconstruction of box and cube polytopes, Farkas equalities, strict emptiness, exact support, and deterministic case generation",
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
