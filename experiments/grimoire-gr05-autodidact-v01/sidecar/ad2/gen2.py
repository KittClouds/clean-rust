"""AD-DF-02 task families with distinct structural opportunities. All tasks have exact size in [lo, hi] over four atoms.

A family plants one mechanism ("gadget") built from random small subterms X, Y, Z inside a random context.
- abs:   absorption gadgets  X&(X|Y), X|(X&Y)
- dist:  distributive gadgets (X&Y)|(X&Z), (X|Y)&(X|Z)
- dem:   De Morgan gadgets   (!X&!Y), (!X|!Y)
- idem:  idempotence / double negation gadgets X&X, X|X, !!X      (the unseen-mechanism family)
- comp:  absorption nested in absorption or under De Morgan      (held-out composition)
- mislead: near-miss gadgets that look like absorption/distribution but do not collapse
- neutral: random terms; repeat: random terms over a heavily repeated atom set
Populations are seeded and class-unique (four-valued signature) inside one population.
"""
import random

from gen import random_term
from terms import AND, OR, atom, binop, neg, size
from packed import Packed

FAMILIES = ("abs", "dist", "dem", "idem", "comp", "mislead", "neutral", "repeat")
FAMILIES3 = FAMILIES + ("rand4",)  # AD-DF-03: adds the natural unplanted family; FAMILIES itself is unchanged
ATOMS = [0, 1, 2, 3]
_PK = Packed(4)


def _SIG(t):
    return _PK.sig(t)


def configure(V):
    """Atoms and class-uniqueness signatures for V atoms."""
    global ATOMS, _PK
    ATOMS = list(range(V))
    _PK = Packed(V)


def small(rng, lo=1, hi=3):
    return random_term(rng, ATOMS, rng.randint(lo, hi))


def gadget(rng, kind):
    x, y, z = small(rng), small(rng), small(rng)
    if kind == "abs":
        return binop(AND, x, binop(OR, x, y)) if rng.random() < 0.5 else binop(OR, x, binop(AND, x, y))
    if kind == "dist":
        if rng.random() < 0.5:
            return binop(OR, binop(AND, x, y), binop(AND, x, z))
        return binop(AND, binop(OR, x, y), binop(OR, x, z))
    if kind == "dem":
        return binop(AND, neg(x), neg(y)) if rng.random() < 0.5 else binop(OR, neg(x), neg(y))
    if kind == "idem":
        c = rng.random()
        return binop(AND, x, x) if c < 0.34 else (binop(OR, x, x) if c < 0.67 else neg(neg(x)))
    if kind == "comp":
        a = gadget_abs(rng, small(rng, 1, 1), small(rng, 1, 1))
        c = rng.random()
        if c < 0.34:
            return binop(AND, neg(a), neg(small(rng, 1, 1)))
        if c < 0.67:
            return binop(OR, neg(a), neg(small(rng, 1, 1)))
        return gadget_abs(rng, small(rng, 1, 1), a)
    if kind == "mislead":
        c = rng.random()
        if c < 0.34:
            return binop(AND, x, binop(OR, neg(x), y))
        if c < 0.67:
            return binop(OR, x, binop(AND, neg(x), y))
        return binop(OR, binop(AND, x, y), binop(AND, neg(x), z))
    raise ValueError(kind)


def gadget_abs(rng, x, y):
    return binop(AND, x, binop(OR, x, y)) if rng.random() < 0.5 else binop(OR, x, binop(AND, x, y))


def embed(rng, g, total):
    """Wraps g in random context until its size is exactly total. Returns None if g is already too large."""
    t = g
    if size(t) > total:
        return None
    while size(t) < total:
        remaining = total - size(t)
        if remaining == 1:
            t = neg(t)
        else:
            s = rng.randint(1, min(remaining - 1, 4))
            other = random_term(rng, ATOMS, s)
            t = binop(AND if rng.random() < 0.5 else OR, t, other)
            if rng.random() < 0.15 and size(t) < total:
                t = neg(t)
    return t


def make_task(rng, family, lo, hi):
    for _ in range(200):
        total = rng.randint(lo, hi)
        if family == "neutral":
            return random_term(rng, ATOMS, total)
        if family == "rand4":
            return random_term(rng, rng.sample(ATOMS, min(4, len(ATOMS))), total)
        if family == "repeat":
            return random_term(rng, [0, 1, 0, 1, 0, 2], total)
        t = embed(rng, gadget(rng, family), total)
        if t is not None:
            return t
    raise RuntimeError(f"cannot build a {family} task in [{lo},{hi}]")


def family_population(family, seed, count, lo=8, hi=12):
    """Seeded, class-unique population. Returns (targets, duplicates_removed)."""
    rng = random.Random(seed)
    seen, out, dup = set(), [], 0
    while len(out) < count:
        t = make_task(rng, family, lo, hi)
        s = _SIG(t)
        if s in seen:
            dup += 1
            continue
        seen.add(s)
        out.append(t)
    return out, dup


def mixed_population(families, seed, count, lo=8, hi=12):
    """Interleaves families round-robin; class-unique across the whole population."""
    rng = random.Random(seed)
    seen, out = set(), []
    i = 0
    while len(out) < count:
        t = make_task(rng, families[i % len(families)], lo, hi)
        i += 1
        s = _SIG(t)
        if s in seen:
            continue
        seen.add(s)
        out.append(t)
    return out
