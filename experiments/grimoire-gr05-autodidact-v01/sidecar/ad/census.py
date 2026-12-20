"""Size-bounded census of terms, rule acquisition from the learner's own census, and cost accounting.

Census: level k holds the retained terms of size k. A candidate of size k is built from size k-1 (negation)
or from two smaller levels (binary). A candidate containing a left side of an acquired rule is pruned:
it is a redex, so its normal form is already in the census.

Census is incremental: extend_to(k) builds only the levels not yet built, and the cost of each level is
recorded as it is built (constructions). A rule change invalidates the pruned census; it must be rebuilt, and
the rebuild is charged again. This is the "rebuild descendants" cost.

Acquisition: terms are grouped by semantic signature; within a group, a larger term is proposed to rewrite
to a smaller one whose occurrence multiset is contained in its own (rank-decreasing, so safe under any
substitution). Every proposal is checked by the independent scalar evaluator on every world before it is
added. Rejections are counted.
"""
import itertools
from collections import Counter, defaultdict

from terms import ATOM, AND, OR, atom, binop, contains_redex, index, neg, occ, redex, signature_maker, size, truth


class Census:
    def __init__(self, v, rules=(), semantic=False):
        self.v = v
        self.rules = list(rules)
        self.semantic = semantic
        self.ws, self.signature = signature_maker(v)
        self.idx = index(self.rules)
        self.levels = [[], [atom(i) for i in range(v)]]
        self.seen = {self.signature(t) for t in self.levels[1]}
        self.best = {}  # signature -> smallest retained term (levels are built in size order)
        for t in self.levels[1]:
            self.best.setdefault(self.signature(t), t)
        self.constructed = [0, v]
        self.retained = [0, v]

    @property
    def depth(self):
        return len(self.levels) - 1

    def extend_to(self, k):
        """Builds levels up to size k. Returns the constructions spent on this call."""
        spent = 0
        for n in range(self.depth + 1, k + 1):
            cand = {neg(t) for t in self.levels[n - 1]}
            for i in range(1, (n - 1) // 2 + 1):
                j = n - 1 - i
                pairs = itertools.combinations_with_replacement(self.levels[i], 2) if i == j else itertools.product(self.levels[i], self.levels[j])
                for a, b in pairs:
                    cand.add(binop(AND, a, b))
                    cand.add(binop(OR, a, b))
            retained = []
            for t in sorted(cand):
                if redex(t, self.idx):
                    continue
                s = self.signature(t)
                if self.semantic and s in self.seen:
                    continue
                retained.append(t)
                self.seen.add(s)
                self.best.setdefault(s, t)
            self.levels.append(retained)
            self.constructed.append(len(cand))
            self.retained.append(len(retained))
            spent += len(cand)
        return spent

    def rows(self):
        out = []
        for n in range(1, self.depth + 1):
            out.append({"size": n, "constructed": self.constructed[n], "retained": self.retained[n]})
        return out

    def total_constructed(self):
        return sum(self.constructed)

    def find_min(self, s):
        """Smallest retained term with signature s, or None."""
        return self.best.get(s)


def census(v, budget, rules=(), semantic=False):
    """Compatibility wrapper used by the parity tests: returns (levels, rows, signature)."""
    c = Census(v, rules, semantic)
    c.extend_to(budget)
    return c.levels, c.rows(), c.signature


def propose(levels, key):
    """Rank-decreasing equalities between terms with the same key. key maps a term to its group label."""
    groups = defaultdict(list)
    for level in levels:
        for t in level:
            groups[key(t)].append(t)
    proposals = []
    for group in groups.values():
        group.sort(key=lambda t: (size(t), t))
        for l in group:
            for r in group:
                if size(r) >= size(l):
                    break
                if not (Counter(occ(r)) - Counter(occ(l))):
                    proposals.append((l, r))
                    break
    return proposals


def check(l, r, ws):
    """Independent scalar check: the two sides agree on every world."""
    for w in ws:
        if truth(l, w) != truth(r, w):
            return False
    return True


def learn(levels, ws, key, prior=(), source="", skip_redex=True):
    """Acquires rules from terms. Returns (rules, diagnostics, added, rejected). Each rule carries provenance.

    skip_redex=True (census enumeration): a proposal whose left side contains a redex is dropped, since that term is
    not in normal form and its normal form is already in the census. skip_redex=False (experience): the left side
    may be reducible, because the experience is a gap the current rules did not close. Soundness is the same
    either way: every rule is checked by the independent evaluator."""
    proposals = propose(levels, key)
    idx = index(prior)
    added = []
    rejected = []
    checked = 0
    for l, r in sorted(proposals, key=lambda lr: (size(lr[0]), size(lr[1]), lr)):
        if (l, r) in idx[l[0]]:
            continue  # already held (prior or added in this pass): not a new rule, no check cost
        if skip_redex and contains_redex(l, idx):
            continue
        ok = check(l, r, ws)
        checked += len(ws)
        if not ok:
            rejected.append((l, r))
            continue
        idx[l[0]].append((l, r))
        added.append((l, r, source))
    rules = list(prior) + [(l, r) for l, r, _ in added]
    diag = {
        "proposals": len(proposals),
        "added": len(added),
        "rejected_by_checker": len(rejected),
        "scalar_checks": checked,
        "provenance": source,
    }
    return rules, diag, added, rejected
