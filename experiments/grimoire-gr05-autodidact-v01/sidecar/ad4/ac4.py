"""AD-DF-04 bracketing-independent (associative-commutative) matching, gap finding and learning.

Internal terms are flattened: (op, (arg, ...)) with the same operator never nested and arguments sorted, so a&(b&c) and
(a&b)&c are one object. Sizes are those of any binary tree for the term. Tasks and laws stay binary at the boundary.
  match      a rule rooted at & or | may match any sub-multiset of a node's arguments; the rest is carried along.
             A variable may bind a group of several arguments.
  gaps       Local8 is asked about sub-multisets of a node's arguments, not only about written subtrees; the law is learned
             from the smallest region that yields the best saving, so it carries no context operand.
  canonical  least form over atom renamings of the flattened term: exact for renaming, operand order and bracketing.
Candidate generation, verification, recheck and the census7 bootstrap are the existing code.
"""
import itertools
import pathlib
import sys
from collections import defaultdict
from functools import lru_cache
from math import factorial

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import learner4  # noqa: E402,F401  (sets the module path)
from au import generalizations  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402
from pattern import Cost, shrinking  # noqa: E402
from terms import ATOM, NOT, binop, fmt, size  # noqa: E402

MAX_ARGS = 10          # sub-multiset search cap per node (2^10 regions); wider nodes are searched by pairs and triples
CANON_CAP = 50_000


# ------------------------------------------------------------------------------------------------ flattened terms
def mk(op, args):
    out = []
    for a in args:
        if a[0] == op:
            out.extend(a[1])
        else:
            out.append(a)
    return out[0] if len(out) == 1 else (op, tuple(sorted(out)))


@lru_cache(maxsize=1 << 17)
def flat(t):
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        return (NOT, flat(t[1]))
    return mk(t[0], (flat(t[1]), flat(t[2])))


@lru_cache(maxsize=1 << 17)
def tree(n):
    """A binary tree for a flattened term (right comb over sorted arguments)."""
    if n[0] == ATOM:
        return n
    if n[0] == NOT:
        return (NOT, tree(n[1]))
    out = tree(n[1][-1])
    for a in reversed(n[1][:-1]):
        out = binop(n[0], tree(a), out)
    return out


@lru_cache(maxsize=1 << 17)
def nsize(n):
    if n[0] == ATOM:
        return 1
    if n[0] == NOT:
        return 1 + nsize(n[1])
    return sum(map(nsize, n[1])) + len(n[1]) - 1


def rename(n, m):
    if n[0] == ATOM:
        return (ATOM, m[n[1]])
    if n[0] == NOT:
        return (NOT, rename(n[1], m))
    return (n[0], tuple(sorted(rename(a, m) for a in n[1])))


@lru_cache(maxsize=1 << 15)
def canon(n):
    """(least renaming of n, pairs label -> name). Atoms are first split by the operator paths of their occurrences."""
    occ = defaultdict(list)

    def walk(x, path):
        if x[0] == ATOM:
            occ[x[1]].append(path)
        elif x[0] == NOT:
            walk(x[1], path + (NOT,))
        else:
            for a in x[1]:
                walk(a, path + (x[0], nsize(a)))

    walk(n, ())
    cells = defaultdict(list)
    for a, ps in occ.items():
        cells[tuple(sorted(ps))].append(a)
    groups = [sorted(cells[k]) for k in sorted(cells)]
    total = 1
    for g in groups:
        total *= factorial(len(g))
    if total > CANON_CAP:
        raise ValueError(f"{total} renamings exceed {CANON_CAP}")
    best = None
    for choice in itertools.product(*(itertools.permutations(g) for g in groups)):
        order = [a for g in choice for a in g]
        c = rename(n, {a: i for i, a in enumerate(order)})
        if best is None or c < best[0]:
            best = (c, tuple(enumerate(order)))
    return best


