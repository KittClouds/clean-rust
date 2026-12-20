"""Exact finite W7 exploration: continuation histories, retractions, and quotas."""
from __future__ import annotations

from collections import defaultdict
from fractions import Fraction as F
from itertools import product


# A tiny cold-history machine. Four record slots are divided between two roots.
# 0 means absent, 1 success, 2 failure. Beta(1,1) is the fixed prior.
ROOT_OF_SLOT = (0, 0, 1, 1)
HISTORIES = list(product((0, 1, 2), repeat=4))


def history_counts(h):
    out = [[0, 0], [0, 0]]  # root -> [successes, failures]
    for slot, value in enumerate(h):
        if value:
            out[ROOT_OF_SLOT[slot]][0 if value == 1 else 1] += 1
    return tuple(v for root in out for v in root)


def history_mp(h):
    counts = history_counts(h)
    successes = counts[0] + counts[2]
    failures = counts[1] + counts[3]
    return successes, failures


def history_mean(h):
    successes, failures = history_mp(h)
    return F(1 + successes, 2 + successes + failures)


def history_operation(h, op):
    kind, root, value = op
    vals = list(h)
    slots = [i for i, r in enumerate(ROOT_OF_SLOT) if r == root]
    if kind == "ADD_ROOT":
        try:
            slot = next(i for i in slots if vals[i] == 0)
        except StopIteration:
            return None
        vals[slot] = value
        return tuple(vals)
    if kind == "RETRACT_ROOT":
        if not any(vals[i] for i in slots):
            return None
        for i in slots:
            vals[i] = 0
        return tuple(vals)
    if kind == "RETRACT_SLOT":
        if vals[root] == 0:
            return None
        vals[root] = 0
        return tuple(vals)
    raise ValueError(op)


def history_key(h, mode):
    if mode == "base":
        return ("same_present_base",)
    if mode == "M":
        return (history_mean(h),)
    if mode == "P":
        s, f = history_mp(h)
        return (s + f,)
    if mode == "MP":
        return history_mp(h)
    if mode == "MPG":
        return history_counts(h)
    if mode == "H":
        return h
    raise ValueError(mode)


def closure_audit(mode, operations):
    classes = defaultdict(list)
    for h in HISTORIES:
        classes[history_key(h, mode)].append(h)
    violations = []
    output_violations = 0
    for key, members in classes.items():
        if len({history_mean(h) for h in members}) > 1:
            output_violations += 1
            if len(violations) < 4:
                violations.append({"kind": "output_not_constant", "key": str(key), "members": [str(x) for x in members[:2]]})
        for op in operations:
            results = [history_operation(h, op) for h in members]
            applicable = [r is not None for r in results]
            if len(set(applicable)) > 1:
                if len(violations) < 4:
                    violations.append({"kind": "applicability_not_constant", "key": str(key), "operation": str(op), "members": [str(x) for x in members[:2]]})
                continue
            if not applicable[0]:
                continue
            next_keys = {history_key(r, mode) for r in results}
            if len(next_keys) > 1 and len(violations) < 4:
                violations.append({"kind": "successor_not_constant", "key": str(key), "operation": str(op), "successor_keys": [str(x) for x in sorted(next_keys, key=repr)]})
    return {
        "state_classes": len(classes),
        "closed": not violations,
        "output_violation_classes": output_violations,
        "first_witnesses": violations,
    }


def history_space_enumeration():
    root_ops = [("ADD_ROOT", r, y) for r in range(2) for y in (1, 2)]
    root_ops += [("RETRACT_ROOT", r, 0) for r in range(2)]
    item_ops = root_ops + [("RETRACT_SLOT", i, 0) for i in range(4)]
    report = {
        "full_cold_history_states": len(HISTORIES),
        "base_only": closure_audit("base", root_ops),
        "M_only": closure_audit("M", root_ops),
        "P_only": closure_audit("P", root_ops),
        "MP_total_counts": closure_audit("MP", root_ops),
        "MPG_root_sufficient_counts": closure_audit("MPG", root_ops),
        "MPG_with_item_level_retractions": closure_audit("MPG", item_ops),
        "exact_H_identity": closure_audit("H", item_ops),
        "interpretation": "MPG is closed for root-level append/retract; individual receipt retractions need per-item reversible deltas or an exact H slice.",
    }
    # A concrete MP collision: same total outcomes, different root allocation.
    h_a = (1, 0, 2, 0)  # root 0 has success; root 1 has failure
    h_b = (2, 0, 1, 0)  # root 0 has failure; root 1 has success
    after_a = history_operation(h_a, ("RETRACT_ROOT", 0, 0))
    after_b = history_operation(h_b, ("RETRACT_ROOT", 0, 0))
    report["MP_retraction_witness"] = {
        "same_MP": history_mp(h_a) == history_mp(h_b),
        "posterior_before_both": str(history_mean(h_a)),
        "posterior_after_retract_root0_A": str(history_mean(after_a)),
        "posterior_after_retract_root0_B": str(history_mean(after_b)),
        "G_root_counts_distinguish": history_key(h_a, "MPG") != history_key(h_b, "MPG"),
    }
    return report


