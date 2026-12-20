"""Cost-sensitive stopping contract (AE-04A, A1).

Objective per task: expected terminal risk (1 - Bayes accuracy of the target) plus the
expected sum of action costs, minimised over policies that may stop at any time.

Unnormalised joint weights are used throughout, so that for a history with joint W:
  total(W)   = P(history)
  risk(W)    = total(W) - max_v sum_{w: T(w)=v} W(w)     (contribution of this history to risk)
The Bellman recursion is
  J(W, avail) = min{ risk(W),  min_a [ c_a * total(W) + sum_y J(W_{a,y}, avail - a) ] }.

This is a different contract from the fixed-budget accuracy objective in exact.py and is
never mixed with it. Terminal probabilities and unit costs are not combined without the
declared valuation implicit in c_a.
"""
from __future__ import annotations

from fractions import Fraction
from typing import Dict, FrozenSet, Tuple

from .exact import Joint, Problem, outcomes, prior_joint, terminal_accuracy, update


def _total(joint: Joint) -> Fraction:
    return sum(joint.values(), Fraction(0))


def _risk(joint: Joint, target) -> Fraction:
    return _total(joint) - terminal_accuracy(joint, target)


def optimal_cost_value(problem: Problem) -> Tuple[Fraction, int]:
    """Exact optimal J* over all policies that may stop, with each action at most once."""
    world_index = {w: i for i, (w, _) in enumerate(problem.prior)}
    memo: Dict = {}
    actions = {a.name: a for a in problem.actions}

    def key(joint: Joint):
        return tuple(sorted((world_index[w], v) for w, v in joint.items()))

    def J(joint: Joint, avail: FrozenSet[str]) -> Fraction:
        k = (key(joint), avail)
        if k in memo:
            return memo[k]
        best = _risk(joint, problem.target)
        tot = _total(joint)
        for name in sorted(avail):
            a = actions[name]
            val = a.cost * tot
            for y in outcomes(joint, a):
                val += J(update(joint, a, y), avail - {name})
            if val < best:
                best = val
        memo[k] = best
        return best

    value = J(prior_joint(problem), frozenset(actions))
    return value, len(memo)


def greedy_stop_cost(problem: Problem) -> Fraction:
    """Myopic stopping policy: take the action with the largest one-step net gain if it is
    positive, otherwise stop. Ties broken by declaration order."""
    actions = list(problem.actions)

    def J(joint: Joint, avail: FrozenSet[str]) -> Fraction:
        r = _risk(joint, problem.target)
        tot = _total(joint)
        best_gain = None
        best_action = None
        for a in actions:
            if a.name not in avail:
                continue
            after = Fraction(0)
            for y in outcomes(joint, a):
                after += _risk(update(joint, a, y), problem.target)
            gain = (r - after) - a.cost * tot
            if best_gain is None or gain > best_gain:
                best_gain, best_action = gain, a
        if best_action is None or best_gain <= 0:
            return r
        a = best_action
        val = a.cost * tot
        for y in outcomes(joint, a):
            val += J(update(joint, a, y), avail - {a.name})
        return val

    return J(prior_joint(problem), frozenset(a.name for a in actions))
