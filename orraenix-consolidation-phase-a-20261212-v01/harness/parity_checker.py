"""Compare saved gateway result receipts without numeric coercion.

Compared exactly: query_id, status, complete, results (ids, order, score_bits and
every other row field). Recorded but not compared: generation_id, because an
incremental publication and a full rebuild of the same corpus, or two separate
installations, carry different generation identities by design.

Every result row must carry score_bits as exactly 16 lowercase hexadecimal digits
(the IEEE-754 binary64 bit pattern).
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

COMPARED_FIELDS = ("query_id", "status", "complete", "results")
RECORDED_FIELDS = ("generation_id",)
SCORE_BITS = re.compile(r"[0-9a-f]{16}")


def canonical(value: Any) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")


def validate(receipt: Any, side: str) -> list[str]:
    if not isinstance(receipt, dict):
        return [f"{side}: receipt root must be an object"]
    errors = [f"{side}: missing required field: {f}" for f in COMPARED_FIELDS + RECORDED_FIELDS if f not in receipt]
    results = receipt.get("results")
    if "results" in receipt and not isinstance(results, list):
        errors.append(f"{side}: results must be a list")
    elif isinstance(results, list):
        for i, row in enumerate(results):
            bits = row.get("score_bits") if isinstance(row, dict) else None
            if not isinstance(bits, str) or not SCORE_BITS.fullmatch(bits):
                errors.append(f"{side}: result {i} lacks score_bits as 16 lowercase hex digits")
    return errors


def compare(left: Any, right: Any) -> list[str]:
    errors = validate(left, "left") + validate(right, "right")
    if errors:
        return errors
    for field in COMPARED_FIELDS:
        if canonical(left[field]) != canonical(right[field]):
            errors.append(f"field differs: {field}")
    return errors


def run_self_test() -> int:
    base = {
        "generation_id": "synthetic-g1",
        "query_id": "q1",
        "status": "ok",
        "complete": True,
        "results": [
            {"id": "a", "score_bits": "3ff0000000000000"},
            {"id": "b", "score_bits": "3fe0000000000000"},
        ],
    }

    def variant(mutate):
        v = json.loads(json.dumps(base))
        mutate(v)
        return v

    accept = {
        "identical accepted": json.loads(json.dumps(base)),
        "different generation_id accepted (incremental vs full rebuild)": variant(
            lambda v: v.update(generation_id="synthetic-g2-full-rebuild")
        ),
    }
    reject = {
        "one-bit score change rejected": variant(lambda v: v["results"][0].update(score_bits="3ff0000000000001")),
        "one-position order change rejected": variant(lambda v: v["results"].reverse()),
        "missing row rejected": variant(lambda v: v["results"].pop()),
        "non-hex score_bits rejected": variant(lambda v: v["results"][0].update(score_bits="not-a-bit-pattern")),
        "short score_bits rejected": variant(lambda v: v["results"][0].update(score_bits="3ff")),
        "uppercase score_bits rejected": variant(lambda v: v["results"][0].update(score_bits="3FF0000000000000")),
        "missing score_bits on a later row rejected": variant(lambda v: v["results"][1].pop("score_bits")),
        "completeness change rejected": variant(lambda v: v.update(complete=False)),
        "missing generation_id rejected": variant(lambda v: v.pop("generation_id")),
    }
    checks = {name: not compare(base, other) for name, other in accept.items()}
    checks.update({name: bool(compare(base, other)) for name, other in reject.items()})
    for name, passed in checks.items():
        print(f"{'PASS' if passed else 'FAIL'} {name}")
    return 0 if all(checks.values()) else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("left", nargs="?", type=Path)
    parser.add_argument("right", nargs="?", type=Path)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        return run_self_test()
    if args.left is None or args.right is None:
        parser.error("provide two receipt paths or use --self-test")
    try:
        left = json.loads(args.left.read_text(encoding="utf-8"))
        right = json.loads(args.right.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"receipt read failed: {exc}", file=sys.stderr)
        return 2
    errors = compare(left, right)
    if isinstance(left, dict) and isinstance(right, dict):
        print(f"generation_id left={left.get('generation_id')} right={right.get('generation_id')} (recorded, not compared)")
    if errors:
        print("MISMATCH")
        for error in errors:
            print(f"- {error}")
        return 1
    print("PARITY")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
