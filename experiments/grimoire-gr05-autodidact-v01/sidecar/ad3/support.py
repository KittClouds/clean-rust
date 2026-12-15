"""AD-DF-03 participant-side local-support exact lookup.

Objective: unit tree size over independent four-valued atoms with NOT, AND, OR, no constants. A tree with b binary and u
unary nodes has size 2b+1+u and b+1 leaves, so a result of size <= d depends on at most floor((d+1)/2) distinct atoms.

Procedure for a queried subtree t (size-d exact lookup, d = table depth):
  1. W = atoms written in t (at most (size+1)//2 of them); rename to 0..|W|-1; packed local signature over 4^|W| worlds;
  2. essential set S = atoms whose state change can change either output plane (exact cofactor comparison, bit-parallel);
  3. |S| > (d+1)//2: bounded miss (says nothing about larger simplifications);
  4. otherwise rename S in sorted-name order to 0..|S|-1, send inessential written atoms to S[0], take the local four-atom
     signature, look up the minimum representative in the shared depth-d table, map atoms back (atoms >= |S| to S[0]);
  5. verify equivalence locally with a fresh packed signature (charged).
Every operation is counted in `counters`; the ambient vocabulary never enters, so cost is independent of it.
Tie rule: the representative is the first minimal term met by the table's level-by-level construction, then renamed. The
rule is the same for any ambient vocabulary; renaming that changes the sorted order of S can change which tied form is
returned, never the size.
"""
import sys
import pathlib

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

from census import Census  # noqa: E402
from packed import Packed  # noqa: E402
from pattern import rebuild  # noqa: E402
from terms import ATOM, NOT, binop, neg, size  # noqa: E402

CACHE_LIMIT = 150_000


def atoms_of(t, out=None):
    out = set() if out is None else out
    if t[0] == ATOM:
        out.add(t[1])
    else:
        for c in t[1:]:
            atoms_of(c, out)
    return out


_MASKS = {}


def _digit0_mask(kw, i):
    key = (kw, i)
    if key not in _MASKS:
        unit = 4 ** (kw - 1 - i)
        width = 4 * unit
        block = (1 << unit) - 1
        rep = ((1 << (width * 4 ** i)) - 1) // ((1 << width) - 1)
        _MASKS[key] = (block * rep, unit)
    return _MASKS[key]


def essential(sig, kw):
    """Indices (0..kw-1) of atoms whose state can change either output plane, by exact cofactor comparison."""
    out = []
    for i in range(kw):
        m0, unit = _digit0_mask(kw, i)
        for f in sig:
            base = f & m0
            if any(((f >> (d * unit)) & m0) != base for d in (1, 2, 3)):
                out.append(i)
                break
    return out


