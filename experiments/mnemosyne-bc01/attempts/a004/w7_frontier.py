"""Exact support sweep for the W7 continuation-sensitive quota toy."""
from __future__ import annotations

from fractions import Fraction as F
from itertools import product


N = 4
HAZARDS = list(product((0, 1, 2), repeat=N))
STATES = [(phase, h) for phase in range(3) for h in HAZARDS]
FATAL = "FATAL"


def make_profiles(n):
    """Return phase x subsystem predictive probabilities from exact Beta counts.

    Component 0: 4n successes; add then retract one failure.
    Components 1 and 3: 2n successes; add one success and retain it.
    Component 2: 3n successes; add then retract one failure.
    """
    def p(successes, failures):
        return F(1 + successes, 2 + successes + failures)
    return [
        [p(4*n, 0), p(2*n, 0), p(3*n, 0), p(2*n, 0)],
        [p(4*n, 1), p(2*n + 1, 0), p(3*n, 1), p(2*n + 1, 0)],
        [p(4*n, 0), p(2*n + 1, 0), p(3*n, 0), p(2*n + 1, 0)],
    ]


def kernel(state, action, profiles):
    phase, hazards = state
    if action is not None and hazards[action] == 0:
        raise ValueError("vent action requires a nonzero hazard")
    next_phase = (1, 2, 2)[phase]
    nxt = [0] * N
    for c, h in enumerate(hazards):
        if c == action:
            continue
        if h == 2:
            return {FATAL: F(1)}
        nxt[c] = 2 if h == 1 else 0
    if action is None:
        return {(next_phase, tuple(nxt)): F(1)}
    q = profiles[phase][action]
    out = {FATAL: 1 - q}
    safe = (next_phase, tuple(nxt))
    out[safe] = out.get(safe, F(0)) + q
    return {k: v for k, v in out.items() if v}


def actions(state):
    return [None] + [i for i, h in enumerate(state[1]) if h]


def value_h(terminal, profiles, horizon, policy=None):
    V = {s: (F(1) if s in terminal else F(0)) for s in STATES}
    for _ in range(horizon):
        nxt = {}
        for s in STATES:
            choices = actions(s) if policy is None else [policy(s, profiles)]
            vals = []
            for a in choices:
                vals.append(sum((p * V.get(t, F(0)) for t, p in kernel(s, a, profiles).items() if t != FATAL), F(0)))
            nxt[s] = max(vals, default=F(0))
        V = nxt
    return V


def fixed_point(profiles, horizon=4, delta=F(1, 10)):
    S = set(STATES)
    trace = []
    for _ in range(64):
        V = value_h(S, profiles, horizon)
        nxt = {s for s in S if V[s] >= 1 - delta}
        trace.append({"before": len(S), "after": len(nxt), "removed": len(S - nxt)})
        if nxt == S:
            return S, V, trace
        S = nxt
    raise AssertionError("support-sweep fixed point did not converge")


def fixed_priority(state, profiles):
    phase, hazards = state
    priority = tuple(sorted(range(N), key=lambda c: (-profiles[0][c], c)))
    return next((c for c in priority if hazards[c]), None)


def current_greedy(state, profiles):
    phase, hazards = state
    candidates = [c for c, h in enumerate(hazards) if h]
    if not candidates:
        return None
    return min(candidates, key=lambda c: (-hazards[c], -profiles[phase][c], c))


def policy_regret(oracle, candidate):
    rows = [(oracle[s] - candidate[s], s) for s in STATES]
    worst, witness = max(rows, key=lambda x: x[0])
    return {
        "states_with_positive_regret": sum(regret > 0 for regret, _ in rows),
        "max_regret": str(worst),
        "witness_state": str(witness),
    }


def run_w7_frontier():
    rows = []
    for n in (1, 2, 4, 8, 16, 32):
        profiles = make_profiles(n)
        terminal, oracle, trace = fixed_point(profiles)
        static = value_h(terminal, profiles, 4, fixed_priority)
        greedy = value_h(terminal, profiles, 4, current_greedy)
        rows.append({
            "evidence_strength_scale": n,
            "phase_success_probabilities": [[str(p) for p in row] for row in profiles],
            "fixed_point_states": len(terminal),
            "fixed_point_trace": trace,
            "nonempty_hazard_states_in_fixed_point": sum(1 for s in terminal if any(s[1])),
            "all_stressed_start_survival": str(oracle[(0, (1, 1, 1, 1))]),
            "one_stress_c0_survival": str(oracle[(0, (1, 0, 0, 0))]),
            "one_stress_c2_survival": str(oracle[(0, (0, 0, 1, 0))]),
            "static_priority_regret": policy_regret(oracle, static),
            "current_greedy_regret": policy_regret(oracle, greedy),
        })
    return {
        "world": "W7B_exact_support_frontier",
        "threshold": "9/10",
        "horizon": 4,
        "evidence_strength_scales": [1, 2, 4, 8, 16, 32],
        "rows": rows,
        "scope": "Synthetic Beta-Bernoulli support sweep; exact Fraction dynamic programming, no claim about physical transition rates.",
    }
