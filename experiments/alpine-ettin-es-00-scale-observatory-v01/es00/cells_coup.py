"""ES-00G coupling-geometry cells (evidence coupling through a non-product prior).

m binary-world components. Prior over {0,1}^m proportional to the product over graph edges of psi(w_i, w_j) = 3 if equal else 1
(pairwise Markov random field; graph = independent, disjoint pairs, chain, star, cycle, dense). Each component has two noisy
observation actions (reliability 9/10 and 4/5) of its own bit. Additive objective (sum of per-component accuracies), shared
hard budget B.

Exact reference: the AE-04 style explicit joint recursion (cells_comp.joint semantics) under the true joint prior.
Factored planner: the admitted factored recursion (cells_comp.factored) run on the product of the true MARGINALS (it is exact only
when the components are independent). Its first decision and its believed value are recorded, and its policy (re-planned at
every step from local posteriors that ignore cross-component evidence) is evaluated exactly under the true joint model.
Objective coupling is covered separately by the C1xC2 hybrid (multiplicative objective) in the component cells.
"""
from __future__ import annotations

import time
from fractions import Fraction as F
from itertools import product

from es00 import paths  # noqa: F401
from ae04 import exact as X
from es00 import cells_comp as CC


def graph(kind, m):
    if kind == "independent":
        return []
    if kind == "pairs":
        return [(i, i + 1) for i in range(0, m - 1, 2)]
    if kind == "chain":
        return [(i, i + 1) for i in range(m - 1)]
    if kind == "star":
        return [(0, i) for i in range(1, m)]
    if kind == "cycle":
        return [(i, (i + 1) % m) for i in range(m)] if m > 2 else [(0, 1)]
    if kind == "dense":
        return [(i, j) for i in range(m) for j in range(i + 1, m)]
    raise ValueError(kind)


TREEWIDTH = {"independent": lambda m: 0, "pairs": lambda m: 1, "chain": lambda m: 1, "star": lambda m: 1,
             "cycle": lambda m: 2 if m > 2 else 1, "dense": lambda m: m - 1}


def channel(r):
    return lambda b: {b: r, 1 - b: 1 - r}


def coupling(kind, m, B):
    edges = graph(kind, m)
    worlds = list(product((0, 1), repeat=m))
    raw = {}
    for w in worlds:
        p = F(1)
        for i, j in edges:
            p *= 3 if w[i] == w[j] else 1
        raw[w] = p
    Z = sum(raw.values())
    prior = {w: p / Z for w, p in raw.items()}
    margs = []
    for i in range(m):
        p1 = sum((p for w, p in prior.items() if w[i] == 1), F(0))
        margs.append(((0, 1 - p1), (1, p1)))
    rel = (F(9, 10), F(4, 5))
    comps = [{"prior": margs[i], "target": (lambda b: b),
              "actions": tuple(X.Action(f"o{k}", channel(r)) for k, r in enumerate(rel))} for i in range(m)]
    # exact joint reference
    acts = {(i, f"o{k}"): X.Action(f"{i}:o{k}", (lambda r, i=i: (lambda w: channel(r)(w[i])))(r))
            for i in range(m) for k, r in enumerate(rel)}
    tg = [(lambda i: (lambda w: w[i]))(i) for i in range(m)]
    order = {w: k for k, w in enumerate(worlds)}
    memo = {}

    def Vj(j, avail, b):
        key = (tuple(sorted((order[w], v) for w, v in j.items())), avail, b)
        if key in memo:
            return memo[key]
        best = sum((X.terminal_accuracy(j, t) for t in tg), F(0))
        if b > 0:
            for k in sorted(avail):
                a = acts[k]
                val = sum((Vj(X.update(j, a, y), avail - {k}, b - 1) for y in X.outcomes(j, a)), F(0))
                if val > best:
                    best = val
        memo[key] = best
        return best

    t = time.perf_counter()
    v_exact = Vj(dict(prior), frozenset(acts), B)
    t_exact = time.perf_counter() - t
    memo_exact = len(memo)
    # factored planner on marginals: believed value
    t = time.perf_counter()
    v_believed, st = CC.factored(comps, B, "add")
    t_fact = time.perf_counter() - t

    # evaluate the factored planner's policy under the true joint (re-plan from local posteriors at each step)
    def fact_choice(locals_, avs, b):
        best, arg = None, None
        stop = None
        sub = [{"prior": tuple(locals_[i].items()), "target": comps[i]["target"],
                "actions": tuple(a for a in comps[i]["actions"] if a.name in avs[i])} for i in range(m)]
        stop, _ = CC.factored(sub, 0, "add")
        best = stop
        for i in range(m):
            for n in sorted(avs[i]):
                a = {x.name: x for x in comps[i]["actions"]}[n]
                val = F(0)
                for y in X.outcomes(locals_[i], a):
                    nl = list(locals_)
                    nl[i] = X.update(locals_[i], a, y)
                    na = list(avs)
                    na[i] = avs[i] - {n}
                    s2 = [{"prior": tuple(nl[k].items()), "target": comps[k]["target"],
                           "actions": tuple(x for x in comps[k]["actions"] if x.name in na[k])} for k in range(m)]
                    val += CC.factored(s2, b - 1, "add")[0]
                if val > best:
                    best, arg = val, (i, n)
        return arg

    t = time.perf_counter()

    def Ev(j, locals_, avs, b):
        arg = fact_choice(locals_, avs, b) if b > 0 else None
        if arg is None:
            return sum((X.terminal_accuracy(j, t_) for t_ in tg), F(0))
        i, n = arg
        a = acts[(i, n)]
        la = {x.name: x for x in comps[i]["actions"]}[n]
        tot = F(0)
        for y in X.outcomes(j, a):
            nl = list(locals_)
            nl[i] = X.update(locals_[i], la, y)
            s = sum(nl[i].values())
            nl[i] = {w: p / s for w, p in nl[i].items()}
            na = list(avs)
            na[i] = avs[i] - {n}
            tot += Ev(X.update(j, a, y), nl, tuple(na), b - 1)
        return tot

    v_fact_true = Ev(dict(prior), [dict(c["prior"]) for c in comps], tuple(frozenset(("o0", "o1")) for _ in range(m)), B)
    t_eval = time.perf_counter() - t
    degs = [0] * m
    for i, j in edges:
        degs[i] += 1
        degs[j] += 1
    return {"kind": kind, "m": m, "B": B, "edges": len(edges), "max_degree": max(degs) if m else 0,
            "density": len(edges) / (m * (m - 1) / 2) if m > 1 else 0.0, "treewidth": TREEWIDTH[kind](m),
            "coupling_type": "evidence (prior MRF)", "shared_resource": "one hard budget",
            "exact_value": str(v_exact), "exact_value_f": float(v_exact), "exact_s": t_exact, "exact_memo": memo_exact,
            "factored_believed": str(v_believed), "factored_believed_f": float(v_believed), "factored_s": t_fact,
            "factored_memo": st["memo"], "factored_policy_true_value": str(v_fact_true),
            "factored_policy_true_value_f": float(v_fact_true), "factored_regret_f": float(v_exact - v_fact_true),
            "factored_misestimate_f": float(v_believed - v_exact), "factored_policy_eval_s": t_eval}
