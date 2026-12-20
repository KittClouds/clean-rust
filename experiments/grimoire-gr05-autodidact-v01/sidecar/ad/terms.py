"""Four-valued signed propositional terms (constant-free; AND, OR, NOT) over atoms 0..V-1.

A term is a nested tuple: (0, i) an atom, (1, t) negation, (2, a, b) conjunction, (3, a, b) disjunction.
Binary operands are stored sorted, so commutativity is part of term identity. Pattern variables in a
rule are atoms too; matching binds them to arbitrary subterms.

Two evaluators are kept separate on purpose:
- truth(): an independent scalar evaluator, one world at a time, used by the law checker;
- signature(): bit-parallel signatures over all worlds, used for grouping and exact memoization.
"""
import itertools
from collections import Counter, defaultdict
from functools import lru_cache

ATOM, NOT, AND, OR = 0, 1, 2, 3
STATES = ((0, 0), (0, 1), (1, 0), (1, 1))  # each atom in a world carries a (p, n) pair of bits


def atom(i):
    return (ATOM, i)


def neg(t):
    return (NOT, t)


def binop(op, a, b):
    return (op, *sorted((a, b)))


@lru_cache(None)
def size(t):
    if t[0] == ATOM:
        return 1
    return 1 + sum(size(c) for c in t[1:])


@lru_cache(None)
def occ(t):
    if t[0] == ATOM:
        return (t[1],)
    out = ()
    for c in t[1:]:
        out += occ(c)
    return out


def worlds(v):
    """All 4**v worlds, in a fixed order."""
    return list(itertools.product(STATES, repeat=v))


def truth(t, world):
    """Independent scalar evaluation of term t in one world: returns the pair (p, n)."""
    op = t[0]
    if op == ATOM:
        return world[t[1]]
    if op == NOT:
        p, n = truth(t[1], world)
        return (n, p)
    p1, n1 = truth(t[1], world)
    p2, n2 = truth(t[2], world)
    if op == AND:
        return (p1 & p2, n1 | n2)
    return (p1 | p2, n1 & n2)


def signature_maker(v):
    """Returns (worlds, signature) where signature(t) is a pair of bitmasks over the worlds."""
    ws = worlds(v)
    atoms = []
    for i in range(v):
        p = sum(1 << k for k, w in enumerate(ws) if w[i][0])
        n = sum(1 << k for k, w in enumerate(ws) if w[i][1])
        atoms.append((p, n))
    cache = {}

    def signature(t):
        hit = cache.get(t)
        if hit is not None:
            return hit
        op = t[0]
        if op == ATOM:
            s = atoms[t[1]]
        elif op == NOT:
            a = signature(t[1])
            s = (a[1], a[0])
        else:
            a, b = signature(t[1]), signature(t[2])
            s = (a[0] & b[0], a[1] | b[1]) if op == AND else (a[0] | b[0], a[1] & b[1])
        cache[t] = s
        return s

    return ws, signature


def fmt(t):
    if t[0] == ATOM:
        return chr(97 + t[1])
    if t[0] == NOT:
        return "!" + fmt(t[1])
    return "(" + fmt(t[1]) + ("&" if t[0] == AND else "|") + fmt(t[2]) + ")"


def matches(p, t, env):
    """Yields every environment under which pattern p matches term t; binary operands may swap."""
    if p[0] == ATOM:
        i = p[1]
        if i in env:
            if env[i] == t:
                yield env
        else:
            yield {**env, i: t}
        return
    if p[0] != t[0]:
        return
    if p[0] == NOT:
        yield from matches(p[1], t[1], env)
        return
    orders = ((t[1], t[2]), (t[2], t[1])) if t[1] != t[2] else ((t[1], t[2]),)
    for a, b in orders:
        for e in matches(p[1], a, env):
            yield from matches(p[2], b, e)


def substitute(r, env):
    if r[0] == ATOM:
        return env[r[1]]
    if r[0] == NOT:
        return neg(substitute(r[1], env))
    return binop(r[0], substitute(r[1], env), substitute(r[2], env))


def index(rules):
    idx = defaultdict(list)
    for l, r in rules:
        idx[l[0]].append((l, r))
    return idx


def redex(t, idx):
    """True if some rule's left side matches t itself (not a subterm)."""
    for l, _ in idx[t[0]]:
        if size(l) <= size(t) and next(matches(l, t, {}), None) is not None:
            return True
    return False


def contains_redex(t, idx):
    if redex(t, idx):
        return True
    return t[0] != ATOM and any(contains_redex(c, idx) for c in t[1:])


def rule_text(l, r):
    return fmt(l) + " -> " + fmt(r)