# ------------------------------------------------------------------------------------------------ matching
def _take(args, sub):
    """args minus the multiset sub, or None."""
    out = list(args)
    for x in sub:
        if x not in out:
            return None
        out.remove(x)
    return tuple(out)


def _args(op, pargs, sargs, env, exact):
    """Yields (env, leftover). Compound pattern arguments first, then bound variables, then free ones."""
    comp = next((i for i, p in enumerate(pargs) if p[0] != ATOM), None)
    if comp is not None:
        p, rest = pargs[comp], pargs[:comp] + pargs[comp + 1:]
        for x in dict.fromkeys(sargs):
            for e in match(p, x, env):
                yield from _args(op, rest, _take(sargs, (x,)), e, exact)
        return
    if not pargs:
        if not (exact and sargs):
            yield env, sargs
        return
    b = next((i for i, p in enumerate(pargs) if p[1] in env), None)
    if b is not None:
        v = env[pargs[b][1]]
        left = _take(sargs, v[1] if v[0] == op else (v,))
        if left is not None:
            yield from _args(op, pargs[:b] + pargs[b + 1:], left, env, exact)
        return
    v, rest = pargs[0][1], pargs[1:]
    for k in range(len(sargs) if exact and not rest else 1, len(sargs) - len(rest) + 1):
        for sub in dict.fromkeys(itertools.combinations(sargs, k)):
            yield from _args(op, rest, _take(sargs, sub), {**env, v: mk(op, sub)}, exact)


def match(p, s, env):
    if p[0] == ATOM:
        if p[1] in env:
            if env[p[1]] == s:
                yield env
        else:
            yield {**env, p[1]: s}
    elif p[0] == s[0]:
        if p[0] == NOT:
            yield from match(p[1], s[1], env)
        elif len(p[1]) <= len(s[1]):
            for e, _ in _args(p[0], p[1], s[1], env, True):
                yield e


def subst(n, env):
    if n[0] == ATOM:
        return env[n[1]]
    if n[0] == NOT:
        return (NOT, subst(n[1], env))
    return mk(n[0], [subst(a, env) for a in n[1]])


class Rules:
    def __init__(self, laws):
        """laws: binary (l, r) pairs; index i is kept for lineage."""
        self.by = defaultdict(list)
        for i, (l, r) in enumerate(laws):
            fl = flat(l)
            self.by[fl[0]].append((fl, flat(r), i, nsize(fl)))

    def root(self, n, cost):
        for l, r, i, sz in self.by.get(n[0], ()):
            if sz > nsize(n):
                continue
            cost.matches += 1
            if n[0] == NOT:
                for e in match(l[1], n[1], {}):
                    return subst(r, e), i
            else:
                if len(l[1]) > len(n[1]):
                    continue
                for e, left in _args(n[0], l[1], n[1], {}, False):
                    return mk(n[0], (subst(r, e),) + left), i
        return None

    def nf(self, n, cost, fired=None):
        if n[0] == ATOM:
            return n
        n = (NOT, self.nf(n[1], cost, fired)) if n[0] == NOT else mk(n[0], [self.nf(a, cost, fired) for a in n[1]])
        hit = self.root(n, cost) if n[0] != ATOM else None
        if hit is None:
            return n
        if fired is not None:
            fired.append(hit[1])
        return self.nf(hit[0], cost, fired)


