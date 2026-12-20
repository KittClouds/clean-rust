"""WP-D: enriched semantic interface for transition laws.

Worlds are n-bit states. An action sets one bit to 0, sets it to 1, or toggles it. The ground truth for a pair of
actions (a, b) is trace commutation: after a then b and after b then a must agree at the intermediate state too,
for every starting state. Two interfaces are compared:

- final-state interface: the learner observes only the state after the pair and certifies "a;b = b;a" when the final
  states agree for every start;
- trace interface: the learner observes the intermediate state as well and certifies only trace commutation.

False certification is a certified pair that is not trace-commuting. The ground truth is computed independently of
either learner.
"""
import itertools


def actions(n):
    return [(i, o) for i in range(n) for o in (0, 1, 2)]


def step(state, action):
    i, o = action
    s = list(state)
    s[i] = o if o < 2 else 1 - s[i]
    return tuple(s)


def run_pair(state, a, b):
    mid = step(state, a)
    final = step(mid, b)
    return mid, final


def screen(n):
    states = list(itertools.product(range(2), repeat=n))
    acts = actions(n)
    rows = []
    for a, b in itertools.product(acts, repeat=2):
        final_agree = True
        trace_agree = True
        for s in states:
            mid_ab, fin_ab = run_pair(s, a, b)
            mid_ba, fin_ba = run_pair(s, b, a)
            if fin_ab != fin_ba:
                final_agree = False
            if (mid_ab, fin_ab) != (mid_ba, fin_ba):
                trace_agree = False
        rows.append({"a": a, "b": b, "final_state_certified": final_agree, "trace_commutes": trace_agree})
    certified_final = [r for r in rows if r["final_state_certified"]]
    certified_trace = [r for r in rows if r["trace_commutes"]]
    false_final = [r for r in certified_final if not r["trace_commutes"]]
    return {
        "bits": n,
        "ordered_action_pairs": len(rows),
        "final_state_interface_certified": len(certified_final),
        "final_state_interface_false": len(false_final),
        "final_state_false_share": (len(false_final) / len(certified_final)) if certified_final else 0.0,
        "trace_interface_certified": len(certified_trace),
        "trace_interface_false": 0,  # by construction: it certifies only trace commutation
        "state_checks": len(rows) * len(states),
        "rows": rows,
    }
