"""WP-B: acquisition of conditional guards under a counterexample-only verifier.

A conditional equality (lhs = rhs under guard G) holds on the worlds where lhs and rhs agree (the equality
domain E). A guard is a set of worlds. The learner proposes rectangles: a nonempty subset of the four atom
states per atom, so a rectangle is the product of per-atom state sets over the 4**V worlds.

The verifier sees the hidden domain E. Its only answer to a proposed rectangle R is None (R is inside E) or
ONE violating world (the lowest world of R outside E). The learner never receives E, the full violation set,
or a coverage count. Coverage is measured afterwards by an oracle and used only for scoring.

Learners:
- G1: the first rectangle in preference order that the verifier certifies (single rectangle).
- G2: greedy disjunction: certify rectangles in preference order, skipping those that add no new world to what
  is already certified, and eliminating every candidate containing a returned counterexample.
- oracle table: the exact domain E (reference only; cost is one entry per world).
"""
import itertools

from census import census
from terms import signature_maker, size, worlds


def domain_masks(v):
    """Worlds where each atom is in a given state subset: masks[j][m] for m in 1..15."""
    ws = worlds(v)
    states = [(0, 0), (0, 1), (1, 0), (1, 1)]
    masks = []
    for j in range(v):
        row = [0] * 16
        for m in range(1, 16):
            bits = 0
            for k, w in enumerate(ws):
                if m & (1 << states.index(w[j])):
                    bits |= 1 << k
            row[m] = bits
        masks.append(row)
    return ws, masks


def rectangles(v):
    """All rectangles, as (worlds bitmask, state-mask tuple, cost); cost = atoms restricted below the full set."""
    ws, masks = domain_masks(v)
    full_state = 15
    out = []
    for combo in itertools.product(range(1, 16), repeat=v):
        bits = (1 << len(ws)) - 1
        for j, m in enumerate(combo):
            bits &= masks[j][m]
        cost = sum(m != full_state for m in combo)
        out.append((bits, combo, cost))
    out.sort(key=lambda g: (-g[0].bit_count(), g[2], g[1]))
    return ws, out


class Verifier:
    """Counterexample-only oracle over a hidden equality domain."""

    def __init__(self, eq):
        self.eq = eq
        self.calls = 0

    def __call__(self, rect):
        self.calls += 1
        bad = rect & ~self.eq
        if not bad:
            return None
        return (bad & -bad).bit_length() - 1  # one violating world index


def learn_g1(cands, verifier, budget):
    cex = []
    for bits, _, _ in cands:
        if verifier.calls >= budget:
            break
        if any((bits >> c) & 1 for c in cex):
            continue
        answer = verifier(bits)
        if answer is None:
            return [bits], cex
        cex.append(answer)
    return [], cex


def learn_g2(cands, verifier, budget):
    certified, cex, union = [], [], 0
    for bits, _, _ in cands:
        if verifier.calls >= budget:
            break
        if bits & ~union == 0:
            continue
        if any((bits >> c) & 1 for c in cex):
            continue
        answer = verifier(bits)
        if answer is None:
            certified.append(bits)
            union |= bits
        else:
            cex.append(answer)
    return certified, cex


def equality_domains(v=3, pairs_size=7):
    """Classical-equivalent false universal pairs and their equality domains, as in the handoff controls."""
    ws, sig = signature_maker(v)
    full = (1 << len(ws)) - 1
    classical = sum(1 << k for k, w in enumerate(ws) if all(p + n == 1 for p, n in w))
    levels, _, _ = census(v, pairs_size)
    terms = sorted((t for level in levels for t in level), key=lambda t: (size(t), t))
    reps, pairs = {}, []
    for t in terms:
        p, n = sig(t)
        key = (p & classical, n & classical)
        if key not in reps:
            reps[key] = t
            continue
        r = reps[key]
        rp, rn = sig(r)
        eq = full ^ ((p ^ rp) | (n ^ rn))
        if eq != full:
            pairs.append((t, r, eq))
    domains = {}
    for t, r, eq in pairs:
        domains.setdefault(eq, []).append((t, r))
    return ws, full, pairs, domains
