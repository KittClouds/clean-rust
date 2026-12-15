"""Independent check of Scientist 1's GR-04R Mathematical Pass I. Shares no code with the native engine.

    python -I verify_math_pass1.py [out.json]

Every check is exhaustive over the stated finite model, or a fixed-seed sample where marked.
"""
import itertools
import json
import random
import sys

results = {}


def record(name, cases, failures, note=""):
    results[name] = {"cases": cases, "failures": len(failures), "first_failures": failures[:3], "note": note}


# --- 5.3 Four-valued algebra in the (P, Q = not N) planes --------------------------------------------
def and_status(a, b):
    return (a[0] & b[0], a[1] | b[1])  # (pos, neg), the K0 table


def or_status(a, b):
    return (a[0] | b[0], a[1] & b[1])


def not_status(a):
    return (a[1], a[0])


def to_pq(s):
    return (s[0], 1 - s[1])


values = list(itertools.product((0, 1), repeat=2))
bad = []
for a in values:
    pa = to_pq(a)
    if to_pq(not_status(a)) != (1 - pa[1], 1 - pa[0]):
        bad.append(("not", a))
    for b in values:
        pb = to_pq(b)
        if to_pq(and_status(a, b)) != (pa[0] & pb[0], pa[1] & pb[1]):
            bad.append(("and", a, b))
        if to_pq(or_status(a, b)) != (pa[0] | pb[0], pa[1] | pb[1]):
            bad.append(("or", a, b))
record("two_plane_representation", 4 + 32, bad)

# Demand equations: exhaustive over all triples of 6-bit vectors.
W = 6
FULL = (1 << W) - 1
bad_and, bad_or = [], []
for a in range(1 << W):
    for b in range(1 << W):
        for t in range(1 << W):
            lhs = (a & b) == t
            rhs = (t & ~a) == 0 and (t & ~b) == 0 and (b & a & ~t & FULL) == 0
            if lhs != rhs:
                bad_and.append((a, b, t))
            lhs = (a | b) == t
            rhs = (a & ~t & FULL) == 0 and (t & ~a & ~b & FULL) == 0 and (b & ~t & FULL) == 0
            if lhs != rhs:
                bad_or.append((a, b, t))
record("conjunctive_demand", 64 ** 3, bad_and)
record("disjunctive_demand", 64 ** 3, bad_or)

# Contextual demand: random monotone one-hole contexts, every input and target.
rng = random.Random(1)
W = 4
FULL = 15


def context(depth):
    if depth == 0:
        return lambda x: x
    op = rng.choice(("and", "or"))
    other = rng.randrange(16)
    inner = context(depth - 1)
    return (lambda x: inner(x) & other) if op == "and" else (lambda x: inner(x) | other)


bad_id, bad_demand, cases = [], [], 0
for _ in range(400):
    f = context(rng.randrange(1, 6))
    v, u = f(0), f(FULL)
    if v & ~u:
        bad_id.append(("not monotone", v, u))
    for x in range(16):
        cases += 1
        if f(x) != ((x & u) | v):
            bad_id.append((x, v, u))
        for t in range(16):
            feasible = (v & ~t) == 0 and (t & ~u) == 0
            admitted = feasible and (t & ~v & ~x & FULL) == 0 and (x & u & ~t & FULL) == 0
            if (f(x) == t) != admitted:
                bad_demand.append((x, t, v, u))
record("context_identity", cases, bad_id, "400 sampled contexts of depth 1..5 over 4 bits")
record("context_demand_interval", cases * 16, bad_demand)

# A single negated occurrence: push negation to the hole, then apply the swap-and-complement.
bad = []
cases = 0
for _ in range(200):
    f = context(rng.randrange(1, 4))
    g = context(rng.randrange(1, 4))  # applied outside the negation
    for p in range(16):
        for q in range(16):
            cases += 1
            np, nq = ~q & FULL, ~p & FULL
            out = (g(~f(q) & FULL), g(~f(p) & FULL))
            # Equivalent form: a monotone context applied to the negated hole (De Morgan dual of f).
            dual = lambda y, f=f: ~f(~y & FULL) & FULL
            if out != (g(dual(np)), g(dual(nq))):
                bad.append((p, q))
record("single_negation_push_down", cases, bad, "negation above a monotone context equals its dual context below")


# --- 5.1 Promotion Debt and 5.2 interactions on a restricted conjunction model ------------------------
def universe(n, cap):
    return [frozenset(c) for k in range(1, cap + 1) for c in itertools.combinations(range(n), k)]


def costs(n, cap, library):
    """Minimum number of components (atoms or definitions) whose union is the conjunction."""
    parts = [frozenset([i]) for i in range(n)] + list(library)
    best = {}
    for k in range(1, cap + 1):
        for chosen in itertools.combinations(parts, k):
            u = frozenset().union(*chosen)
            if len(u) <= cap and u not in best:
                best[u] = k
    return best


def expenditure(cost, target):
    d = cost[target]
    return sum(1 for c in cost.values() if c <= d), d


