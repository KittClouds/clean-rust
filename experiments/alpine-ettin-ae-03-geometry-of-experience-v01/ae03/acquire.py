"""Acquisition environment and exact selectors for the SourceMap family.

The learner holds a factorised posterior; the environment holds the function.
Utilities are computed from predictions only. Only `Env.observe` is evidence.
"""
from __future__ import annotations

import itertools

import numpy as np

from . import core


class Env:
    def __init__(self, a, K, eps=0.0, reveal=None, frozen=False, seed=0):
        self.a, self.K, self.eps, self.reveal, self.frozen = np.asarray(a), K, eps, reveal, frozen
        self.rng = np.random.default_rng(seed)
        self.memory: dict = {}

    def observe(self, x):
        """Returns (y, revealed, is_replay)."""
        key = tuple(int(v) for v in x)
        if self.frozen and key in self.memory:
            return (*self.memory[key], True)
        n, K = len(x), self.K
        y = core.apply_map(self.a, np.asarray(x))
        flip = self.rng.random(n) < self.eps
        y = np.where(flip, (y + self.rng.integers(1, K + 1, n)) % (K + 1), y)
        revealed = np.ones(n, bool)
        if self.reveal is not None:
            revealed = np.zeros(n, bool)
            revealed[self.rng.choice(n, self.reveal, replace=False)] = True
        self.memory[key] = (y, revealed)
        return y, revealed, False


def entropy(p, axis=-1):
    return -(p * np.log(np.where(p > 0, p, 1.0))).sum(axis)


def predictive_batch(p, pool, K, eps):
    """(m, n, K+1) predictive outcome distribution of every candidate input."""
    src = np.concatenate([np.zeros((len(pool), 1), np.int64), pool], 1)
    pred = np.einsum("ja,mav->mjv", p, np.eye(K + 1)[src], optimize=True)
    return (1 - eps - eps / K) * pred + eps / K if eps > 0 else pred


def eig(p, pool, K, eps, reveal_fraction=1.0):
    noise = 0.0 if eps == 0 else -((1 - eps) * np.log(1 - eps) + eps * np.log(eps / K))
    return reveal_fraction * (entropy(predictive_batch(p, pool, K, eps)) - noise).sum(1)


def query_risk(p, queries, K):
    """Sum over outputs and queries of 1 - max predictive probability."""
    src = np.concatenate([np.zeros((len(queries), 1), np.int64), queries], 1)
    pred = np.einsum("ja,qav->qjv", p, np.eye(K + 1)[src], optimize=True)
    return float((1 - pred.max(-1)).sum() / len(queries))


def expected_risk(p, pool, queries, K, eps):
    """Expected query risk after observing each candidate (exact per output)."""
    n = len(p)
    src = np.concatenate([np.zeros((len(pool), 1), np.int64), pool], 1)        # (m, n+1)
    qs = np.concatenate([np.zeros((len(queries), 1), np.int64), queries], 1)    # (q, n+1)
    lik = np.eye(K + 1)[src]                                                    # (m, n+1, v)
    if eps > 0:
        lik = (1 - eps - eps / K) * lik + eps / K
    joint = lik[:, None, :, :] * p[None, :, :, None]                            # (m, j, a, v): P(a, v)
    qhot = np.eye(K + 1)[qs]                                                    # (q, a, u)
    total = np.zeros(len(pool))
    for q in range(len(queries)):
        mass = np.einsum("mjav,au->mjvu", joint, qhot[q], optimize=True)
        total += (joint.sum(2) - mass.max(-1)).sum((1, 2))
    return total / len(queries)


def argbest(score, rng):
    best = np.flatnonzero(score >= score.max() - 1e-9)
    return int(rng.choice(best))


def coordinate_ascent(p, K, eps, rng, restarts=2):
    """Greedy slot-by-slot EIG maximisation when the action space is too large."""
    n = len(p)
    best_x, best_v, evaluated = None, -1.0, 0
    for _ in range(restarts):
        x = rng.integers(1, K + 1, n)
        value = eig(p, x[None], K, eps)[0]
        improved = True
        while improved:
            improved = False
            for a in rng.permutation(n):
                cands = np.repeat(x[None], K, 0)
                cands[:, a] = np.arange(1, K + 1)
                scores = eig(p, cands, K, eps)
                evaluated += K
                if scores.max() > value + 1e-9:
                    value, x, improved = scores.max(), cands[int(scores.argmax())], True
        if value > best_v:
            best_x, best_v = x, value
    return best_x, evaluated


def code_schedule(n, K, t):
    """Non-adaptive design: slot a shows the t-th base-K digit of a."""
    digits = max(1, int(np.ceil(np.log(n) / np.log(K) - 1e-9))) if n > 1 else 1
    d = t % digits
    return (np.arange(n) // K ** d) % K + 1


def input_pool(n, K):
    return np.array(list(itertools.product(range(1, K + 1), repeat=n)), dtype=np.int64)


def solved(p, K, mode, queries=None, threshold=0.95):
    if mode == "identify":
        return bool((p.max(1) >= threshold).all())
    src = np.concatenate([np.zeros((len(queries), 1), np.int64), queries], 1)
    pred = np.einsum("ja,qav->qjv", p, np.eye(K + 1)[src], optimize=True)
    return bool((pred.max(-1) >= threshold).all())
