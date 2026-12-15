"""AD-DF-02 joint anti-unification over a verified equivalent pair (l, r).

A generalisation abstracts a set S of distinct non-atomic subterm values of l, replacing every outermost
occurrence of each value, on BOTH sides, by one shared parameter (a shared substitution map). Atoms stay as
parameters (untyped, repeated-variable constraints preserved because equal atoms share one parameter).
Commutative operand alignment is by value, not by position, because binary operands are stored sorted and matching
tries both orders.

Modes: whole (the pair itself), shape (untyped subterm parameters), typed (parameters restricted to the root kind
of the abstracted subterm).

A valid instance pair does not establish the generalisation. Every candidate must pass, in order:
 1. variable closure and strict shrinking (termination, resource safety);
 2. universal verification over all four-valued worlds of its own k variables (packed signatures, k <= KMAX);
 3. an independent scalar re-check over every world, and random typed substitutions checked on the task universe;
 4. instance recovery: matching the left side on l and substituting into the right side reproduces r.
Failures keep verified counterexample worlds.
"""
import itertools
import random

from census import check
from gen import random_term
from terms import ATOM, NOT, atom, binop, neg, signature_maker, size, substitute, truth, worlds

from pattern import (Cost, canonical, dense, kind_of, matches2, rebuild, shrinking, variables)

KMAX = 6
MAX_SUBSETS = 1024
_SIG = {}
_UNIVERSE = {}


def sigmaker(k):
    if k not in _SIG:
        _SIG[k] = signature_maker(k)
    return _SIG[k]


def universe():
    """The four-atom task universe: worlds and signature function."""
    if "u" not in _UNIVERSE:
        _UNIVERSE["u"] = signature_maker(4)
    return _UNIVERSE["u"]


def proper_values(t):
    """Distinct non-atomic subterm values of t, excluding t itself, in a deterministic order."""
    seen = set()

    def walk(x, top):
        if x[0] == ATOM:
            return
        if not top:
            seen.add(x)
        for c in x[1:]:
            walk(c, False)

    walk(t, True)
    return sorted(seen, key=lambda v: (size(v), v))


def abstract(t, mapping):
    """Top-down replacement of mapped values by parameters."""
    if t in mapping:
        return mapping[t]
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        return neg(abstract(t[1], mapping))
    return binop(t[0], abstract(t[1], mapping), abstract(t[2], mapping))


def generalizations(l, r, mode, cost):
    """Yields (L, R, info) canonical, closed and strictly shrinking, deduplicated. info records the abstraction."""
    seen = set()
    out = []
    values = [] if mode == "whole" else proper_values(l)
    subsets = [()] if mode == "whole" else itertools.chain.from_iterable(
        itertools.combinations(values, n) for n in range(len(values) + 1))
    for count, subset in enumerate(subsets):
        if count >= MAX_SUBSETS:
            break
        mapping, counter = {}, {}
        for v in subset:
            if mode == "typed":
                kind = v[0]
                n = counter.get(kind, 0)
                counter[kind] = n + 1
                mapping[v] = atom(100 * (kind + 1) + n)
            else:
                mapping[v] = atom(50 + len(mapping))  # clear of ambient atom names (< 50) and of typed codes (>= 100)
        L, R = abstract(l, mapping), abstract(r, mapping)
        cost.candidates += 1
        if not shrinking(L, R):
            continue
        key = canonical(L, R)
        if key in seen:
            continue
        seen.add(key)
        out.append((key[0], key[1], {"abstracted": [str(v) for v in subset], "mode": mode}))
    out.sort(key=lambda c: (size(c[0]), size(c[1]), c[0], c[1]))
    return out


def verify(L, R, cost, keep=3):
    """Universal verification of the dense form. Returns {'status': valid|invalid|censored, ...}.
    Counterexamples are confirmed by the scalar evaluator before being kept."""
    dl, dr, k = dense(L, R)
    if k > KMAX:
        return {"status": "censored", "reason": f"{k} parameters exceed KMAX {KMAX}", "k": k}
    ws, sig = sigmaker(k)
    cost.sig_evals += size(dl) + size(dr)
    pl, nl = sig(dl)
    pr, nr = sig(dr)
    full = (1 << len(ws)) - 1
    eq = full ^ ((pl ^ pr) | (nl ^ nr))
    if eq == full:
        return {"status": "valid", "k": k, "eq_mask": eq}
    bad = full & ~eq
    cex = []
    while bad and len(cex) < keep:
        low = (bad & -bad).bit_length() - 1
        bad &= bad - 1
        w = ws[low]
        cost.checks += 2
        if truth(dl, w) != truth(dr, w):
            cex.append({"world": [list(s) for s in w], "left": list(truth(dl, w)), "right": list(truth(dr, w))})
    return {"status": "invalid", "k": k, "eq_mask": eq, "counterexamples": cex, "equal_worlds": eq.bit_count(),
            "worlds": len(ws), "dense": (dl, dr)}


def independent_recheck(L, R, cost, rng, samples=6):
    """Independent semantic check of an accepted law: scalar evaluation on every world of its own variables, and
    random type-respecting substitutions checked on the four-atom task universe."""
    dl, dr, k = dense(L, R)
    ws = worlds(k)
    cost.checks += 2 * len(ws)
    if not check(dl, dr, ws):
        return False, "scalar universal check failed"
    uws, _ = universe()
    vs = variables(L)
    for _ in range(samples):
        env = {}
        for v in vs:
            for _try in range(200):
                t = random_term(rng, [0, 1, 2, 3], rng.randint(1, 4))
                if v < 100 or t[0] == kind_of(v):
                    env[v] = t
                    break
            else:
                return False, f"no sample for typed parameter {v}"
        a, b = substitute(L, env), substitute(R, env)
        cost.checks += len(uws)
        if not check(a, b, uws):
            return False, "random substitution instance failed"
    return True, "ok"


def instance_recovers(L, R, l, r):
    """Matching L on l and substituting into R reproduces r (some operand alignment)."""
    for env in matches2(L, l, {}):
        if substitute(R, env) == r:
            return True
    return False