# W7 uses a diagonal Beta-Bernoulli continuation model: A_i is posterior
# concentration, b_i is success mass, M_i=b_i/A_i and predictive P_i=M_i.
# Each row is held in cold H; G names the retractable record/root.
RECORDS = {
    "c0_old_a": (0, 1), "c0_old_b": (0, 1), "c0_new": (0, 2),
    "c1_old": (1, 1), "c1_new": (1, 1),
    "c2_old_a": (2, 2), "c2_old_b": (2, 2), "c2_new": (2, 1),
    "c3_old": (3, 1), "c3_new": (3, 1),
}
ACTIVE = (
    frozenset({"c0_old_a", "c0_old_b", "c1_old", "c2_old_a", "c2_old_b", "c3_old"}),
    frozenset({"c0_old_a", "c0_old_b", "c0_new", "c1_old", "c1_new", "c2_old_a", "c2_old_b", "c2_new", "c3_old", "c3_new"}),
    frozenset({"c0_old_b", "c0_new", "c1_old", "c1_new", "c2_old_b", "c2_new", "c3_old", "c3_new"}),
)
PHASE_NEXT = (1, 2, 2)
N_COMPONENTS = 4
HAZARDS = list(product((0, 1, 2), repeat=N_COMPONENTS))
FULL_STATES = [(phase, h) for phase in range(3) for h in HAZARDS]
FATAL = "FATAL"


def reconstitute_phase(phase):
    """Exact M/P reconstruction from only the active cold-H record IDs."""
    A = [2] * N_COMPONENTS
    b = [1] * N_COMPONENTS
    for rid in ACTIVE[phase]:
        component, outcome = RECORDS[rid]
        A[component] += 1
        b[component] += int(outcome == 1)
    M = [F(bi, ai) for ai, bi in zip(A, b)]
    # One-step continuation operator: predictive value now, after success, after failure.
    P = [(M[i], F(b[i] + 1, A[i] + 1), F(b[i], A[i] + 1)) for i in range(N_COMPONENTS)]
    return A, b, M, P


PHASE_POSTERIORS = [reconstitute_phase(p) for p in range(3)]
SUCCESS_P = [row[2] for row in PHASE_POSTERIORS]
PROFILES = [
    tuple((PHASE_POSTERIORS[p][0][c], PHASE_POSTERIORS[p][1][c], PHASE_POSTERIORS[p][2][c], PHASE_POSTERIORS[p][3][c]) for p in range(3))
    for c in range(N_COMPONENTS)
]


def full_kernel(state, action):
    phase, hazards = state
    if action is not None and hazards[action] == 0:
        raise ValueError("cannot allocate a vent to an unflagged subsystem")
    next_phase = PHASE_NEXT[phase]
    settled = [0] * N_COMPONENTS
    for c, hazard in enumerate(hazards):
        if c == action:
            settled[c] = 0
        elif hazard == 0:
            settled[c] = 0
        elif hazard == 1:
            settled[c] = 2
        else:
            return {FATAL: F(1)}
    if action is None:
        return {(next_phase, tuple(settled)): F(1)}
    p = SUCCESS_P[phase][action]
    out = {FATAL: 1 - p}
    success_state = (next_phase, tuple(settled))
    out[success_state] = out.get(success_state, F(0)) + p
    return {k: v for k, v in out.items() if v}


def full_actions(state):
    _, hazards = state
    return [None] + [c for c, h in enumerate(hazards) if h > 0]


def full_values(terminal, horizon, policy=None):
    V = {s: (F(1) if s in terminal else F(0)) for s in FULL_STATES}
    for _ in range(horizon):
        nxt = {}
        for s in FULL_STATES:
            acts = full_actions(s)
            if policy is not None:
                acts = [policy(s)]
            vals = []
            for action in acts:
                trans = full_kernel(s, action)
                vals.append(sum((p * V.get(ns, F(0)) for ns, p in trans.items() if ns != FATAL), F(0)))
            nxt[s] = max(vals, default=F(0))
        V = nxt
    return V


def full_fixed_point(horizon=4, threshold=F(9, 10)):
    S = set(FULL_STATES)
    trace = []
    for _ in range(64):
        V = full_values(S, horizon)
        nxt = {s for s in S if V[s] >= threshold}
        trace.append({"before": len(S), "after": len(nxt), "removed": len(S - nxt)})
        if nxt == S:
            return S, V, trace
        S = nxt
    raise AssertionError("fixed-point iteration did not converge")


