"""Validate v04 fixture coverage and replay the independently checkable arithmetic."""

import argparse
import json
import math
from pathlib import Path

from verify_fixture_result import require, verify


CHECKS = frozenset({
    "pca_and_reconstruction",
    "alignment_and_drift",
    "matrix_and_reference",
    "permutation_and_negative_joins",
    "affine_and_contrast",
    "mask_and_nonfinite_negatives",
    "intervals_and_gate",
})

PARITY_CHECKS = (
    "functional parity 1x",
    "functional parity half",
    "original parity 1x",
    "original parity half",
    "zero mask",
    "native replacement",
    "full mask",
)


def expected_residuals():
    tolerances = {
        "PCA basis/sign": (1e-8, 0),
        "PCA orthonormal": (1e-8, 0),
        "PCA reconstruction": (1e-8, 0),
        "candidate permutation 1x": (1e-5, 1e-5),
        "candidate permutation half": (1e-5, 1e-5),
    }
    for view in range(2):
        for check in PARITY_CHECKS:
            tolerances[f"view{view} {check}"] = (1e-5, 1e-5)
        for arm in ("HALF", "1X"):
            tolerances[f"view{view} {arm} affine midpoint"] = (1e-5, 0)
    return tolerances


def verify_reported_coverage(result):
    require(set(result["checks"]) == CHECKS, "fixture check inventory")
    require(all(result["checks"][name] == "PASS" for name in CHECKS), "fixture check failed")
    require("error" not in result, "unexpected error in PASS result")
    evidence = result["evidence"]
    tolerances = expected_residuals()
    for row in evidence["residuals"]:
        check = row["check"]
        require(check in tolerances, f"unexpected or repeated residual: {check}")
        require((row["atol"], row["rtol"]) == tolerances.pop(check), f"tolerances: {check}")
        maximum, excess = row["max_abs"], row["max_excess"]
        require(
            type(maximum) in (float, int) and math.isfinite(maximum) and maximum >= 0
            and type(excess) in (float, int) and math.isfinite(excess) and excess <= 0,
            f"residual: {check}",
        )
    require(not tolerances, "missing residuals")


def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        require(key not in obj, f"duplicate JSON key: {key}")
        obj[key] = value
    return obj


def refuse_nonfinite(token):
    raise ValueError(f"nonfinite JSON token: {token}")


def verify_complete(result):
    verify_reported_coverage(result)
    return verify(result)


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
    print(json.dumps({
        "vectors": result["head_vectors"],
        "reported_checks_validated": len(CHECKS),
        "reported_residuals_validated": len(result["evidence"]["residuals"]),
        "recomputed_contrast_residual": residual,
    }))


if __name__ == "__main__":
    main()
