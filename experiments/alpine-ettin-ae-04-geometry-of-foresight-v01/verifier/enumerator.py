"""Independent exhaustive policy-tree enumerator (AE-04 verification reference).

Deliberately does NOT use the dynamic programme or memoisation in ae04/exact.py. It
generates every deterministic policy as an explicit map from history to action (or stop),
then evaluates each policy by walking every world and every outcome branch, accumulating
joint probabilities per leaf history. Terminal accuracy of a leaf is the Bayes accuracy of
the target given that history. The expected accuracy of a policy is the sum over leaves.

Feasible only for small worlds and budgets; that is the point of the reference.
"""
from __future__ import annotations

from fractions import Fraction
from itertools import product
from typing import Dict, Hashable, List, Tuple


def _support_outcomes(prior, actions):
    support = {}
    for a in actions:
        ys = set()
        for w, _ in prior:
            for y, p in a["channel"](w).items():
                if p:
                    ys.add(y)
        support[a["name"]] = sorted(ys, key=repr)
    return support


def _gen_policies(history, avail, budget, support):
    """Yield every policy restricted to histories extending `history`.

    A policy is a dict {history_tuple: action_name or None}.
    """
    choices = [None] + (sorted(avail) if budget > 0 else [])
    for choice in choices:
        if choice is None:
            yield {history: None}
            continue
        child_options = []
        for y in support[choice]:
            child_options.append(list(_gen_policies(history + ((choice, y),), avail - {choice}, budget - 1, support)))
        for combo in product(*child_options):
            policy = {history: choice}
            for part in combo:
                policy.update(part)
            yield policy


def enumerate_policies(prior, actions, budget):
    names = frozenset(a["name"] for a in actions)
    support = _support_outcomes(prior, actions)
    for pol in _gen_policies((), names, budget, support):
        yield pol


def evaluate_policy(policy, prior, actions, target):
    """Expected terminal Bayes accuracy of an explicit policy."""
    act = {a["name"]: a for a in actions}
    leaves: Dict[Tuple, Dict[Hashable, Fraction]] = {}

    for w, pw in prior:
        stack = [((), Fraction(1))]
        while stack:
            hist, prob = stack.pop()
            chosen = policy[hist]
            if chosen is None:
                slot = leaves.setdefault(hist, {})
                t = target(w)
                slot[t] = slot.get(t, Fraction(0)) + pw * prob
                continue
            for y, py in act[chosen]["channel"](w).items():
                if py:
                    stack.append((hist + ((chosen, y),), prob * py))
    total = Fraction(0)
    for hist, mass in leaves.items():
        total += max(mass.values())
    return total


def optimal_by_enumeration(prior, actions, target, budget):
    """Maximum expected accuracy over all deterministic policies (stop allowed)."""
    best = None
    best_policy = None
    count = 0
    for pol in enumerate_policies(prior, actions, budget):
        count += 1
        v = evaluate_policy(pol, prior, actions, target)
        if best is None or v > best:
            best, best_policy = v, pol
    return best, best_policy, count


def fixed_by_enumeration(prior, actions, target, budget):
    """Best non-adaptive sequence (each action at most once, stop allowed at any step)."""
    best = None
    best_seq = None
    names = [a["name"] for a in actions]
    seqs = [()]
    from itertools import permutations
    for k in range(1, min(budget, len(names)) + 1):
        seqs += list(permutations(names, k))
    act = {a["name"]: a for a in actions}
    for seq in seqs:
        # a fixed sequence realised as a policy: at history of length i take seq[i]
        policy = {}

        def fill(hist, i, support_fn):
            if i == len(seq):
                policy[hist] = None
                return
            policy[hist] = seq[i]
            for y in support_fn(seq[i]):
                fill(hist + ((seq[i], y),), i + 1, support_fn)

        support = _support_outcomes(prior, actions)
        fill((), 0, lambda nm: support[nm])
        v = evaluate_policy(policy, prior, actions, target)
        if best is None or v > best:
            best, best_seq = v, seq
    return best, best_seq
