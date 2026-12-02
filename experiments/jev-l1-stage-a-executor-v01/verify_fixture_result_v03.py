"""Verify the reported v04 checks and replay arithmetic available in its output."""

import argparse
import json
import math
import sys
from pathlib import Path

# The verifier deployment binds these two sibling modules by hash.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from verify_fixture_result import logits, require
from verify_fixture_result_v02 import refuse_nonfinite, unique_object, verify_complete


def cross_check_residuals(evidence):
    for row in evidence["residuals"]:
        if row["rtol"] == 0:
            require(row["max_abs"] <= row["atol"], f"absolute tolerance: {row['check']}")
            require(
                math.isclose(
                    row["max_abs"] - row["atol"], row["max_excess"],
                    abs_tol=1e-12, rel_tol=1e-7,
                ),
                f"absolute residual inconsistency: {row['check']}",
            )

    # Replaying float32 midpoint arithmetic in Python double can differ by
    # rounding. These tolerances compare the report, not the fixture's gate.
    reported = {row["check"]: row["max_abs"] for row in evidence["residuals"]}
    for index, view in enumerate(evidence["views"]):
        for arm, other in (("1x", "half"), ("half", "1x")):
            intact = logits(view, f"intact_{arm}")
            for source in ("functional", "original"):
                expected = logits(view, f"{source}_{arm}")
                maximum = max(abs(a - b) for a, b in zip(intact, expected))
                require(
                    math.isclose(
                        reported[f"view{index} {source} parity {arm}"], maximum,
                        abs_tol=1e-7, rel_tol=1e-6,
                    ),
                    f"reported {source} parity residual: {index} {arm}",
                )
            donor = logits(view, f"full_{arm}_from_{other}")
            midpoint = logits(view, f"mid_{arm}")
            maximum = max(abs(a - (b + c) / 2) for a, b, c in zip(midpoint, intact, donor))
            require(
                math.isclose(
                    reported[f"view{index} {arm.upper()} affine midpoint"], maximum,
                    abs_tol=1e-7, rel_tol=1e-6,
                ),
                f"reported midpoint residual: {index} {arm}",
            )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture_result", type=Path)
    args = parser.parse_args()
    result = json.loads(
        args.fixture_result.read_bytes(),
        object_pairs_hook=unique_object,
        parse_constant=refuse_nonfinite,
    )
    residual = verify_complete(result)
    cross_check_residuals(result["evidence"])
    print(json.dumps({
        "vectors": result["head_vectors"],
        "reported_checks_validated": len(result["checks"]),
        "reported_residuals_validated": len(result["evidence"]["residuals"]),
        "recomputed_contrast_residual": residual,
    }))


if __name__ == "__main__":
    main()