def component_partitions(items):
    if not items:
        yield []
        return
    first = items[0]
    for partition in component_partitions(items[1:]):
        yield [[first]] + [g[:] for g in partition]
        for i in range(len(partition)):
            clone = [g[:] for g in partition]
            clone[i] = [first] + clone[i]
            yield clone


def unique_partitions(items):
    seen = set()
    for p in component_partitions(list(items)):
        norm = tuple(sorted(tuple(sorted(g)) for g in p))
        if norm not in seen:
            seen.add(norm)
            yield [list(g) for g in norm]


def quotient_key(state, groups):
    phase, hazards = state
    cells = []
    for group in groups:
        cells.append(tuple(sum(1 for c in group if hazards[c] == h) for h in (0, 1, 2)))
    return (phase, tuple(cells))


def quotient_states(groups):
    return sorted({quotient_key(s, groups) for s in FULL_STATES}, key=repr)


def quotient_actions(qstate):
    _, cells = qstate
    out = [None]
    for gi, counts in enumerate(cells):
        for hazard in (1, 2):
            if counts[hazard] > 0:
                out.append((gi, hazard))
    return out


def representative(qstate, groups):
    phase, cells = qstate
    hazards = [0] * N_COMPONENTS
    for group, counts in zip(groups, cells):
        expanded = [0] * counts[0] + [1] * counts[1] + [2] * counts[2]
        for c, h in zip(sorted(group), expanded):
            hazards[c] = h
    return phase, tuple(hazards)


def concrete_action(state, abstract_action, groups):
    if abstract_action is None:
        return None
    gi, hazard = abstract_action
    _, hazards = state
    return next(c for c in groups[gi] if hazards[c] == hazard)


def quotient_kernel(qstate, abstract_action, groups):
    s = representative(qstate, groups)
    dist = full_kernel(s, concrete_action(s, abstract_action, groups))
    out = {}
    for ns, p in dist.items():
        q = FATAL if ns == FATAL else quotient_key(ns, groups)
        out[q] = out.get(q, F(0)) + p
    return out


def quotient_lumpability(groups):
    qmembers = defaultdict(list)
    for s in FULL_STATES:
        qmembers[quotient_key(s, groups)].append(s)
    for q, members in qmembers.items():
        for action in quotient_actions(q):
            expected = None
            for s in members:
                concrete = concrete_action(s, action, groups)
                dist = full_kernel(s, concrete)
                mapped = defaultdict(F)
                for ns, p in dist.items():
                    mapped[FATAL if ns == FATAL else quotient_key(ns, groups)] += p
                mapped = dict(mapped)
                if expected is None:
                    expected = mapped
                elif mapped != expected:
                    return False, {"quotient_state": str(q), "action": str(action), "first": str(expected), "counterexample": str(mapped)}
    return True, None


def quotient_values(groups, terminal, horizon):
    Q = quotient_states(groups)
    terminal_q = {quotient_key(s, groups) for s in terminal}
    V = {q: (F(1) if q in terminal_q else F(0)) for q in Q}
    for _ in range(horizon):
        nxt = {}
        for q in Q:
            vals = []
            for action in quotient_actions(q):
                dist = quotient_kernel(q, action, groups)
                vals.append(sum((p * V.get(ns, F(0)) for ns, p in dist.items() if ns != FATAL), F(0)))
            nxt[q] = max(vals, default=F(0))
        V = nxt
    return V


def quotient_fixed_point(groups, horizon=4, threshold=F(9, 10)):
    Q = set(quotient_states(groups))
    trace = []
    for _ in range(64):
        V = quotient_values(groups, Q, horizon)
        nxt = {q for q in Q if V[q] >= threshold}
        trace.append({"before": len(Q), "after": len(nxt), "removed": len(Q - nxt)})
        if nxt == Q:
            return Q, V, trace
        Q = nxt
    raise AssertionError("quotient fixed-point iteration did not converge")


def policy_static(state):
    _, hazards = state
    # Priority frozen from phase-0 predictive survival, ties by component index.
    priority = (0, 1, 3, 2)
    return next((c for c in priority if hazards[c] > 0), None)


def policy_dynamic_greedy(state):
    phase, hazards = state
    candidates = [c for c, h in enumerate(hazards) if h > 0]
    if not candidates:
        return None
    # Save imminent glass failures first; within a hazard tier use current M/P.
    return min(candidates, key=lambda c: (-hazards[c], -SUCCESS_P[phase][c], c))


