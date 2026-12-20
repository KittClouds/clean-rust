"""Independent exact oracle for the MNEM BC-01 finite W7 claims.

This file intentionally does not import either experiment runner. It rebuilds
the transition kernel and fixed-point dynamic programs from the declared toy
rules so the full-state and quotient calculations have a separate code path.
"""
from __future__ import annotations

import hashlib
import json
from collections import defaultdict
from fractions import Fraction as Q
from itertools import product


N = 4
HAZARDS = tuple(product((0, 1, 2), repeat=N))
FULL = tuple((phase, h) for phase in range(3) for h in HAZARDS)
BAD = "FATAL"
GROUPS = ((0,), (1, 3), (2,))
NEXT_PHASE = (1, 2, 2)


def support_profiles(scale: int):
    def pred(successes: int, failures: int) -> Q:
        return Q(1 + successes, 2 + successes + failures)
    return (
        (pred(4*scale, 0), pred(2*scale, 0), pred(3*scale, 0), pred(2*scale, 0)),
        (pred(4*scale, 1), pred(2*scale + 1, 0), pred(3*scale, 1), pred(2*scale + 1, 0)),
        (pred(4*scale, 0), pred(2*scale + 1, 0), pred(3*scale, 0), pred(2*scale + 1, 0)),
    )


def transitions(state, selected, profiles):
    phase, hazard_vector = state
    if selected is not None and hazard_vector[selected] == 0:
        raise AssertionError("invalid resource assignment")
    later = NEXT_PHASE[phase]
    successor = tuple(0 if i == selected or h == 0 else (2 if h == 1 else 0)
                      for i, h in enumerate(hazard_vector))
    if selected is None:
        if any(h == 2 for i, h in enumerate(hazard_vector) if i != selected):
            return {BAD: Q(1)}
        return {(later, successor): Q(1)}
    if any(h == 2 for i, h in enumerate(hazard_vector) if i != selected):
        return {BAD: Q(1)}
    success_probability = profiles[phase][selected]
    out = {BAD: 1 - success_probability}
    target = (later, successor)
    out[target] = out.get(target, Q(0)) + success_probability
    return {key: value for key, value in out.items() if value}


def available(state):
    return (None,) + tuple(i for i, h in enumerate(state[1]) if h)


def one_finite_horizon(states, terminal, profiles, horizon):
    value = {s: Q(s in terminal) for s in states}
    for _ in range(horizon):
        updated = {}
        for state in states:
            choices = []
            for action in available(state):
                dist = transitions(state, action, profiles)
                choices.append(sum((p * value.get(t, Q(0)) for t, p in dist.items() if t != BAD), Q(0)))
            updated[state] = max(choices, default=Q(0))
        value = updated
    return value


def safety_fixed_point(profiles, horizon=4, threshold=Q(9, 10)):
    live = set(FULL)
    for _ in range(64):
        value = one_finite_horizon(FULL, live, profiles, horizon)
        reduced = {s for s in live if value[s] >= threshold}
        if reduced == live:
            return live, value
        live = reduced
    raise AssertionError("full fixed point failed to converge")


def abstract_key(state):
    phase, hazard_vector = state
    hist = tuple(tuple(sum(hazard_vector[i] == level for i in group) for level in (0, 1, 2))
                 for group in GROUPS)
    return phase, hist


ABSTRACT = tuple(sorted({abstract_key(s) for s in FULL}, key=repr))


def canonical_state(key):
    phase, hist = key
    hazard_vector = [0] * N
    for group, counts in zip(GROUPS, hist):
        expanded = [level for level, count in enumerate(counts) for _ in range(count)]
        for component, level in zip(sorted(group), expanded):
            hazard_vector[component] = level
    return phase, tuple(hazard_vector)


def abstract_actions(key):
    _, hist = key
    actions = [None]
    for group_id, counts in enumerate(hist):
        for level in (1, 2):
            if counts[level]:
                actions.append((group_id, level))
    return tuple(actions)


def lift_action(state, abstract_action):
    if abstract_action is None:
        return None
    group_id, level = abstract_action
    return next(i for i in GROUPS[group_id] if state[1][i] == level)


def abstract_transition(key, action, profiles):
    state = canonical_state(key)
    raw = transitions(state, lift_action(state, action), profiles)
    mapped = defaultdict(Q)
    for target, probability in raw.items():
        mapped[BAD if target == BAD else abstract_key(target)] += probability
    return dict(mapped)


def abstract_horizon(terminal, profiles, horizon):
    value = {s: Q(s in terminal) for s in ABSTRACT}
    for _ in range(horizon):
        updated = {}
        for state in ABSTRACT:
            values = []
            for action in abstract_actions(state):
                dist = abstract_transition(state, action, profiles)
                values.append(sum((p * value.get(t, Q(0)) for t, p in dist.items() if t != BAD), Q(0)))
            updated[state] = max(values, default=Q(0))
        value = updated
    return value


