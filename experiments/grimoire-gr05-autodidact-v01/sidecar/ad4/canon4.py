"""AD-DF-04 exact renaming-class canonical forms.

A tuple of terms is replaced by its least representative under every injective renaming of its atoms (binary operands
re-sorted after each renaming, so commutativity is included). Atoms are first grouped by occurrence counts across the
tuple; only bijections that map cell i to label block i are tried. Cell structure is itself renaming-invariant, so the
minimum over these bijections is exact: two tuples that differ only by an atom renaming have the same canonical form.

Used at every learner and execution boundary: a task term is canonicalised before it is seen, and an answer is mapped
back to the caller's atom names with the inverse map. The whole learner then depends only on renaming classes.
"""
import pathlib
import sys
from collections import Counter
from functools import lru_cache
from itertools import permutations, product
from math import factorial

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

from pattern import rebuild  # noqa: E402  AD-DF-02 pattern module: renames atoms and re-sorts binary operands
from terms import ATOM  # noqa: E402

CAP = 50_000  # largest cell-permutation product tried; beyond it the caller must censor the case


class CanonTooLarge(Exception):
    pass


def atoms(t, out=None):
    out = set() if out is None else out
    stack = [t]
    while stack:
        x = stack.pop()
        if x[0] == ATOM:
            out.add(x[1])
        else:
            stack.extend(x[1:])
    return out


def _occurrences(t):
    c = Counter()
    stack = [t]
    while stack:
        x = stack.pop()
        if x[0] == ATOM:
            c[x[1]] += 1
        else:
            stack.extend(x[1:])
    return c


def _cells(names, terms):
    occ = [_occurrences(t) for t in terms]
    inv = {a: tuple(c[a] for c in occ) for a in names}
    cells = []
    for a in sorted(names, key=lambda a: inv[a]):
        if cells and inv[cells[-1][0]] == inv[a]:
            cells[-1].append(a)
        else:
            cells.append([a])
    return cells


def canon_tuple(terms):
    """Exact canonical form of a tuple of terms under atom renaming. Returns (canonical tuple, map original -> label)."""
    names = sorted(set().union(*(atoms(t) for t in terms)))
    cells = _cells(names, terms)
    total = 1
    for c in cells:
        total *= factorial(len(c))
    if total > CAP:
        raise CanonTooLarge(f"{total} cell permutations exceed {CAP}")
    best, best_map = None, None
    for choice in product(*(permutations(c) for c in cells)):
        order = [a for cell in choice for a in cell]
        m = {a: j for j, a in enumerate(order)}
        cand = tuple(rebuild(t, m) for t in terms)
        if best is None or cand < best:
            best, best_map = cand, m
    return best, best_map


@lru_cache(maxsize=1 << 17)
def canon_term(t):
    """Canonical representative of one term, and its map original -> canonical label (as a sorted tuple of pairs)."""
    ct, m = canon_tuple((t,))
    return ct[0], tuple(sorted(m.items()))


def canon_rule(L, R):
    """Exact canonical form of a rule (left, right) under renaming of all its variables."""
    ct, m = canon_tuple((L, R))
    return ct, tuple(sorted(m.items()))


def invert(pairs):
    return {j: a for a, j in pairs}


def to_canonical(t):
    """(canonical term, inverse map canonical label -> original name) for a task term."""
    ct, pairs = canon_term(t)
    return ct, invert(pairs)


def back(t, inv):
    """Maps a term over canonical labels to the caller's atom names. Every atom of t must be in inv."""
    return rebuild(t, inv)


def is_normal_shape(t):
    """Sanity helper for tests: canonical labels are exactly 0..k-1."""
    labels = sorted(atoms(t))
    return labels == list(range(len(labels)))


__all__ = ["CAP", "CanonTooLarge", "atoms", "canon_term", "canon_rule", "canon_tuple", "invert", "to_canonical", "back",
           "is_normal_shape"]
