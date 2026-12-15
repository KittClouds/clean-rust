"""Exact finite-world acquisition engine (AE-04A).

Worlds are hashable; a prior maps world -> Fraction. An action is a channel that maps a
world to a distribution over outcomes (dict outcome -> Fraction). Target is a function of
the world. Quantities are exact rationals; entropies are floats reported to 1e-9.

Weights are JOINT (unnormalised) over worlds given a history, so that
sum_w W(w) = P(history). Terminal Bayes accuracy for guessing the target is
max_v sum_{w: T(w)=v} W(w), and expected accuracy adds this over histories.
"""
from __future__ import annotations

from dataclasses import dataclass
from fractions import Fraction
from functools import lru_cache
from math import log2
from typing import Callable, Dict, FrozenSet, Hashable, Tuple

World = Hashable
Joint = Dict[World, Fraction]


@dataclass(frozen=True)
class Action:
    name: str
    channel: Callable[[World], Dict[Hashable, Fraction]]
    cost: Fraction = Fraction(0)


@dataclass(frozen=True)
class Problem:
    prior: Tuple[Tuple[World, Fraction], ...]
    target: Callable[[World], Hashable]
    actions: Tuple[Action, ...]
    budget: int


def prior_joint(problem: Problem) -> Joint:
    return {w: p for w, p in problem.prior}


def update(joint: Joint, action: Action, outcome) -> Joint:
    out: Joint = {}
    for w, weight in joint.items():
        p = action.channel(w).get(outcome, Fraction(0))
        if p:
            out[w] = weight * p
    return out


def outcomes(joint: Joint, action: Action):
    seen = set()
    for w in joint:
        for y, p in action.channel(w).items():
            if p:
                seen.add(y)
    return sorted(seen, key=repr)


def terminal_accuracy(joint: Joint, target) -> Fraction:
    """max_v P(T=v, history) for the given (unnormalised) joint."""
    if not joint:
        return Fraction(0)
    mass: Dict[Hashable, Fraction] = {}
    for w, weight in joint.items():
        v = target(w)
        mass[v] = mass.get(v, Fraction(0)) + weight
    return max(mass.values())


def target_risk_gain(joint: Joint, action: Action, target) -> Fraction:
    """One-step expected increase in terminal accuracy (= reduction in Bayes risk)."""
    before = terminal_accuracy(joint, target)
    after = Fraction(0)
    for y in outcomes(joint, action):
        after += terminal_accuracy(update(joint, action, y), target)
    return after - before


def entropy_bits(joint: Joint) -> float:
    total = sum(joint.values())
    h = 0.0
    for weight in joint.values():
        q = float(weight / total)
        if q > 0:
            h -= q * log2(q)
    return h


def expected_info_gain(joint: Joint, action: Action) -> float:
    """I(H; Y_a) given the current joint, over whole worlds (entropy objective)."""
    total = sum(joint.values())
    h_before = entropy_bits(joint)
    expected_after = 0.0
    for y in outcomes(joint, action):
        post = update(joint, action, y)
        py = float(sum(post.values()) / total)
        if py > 0:
            expected_after += py * entropy_bits(post)
    return h_before - expected_after


def identification_probability(joint: Joint, total_prior_key=None) -> Fraction:
    """Probability mass of the most probable world given history (MAP accuracy over worlds)."""
    total = sum(joint.values())
    return max(joint.values()) / total if joint else Fraction(0)


def greedy_policy_value(problem: Problem, rule: str, tie_break: str = "first") -> Tuple[Fraction, list]:
    """Greedy one-step policy with fixed budget.

    rule = 'target_risk' : choose action with largest expected target-accuracy gain
    rule = 'info_gain'   : choose action with largest expected whole-world information gain
    tie_break: 'first' (declaration order) or 'last'.
    Returns expected terminal accuracy and the chosen path (action names with outcomes).
    """
    first_choices: list = []

    def rec(joint: Joint, budget: int, avail: FrozenSet[str]) -> Fraction:
        if budget == 0 or not avail:
            return terminal_accuracy(joint, problem.target)
        candidates = [a for a in problem.actions if a.name in avail]
        scored = []
        for a in candidates:
            if rule == "target_risk":
                s = float(target_risk_gain(joint, a, problem.target))
            else:
                s = expected_info_gain(joint, a)
            scored.append((s, a))
        best_score = max(s for s, _ in scored)
        ties = [a for s, a in scored if abs(s - best_score) < 1e-12]
        chosen = ties[0] if tie_break == "first" else ties[-1]
        if budget == problem.budget:
            first_choices.append((chosen.name, [round(s, 12) for s, _ in scored]))
        value = Fraction(0)
        for y in outcomes(joint, chosen):
            value += rec(update(joint, chosen, y), budget - 1, avail - {chosen.name})
        return value

    value = rec(prior_joint(problem), problem.budget, frozenset(a.name for a in problem.actions))
    return value, first_choices


@lru_cache(maxsize=None)
def _dummy():
    return None


def optimal_value(problem: Problem, allow_stop: bool = True) -> Tuple[Fraction, dict]:
    """Exact dynamic programme over history joints, maximising terminal target accuracy.

    Each action is used at most once. Stopping before the budget is allowed. Returns the
    optimal value and a memo size statistic. Adaptive policies are included automatically.
    """
    world_index = {w: i for i, (w, _) in enumerate(problem.prior)}
    memo: dict = {}
    names = [a.name for a in problem.actions]
    actions = {a.name: a for a in problem.actions}

    def key(joint: Joint):
        return tuple(sorted((world_index[w], v) for w, v in joint.items()))

    def V(joint: Joint, budget: int, avail: FrozenSet[str]) -> Fraction:
        k = (key(joint), budget, avail)
        if k in memo:
            return memo[k]
        best = terminal_accuracy(joint, problem.target) if allow_stop else None
        if budget > 0:
            for name in names:
                if name not in avail:
                    continue
                a = actions[name]
                val = Fraction(0)
                for y in outcomes(joint, a):
                    val += V(update(joint, a, y), budget - 1, avail - {name})
                if best is None or val > best:
                    best = val
        if best is None:
            best = terminal_accuracy(joint, problem.target)
        memo[k] = best
        return best

    value = V(prior_joint(problem), problem.budget, frozenset(names))
    return value, {"memo_entries": len(memo)}


def fixed_design_value(problem: Problem, sequence: Tuple[str, ...]) -> Fraction:
    """Expected terminal accuracy of a fixed (non-adaptive) sequence of actions."""
    actions = {a.name: a for a in problem.actions}

    def rec(joint: Joint, i: int) -> Fraction:
        if i == len(sequence):
            return terminal_accuracy(joint, problem.target)
        a = actions[sequence[i]]
        val = Fraction(0)
        for y in outcomes(joint, a):
            val += rec(update(joint, a, y), i + 1)
        return val

    return rec(prior_joint(problem), 0)
