"""ES-00E planning-horizon cells (AE-04 and AE-04R planners, unchanged). Instrumentation only: X.update is wrapped to count
expanded (history, action, outcome) edges; the wrapped function returns exactly what the original returns.

Specimens: P0 greedy one-step (target risk), P1 receding horizon with exact depth-2 lookahead (AE-04 R2),
P2 exact bounded-horizon DP without memo (AE-04 lookahead at full depth), P3 receding horizon depth-1 (AE-04 R1),
P4 memoised exact DP (AE-04 optimal_value), P5 compiled canonical belief-state table (AE-04R build_table on the canonical
problem, then one walk). P6 (factored planner) lives in the component cells.
"""
from __future__ import annotations

import time
from fractions import Fraction as F

import numpy as np

from es00 import paths  # noqa: F401
from ae04 import exact as X


def instance(seed, M, A, h):
    rng = np.random.default_rng(seed)
    prior = tuple((w, F(1, M)) for w in range(M))
    acts = []
    for k in range(A):
        bits = [int(b) for b in rng.integers(0, 2, M)]
        while len(set(bits)) == 1:
            bits = [int(b) for b in rng.integers(0, 2, M)]
        r = F(9, 10) if rng.random() < 0.5 else F(1)

        def ch(w, bits=bits, r=r):
            b = bits[w]
            return {b: F(1)} if r == 1 else {b: r, 1 - b: 1 - r}
        acts.append(X.Action(f"a{k}", ch))
    return X.Problem(prior=prior, target=lambda w: w, actions=tuple(acts), budget=h)


def to_tab(prob):
    from ae04r import tabular as T
    M = len(prob.prior)
    ch = {a.name: tuple(tuple(sorted(a.channel(w).items(), key=lambda kv: repr(kv[0]))) for w in range(M)) for a in prob.actions}
    return T.TabProblem(prior=tuple(p for _, p in prob.prior), tgt=tuple(range(M)), acts=tuple(a.name for a in prob.actions),
                        ch=ch, budget=prob.budget)


def plan(planner, M, A, h, instances, block):
    import run_approximate_planning as AP
    from ae04r import tabular as T
    counter = [0]
    orig = X.update

    def counted(j, a, y):
        counter[0] += 1
        return orig(j, a, y)

    X.update = counted
    rows = []
    try:
        for i in range(instances):
            prob = instance(block + 1000 * A + 37 * h + i, M, A, h)
            counter[0] = 0
            extra = {}
            t = time.perf_counter()
            if planner == "P0":
                v, _ = X.greedy_policy_value(prob, "target_risk")
            elif planner == "P1":
                v = AP.receding_policy_value(prob, 2)
            elif planner == "P3":
                v = AP.receding_policy_value(prob, 1)
            elif planner == "P2":
                acts = {a.name: a for a in prob.actions}
                v = AP.lookahead(X.prior_joint(prob), frozenset(acts), h, prob.target, acts)
            elif planner == "P4":
                v, st = X.optimal_value(prob)
                extra["memo_entries"] = st["memo_entries"]
            elif planner == "P5":
                tab = to_tab(prob)
                t0 = time.perf_counter()
                key, canon, wmap, nmap = T.canonical(tab)
                extra["canonicalise_s"] = time.perf_counter() - t0
                table, root = T.build_table(canon.to_problem(), canon.budget, {k: k for k in range(M)})
                extra["table_entries"] = len(table)
                t0 = time.perf_counter()
                v, hist, miss = T.transported_walk(tab, table, wmap, nmap)
                extra.update({"walk_s": time.perf_counter() - t0, "walk_histories": hist, "walk_misses": miss,
                              "root_equals_walk": root == v})
            else:
                raise ValueError(planner)
            el = time.perf_counter() - t
            rows.append({"instance": i, "value": str(v), "value_f": float(v), "plan_s": el, "expanded_edges": counter[0], **extra})
    finally:
        X.update = orig
    return {"planner": planner, "M": M, "A": A, "h": h, "nominal_unmerged_tree": (A * 2) ** h, "rows": rows}
