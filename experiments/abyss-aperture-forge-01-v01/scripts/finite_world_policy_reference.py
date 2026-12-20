#!/usr/bin/env python3
"""Tiny exact placement/policy oracle; abstract costs, not host-I/O evidence."""
from fractions import Fraction
from itertools import product
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "results" / "AF-14-FINITE-WORLD-POLICY-REFERENCE-V01.json"
RECORDS = ("X", "Y", "Z")
PLACEMENTS = (("X", "Y"), ("X", "Z"), ("Y", "Z"))
SETUP_COST = 2
RECORD_COST = 1


def blocks_for(pair):
    return (frozenset(pair), frozenset(set(RECORDS) - set(pair)))


def cost_for_blocks(blocks, acquired):
    return sum(SETUP_COST + RECORD_COST * len(block)
               for block in blocks if block & acquired)


def execute(pair, policy, world, p_zero):
    x, y, z = world
    blocks = blocks_for(pair)
    if policy == "fixed-complete":
        acquired = set(RECORDS)
        answer = y if x == 0 else z
    elif policy == "adaptive-conditional":
        acquired = {"X"}
        if x == 0:
            acquired.add("Y")
            answer = y
        else:
            acquired.add("Z")
            answer = z
    else:
        raise ValueError(policy)
    probability = (p_zero if x == 0 else 1 - p_zero) / 4
    required = {"X", "Y" if x == 0 else "Z"}
    return {
        "world": [x, y, z],
        "probability": rational(probability),
        "acquired_records": sorted(acquired),
        "required_records": sorted(required),
        "output": answer,
        "exact": required <= acquired,
        "blocks_touched": sum(bool(block & acquired) for block in blocks),
        "cost_units": cost_for_blocks(blocks, acquired),
    }


def expected(rows):
    return sum(Fraction(r["probability"]["numerator"],
                        r["probability"]["denominator"]) * r["cost_units"]
               for r in rows)


def rational(value):
    return {"numerator": value.numerator, "denominator": value.denominator}


def evaluate(p_zero):
    worlds = list(product((0, 1), repeat=3))
    rows = []
    for pair in PLACEMENTS:
        for policy in ("fixed-complete", "adaptive-conditional"):
            trace = [execute(pair, policy, w, p_zero) for w in worlds]
            assert all(item["exact"] for item in trace)
            rows.append({
                "placement_pair": list(pair),
                "policy": policy,
                "trace": trace,
                "expected_cost_units": rational(expected(trace)),
                "expected_blocks_touched": rational(sum(
                    Fraction(r["probability"]["numerator"],
                             r["probability"]["denominator"]) * r["blocks_touched"]
                    for r in trace
                )),
            })
    return rows


def best(rows):
    return min(rows, key=lambda r: (
        Fraction(**r["expected_cost_units"]), r["placement_pair"], r["policy"]
    ))


def main():
    train_p = Fraction(4, 5)
    shift_p = Fraction(1, 5)
    train_rows = evaluate(train_p)
    shift_rows = evaluate(shift_p)
    direct_rows = [r for r in train_rows if r["policy"] == "fixed-complete"]
    # A pairwise co-access placement trained on a full sufficient request sees
    # all pairs equally. The declared tie-break selects XY.
    independent_pair = min(PLACEMENTS)
    heldout_adaptive = next(
        r for r in shift_rows
        if r["placement_pair"] == list(independent_pair)
        and r["policy"] == "adaptive-conditional"
    )
    joint_train = best(train_rows)
    joint_shift = best(shift_rows)
    payload = {
        "campaign": "abyss-aperture-forge-01-v01",
        "artifact": "AF-14-FINITE-WORLD-POLICY-REFERENCE-V01",
        "model": {
            "worlds": ["(x,y,z) in {0,1}^3"],
            "task": "return y when x=0, otherwise return z",
            "lawful_observation_policy": "acquire X, observe x, then acquire only the required Y or Z",
            "placement": "one capacity-2 block and one singleton; no replication",
            "probability": "P(x=0)=p; y,z conditionally uniform and independent",
            "abstract_cost": "each touched block costs setup 2 + one unit per resident record",
            "host_measurement": False,
            "construction_cost": "excluded; exact finite reference only",
        },
        "training_distribution": {"p_x_zero": rational(train_p), "strategies": train_rows},
        "shift_distribution": {"p_x_zero": rational(shift_p), "strategies": shift_rows},
        "independent_baseline": {
            "method": "pairwise co-access on a fixed complete request",
            "all_pair_weights_equal": True,
            "declared_lexicographic_tie_break": list(independent_pair),
            "shifted_adaptive_cost": heldout_adaptive["expected_cost_units"],
        },
        "joint_optima": {
            "training": {k: joint_train[k] for k in ("placement_pair", "policy", "expected_cost_units")},
            "shift": {k: joint_shift[k] for k in ("placement_pair", "policy", "expected_cost_units")},
        },
        "interpretation": (
            "On the training distribution XY is jointly optimal and adaptive acquisition "
            "costs less than complete acquisition. After the branch probability reverses, "
            "the trained XY layout is worse than the jointly reselected XZ layout. This is "
            "an exact finite-model coupling and shift control, not native I/O evidence."
        ),
    }
    encoded = (json.dumps(payload, indent=2, sort_keys=True) + "\n").encode("utf-8")
    OUT.write_bytes(encoded)
    print(json.dumps({
        "path": str(OUT),
        "sha256": hashlib.sha256(encoded).hexdigest(),
        "training_joint": payload["joint_optima"]["training"],
        "shift_joint": payload["joint_optima"]["shift"],
        "trained_layout_shift_cost": heldout_adaptive["expected_cost_units"],
        "direct_complete_training_cost": direct_rows[0]["expected_cost_units"],
    }, indent=2))


if __name__ == "__main__":
    main()
