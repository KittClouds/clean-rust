"""WP-C: discovery arms. Each arm receives a target term and returns an equivalent term, with cost accounting.

Task: given target T (4 atoms, size 6..9), return a term equivalent to T of minimal size.

Arms (names follow the run plan where a counterpart exists; the receipt states the gaps):
- C1 flat: matched-budget flat expanded search. No rules, no memory between tasks; builds an unpruned census up to
  size(T) and stops (incomplete) if the cumulative construction count exceeds the declared per-task cap.
- C2 exact memo: persistent exact semantic table (signature dedup), extraction by signature. Strong comparator.
- C3 supplied laws: the seven textbook shrinking laws, applied by the identical normalizer. Possession control.
- C4 self laws: rules acquired from the learner's own unpruned census (depth K_LEARN), applied by the normalizer.
- C5 self laws + table: persistent semantic table pruned by the self-acquired rules; rebuilt when rules change.

Oracle: exact minimal size from a full semantic census to ORACLE_DEPTH. Built once, reported as a declared
instrument, never read by any learner arm.

Every returned term is checked by the independent scalar evaluator. A wrong output is counted, not hidden.
"""
from census import Census, check, learn
from gen import supplied_laws
from terms import ATOM, AND, NOT, OR, binop, matches, neg, size, substitute

V = 4
K_LEARN = 7          # acquisition census depth, declared before the screen
C1_CAP = 20_000      # per-task construction cap for the flat arm, declared before the screen
ORACLE_DEPTH = 9


class Ops:
    """constructions: census candidate builds (including rebuilds); matches: rule-match attempts;
    checks: scalar world evaluations (equivalence checks and rule checks)."""

    def __init__(self):
        self.constructions = 0
        self.matches = 0
        self.checks = 0

    def add(self, other):
        self.constructions += other.constructions
        self.matches += other.matches
        self.checks += other.checks

    def total(self):
        return self.constructions + self.matches + self.checks

    def as_dict(self):
        return {"constructions": self.constructions, "matches": self.matches, "checks": self.checks, "total": self.total()}


def rewrite_root(t, rules, ops):
    """Applies the first rule whose left side matches the root. Returns the rewritten term or None."""
    for l, r in rules:
        if size(l) > size(t):
            continue
        ops.matches += 1
        for env in matches(l, t, {}):
            return substitute(r, env)
    return None


def normalize(t, rules, ops):
    """Shrinking normal form. Children first, then the root until no rule applies; each rewrite strictly shrinks
    the term (every rule has size(rhs) < size(lhs)), so the process terminates."""
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        t = neg(normalize(t[1], rules, ops))
    else:
        t = binop(t[0], normalize(t[1], rules, ops), normalize(t[2], rules, ops))
    rewritten = rewrite_root(t, rules, ops)
    if rewritten is None:
        return t
    return normalize(rewritten, rules, ops)


def equivalent(a, b, ws, ops):
    ops.checks += len(ws)
    return check(a, b, ws)


class Oracle:
    """Exact minimal sizes. Declared instrument: a full semantic census to ORACLE_DEPTH."""

    def __init__(self):
        self.census = Census(V, semantic=True)
        self.census.extend_to(ORACLE_DEPTH)
        self.sig = self.census.signature
        self.ws = self.census.ws
        self.constructions = self.census.total_constructed()

    def min_size(self, t):
        hit = self.census.find_min(self.sig(t))
        return None if hit is None else size(hit)


class C1Flat:
    name = "C1-flat"

    def solve(self, t, sig, ops):
        c = Census(V, semantic=False)
        spent = 0
        for n in range(2, size(t) + 1):
            spent += c.extend_to(n)
            if spent > C1_CAP:
                ops.constructions += spent
                return None
        ops.constructions += spent
        return c.find_min(sig(t))


class C2Memo:
    name = "C2-exact-memo"

    def __init__(self):
        self.table = Census(V, semantic=True)

    def solve(self, t, sig, ops):
        ops.constructions += self.table.extend_to(size(t))
        return self.table.find_min(sig(t))


