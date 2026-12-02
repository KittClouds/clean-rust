"""Verify the v04 result without importing the fixture runner or its runtime."""

import argparse
import json
import math
from pathlib import Path


BUCKETS = {
    "matrix": 28,
    "independent-parity": 4,
    "original-head-parity": 4,
    "candidate-permutation": 2,
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def logits(view, name):
    value = view[name]
    require(isinstance(value, list) and len(value) == 1, f"{name} batch shape")
    row = value[0]
    require(isinstance(row, list) and len(row) == 4, f"{name} candidate shape")
    require(all(type(x) in (int, float) and math.isfinite(x) for x in row), f"{name} finite logits")
    return row


def verify_view(view):
    require(view["donor_keys"] == view["recipient_keys"], "donor order differs")
    require(
        [k["candidate"] for k in view["recipient_keys"]] == [f"candidate-{i}" for i in range(4)],
        "unexpected candidate IDs or order",
    )
    for key in view["recipient_keys"]:
        require(
            (key["history"], key["neighborhood"], key["view"])
            == ("synthetic-h0", "synthetic-n0", view["view"]),
            "unexpected fixture context",
        )
    for arm, full, mid in (
        ("1x", "full_1x_from_half", "mid_1x"),
        ("half", "full_half_from_1x", "mid_half"),
    ):
        intact = logits(view, f"intact_{arm}")
        for reference in ("functional", "original"):
            expected = logits(view, f"{reference}_{arm}")
            require(
                all(abs(a - b) <= 1e-5 + 1e-5 * abs(b) for a, b in zip(intact, expected)),
                f"{view['view']} {arm} {reference} parity",
            )
        require(
            all(
                abs(a - (b + c) / 2) <= 1e-5
                for a, b, c in zip(logits(view, mid), intact, logits(view, full))
            ),
            f"{view['view']} {arm} midpoint parity",
        )


def verify(result):
    require(result["schema"] == "jev-l1-stage-a-fixtures-v04", "wrong schema")
    require(result["status"] == "PASS" and result["seed"] == 20261112, "wrong fixture identity or result")
    require(result["head_vectors"] == 38 and result["vectors_by_fixture"] == BUCKETS, "vector counts")
    evidence = result["evidence"]
    anchor, fact = evidence["views"]
    require((anchor["view"], fact["view"]) == ("anchor", "fact"), "fixture views")
    for view in (anchor, fact):
        verify_view(view)

    def separation(name):
        base, changed = logits(anchor, name), logits(fact, name)
        return (changed[1] - changed[0]) - (base[1] - base[0])

    d = separation("intact_half") - separation("intact_1x")
    w = separation("mid_half") - separation("mid_1x")
    a = separation("full_half_from_1x") - separation("intact_half")
    b = separation("full_1x_from_half") - separation("intact_1x")
    residual = abs(d - w - (b - a) / 2)
    require(residual <= 4e-5, "contrast parity")
    for name, value in (("D", d), ("W", w), ("A_full", a), ("B_full", b),
                        ("absolute_identity_residual", residual)):
        require(math.isclose(evidence["contrast"][name], value, abs_tol=1e-6, rel_tol=0), name)
    negative = evidence["join_negative"]
    order = [f"candidate-{i}" for i in range(4)]
    require(
        negative["permutation"] == [0, 2, 1, 3]
        and negative["recipient_candidates"] == order
        and negative["donor_candidates"] == [order[i] for i in (0, 2, 1, 3)]
        and negative["observed_rejection"] is True,
        "swapped donor negative fixture",
    )
    intervals = evidence["interval_and_gate"]
    n = 128
    coverage = 1 - 2 * sum(math.comb(n, i) for i in range(50)) / 2**n
    narrower = 1 - 2 * sum(math.comb(n, i) for i in range(51)) / 2**n
    require(
        intervals["reference_index"] == 49
        and intervals["ordered_interval"] == [49, 78, 49]
        and intervals["tied_interval"] == [3.0, 3.0, 49]
        and intervals["positive_gate"] is True
        and intervals["wrong_direction_gate"] is False
        and math.isclose(intervals["actual_coverage"], coverage, rel_tol=0, abs_tol=1e-12)
        and math.isclose(intervals["narrower_coverage"], narrower, rel_tol=0, abs_tol=1e-12)
        and narrower < 0.9875 <= coverage,
        "interval and decision fixtures",
    )
    return residual


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixture_result", type=Path)
    args = parser.parse_args()
    result = json.loads(args.fixture_result.read_bytes())
    print(json.dumps({"vectors": 38, "recomputed_contrast_residual": verify(result)}))
