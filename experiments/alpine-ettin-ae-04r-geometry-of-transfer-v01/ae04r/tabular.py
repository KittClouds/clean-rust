"""Tabular acquisition problems, canonical relabelling and transport (AE-04R, R01).

A TabProblem stores everything needed to decide an acquisition problem exactly:
  prior: tuple of prior weights (Fraction), one per world, labelled 0..M-1
  tgt:   tuple of target values, one per world (NOT relabelled by transport; moves with its world)
  acts:  tuple of action names (each usable once)
  ch:    dict name -> tuple (per world) of tuple of (outcome, Fraction) pairs
  budget: int

Canonical form: over all action orders, the sorted tuple of world rows
  row_i = (prior_i, tgt_i, ch[a_1][i], ..., ch[a_n][i]),
minimised lexicographically. The key is (budget, minimal rows). It is invariant under world
permutations and action renaming, and two problems with equal keys are identical up to those
relabellings. A cache hit is accepted only after an exact row comparison (same_rows), so a
false reuse cannot pass silently. Outcome-symbol renaming is NOT canonicalised: it changes the
key and is refused (a conservative miss, measured in R2).

Belief-state tables are keyed on the normalised posterior, the available actions and the budget,
with value stored per unit of mass and rescaled on lookup (value is homogeneous of degree 1 in the
joint weights). Decisions are stored in canonical action names.
"""
from __future__ import annotations

from fractions import Fraction as F
from itertools import permutations

from ae04 import exact as X  # predecessor engine (read-only import)


class TabProblem:
    __slots__ = ("prior", "tgt", "acts", "ch", "budget")

    def __init__(self, prior, tgt, acts, ch, budget):
        self.prior = tuple(prior)
        self.tgt = tuple(tgt)
        self.acts = tuple(acts)
        self.ch = {k: tuple(v) for k, v in ch.items()}
        self.budget = int(budget)

    def rows_for(self, order_names):
        m = len(self.prior)
        return [(self.prior[i], self.tgt[i]) + tuple(self.ch[a][i] for a in order_names) for i in range(m)]

    def to_problem(self) -> X.Problem:
        m = len(self.prior)
        acts = []
        for name in self.acts:
            col = self.ch[name]
            acts.append(X.Action(name, (lambda col: (lambda w: {o: p for o, p in col[w]}))(col)))
        return X.Problem(prior=tuple((i, self.prior[i]) for i in range(m)),
                         target=(lambda tg: (lambda w: tg[w]))(self.tgt),
                         actions=tuple(acts), budget=self.budget)


def canonical(tab: TabProblem):
    """Return (key, canonical TabProblem, world_map, name_map).

    world_map: original world index -> canonical position.
    name_map:  original action name -> canonical action name.
    """
    m = len(tab.prior)
    best = None
    best_info = None
    for order in permutations(tab.acts):
        rows = tab.rows_for(order)
        idx = sorted(range(m), key=lambda i: rows[i])
        key_rows = tuple(rows[i] for i in idx)
        if best is None or key_rows < best:
            best = key_rows
            best_info = (order, idx)
    order, idx = best_info
    name_map = {name: f"c{j}" for j, name in enumerate(order)}
    world_map = {orig: pos for pos, orig in enumerate(idx)}
    canon_ch = {name_map[name]: tuple(tab.ch[name][orig] for orig in idx) for name in order}
    canon = TabProblem(prior=tuple(tab.prior[i] for i in idx), tgt=tuple(tab.tgt[i] for i in idx),
                       acts=tuple(name_map[n] for n in order), ch=canon_ch, budget=tab.budget)
    return (tab.budget, best), canon, world_map, name_map


def key_of(joint, avail, budget, idx):
    """Normalised posterior over canonical positions, plus the available action set."""
    t = sum(joint.values())
    return (tuple(sorted((idx[w], v / t) for w, v in joint.items())), avail)


def build_table(problem: X.Problem, budget: int, idx):
    """Exact belief-state DP. Returns (table, root value). Table: key -> (value per unit mass, action)."""
    table: dict = {}
    acts = {a.name: a for a in problem.actions}

    def V(j, av, b):
        t = sum(j.values())
        k = (key_of(j, av, b, idx), b)
        if k in table:
            return table[k][0] * t
        best = X.terminal_accuracy(j, problem.target)
        best_a = None
        if b > 0:
            for name in sorted(av):
                a = acts[name]
                val = sum((V(X.update(j, a, y), av - {name}, b - 1) for y in X.outcomes(j, a)), F(0))
                if val > best:
                    best, best_a = val, name
        table[k] = (best / t, best_a)
        return best

    root = V(X.prior_joint(problem), frozenset(acts), budget)
    return table, root


def transported_walk(tab: TabProblem, table, world_map, name_map):
    """Execute a canonical table on the ORIGINAL problem through the admissible bijection.

    Each reachable history is mapped to canonical coordinates for the table lookup; the stored
    canonical decision is mapped back to the original action name. Returns
    (exact value on the original problem, histories visited, table misses).
    """
    prob = tab.to_problem()
    acts = {a.name: a for a in prob.actions}
    inv = {c: o for o, c in name_map.items()}
    stats = [0, 0]

    def rec(j, av, b):
        stats[0] += 1
        k = (key_of(j, frozenset(name_map[n] for n in av), b, world_map), b)
        if k not in table:
            stats[1] += 1
            return X.terminal_accuracy(j, prob.target)
        chosen_c = table[k][1]
        if chosen_c is None or b == 0:
            return X.terminal_accuracy(j, prob.target)
        name = inv[chosen_c]
        a = acts[name]
        out = F(0)
        for y in X.outcomes(j, a):
            out += rec(X.update(j, a, y), av - {name}, b - 1)
        return out

    value = rec(X.prior_joint(prob), frozenset(acts), tab.budget)
    return value, stats[0], stats[1]


def same_rows(a: TabProblem, b: TabProblem) -> bool:
    """Exact validity check for reuse: identical canonical rows, budget and action names."""
    return a.acts == b.acts and a.budget == b.budget and a.rows_for(a.acts) == b.rows_for(b.acts)