class C3Supplied:
    name = "C3-supplied-laws"

    def __init__(self):
        self.rules = list(supplied_laws())

    def solve(self, t, sig, ops):
        return normalize(t, self.rules, ops)


class C4SelfLaws:
    name = "C4-self-laws"

    def __init__(self):
        self.rules = []

    def solve(self, t, sig, ops):
        return normalize(t, self.rules, ops)


class C5SelfLawsTable:
    name = "C5-self-laws-table"

    def __init__(self):
        self.rules = []
        self.table = Census(V, rules=(), semantic=True)

    def rebuild(self, rules):
        """Rule change: the pruned table is invalid and is rebuilt. The rebuild is not free."""
        self.rules = list(rules)
        self.table = Census(V, rules=self.rules, semantic=True)

    def solve(self, t, sig, ops):
        ops.constructions += self.table.extend_to(size(t))
        return self.table.find_min(sig(t))


def acquire(acq, prior_rules, ws, sig, ops, source):
    """Acquires rules from the learner's unpruned census of depth K_LEARN. Returns (rules, diag)."""
    ops.constructions += acq.extend_to(K_LEARN)
    rules, diag, _added, _rejected = learn(acq.levels, ws, key=sig, prior=prior_rules, source=source)
    ops.checks += diag["scalar_checks"]
    return rules, diag


def experience_levels(pairs):
    """Terms the learner has itself produced: each answered target, its own answer, and all their subterms.
    Returned as size-indexed lists so that learn() can propose equalities among them."""
    seen = set()
    stack = []
    for t, out in pairs:
        stack.append(t)
        stack.append(out)
    while stack:
        x = stack.pop()
        if x in seen:
            continue
        seen.add(x)
        if x[0] != ATOM:
            stack.extend(x[1:])
    by_size = {}
    for x in seen:
        by_size.setdefault(size(x), []).append(x)
    top = max(by_size) if by_size else 0
    return [sorted(by_size.get(n, [])) for n in range(top + 1)]


def acquire_mixed(acq, pairs, prior_rules, ws, sig, ops, provenance, rule_source):
    """Census-derived rules first (enumerative self-experience), then experience-derived rules from the learner's
    own answers. Each new rule is recorded in rule_source with its family. Returns (rules, diagnostics)."""
    ops.constructions += acq.extend_to(K_LEARN)
    census_rules, d1, added1, _ = learn(acq.levels, ws, key=sig, prior=prior_rules, source="census")
    for l, r, _src in added1:
        rule_source.setdefault((l, r), "census")
    exp_lv = experience_levels(pairs) if pairs else []
    if exp_lv:
        exp_rules, d2, added2, _ = learn(exp_lv, ws, key=sig, prior=census_rules, source="experience", skip_redex=False)
    else:
        exp_rules, d2, added2 = census_rules, {"proposals": 0, "added": 0, "rejected_by_checker": 0, "scalar_checks": 0}, []
    for l, r, _src in added2:
        rule_source.setdefault((l, r), "experience")
    ops.checks += d1["scalar_checks"] + d2["scalar_checks"]
    diag = {
        "provenance": provenance,
        "census_added": d1["added"],
        "experience_added": d2["added"],
        "rejected_by_checker": d1["rejected_by_checker"] + d2["rejected_by_checker"],
        "scalar_checks": d1["scalar_checks"] + d2["scalar_checks"],
        "experience_pairs": len(pairs),
        "experience_terms": sum(len(x) for x in exp_lv),
    }
    return exp_rules, diag


def solve_checked(arm, t, ws, sig, ops, oracle_size):
    """Runs an arm on one target and checks the answer. Returns a per-task record."""
    out = arm.solve(t, sig, ops)
    if out is None:
        return {"status": "incomplete", "correct": None, "size": None, "minimal": False, "oracle": oracle_size, "out": None}
    ok = equivalent(t, out, ws, ops)
    return {
        "status": "answered",
        "correct": ok,
        "size": size(out),
        "minimal": ok and size(out) == oracle_size,
        "oracle": oracle_size,
        "out": out,  # the term itself; the driver strips it before recording
    }