class LocalSupport:
    def __init__(self, depth=8):
        self.depth = depth
        self.bound = (depth + 1) // 2
        self.table = Census(4, semantic=True)
        self.build_constructions = self.table.extend_to(depth)
        self.pk = {}
        self.pk4 = Packed(4)
        self.counters = {"queries": 0, "hits": 0, "bounded_misses": 0, "lookup_misses": 0, "improvements": 0,
                         "local_sig_nodes": 0, "projection_steps": 0, "lookups": 0, "verify_nodes": 0,
                         "build_constructions": self.build_constructions}

    def _pk(self, kw):
        p = self.pk.get(kw)
        if p is None or len(p.cache) > CACHE_LIMIT:
            p = self.pk[kw] = Packed(kw)
        return p

    # -- local signature and classification -------------------------------------------------
    def analyse(self, t):
        written = sorted(atoms_of(t))
        kw = len(written)
        m = {a: i for i, a in enumerate(written)}
        tr = rebuild(t, m)
        pk = self._pk(kw)
        sig = pk.sig(tr)
        self.counters["local_sig_nodes"] += size(tr)      # charged per query, independent of cache state
        ess = essential(sig, kw)
        self.counters["projection_steps"] += kw
        return written, tr, sig, ess

    def class_key(self, t):
        """Ambient-independent semantic class key: essential atom names plus the projected function."""
        written, tr, sig, ess = self.analyse(t)
        mp = {w: 0 for w in range(len(written))}
        for j, e in enumerate(ess):
            mp[e] = j
        t4 = rebuild(tr, mp) if len(ess) <= 4 else None
        if t4 is None:
            return (tuple(written[e] for e in ess), sig)
        return (tuple(written[e] for e in ess), self.pk4.sig(t4))

    # -- exact lookup -----------------------------------------------------------------------
    def lookup(self, t):
        """Minimum representative of t's class within the depth bound, or None (bounded miss). Returns (term|None, k)."""
        self.counters["queries"] += 1
        written, tr, sig, ess = self.analyse(t)
        k = len(ess)
        if k > self.bound:
            self.counters["bounded_misses"] += 1
            return None, k
        mp = {w: 0 for w in range(len(written))}
        for j, e in enumerate(ess):
            mp[e] = j
        t4 = rebuild(tr, mp)
        if len(self.pk4.cache) > CACHE_LIMIT:
            self.pk4 = Packed(4)
        s4 = self.pk4.sig(t4)
        self.counters["local_sig_nodes"] += size(t4)
        self.counters["lookups"] += 1
        rep = self.table.best.get(s4)
        if rep is None:
            self.counters["lookup_misses"] += 1
            return None, k
        back = {j: written[e] for j, e in enumerate(ess)}
        for j in range(k, 4):
            back[j] = written[ess[0]]
        out = rebuild(rep, back)
        # verification: fresh local signature of the reconstruction (rep atoms are a subset of the written atoms)
        m = {a: i for i, a in enumerate(written)}
        pk = self._pk(len(written))
        ok = pk.sig(rebuild(out, m)) == sig
        self.counters["verify_nodes"] += size(out)
        if not ok:
            raise AssertionError("local lookup reconstruction is inequivalent")
        self.counters["hits"] += 1
        return out, k

    def improve(self, a, cost=None):
        """Bottom-up peephole with local exact lookups. Returns the improved term or None."""
        c = self.counters

        def go(t):
            if t[0] == ATOM:
                return t
            t2 = neg(go(t[1])) if t[0] == NOT else binop(t[0], go(t[1]), go(t[2]))
            rep, _k = self.lookup(t2)
            if rep is not None and size(rep) < size(t2):
                c["improvements"] += 1
                return rep
            return t2

        before = {k: c[k] for k in ("lookups", "local_sig_nodes", "verify_nodes", "projection_steps")}
        out = go(a)
        if cost is not None:
            cost.lookups += c["lookups"] - before["lookups"]
            cost.sig_evals += (c["local_sig_nodes"] - before["local_sig_nodes"]) + (c["projection_steps"] - before["projection_steps"])
            cost.checks += c["verify_nodes"] - before["verify_nodes"]
        return out if size(out) < size(a) else None


# ---- evaluator side (independent of LocalSupport: its own packed instances plus scalar spot checks) ----

import random  # noqa: E402
from terms import STATES, truth  # noqa: E402

_EVAL_PK = {}


def evaluator_equivalent(t, a, rng=None, samples=256):
    """Evaluator: equal packed signatures over the union of written atoms (own instances), plus scalar `truth` on random
    worlds drawn independently. Returns True only if both agree."""
    written = sorted(atoms_of(t) | atoms_of(a))
    kw = len(written)
    m = {x: i for i, x in enumerate(written)}
    pk = _EVAL_PK.get(kw)
    if pk is None or len(pk.cache) > CACHE_LIMIT:
        pk = _EVAL_PK[kw] = Packed(kw)
    if pk.sig(rebuild(t, m)) != pk.sig(rebuild(a, m)):
        return False
    rng = rng or random.Random(0)
    top = max(written) + 1
    for _ in range(samples):
        w = [STATES[0]] * top
        for x in written:
            w[x] = STATES[rng.randrange(4)]
        if truth(t, w) != truth(a, w):
            return False
    return True
