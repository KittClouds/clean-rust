"""Minimal exact engine for constructive state transitions (AE-04R reconciliation).

Why this exists: the predecessor engine ae04.exact models a FIXED latent world, Bayesian belief updates,
each action usable at most once (`avail`), and reward = terminal target accuracy. It has no transition that
changes the world (acquiring a capability, making progress), no repeatable action, and no state-dependent
reward. The literal W1 and W2 witnesses need all three, so they are not expressible there.

Model here: a composite state is a tuple of component states. A component declares
  init: its initial state; actions: name -> (state -> tuple of (prob Fraction, next_state));
  reward: state -> Fraction (terminal value).
Every step spends one unit of a shared hard budget. Actions are repeatable. Stopping is allowed.
All arithmetic is exact (Fraction).
"""
from __future__ import annotations

from dataclasses import dataclass
from fractions import Fraction as F
from itertools import product
from typing import Callable, Dict, Hashable, Tuple

State = Hashable


@dataclass(frozen=True)
class Component:
    name: str
    init: State
    actions: Dict[str, Callable[[State], Tuple[Tuple[F, State], ...]]]
    reward: Callable[[State], F]


class Composite:
    def __init__(self, comps):
        self.comps = tuple(comps)
        self.acts = [(i, n) for i, c in enumerate(self.comps) for n in c.actions]  # declaration order

    def init(self):
        return tuple(c.init for c in self.comps)

    def reward(self, s):
        return sum((c.reward(x) for c, x in zip(self.comps, s)), F(0))

    def step(self, s, act):
        i, n = act
        out = []
        for p, x2 in self.comps[i].actions[n](s[i]):
            if p:
                out.append((p, s[:i] + (x2,) + s[i + 1:]))
        return out

    def label(self, act):
        return f"{self.comps[act[0]].name}.{act[1]}"


# ---------- exact adaptive optimum (backward recursion with memo)
def optimal(cp: Composite, budget: int):
    memo = {}

    def V(s, b):
        k = (s, b)
        if k in memo:
            return memo[k]
        best, arg = cp.reward(s), None
        if b > 0:
            for a in cp.acts:
                v = sum((p * V(s2, b - 1)[0] for p, s2 in cp.step(s, a)), F(0))
                if v > best:
                    best, arg = v, a
        memo[k] = (best, arg)
        return memo[k]

    return V(cp.init(), budget)[0], memo


# ---------- independent check: explicit enumeration of every deterministic history-dependent policy tree
def enumerate_policies(cp: Composite, s, b):
    """Yield policy trees: ('stop',) or (act, ((next_state, subtree), ...)). Exhaustive, no value pruning."""
    yield ("stop",)
    if b == 0:
        return
    for a in cp.acts:
        branches = cp.step(s, a)
        subs = [list(enumerate_policies(cp, s2, b - 1)) for _, s2 in branches]
        for combo in product(*subs):
            yield (a, tuple((s2, t) for (_, s2), t in zip(branches, combo)))


def evaluate_policy(cp: Composite, tree, s):
    """Forward evaluation of a policy tree (distribution propagation, separate code path from `optimal`)."""
    if tree[0] == "stop":
        return cp.reward(s)
    a, subs = tree
    sub = dict(subs)
    return sum((p * evaluate_policy(cp, sub[s2], s2) for p, s2 in cp.step(s, a)), F(0))


def best_by_enumeration(cp: Composite, budget: int):
    s0 = cp.init()
    best, n, arg = None, 0, None
    for t in enumerate_policies(cp, s0, budget):
        n += 1
        v = evaluate_policy(cp, t, s0)
        if best is None or v > best:
            best, arg = v, t
    return best, n, arg


# ---------- open-loop (fixed sequence) designs
def open_loop_value(cp: Composite, seq):
    dist = {cp.init(): F(1)}
    for a in seq:
        nxt = {}
        for s, p in dist.items():
            for q, s2 in cp.step(s, a):
                nxt[s2] = nxt.get(s2, F(0)) + p * q
        dist = nxt
    return sum((p * cp.reward(s) for s, p in dist.items()), F(0))


def best_open_loop(cp: Composite, budget: int):
    best, arg = None, None
    for L in range(budget + 1):
        for seq in product(cp.acts, repeat=L):
            v = open_loop_value(cp, seq)
            if best is None or v > best:
                best, arg = v, seq
    return best, arg


# ---------- local frontiers and the best fixed allocation sum_i V_i(k_i), sum k_i <= B
def local_frontier(comp: Component, budget: int):
    return [optimal(Composite([comp]), k)[0] for k in range(budget + 1)]


def best_fixed_allocation(cp: Composite, budget: int):
    fr = [local_frontier(c, budget) for c in cp.comps]
    best, arg = None, None
    for ks in product(range(budget + 1), repeat=len(fr)):
        if sum(ks) > budget:
            continue
        v = sum((fr[i][k] for i, k in enumerate(ks)), F(0))
        if best is None or v > best:
            best, arg = v, ks
    return best, arg, fr


# ---------- greedy immediate-reward policy (myopic expected reward gain, declaration-order tie break)
def greedy_immediate(cp: Composite, budget: int):
    trace = []

    def rec(s, b, depth):
        if b == 0:
            return cp.reward(s)
        r0 = cp.reward(s)
        scored = [(sum((p * cp.reward(s2) for p, s2 in cp.step(s, a)), F(0)) - r0, a) for a in cp.acts]
        g = max(x for x, _ in scored)
        a = next(a for x, a in scored if x == g)
        if depth == len(trace):
            trace.append({"depth": depth, "state": repr(s), "gains": {cp.label(a2): str(x) for x, a2 in scored},
                          "chosen": cp.label(a)})
        return sum((p * rec(s2, b - 1, depth + 1) for p, s2 in cp.step(s, a)), F(0))

    return rec(cp.init(), budget, 0), trace


def run_policy(cp: Composite, rule, budget: int):
    """Evaluate an explicitly stated policy: rule(state, steps_left) -> act or None (stop)."""
    def rec(s, b):
        a = rule(s, b) if b > 0 else None
        if a is None:
            return cp.reward(s)
        return sum((p * rec(s2, b - 1) for p, s2 in cp.step(s, a)), F(0))

    return rec(cp.init(), budget)