def abstract_fixed_point(profiles, horizon=4, threshold=Q(9, 10)):
    live = set(ABSTRACT)
    for _ in range(64):
        value = abstract_horizon(live, profiles, horizon)
        reduced = {s for s in live if value[s] >= threshold}
        if reduced == live:
            return live, value
        live = reduced
    raise AssertionError("quotient fixed point failed to converge")


def verify_lumpability(profiles):
    members = defaultdict(list)
    for state in FULL:
        members[abstract_key(state)].append(state)
    checks = 0
    for abstract_state, concrete_states in members.items():
        for action in abstract_actions(abstract_state):
            expected = None
            for state in concrete_states:
                concrete_action = lift_action(state, action)
                mapped = defaultdict(Q)
                for target, probability in transitions(state, concrete_action, profiles).items():
                    mapped[BAD if target == BAD else abstract_key(target)] += probability
                if expected is None:
                    expected = dict(mapped)
                elif expected != dict(mapped):
                    return False, checks, {"state": str(abstract_state), "action": str(action)}
                checks += 1
    return True, checks, None


def run():
    # Independent support frontier re-computation.
    frontier = []
    for scale in (1, 2, 4, 8, 16, 32):
        viable, values = safety_fixed_point(support_profiles(scale))
        frontier.append({
            "scale": scale,
            "viable_states": len(viable),
            "nonzero_hazard_states": sum(any(state[1]) for state in viable),
            "all_stressed_survival": str(values[(0, (1, 1, 1, 1))]),
        })
    assert [r["viable_states"] for r in frontier] == [3, 8, 25, 62, 81, 81]

    # Independent exact parity and transition closure for the declared W7 profile.
    profiles = (
        (Q(3, 4), Q(2, 3), Q(1, 2), Q(2, 3)),
        (Q(3, 5), Q(3, 4), Q(3, 4), Q(3, 4)),
        (Q(1, 2), Q(3, 4), Q(1, 2), Q(3, 4)),
    )
    lumpable, transition_checks, witness = verify_lumpability(profiles)
    full_live, full_value = safety_fixed_point(profiles)
    small_live, small_value = abstract_fixed_point(profiles)
    assert lumpable and witness is None
    assert all(full_value[s] == small_value[abstract_key(s)] for s in FULL)
    assert all((s in full_live) == (abstract_key(s) in small_live) for s in FULL)

    # Two equal-mean Beta posteriors have different two-step continuation risk.
    p_11_now, p_11_after = Q(1, 2), Q(2, 3)
    p_22_now, p_22_after = Q(1, 2), Q(3, 5)
    assert p_11_now * p_11_after == Q(1, 3)
    assert p_22_now * p_22_after == Q(3, 10)
    result = {
        "experiment": "MNEM-BC01-A008-INDEPENDENT-EXACT-ORACLE",
        "support_frontier": frontier,
        "quotient_oracle": {
            "full_state_count": len(FULL),
            "abstract_state_count": len(ABSTRACT),
            "transition_lumpability": lumpable,
            "concrete_transition_checks": transition_checks,
            "value_parity_all_states": all(full_value[s] == small_value[abstract_key(s)] for s in FULL),
            "fixed_point_membership_parity_all_states": all((s in full_live) == (abstract_key(s) in small_live) for s in FULL),
            "full_viable_count": len(full_live),
            "abstract_viable_count": len(small_live),
        },
        "mean_only_counterexample": {
            "current_mean_both": "1/2",
            "two_success_probability_beta_1_1": str(p_11_now * p_11_after),
            "two_success_probability_beta_2_2": str(p_22_now * p_22_after),
            "decision_threshold": "31/100",
        },
        "scope": "Independent Python implementation using exact fractions; checks only the declared synthetic W7 transition model.",
    }
    raw = (json.dumps(result, indent=2, sort_keys=True) + "\n").encode("utf-8")
    digest = hashlib.sha256(raw).hexdigest()
    with open("MNEM-BC01-A008-ORACLE-RECEIPT.json", "wb") as handle:
        handle.write(raw)
    with open("MNEM-BC01-A008-ORACLE-RECEIPT.json.sha256", "w", encoding="utf-8") as handle:
        handle.write(f"{digest}  MNEM-BC01-A008-ORACLE-RECEIPT.json\n")
    print(f"frontier={[(r['scale'], r['viable_states']) for r in frontier]}")
    print(f"quotient={len(FULL)}->{len(ABSTRACT)} lumpable={lumpable} transition_checks={transition_checks} value_and_membership_parity=True")
    print(f"mean-only two-step={p_11_now*p_11_after} vs {p_22_now*p_22_after}; sha256={digest}")


if __name__ == "__main__":
    run()
