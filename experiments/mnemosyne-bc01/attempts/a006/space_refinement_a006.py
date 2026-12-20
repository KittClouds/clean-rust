"""Exact finite-state continuation-coordinate refinement for MNEM BC-01."""
from __future__ import annotations

import hashlib
import json
from collections import defaultdict
from fractions import Fraction as F

from w7_space import (
    FULL_STATES,
    PROFILES,
    full_fixed_point,
    quotient_fixed_point,
    quotient_key,
    quotient_lumpability,
    quotient_states,
    unique_partitions,
)


def posterior_signature(alpha: int, beta: int):
    concentration = alpha + beta
    mean = F(alpha, concentration)
    after_success = F(alpha + 1, concentration + 1)
    after_failure = F(alpha, concentration + 1)
    return mean, after_success, after_failure


def posterior_coordinate_audit():
    groups = defaultdict(list)
    p_signatures = defaultdict(list)
    collision_pairs = 0
    posterior_count = 0
    for concentration in range(2, 65):
        for alpha in range(1, concentration):
            beta = concentration - alpha
            sig = posterior_signature(alpha, beta)
            posterior_count += 1
            groups[sig[0]].append((alpha, beta))
            p_signatures[sig].append((alpha, beta))
    for members in groups.values():
        collision_pairs += len(members) * (len(members) - 1) // 2
    assert all(len(members) == 1 for members in p_signatures.values())

    low = posterior_signature(1, 1)
    high = posterior_signature(2, 2)
    two_success_low = low[0] * low[1]
    two_success_high = high[0] * high[1]
    threshold = F(31, 100)
    assert low[0] == high[0] == F(1, 2)
    assert two_success_low == F(1, 3)
    assert two_success_high == F(3, 10)
    assert two_success_low >= threshold > two_success_high
    return {
        "posterior_states_checked": posterior_count,
        "distinct_mean_coordinates": len(groups),
        "mean_collision_pairs": collision_pairs,
        "distinct_M_P_triplets": len(p_signatures),
        "M_P_triplet_collisions": 0,
        "same_mean_counterexample": {
            "posterior_alpha_beta_A": [1, 1],
            "posterior_alpha_beta_B": [2, 2],
            "M_both": "1/2",
            "P_A_current_after_success_after_failure": [str(v) for v in low],
            "P_B_current_after_success_after_failure": [str(v) for v in high],
            "two_success_probability_A": str(two_success_low),
            "two_success_probability_B": str(two_success_high),
            "decision_threshold": str(threshold),
            "threshold_decision_A": two_success_low >= threshold,
            "threshold_decision_B": two_success_high >= threshold,
        },
        "finite_domain": "Beta posterior alpha,beta in positive integers with alpha+beta <= 64; exact Fraction arithmetic.",
        "interpretation": "M alone is not continuation-sufficient. In this conjugate toy, the exact current/after-success/after-failure P triplet uniquely identifies alpha,beta; this is not a claim for arbitrary non-conjugate or coupled models.",
    }


def partition_refinement_audit():
    terminal, full_values, _ = full_fixed_point(horizon=4)
    rows = []
    valid_count = 0
    for groups in unique_partitions(range(4)):
        lumpable, witness = quotient_lumpability(groups)
        row = {
            "groups": groups,
            "quotient_state_count": len(quotient_states(groups)),
            "exact_transition_lumpability": lumpable,
        }
        if lumpable:
            valid_count += 1
            q_terminal, q_values, _ = quotient_fixed_point(groups, horizon=4)
            value_parity = all(
                full_values[state] == q_values[quotient_key(state, groups)]
                for state in FULL_STATES
            )
            membership_parity = all(
                (state in terminal) == (quotient_key(state, groups) in q_terminal)
                for state in FULL_STATES
            )
            row.update({
                "fixed_point_value_parity": value_parity,
                "fixed_point_membership_parity": membership_parity,
            })
            assert value_parity and membership_parity
        else:
            row["first_lumpability_witness"] = witness
        rows.append(row)

    coarsest = min(
        (row for row in rows if row["exact_transition_lumpability"]),
        key=lambda row: (len(row["groups"]), row["quotient_state_count"]),
    )
    assert len(rows) == 15 and valid_count == 2
    assert coarsest["groups"] == [[0], [1, 3], [2]]
    return {
        "all_set_partitions": len(rows),
        "exact_lumpable_partitions": valid_count,
        "coarsest_exact_partition": coarsest,
        "partitions": rows,
        "hazard_only_global_count_partition": {
            "groups": [[0, 1, 2, 3]],
            "lumpable": next(
                row["exact_transition_lumpability"]
                for row in rows
                if row["groups"] == [[0, 1, 2, 3]]
            ),
            "conclusion": "A count-only summary that forgets continuation class is not a valid quotient.",
        },
        "scope": "Exact partition and Bellman-value audit on the four-component W7 finite model only.",
    }


def main():
    receipt = {
        "experiment": "MNEM-BC01-A005-CONTINUATION-COORDINATE-REFINEMENT",
        "posterior_coordinate_audit": posterior_coordinate_audit(),
        "heterogeneous_state_quotient_audit": partition_refinement_audit(),
        "candidate_space": {
            "coordinates": [
                "world phase",
                "hazard occupancy histogram within exact continuation-equivalence classes",
                "per-root conjugate sufficient statistics (alpha,beta), or equivalent exact P signature",
                "reversible provenance/retraction index backed by immutable H",
                "shared action-resource state (for example remaining vent capacity)",
            ],
            "status": "candidate derived from this toy enumeration; not yet a general architecture or production contract",
        },
        "limitations": [
            "All transition probabilities and histories are synthetic finite fixtures.",
            "The model is diagonal Beta-Bernoulli, not a coupled matrix-Gaussian continuation process.",
            "Exact quotient validity is checked only for the declared actions and four-component transition model.",
            "No Odin implementation, physical system, external model, or cold-file I/O was exercised.",
        ],
    }
    raw = (json.dumps(receipt, indent=2, sort_keys=True) + "\n").encode("utf-8")
    digest = hashlib.sha256(raw).hexdigest()
    with open("MNEM-BC01-A005-RECEIPT.json", "wb") as handle:
        handle.write(raw)
    with open("MNEM-BC01-A005-RECEIPT.json.sha256", "w", encoding="utf-8") as handle:
        handle.write(f"{digest}  MNEM-BC01-A005-RECEIPT.json\n")
    print(f"A005 exact coordinate audit: {digest}")
    print(f"posterior: {receipt['posterior_coordinate_audit']['posterior_states_checked']} states; M collisions={receipt['posterior_coordinate_audit']['mean_collision_pairs']}; M/P collisions=0")
    print(f"quotients: {receipt['heterogeneous_state_quotient_audit']['all_set_partitions']} partitions; exact={receipt['heterogeneous_state_quotient_audit']['exact_lumpable_partitions']}; coarsest={receipt['heterogeneous_state_quotient_audit']['coarsest_exact_partition']['groups']}")


if __name__ == "__main__":
    main()
