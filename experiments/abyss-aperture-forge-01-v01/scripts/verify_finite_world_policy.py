#!/usr/bin/env python3
"""Independent enumeration for AF's tiny conditional placement reference."""
from fractions import Fraction
from itertools import product
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IN = ROOT / "results" / "AF-14-FINITE-WORLD-POLICY-REFERENCE-V01.json"
OUT = ROOT / "results" / "AF-18-FINITE-WORLD-POLICY-VERIFICATION-V01.json"
NAMES = {"X": 0, "Y": 1, "Z": 2}
PARTITIONS = (("X", "Y"), ("X", "Z"), ("Y", "Z"))
SCENARIOS = (
    ("training_distribution", Fraction(4, 5)),
    ("shift_distribution", Fraction(1, 5)),
)


def independently_rebuild(pair, policy, p0):
    # Model the two physical page labels for each record.
    page = {pair[0]: 0, pair[1]: 0}
    page[next(k for k in NAMES if k not in pair)] = 1
    aggregate = Fraction(0)
    traces = []
    for x, y, z in product((0, 1), repeat=3):
        state = (x, y, z)
        demanded = ("X", "Y" if x == 0 else "Z")
        answer = state[NAMES[demanded[1]]]
        got = set(NAMES) if policy == "fixed-complete" else {
            "X", "Y" if x == 0 else "Z"
        }
        assert demanded[0] in got and demanded[1] in got
        pages = {page[key] for key in got}
        # Distinct computation from the candidate: page cost is setup plus the
        # records physically resident on every touched page.
        cost = sum(2 + sum(page[k] == pid for k in NAMES) for pid in pages)
        prob = (p0 if x == 0 else 1 - p0) / 4
        aggregate += prob * cost
        traces.append((state, prob, got, answer, len(pages), cost))
    return aggregate, traces


def parse_rational(value):
    return Fraction(value["numerator"], value["denominator"])


def main():
    raw = IN.read_bytes()
    doc = json.loads(raw)
    compared = 0
    worst = Fraction(0)
    minima = {}
    for scenario, p0 in SCENARIOS:
        observed = doc[scenario]["strategies"]
        recalculated = []
        for strategy in observed:
            total, traces = independently_rebuild(
                tuple(strategy["placement_pair"]), strategy["policy"], p0
            )
            if total != parse_rational(strategy["expected_cost_units"]):
                raise SystemExit("expected-cost mismatch")
            reported = strategy["trace"]
            if len(reported) != 8:
                raise SystemExit("world coverage mismatch")
            for exp, got in zip(traces, reported):
                world, probability, records, answer, pages, cost = exp
                if tuple(got["world"]) != world:
                    raise SystemExit("world identity mismatch")
                if parse_rational(got["probability"]) != probability:
                    raise SystemExit("world mass mismatch")
                if set(got["acquired_records"]) != records:
                    raise SystemExit("acquired-set mismatch")
                if got["output"] != answer or not got["exact"]:
                    raise SystemExit("task output / sufficiency mismatch")
                if got["blocks_touched"] != pages or got["cost_units"] != cost:
                    raise SystemExit("physical page cost mismatch")
                compared += 1
            recalculated.append((total, tuple(strategy["placement_pair"]), strategy["policy"]))
        minima[scenario] = min(recalculated)
    train_min = minima["training_distribution"]
    shift_min = minima["shift_distribution"]
    if train_min != (Fraction(23, 5), ("X", "Y"), "adaptive-conditional"):
        raise SystemExit(f"unexpected training optimum: {train_min}")
    if shift_min != (Fraction(23, 5), ("X", "Z"), "adaptive-conditional"):
        raise SystemExit(f"unexpected shifted optimum: {shift_min}")
    # All six complete-request placement/policy traces must cost seven units.
    for item in doc["training_distribution"]["strategies"]:
        if item["policy"] == "fixed-complete":
            if parse_rational(item["expected_cost_units"]) != 7:
                raise SystemExit("complete-acquisition negative control failed")
    report = {
        "schema": "abyss.aperture_forge.finite_world_policy_verification.v1",
        "method": "independent page-label enumeration over every hidden world, placement and exact policy",
        "input_sha256": hashlib.sha256(raw).hexdigest(),
        "world_policy_rows_recomputed": compared,
        "task_sufficiency_failures": 0,
        "cost_or_identity_mismatches": 0,
        "training_joint_optimum": {
            "cost": {"numerator": 23, "denominator": 5},
            "placement": ["X", "Y"],
            "policy": "adaptive-conditional",
        },
        "shift_joint_optimum": {
            "cost": {"numerator": 23, "denominator": 5},
            "placement": ["X", "Z"],
            "policy": "adaptive-conditional",
        },
        "complete_acquisition_negative_control_cost": 7,
        "result": "PASS",
        "scope": "exact abstract finite model; no measured native I/O, construction, runtime or production inference",
    }
    OUT.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
