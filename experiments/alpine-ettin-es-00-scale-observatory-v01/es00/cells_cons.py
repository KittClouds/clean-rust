"""ES-00I constructive-engine scale cells (AE-04R ae04r/constructive.py, unchanged; REC01 generation).

Family (bounded, uses only the engine's existing semantics): m components, each with prerequisite depth d (value v_i is earned
only when progress reaches d). Each component has k step actions; action j advances progress by j+1 with probability 1/(j+1)
and otherwise leaves it unchanged (transition branching 2). Every action spends one unit of a shared hard budget B.
"""
from __future__ import annotations

import time
from fractions import Fraction as F

from es00 import paths  # noqa: F401
from ae04r import constructive as C


def build(m, d, k, seed):
    comps = []
    for i in range(m):
        v = F(1, 1) - F(i, 2 * m)          # distinct component values in (1/2, 1]

        def mk(j):
            q = F(1, j + 1)
            return lambda x, j=j, q=q: ((q, min(x + j + 1, d)), (1 - q, x)) if q < 1 else ((F(1), min(x + j + 1, d)),)
        acts = {f"s{j}": mk(j) for j in range(k)}
        comps.append(C.Component(f"C{i}", 0, acts, (lambda v: (lambda x: v if x == d else F(0)))(v)))
    return C.Composite(comps)


def constructive(m, d, k, B, enumerate_check):
    cp = build(m, d, k, 0)
    t = time.perf_counter()
    v, memo = C.optimal(cp, B)
    t_dp = time.perf_counter() - t
    out = {"m": m, "d": d, "k": k, "B": B, "nominal_states": (d + 1) ** m, "actions": m * k,
           "value": str(v), "value_f": float(v), "dp_s": t_dp, "memo_states": len(memo),
           "nominal_unmerged_tree": (m * k * 2) ** B}
    t = time.perf_counter()
    fx, alloc, _ = C.best_fixed_allocation(cp, B)
    out.update({"fixed_allocation": str(fx), "fixed_allocation_s": time.perf_counter() - t, "adaptive_gain_f": float(v - fx)})
    t = time.perf_counter()
    g, _ = C.greedy_immediate(cp, B)
    out.update({"greedy": str(g), "greedy_s": time.perf_counter() - t, "greedy_regret_f": float(v - g)})
    if enumerate_check:
        t = time.perf_counter()
        ev, npol, _ = C.best_by_enumeration(cp, B)
        out.update({"enumeration_value": str(ev), "enumeration_policies": npol, "enumeration_s": time.perf_counter() - t,
                    "dp_equals_enumeration": ev == v})
    return out