def run_w7():
    history = history_space_enumeration()
    assert history["MPG_root_sufficient_counts"]["closed"]
    assert not history["MP_total_counts"]["closed"]
    assert not history["MPG_with_item_level_retractions"]["closed"]

    # Two roots share the same record-generating shape for components 1 and 3.
    # The coarsest exact orbit partition is discovered by enumerating all set partitions.
    valid_partitions = []
    for groups in unique_partitions(range(N_COMPONENTS)):
        if all(len({PROFILES[c] for c in group}) == 1 for group in groups):
            valid_partitions.append(groups)
    groups = min(valid_partitions, key=lambda g: len(g))
    assert len(groups) == 3 and len(list(unique_partitions(range(N_COMPONENTS)))) == 15
    assert groups == [[0], [1, 3], [2]]

    # The whole cold record set changes through add and retraction. Read just the
    # two retracted slices to verify the summary delta, not the entire history.
    retracted = sorted(ACTIVE[1] - ACTIVE[2])
    assert retracted == ["c0_old_a", "c2_old_a"]
    _, _, M_before, P_before = reconstitute_phase(1)
    _, _, M_after, P_after = reconstitute_phase(2)

    terminal, exact_values, fp_trace = full_fixed_point(horizon=4)
    lumpable, closure_witness = quotient_lumpability(groups)
    assert lumpable
    q_terminal, q_values, q_trace = quotient_fixed_point(groups, horizon=4)
    parity = all(exact_values[s] == q_values[quotient_key(s, groups)] for s in FULL_STATES)
    set_parity = all((s in terminal) == (quotient_key(s, groups) in q_terminal) for s in FULL_STATES)
    assert parity and set_parity

    # A global count quotient that forgets continuation class is not closed.
    hom_groups = [list(range(N_COMPONENTS))]
    h_a = (2, 0, 0, 0)
    h_b = (0, 0, 2, 0)
    s_a, s_b = (0, h_a), (0, h_b)
    assert quotient_key(s_a, hom_groups) == quotient_key(s_b, hom_groups)
    dist_a = full_kernel(s_a, 0)
    dist_b = full_kernel(s_b, 2)
    homogeneous_witness = {
        "same_phase_and_hazard_counts": True,
        "vent_glass_success_probability_A": str(SUCCESS_P[0][0]),
        "vent_glass_success_probability_B": str(SUCCESS_P[0][2]),
        "abstract_successor_distributions_differ": dist_a != dist_b,
    }
    assert homogeneous_witness["abstract_successor_distributions_differ"]

    # Fixed-priority and state-dependent allocation are compared with the exact DP.
    static_values = full_values(terminal, 4, policy_static)
    greedy_values = full_values(terminal, 4, policy_dynamic_greedy)
    def regret(candidate):
        rows = [(exact_values[s] - candidate[s], s) for s in FULL_STATES]
        worst, state = max(rows, key=lambda row: row[0])
        return {"states_with_positive_regret": sum(v > 0 for v, _ in rows), "max_regret": str(worst), "witness_state": str(state)}

    start = (0, (1, 1, 1, 1))
    return {
        "history_space_closure_enumeration": history,
        "continuation_profiles_A_b_M_P_by_component": [
            [[str(value) for value in row] for row in profile] for profile in PROFILES
        ],
        "cold_H_selective_retraction": {
            "retracted_record_ids": retracted,
            "cold_records_opened_for_retraction_audit": len(retracted),
            "total_cold_records_in_phase1": len(ACTIVE[1]),
            "M_before": [str(x) for x in M_before], "P_before": [str(x) for x in P_before],
            "M_after": [str(x) for x in M_after], "P_after": [str(x) for x in P_after],
        },
        "heterogeneous_quotient_enumeration": {
            "all_component_partitions_enumerated": 15,
            "exact_transition_profile_partitions": len(valid_partitions),
            "coarsest_exact_groups": groups,
            "full_state_count": len(FULL_STATES),
            "coarsest_quotient_state_count": len(quotient_states(groups)),
            "compression_fraction": str(F(1) - F(len(quotient_states(groups)), len(FULL_STATES))),
            "exact_lumpability": lumpable,
            "fixed_point_value_parity_all_states": parity,
            "fixed_point_membership_parity_all_states": set_parity,
            "full_fixed_point_trace": fp_trace,
            "quotient_fixed_point_trace": q_trace,
            "homogeneous_count_space_counterexample": homogeneous_witness,
        },
        "receding_horizon_and_allocation": {
            "horizon": 4,
            "delta": "1/10",
            "fixed_point_size": len(terminal),
            "fixed_point_trace": fp_trace,
            "all_stressed_start_in_fixed_point": start in terminal,
            "exact_survival_from_all_stressed": str(exact_values[start]),
            "static_priority_regret": regret(static_values),
            "dynamic_greedy_regret": regret(greedy_values),
            "policy_interpretation": "Exact Bellman allocation is the oracle; greedy is state-dependent but remains a heuristic unless regret is zero over the enumerated state set.",
        },
        "scope": "Synthetic exact finite model; scalar diagonal Beta-Bernoulli continuation coordinates, not a physical plant or a matrix-Gaussian validation.",
    }
