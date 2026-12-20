"""AD-DF-02 patterns: typed parameters, canonical identity, shrinking normalisation with cost accounting.

Variable encoding (atoms double as pattern variables, as in AD-DF-01):
- untyped variable: index < 100; binds any subterm;
- typed variable: index = 100 * (kind + 1) + n, kind in {0 atom, 1 not, 2 and, 3 or}; binds only a subterm whose
  root has that kind. A typed rule is a restriction of the untyped rule, so universal validity of the untyped
  dense form is what is verified.
"""
import itertools
from collections import Counter, defaultdict

from terms import ATOM, NOT, binop, neg, occ, size, substitute


class Cost:
    """Operation counters. They are different units and are never summed into one number by this code."""

    FIELDS = ("constructions", "matches", "lookups", "sig_evals", "checks", "candidates")

    def __init__(self):
        for f in self.FIELDS:
            setattr(self, f, 0)

    def add(self, other):
        for f in self.FIELDS:
            setattr(self, f, getattr(self, f) + getattr(other, f))
        return self

    def as_dict(self):
        return {f: getattr(self, f) for f in self.FIELDS}


def is_typed(i):
    return i >= 100


def kind_of(i):
    return (i // 100) - 1


def matches2(p, t, env):
    """Like terms.matches, with typed variables."""
    if p[0] == ATOM:
        i = p[1]
        if i >= 100 and t[0] != kind_of(i):
            return
        if i in env:
            if env[i] == t:
                yield env
        else:
            yield {**env, i: t}
        return
    if p[0] != t[0]:
        return
    if p[0] == NOT:
        yield from matches2(p[1], t[1], env)
        return
    orders = ((t[1], t[2]), (t[2], t[1])) if t[1] != t[2] else ((t[1], t[2]),)
    for a, b in orders:
        for e in matches2(p[1], a, env):
            yield from matches2(p[2], b, e)


def variables(t, out=None):
    out = [] if out is None else out
    if t[0] == ATOM:
        if t[1] not in out:
            out.append(t[1])
    else:
        for c in t[1:]:
            variables(c, out)
    return out


def rebuild(t, m):
    """Renames variables by the map m and restores sorted binary operands."""
    if t[0] == ATOM:
        return (ATOM, m[t[1]])
    if t[0] == NOT:
        return neg(rebuild(t[1], m))
    return binop(t[0], rebuild(t[1], m), rebuild(t[2], m))


def _assign(order):
    """New indices for variables listed in `order`: untyped get 0.., typed get 100*(kind+1)+rank."""
    m, untyped, typed = {}, 0, Counter()
    for v in order:
        if is_typed(v):
            k = kind_of(v)
            m[v] = 100 * (k + 1) + typed[k]
            typed[k] += 1
        else:
            m[v] = untyped
            untyped += 1
    return m


def canonical(L, R):
    """Canonical identity of a rule up to variable renaming and operand order. Exhaustive for up to 5 variables,
    first-occurrence fixpoint beyond that (flagged by canonical_exact)."""
    vs = variables(L)
    for v in variables(R):
        if v not in vs:
            vs.append(v)
    if len(vs) <= 5:
        best = None
        for perm in itertools.permutations(vs):
            m = _assign(perm)
            cand = (rebuild(L, m), rebuild(R, m))
            if best is None or cand < best:
                best = cand
        return best
    cur = (L, R)
    for _ in range(4):
        m = _assign(variables(cur[0]) + [v for v in variables(cur[1]) if v not in variables(cur[0])])
        nxt = (rebuild(cur[0], m), rebuild(cur[1], m))
        if nxt == cur:
            break
        cur = nxt
    return cur


def canonical_exact(L, R):
    return len(set(variables(L)) | set(variables(R))) <= 5


def dense(L, R):
    """Dense untyped form for universal verification: variables renumbered 0..k-1 (types dropped)."""
    vs = variables(L)
    m = {v: i for i, v in enumerate(vs)}
    return rebuild(L, m), rebuild(R, m), len(vs)


def shrinking(L, R):
    """Resource safety: strictly smaller, and every variable occurrence on the right is available on the left."""
    return size(R) < size(L) and not (Counter(occ(R)) - Counter(occ(L)))


def index_rules(rules):
    idx = defaultdict(list)
    for l, r in rules:
        idx[l[0]].append((l, r))
    return idx


def rewrite_root(t, idx, cost):
    for l, r in idx.get(t[0], ()):
        if size(l) > size(t):
            continue
        cost.matches += 1
        for env in matches2(l, t, {}):
            return substitute(r, env)
    return None


def normalize2(t, idx, cost):
    """Shrinking normal form with typed rules. Children first, then root rewriting, until no rule applies."""
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        t = neg(normalize2(t[1], idx, cost))
    else:
        t = binop(t[0], normalize2(t[1], idx, cost), normalize2(t[2], idx, cost))
    out = rewrite_root(t, idx, cost)
    if out is None:
        return t
    return normalize2(out, idx, cost)
