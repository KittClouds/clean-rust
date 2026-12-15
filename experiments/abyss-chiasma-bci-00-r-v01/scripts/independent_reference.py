from __future__ import annotations

import hashlib
import json
import sys
from fractions import Fraction
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "data" / "frozen-fixtures-v01.tsv"
FIXTURE_MANIFEST = ROOT / "data" / "FIXTURE-MANIFEST-V01.json"
CANDIDATE = ROOT / "results" / "CANDIDATE-TRANSITION-BOUNDS-V01.jsonl"
OUT = ROOT / "results" / "INDEPENDENT-REFERENCE-RECEIPT-V01.json"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def parse_f32_bits(text: str) -> list[int]:
    if text in ("", "-"):
        return []
    return [int(part, 16) for part in text.split(",")]


def binary_fraction(bits: int, width: int) -> Fraction:
    if width == 32:
        fraction_bits, exponent_bits, bias = 23, 8, 127
    elif width == 64:
        fraction_bits, exponent_bits, bias = 52, 11, 1023
    else:
        raise ValueError("unsupported IEEE binary width")
    sign = -1 if bits >> (fraction_bits + exponent_bits) else 1
    exponent_mask = (1 << exponent_bits) - 1
    exponent = (bits >> fraction_bits) & exponent_mask
    fraction = bits & ((1 << fraction_bits) - 1)
    if exponent == exponent_mask:
        raise ValueError("nonfinite IEEE value in finite control")
    if exponent == 0:
        significand = fraction
        power = 1 - bias - fraction_bits
    else:
        significand = (1 << fraction_bits) | fraction
        power = exponent - bias - fraction_bits
    value = Fraction(sign * significand)
    return value * (1 << power) if power >= 0 else value / (1 << -power)


def load_fixtures() -> dict[str, dict[str, object]]:
    out: dict[str, dict[str, object]] = {}
    for line in FIXTURES.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != 9:
            raise ValueError(f"fixture row has {len(fields)} fields")
        name, source, generation_from, generation_to, row_id, old, new, query, requested = fields
        out[name] = {
            "source_id": source,
            "from_generation": int(generation_from),
            "to_generation": int(generation_to),
            "row_id": int(row_id),
            "old_bits": parse_f32_bits(old),
            "new_bits": parse_f32_bits(new),
            "query_bits": parse_f32_bits(query),
            "requested_bits": parse_f32_bits(requested),
        }
    return out


def main() -> int:
    frozen_manifest = json.loads(FIXTURE_MANIFEST.read_text(encoding="utf-8"))
    if frozen_manifest["file"] != FIXTURES.name:
        raise ValueError("fixture manifest names a different fixture file")
    if frozen_manifest["bytes"] != FIXTURES.stat().st_size or frozen_manifest["sha256"] != sha256(FIXTURES):
        raise ValueError("frozen fixture file does not match its manifest")
    fixtures = load_fixtures()
    candidate_lines = CANDIDATE.read_bytes().splitlines()
    candidate_records = [json.loads(line) for line in candidate_lines]
    mismatches: list[dict[str, object]] = []
    requested_underbounds = 0
    zero_realized_changes = 0
    max_dimension = 0

    for candidate in candidate_records:
        name = candidate["case"]
        fixture = fixtures.get(name)
        if fixture is None:
            mismatches.append({"case": name, "error": "candidate has no frozen fixture"})
            continue
        for key, expected in fixture.items():
            actual = candidate.get(key)
            if key.endswith("_bits") and isinstance(expected, list):
                actual = parse_f32_bits(actual) if isinstance(actual, str) else actual
            if actual != expected:
                mismatches.append({"case": name, "error": f"identity/input mismatch: {key}"})

        old = [binary_fraction(value, 32) for value in fixture["old_bits"]]
        new = [binary_fraction(value, 32) for value in fixture["new_bits"]]
        query = [binary_fraction(value, 32) for value in fixture["query_bits"]]
        exact_l1 = sum((abs(b - a) for a, b in zip(old, new)), Fraction(0))
        exact_dot_change = abs(sum((q * (b - a) for q, a, b in zip(query, old, new)), Fraction(0)))
        q_inf = max((abs(value) for value in query), default=Fraction(0))
        exact_score_bound = q_inf * exact_l1
        candidate_l1 = binary_fraction(int(candidate["realized_l1_upper_bits"], 16), 64)
        candidate_score = binary_fraction(int(candidate["score_delta_upper_bits"], 16), 64)
        if candidate_l1 < exact_l1:
            mismatches.append({"case": name, "error": "realized L1 certificate underbounds exact dyadic value"})
        if candidate_score < exact_score_bound or candidate_score < exact_dot_change:
            mismatches.append({"case": name, "error": "score certificate underbounds exact dyadic value"})
        if exact_l1 == 0:
            zero_realized_changes += 1
        requested = fixture["requested_bits"]
        if requested:
            requested_l1 = sum((abs(binary_fraction(value, 32)) for value in requested), Fraction(0))
            if exact_l1 > requested_l1:
                requested_underbounds += 1
        max_dimension = max(max_dimension, len(old))

    if len(candidate_records) != len(fixtures):
        mismatches.append({
            "error": "candidate record count differs from frozen fixture count",
            "candidate_records": len(candidate_records),
            "frozen_fixtures": len(fixtures),
        })
    names = [record["case"] for record in candidate_records]
    if len(names) != len(set(names)) or set(names) != set(fixtures):
        mismatches.append({"error": "candidate fixture identities are duplicate or incomplete"})

    receipt = {
        "schema": "CHIASMA-BCI00R-INDEPENDENT-REFERENCE-RECEIPT-V01",
        "reference": "Python Fraction exact dyadic arithmetic over parsed IEEE-754 bit patterns; no Rust candidate calls",
        "reference_script_sha256": sha256(Path(__file__).resolve()),
        "fixture_sha256": sha256(FIXTURES),
        "fixture_manifest_sha256": sha256(FIXTURE_MANIFEST),
        "candidate_output_sha256": sha256(CANDIDATE),
        "frozen_fixture_count": len(fixtures),
        "candidate_record_count": len(candidate_records),
        "maximum_dimension": max_dimension,
        "exact_l1_enclosures_checked": len(candidate_records),
        "exact_score_enclosures_checked": len(candidate_records),
        "requested_delta_underbounds_observed": requested_underbounds,
        "zero_realized_change_cases": zero_realized_changes,
        "mismatch_count": len(mismatches),
        "mismatches": mismatches[:20],
        "result": "PASS" if not mismatches else "FAIL",
        "scope": "Synthetic successor control only; does not verify Living Eye V02 or historical execution.",
    }
    OUT.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))
    return 0 if not mismatches else 1


if __name__ == "__main__":
    raise SystemExit(main())