# ------------------------------------------------------------------------------------------------ Local8 over regions
def improve(sup, n, cost, pairs=None):
    """Bottom-up exact local improvement over argument regions. Appends (region, replacement) pairs. Flattened in and out."""
    def region(x):
        before = {k: sup.counters[k] for k in ("lookups", "local_sig_nodes", "verify_nodes", "projection_steps")}
        rep, _ = sup.lookup(tree(x))
        cost.lookups += sup.counters["lookups"] - before["lookups"]
        cost.sig_evals += sum(sup.counters[k] - before[k] for k in ("local_sig_nodes", "projection_steps"))
        cost.checks += sup.counters["verify_nodes"] - before["verify_nodes"]
        return None if rep is None or size(rep) >= nsize(x) else flat(rep)

    def go(x):
        if x[0] == ATOM:
            return x
        x = (NOT, go(x[1])) if x[0] == NOT else mk(x[0], [go(a) for a in x[1]])
        while x[0] != ATOM:
            best = None
            if x[0] == NOT:
                r = region(x)
                best = r and (nsize(x) - nsize(r), x, r, ())
            else:
                n_args = len(x[1])
                for k in range(2, n_args + 1) if n_args <= MAX_ARGS else (2, 3):
                    for sub in dict.fromkeys(itertools.combinations(x[1], k)):
                        s = mk(x[0], sub)
                        r = region(s)
                        if r is not None and (best is None or nsize(s) - nsize(r) > best[0]):
                            best = (nsize(s) - nsize(r), s, r, _take(x[1], sub))
            if not best:
                return x
            if pairs is not None:
                pairs.append((best[1], best[2]))
            x = mk(x[0], (best[2],) + best[3]) if best[3] else best[2]
        return x

    out = go(n)
    return out if nsize(out) < nsize(n) else None


# ------------------------------------------------------------------------------------------------ learner
class ACLearner(Learner3):
    """census7 bootstrap + verified generalisation, all modulo associativity and commutativity."""

    def __init__(self, support, seed=0, gap_uses_learned=True, experience=True):
        self.rules = self.census_rules = None
        super().__init__(M3["exp" if experience else "census"], support, seed=seed, gap_uses_learned=gap_uses_learned)

    def _rebuild(self):
        super()._rebuild()
        self.rules = Rules([(x["l"], x["r"]) for x in self.laws])
        self.census_rules = Rules([(x["l"], x["r"]) for x in self.laws if x["family"] == "census"])

    def step(self, t):
        self.tasks_seen += 1
        fired, pairs = [], []
        a = (self.rules if self.gap_uses_learned else self.census_rules).nf(canon(flat(t))[0], self.acq, fired)
        if improve(self.support, a, self.acq, pairs) is None:
            return None
        gid = len(self.gaps)
        self.gaps.append({"id": gid, "at_task": self.tasks_seen, "residual": fmt(tree(a)), "parent_rewrites": sorted(set(fired))})
        self.stats["gaps"] += 1
        n0 = len(self.laws)
        for s, r in pairs:
            touched = []
            bs, br = tree(s), tree(r)
            for L, R, info in generalizations(bs, br, self.mode.gen, self.acq):
                rec = self.pool.get((L, R))
                if rec is None:
                    rec = self.pool[(L, R)] = self._evaluate_candidate(L, R, bs, br, info, gid)
                rec["support"].add(gid)
                touched.append((L, R))
            self._adopt(touched, gid)
        for x in self.laws[n0:]:
            x["lineage"]["parent_rewrites_of_gap"] = sorted(set(fired))
        return gid

    def _adopt(self, touched, gid):
        for key in sorted(set(touched), key=lambda k: (size(k[0]), size(k[1]), k)):
            rec = self.pool[key]
            if rec["adopted"] or rec["status"] != "valid" or not shrinking(*key):
                continue
            L, R = key
            rec["adopted"] = True
            if nsize(self.rules.nf(flat(L), self.acq)) <= size(R):
                self.stats["subsumed"] += 1
                continue
            self.laws.append({"l": L, "r": R, "family": "experience-ac", "lineage": {"first_gap": rec["first_gap"], "adopted_at_gap": gid}})
            self.stats["adopted"] += 1
            self._rebuild()


def answer(rules, t, cost, sup=None):
    """Normal form of a task in the caller's atom names. With sup, also spends Local8 over regions at inference."""
    c, pairs = canon(flat(t))
    a = rules.nf(c, cost)
    for _ in range(4 if sup else 0):
        b = improve(sup, a, cost)
        if b is None:
            break
        a = rules.nf(b, cost)
    return tree(rename(a, dict(pairs)))
