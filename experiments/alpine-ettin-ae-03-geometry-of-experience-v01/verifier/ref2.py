"""Second implementation of the exact reference. Imports nothing from ae03.

Enumerates programs and interprets them one value at a time.
"""
from __future__ import annotations

import itertools


def run_source(a, x):
    return tuple(0 if s == 0 else x[s - 1] for s in a)


def run_program(program, x):
    w = list(x)
    for op, a, b in program:
        if op == "Clear":
            w[a] = 0
        elif op == "Copy":
            w[b] = w[a]
        elif op == "Move":
            w[b], w[a] = w[a], 0
        elif op == "Swap":
            w[a], w[b] = w[b], w[a]
    return tuple(w)


def programs(n, length):
    ops = [("Clear", a, None) for a in range(n)]
    for a, b in itertools.permutations(range(n), 2):
        ops += [("Copy", a, b), ("Move", a, b)]
        if a < b:
            ops.append(("Swap", a, b))
    for size in range(1, length + 1):
        yield from itertools.product(ops, repeat=size)


def behaviours(family, n, K):
    """Distinct behaviours as dict input -> output."""
    inputs = list(itertools.product(range(K + 1), repeat=n))
    seen = {}
    if family == "full":
        for a in itertools.product(range(n + 1), repeat=n):
            seen[tuple(run_source(a, x) for x in inputs)] = None
    elif family == "perm":
        for p in itertools.permutations(range(1, n + 1)):
            seen[tuple(run_source(p, x) for x in inputs)] = None
    elif family == "grammar2":
        for prog in programs(n, 2):
            seen[tuple(run_program(prog, x) for x in inputs)] = None
    elif family == "guard":
        prims = {}
        for prog in programs(n, 1):
            prims[tuple(run_program(prog, x) for x in inputs)] = prog
        for g in range(n):
            for (_, f), (_, h) in itertools.permutations(prims.items(), 2):
                seen[tuple(run_program(f if x[g] == 0 else h, x) for x in inputs)] = None
    return inputs, list(seen)


def posterior_predictive(inputs, behs, observations, query, eps, K):
    """Predictive over whole output tuples for `query`; {} when unsatisfiable."""
    index = {x: i for i, x in enumerate(inputs)}
    weights = []
    for b in behs:
        w = 1.0
        for x, y, revealed in observations:
            out = b[index[tuple(int(v) for v in x)]]
            for j, seen in enumerate(revealed):
                if seen:
                    w *= (1 - eps) if out[j] == int(y[j]) else (eps / K if eps > 0 else 0.0)
        weights.append(w)
    z = sum(weights)
    dist = {}
    if z > 0:
        q = index[tuple(int(v) for v in query)]
        for b, w in zip(behs, weights):
            if w > 0:
                dist[b[q]] = dist.get(b[q], 0.0) + w / z
    return dist