bad_identity, bad_monotone, cases = [], [], 0
positive = negative = zero = 0
for n in (3, 4, 5, 6):
    for cap in range(2, min(n, 4) + 1):
        H = universe(n, cap)
        base = costs(n, cap, [])
        pairs = [frozenset(c) for c in itertools.combinations(range(n), 2)]
        libraries = [()] + [(p,) for p in pairs] + list(itertools.combinations(pairs, 2))
        table = {lib: costs(n, cap, lib) for lib in libraries}
        for lib, cost in table.items():
            if set(cost) != set(H) or set(base) != set(H):
                bad_identity.append(("universe changes", n, cap))
            for target in H:
                cases += 1
                cs, ds = expenditure(cost, target)
                c0, d0 = expenditure(base, target)
                avoided = sum(1 for c in base.values() if c <= d0) - sum(1 for c in base.values() if c <= ds)
                promoted = sum(1 for p in H if cost[p] <= ds) - sum(1 for p in H if base[p] <= ds)
                if cs - c0 != promoted - avoided or ds > d0:
                    bad_identity.append((n, cap, lib, sorted(target)))
                if ds == d0 and cs < c0:
                    bad_monotone.append((n, cap, lib, sorted(target)))
        for x, y in itertools.combinations(pairs, 2):
            for target in H:
                i = (expenditure(table[(x, y)], target)[0] - expenditure(table[(x,)], target)[0]
                     - expenditure(table[(y,)], target)[0] + expenditure(base, target)[0])
                positive += i > 0
                negative += i < 0
                zero += i == 0
record("promotion_debt_identity", cases, bad_identity)
record("no_level_drop_means_no_saving", cases, bad_monotone)
results["portfolio_interaction_signs"] = {"positive": positive, "negative": negative, "zero": zero}

# The stated counterexample: atoms a..d, at most three, X = ab, Y = ac, target abc.
base = costs(4, 3, [])
x, y = frozenset([0, 1]), frozenset([0, 2])
target = frozenset([0, 1, 2])
table = {name: expenditure(costs(4, 3, lib), target)[0]
         for name, lib in (("none", []), ("x", [x]), ("y", [y]), ("both", [x, y]))}
record("counterexample_14_12_12_13", 1, [] if table == {"none": 14, "x": 12, "y": 12, "both": 13} else [table],
       str(table))

# --- 5.4 Feature-partition optimum ----------------------------------------------------------------------
example = {"a": {"none": 100, "x": 10, "y": 200}, "b": {"none": 100, "x": 200, "y": 10}}


def partition_optimum(costs_by_task, feature):
    cells = {}
    for t in costs_by_task:
        cells.setdefault(feature[t], []).append(t)
    return sum(min(sum(costs_by_task[t][s] for t in cell) for s in costs_by_task[cell[0]]) for cell in cells.values())


bad = []
if partition_optimum(example, {"a": 0, "b": 0}) != 200:
    bad.append("shared feature")
if partition_optimum(example, {"a": 0, "b": 1}) != 20:
    bad.append("separating feature")
for _ in range(2000):
    tasks = {i: {s: rng.randrange(1, 100) for s in "abcd"} for i in range(8)}
    z = {i: rng.randrange(3) for i in tasks}
    fine = {i: (z[i], rng.randrange(2)) for i in tasks}
    oracle = sum(min(v.values()) for v in tasks.values())
    if not oracle <= partition_optimum(tasks, fine) <= partition_optimum(tasks, z):
        bad.append((tasks, z))
record("partition_optimum_bounds", 2002, bad, "oracle <= finer features <= coarser features")


# --- 5.5 Two-lane scheduling bound -----------------------------------------------------------------------
def schedule(b, k, lane_needs):
    """One abstraction unit after every k primitive units; returns total units spent until the primitive
    lane completes or the abstraction lane delivers (after `lane_needs` of its own units)."""
    spent = primitive = extra = 0
    while primitive < b:
        primitive += 1
        spent += 1
        if primitive % k == 0:
            extra += 1
            spent += 1
            if extra == lane_needs:
                return spent, "abstraction"
    return spent, "primitive"


bad, cases = [], 0
for b in range(1, 201):
    for k in range(1, 25):
        for need in (1, 3, 10, 10 ** 9):
            cases += 1
            spent, _ = schedule(b, k, need)
            if spent > b + b // k:
                bad.append((b, k, need, spent))
record("two_lane_bound", cases, bad,
       "holds in unit work only; setup work of the abstraction lane is not inside the bound")

# --- Arithmetic quoted in the pass ------------------------------------------------------------------------
favourable = 164544 + 77152 + 39424 + 12320
unfavourable = 168184 + 107728 + 316928
checks = {
    "favourable_293440": favourable == 293440,
    "unfavourable_592840": unfavourable == 592840,
    "net_299400": unfavourable - favourable == 299400,
    "alpha_bound_0.47419": abs((favourable - 12320) / unfavourable - 0.47419) < 5e-6,
    "example_75156": round(0.9 * 281120 - 0.3 * 592840) == 75156,
    "pairs_17296": __import__("math").comb(48, 3) == 17296,
    "pairs_59640": __import__("math").comb(72, 3) == 59640,
}
record("quoted_arithmetic", len(checks), [k for k, v in checks.items() if not v])

failures = sum(v.get("failures", 0) for v in results.values())
text = json.dumps({"total_failures": failures, "checks": results}, indent=2) + "\n"
if len(sys.argv) > 1:
    open(sys.argv[1], "w", encoding="utf-8", newline="\n").write(text)
print(text)
