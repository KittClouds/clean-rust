#!/usr/bin/env python3
"""Independent exact verifier for the A002 cross-process checkpoint round trip."""
from __future__ import annotations

import argparse
import hashlib
import json
from fractions import Fraction
from pathlib import Path


def f32(bits: int) -> Fraction:
    sign = -1 if bits >> 31 else 1
    exponent = (bits >> 23) & 0xFF
    fraction = bits & 0x7FFFFF
    if exponent == 0xFF:
        raise ValueError("nonfinite checkpoint value")
    mantissa = fraction if exponent == 0 else (1 << 23) | fraction
    power = -149 if exponent == 0 else exponent - 150
    return Fraction(sign * mantissa * (1 << power), 1) if power >= 0 else Fraction(sign * mantissa, 1 << -power)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--checkpoint", required=True, type=Path)
    ap.add_argument("--fixture", required=True, type=Path)
    ap.add_argument("--writer-log", required=True, type=Path)
    ap.add_argument("--reader-log", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    fields = args.checkpoint.read_text(encoding="utf-8").rstrip("\n").split("|")
    if len(fields) != 7 or fields[0] != "CHIA3":
        raise SystemExit("checkpoint format mismatch")
    _, generation, branch, dim, q_text, x_text, score_text = fields
    q = [] if not q_text else [int(v, 16) for v in q_text.split(",")]
    x = [] if not x_text else [int(v, 16) for v in x_text.split(",")]
    if len(q) != int(dim) or len(x) != int(dim):
        raise SystemExit("checkpoint shape mismatch")

    fixture_row = args.fixture.read_text(encoding="utf-8").splitlines()[0].split("|")
    expected_q = [] if not fixture_row[3] else [int(v, 16) for v in fixture_row[3].split(",")]
    expected_x = [] if not fixture_row[4] else [int(v, 16) for v in fixture_row[4].split(",")]
    exact = sum((f32(a) * f32(b) for a, b in zip(q, x)), Fraction())
    units = exact * (1 << 298)
    if units.denominator != 1:
        raise SystemExit("checkpoint score is not an exact 2^-298 unit integer")
    expected_score = int(units) % (1 << 640)
    writer = args.writer_log.read_text(encoding="utf-8")
    reader = args.reader_log.read_text(encoding="utf-8")
    if "A002_CHECKPOINT " not in writer or "A002_CHECKPOINT_VERIFY " not in reader:
        raise SystemExit("missing separate writer/reader process receipts")
    writer_obj = json.loads(next(line.split("A002_CHECKPOINT ", 1)[1] for line in writer.splitlines() if "A002_CHECKPOINT " in line))
    reader_obj = json.loads(next(line.split("A002_CHECKPOINT_VERIFY ", 1)[1] for line in reader.splitlines() if "A002_CHECKPOINT_VERIFY " in line))
    checks = {
        "generation": int(generation) == 4 == int(reader_obj["generation"]),
        "branch": int(branch) == 9 == int(reader_obj["branch"]),
        "dimension": len(q) == len(expected_q) == int(reader_obj["dimension"]),
        "source_identity": q == expected_q and x == expected_x,
        "score_640": int(score_text, 16) == expected_score,
        "reader_matches_checkpoint": reader_obj["score"] == score_text,
        "writer_length": int(writer_obj["bytes"]) == args.checkpoint.stat().st_size,
    }
    result = {
        "schema": "CHIASMA-A003-A002-INDEPENDENT-CHECKPOINT-V01",
        "checkpoint_sha256": hashlib.sha256(args.checkpoint.read_bytes()).hexdigest(),
        "checkpoint_bytes": args.checkpoint.stat().st_size,
        "checks": checks,
        "pass": all(checks.values()),
        "oracle": "independent Fraction arithmetic and exact 2^298-scaled 640-bit score reconstruction",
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
