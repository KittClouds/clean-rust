"""Target-term generators and the supplied (textbook) law set used as a possession control.

Generators draw from a seeded random source only. Populations are declared by seed, and no generator reads
evaluation labels or any learner state.
"""
import random

from terms import AND, OR, atom, binop, neg, signature_maker, truth, worlds


def random_term(rng, variables, nodes):
    """Random term over the given atom indices with exactly `nodes` nodes (sizes are exact)."""
    if nodes <= 1:
        return atom(rng.choice(variables))
    if nodes == 2 or rng.random() < 0.2:
        return neg(random_term(rng, variables, nodes - 1))
    left = rng.randint(1, nodes - 2)
    op = AND if rng.random() < 0.5 else OR
    return binop(op, random_term(rng, variables, left), random_term(rng, variables, nodes - 1 - left))


def block_term(rng, nodes):
    """Composed target over two disjoint variable blocks {0,1} and {2,3}; both blocks are used."""
    left = rng.randint(3, nodes - 3)
    op = AND if rng.random() < 0.5 else OR
    a = random_term(rng, [0, 1], left)
    b = random_term(rng, [2, 3], nodes - 1 - left)
    return binop(op, a, b)


def supplied_laws():
    """Textbook shrinking laws, written by hand. They are checked by the independent evaluator before use."""
    a, b, c = atom(0), atom(1), atom(2)
    return [
        (binop(AND, a, a), a),
        (binop(OR, a, a), a),
        (neg(neg(a)), a),
        (binop(AND, a, binop(OR, a, b)), a),
        (binop(OR, a, binop(AND, a, b)), a),
        (binop(OR, binop(AND, a, b), binop(AND, a, c)), binop(AND, a, binop(OR, b, c))),
        (binop(AND, binop(OR, a, b), binop(OR, a, c)), binop(OR, a, binop(AND, b, c))),
    ]


def check_supplied(ws):
    """Every supplied law must agree on every world, using the scalar evaluator only."""
    bad = []
    for l, r in supplied_laws():
        if any(truth(l, w) != truth(r, w) for w in ws):
            bad.append((l, r))
    return bad


def adverse_term(rng, nodes):
    """Repeated-binding trap: atoms 0 and 1 dominate, atom 2 is rare, atom 3 is never drawn."""
    return random_term(rng, [0, 1, 0, 1, 0, 2], nodes)


def population(kind, seed, count, lo, hi):
    """Unique-by-class targets over four atoms. Returns (targets, rejected duplicates, attempts).
    kinds: ordinary (uniform random), composed (two disjoint blocks), adverse (repeated-binding trap)."""
    rng = random.Random(seed)
    ws, signature = signature_maker(4)
    seen = set()
    out = []
    duplicates = 0
    attempts = 0
    while len(out) < count:
        attempts += 1
        nodes = rng.randint(lo, hi)
        if kind == "ordinary":
            t = random_term(rng, [0, 1, 2, 3], nodes)
        elif kind == "composed":
            t = block_term(rng, nodes)
        elif kind == "adverse":
            t = adverse_term(rng, nodes)
        else:
            raise ValueError(kind)
        s = signature(t)
        if s in seen:
            duplicates += 1
            continue
        seen.add(s)
        out.append(t)
    return out, duplicates, attempts
