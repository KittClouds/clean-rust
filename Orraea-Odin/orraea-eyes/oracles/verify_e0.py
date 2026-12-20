#!/usr/bin/env python3
"""Independent Fraction oracle for E0's frozen F01-R arithmetic rows."""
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
        raise ValueError("nonfinite fixture value")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    return Fraction(sign * mantissa * (1 << max(power, 0)), 1 << max(-power, 0))


def round_even(value: Fraction) -> int:
    quotient, remainder = divmod(value.numerator, value.denominator)
    twice = remainder * 2
    return quotient + int(twice > value.denominator or (twice == value.denominator and quotient & 1))


def floor_log2(value: Fraction) -> int:
    exponent = value.numerator.bit_length() - value.denominator.bit_length()
    if exponent >= 0:
        if value.numerator < value.denominator << exponent:
            exponent -= 1
    elif value.numerator << -exponent < value.denominator:
        exponent -= 1
    return exponent


def rn32(value: Fraction) -> int:
    if value == 0:
        return 0
    sign = 0x80000000 if value < 0 else 0
    magnitude = abs(value)
    if magnitude < Fraction(1, 1 << 126):
        significand = round_even(magnitude * (1 << 149))
        return sign | (0x00800000 if significand >= (1 << 23) else significand)
    exponent = floor_log2(magnitude)
    shift = exponent - 23
    scaled = magnitude / (1 << shift) if shift >= 0 else magnitude * (1 << -shift)
    significand = round_even(scaled)
    if significand >= (1 << 24):
        significand >>= 1
        exponent += 1
    encoded_exponent = exponent + 127
    if encoded_exponent >= 255:
        return sign | 0x7F800000
    return sign | (encoded_exponent << 23) | (significand - (1 << 23))


def exact_dot(query: list[int], vector: list[int]) -> Fraction:
    if len(query) != len(vector):
        raise ValueError("dot dimension mismatch")
    return sum((f32_fraction(a) * f32_fraction(b) for a, b in zip(query, vector)), Fraction())


def fixed640(value: Fraction) -> str:
    scaled = value * (1 << 298)
    if scaled.denominator != 1:
        raise AssertionError("dot escaped the exact 2^-298 grid")
    integer = scaled.numerator
    if not -(1 << 639) <= integer < (1 << 639):
        raise AssertionError("dot exceeds signed 640-bit range")
    return f"{integer % (1 << 640):0160x}"


def parse_bits(text: str) -> list[int]:
    return [] if not text else [int(part, 16) for part in text.split(",")]


def parse_edits(text: str, vector: list[int]) -> list[tuple[int, int]]:
    edits = [] if not text else [(int(i), int(v, 16)) for i, v in (part.split(":") for part in text.split(","))]
    previous = -1
    for index, value in edits:
        if index <= previous or index < 0 or index >= len(vector) or vector[index] == value:
            raise ValueError("invalid or noncanonical sparse edit list")
        previous = index
    return edits


def verify_population(
    population: str, fixture: Path, candidate: Path, expected_sha256: str, expected_bytes: int
) -> dict[str, object]:
    fixture_bytes = fixture.read_bytes()
    source_rows = [line for line in fixture_bytes.decode("utf-8").splitlines() if line]
    candidate_bytes = candidate.read_bytes()
    candidate_rows = [line for line in candidate_bytes.decode("utf-8").splitlines() if line]
    errors: list[str] = []
    fixture_sha256 = hashlib.sha256(fixture_bytes).hexdigest().upper()
    if len(fixture_bytes) != expected_bytes or fixture_sha256.lower() != expected_sha256.lower():
        errors.append("frozen fixture byte count or manifest SHA-256 mismatch")
    if len(source_rows) != 48 or len(candidate_rows) != 48:
        errors.append(f"row count source={len(source_rows)} candidate={len(candidate_rows)} expected=48")
    seen: set[int] = set()
    for line_no, (source, result) in enumerate(zip(source_rows, candidate_rows), 1):
        fields = source.split("|")
        if len(fields) != 7:
            errors.append(f"source line {line_no}: malformed field count")
            continue
        source_population, case_text, dim_text, query_text, vector_text, query_edits_text, vector_edits_text = fields
        case_id, dimension = int(case_text), int(dim_text)
        query, vector = parse_bits(query_text), parse_bits(vector_text)
        if source_population != population or len(query) != dimension or len(vector) != dimension:
            errors.append(f"source line {line_no}: identity or dimension mismatch")
            continue
        if case_id in seen:
            errors.append(f"source line {line_no}: duplicate case id {case_id}")
        seen.add(case_id)
        query_edits = parse_edits(query_edits_text, query)
        vector_edits = parse_edits(vector_edits_text, vector)
        query_after, vector_after = query.copy(), vector.copy()
        for index, value in query_edits:
            query_after[index] = value
        for index, value in vector_edits:
            vector_after[index] = value
        before, after = exact_dot(query, vector), exact_dot(query_after, vector_after)
        expected = [
            "E0_ROW", population, str(case_id), str(dimension),
            fixed640(before), f"{rn32(before):08x}", fixed640(after), f"{rn32(after):08x}",
        ]
        actual = result.split("\t")
        if actual != expected:
            errors.append(f"line {line_no} case {case_id}: candidate mismatch")
    return {
        "population": population,
        "fixture_path": str(fixture),
        "fixture_sha256": fixture_sha256,
        "candidate_path": str(candidate),
        "candidate_sha256": hashlib.sha256(candidate_bytes).hexdigest().upper(),
        "rows_checked": min(len(source_rows), len(candidate_rows)),
        "unique_case_ids": len(seen),
        "mismatch_count": len(errors),
        "errors": errors,
        "pass": not errors and len(source_rows) == len(candidate_rows) == 48,
        "oracle": "Python Fraction exact dyadic products, independent signed 640-bit encoding, and exact RN32 ties-to-even",
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=Path, required=True)
    parser.add_argument("--candidate-dir", type=Path, required=True)
    parser.add_argument("--candidate-version", default="v3")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    root = args.repo / "experiments/abyss-chiasma-folded-eye-f01-r-v01"
    data = root / "data"
    manifest_path = root / "POPULATION-MANIFEST-V01.json"
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    population_specs = {item["population"]: item for item in manifest["populations"]}
    results = [
        verify_population(
            pop,
            data / f"{pop}.tsv",
            args.candidate_dir / f"f01-{pop}-{args.candidate_version}.tsv",
            population_specs[pop]["native_fixture_sha256"],
            population_specs[pop]["native_fixture_bytes"],
        )
        for pop in ("DEV", "SELECT", "STRESS")
    ]
    report = {
        "schema": "ORRAEA-EYES-E0-F01-R-PYTHON-VERIFY-V01",
        "fixture_manifest": str(manifest_path),
        "fixture_manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest().upper(),
        "frozen_before_candidate_evaluation": manifest.get("frozen_before_candidate_evaluation") is True,
        "runtime_expected_answers_absent": manifest.get("runtime_expected_answers_present") is False,
        "population_results": results,
        "rows_checked": sum(int(result["rows_checked"]) for result in results),
        "mismatch_count": sum(int(result["mismatch_count"]) for result in results),
        "pass": all(bool(result["pass"]) for result in results)
        and manifest.get("frozen_before_candidate_evaluation") is True
        and manifest.get("runtime_expected_answers_present") is False,
    }
    encoded = json.dumps(report, indent=2, sort_keys=True) + "\n"
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(encoded, encoding="utf-8", newline="\n")
    print(json.dumps(report, separators=(",", ":")))
    return 0 if report["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
