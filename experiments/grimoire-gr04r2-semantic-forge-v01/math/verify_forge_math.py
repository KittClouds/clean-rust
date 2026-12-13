"""Independent controls for Mathematical Passes II and III, plus the literal-support criterion.

    python -I -B verify_forge_math.py [out.json]

Standard library only. The pasted passes named their own scripts; those files were not supplied, so
every control here is written from the stated equations, and agreement is with exhaustive methods.
Sets of evidence coordinates are bit masks: atom i has support bit 2i and opposition bit 2i+1.
"""
import itertools
import json
import random
import sys

SEED = 20261213
rng = random.Random(SEED)
report = {"seed": SEED, "controls": {}, "findings": []}


def record(name, checked, failures, **extra):
    report["controls"][name] = {"checked": checked, "failures": failures, **extra}


# ---- four-valued expressions, direct evaluation -------------------------------------------------
def formula(atoms, depth, constants=True):
    pick = rng.random()
    if depth == 0 or pick < 0.3:
        if constants and rng.random() < 0.12:
            return ("t",) if rng.random() < 0.5 else ("f",)
        return ("a", rng.randrange(atoms))
    if pick < 0.45:
        return ("n", formula(atoms, depth - 1, constants))
    return ("&" if pick < 0.72 else "|", formula(atoms, depth - 1, constants), formula(atoms, depth - 1, constants))


def evaluate(f, x):
    """(positive, negative) from the Belnap tables, never from the antichains."""
    k = f[0]
    if k == "t":
        return 1, 0
    if k == "f":
        return 0, 1
    if k == "a":
        return (x >> (2 * f[1])) & 1, (x >> (2 * f[1] + 1)) & 1
    if k == "n":
        p, n = evaluate(f[1], x)
        return n, p
    (p1, n1), (p2, n2) = evaluate(f[1], x), evaluate(f[2], x)
    return (p1 & p2, n1 | n2) if k == "&" else (p1 | p2, n1 & n2)


# ---- 5.1 antichain algebra ------------------------------------------------------------------------
def minimise(sets):
    out = []
    for s in sorted(set(sets), key=lambda s: (bin(s).count("1"), s)):
        if not any(t & s == t for t in out):
            out.append(s)
    return frozenset(out)


def plus(a, b):
    return minimise(a | b)


def times(a, b):
    return minimise(x | y for x in a for y in b)


def antichain(f):
    k = f[0]
    if k == "t":
        return frozenset([0]), frozenset()
    if k == "f":
        return frozenset(), frozenset([0])
    if k == "a":
        return frozenset([1 << (2 * f[1])]), frozenset([1 << (2 * f[1] + 1)])
    if k == "n":
        p, n = antichain(f[1])
        return n, p
    (p1, n1), (p2, n2) = antichain(f[1]), antichain(f[2])
    return (times(p1, p2), plus(n1, n2)) if k == "&" else (plus(p1, p2), times(n1, n2))


def J(x, atoms):
    out = 0
    for i in range(atoms):
        p, n = (x >> (2 * i)) & 1, (x >> (2 * i + 1)) & 1
        out |= (1 - n) << (2 * i) | (1 - p) << (2 * i + 1)
    return out


def antichain_and_duality(atoms=3, count=4000):
    checked = bad_eval = bad_minimal = bad_dual = 0
    equal_positive = {}
    size_max = 0
    for _ in range(count):
        f = formula(atoms, 4)
        mp, mn = antichain(f)
        size_max = max(size_max, len(mp), len(mn))
        table = [evaluate(f, x) for x in range(4 ** atoms)]
        for x, (p, n) in enumerate(table):
            checked += 1
            bad_eval += (p, n) != (int(any(m & x == m for m in mp)), int(any(m & x == m for m in mn)))
            bad_dual += n != 1 - table[J(x, atoms)][0]
        for plane, m in ((0, mp), (1, mn)):
            true = [x for x in range(4 ** atoms) if table[x][plane]]
            bad_minimal += minimise(true) != m
        key = tuple(p for p, _ in table)
        neg = tuple(n for _, n in table)
        bad_dual += equal_positive.setdefault(key, neg) != neg
    record("antichain_algebra", checked, bad_eval + bad_minimal, largest_antichain=size_max, formulas=count)
    record("evidence_duality", checked, bad_dual, distinct_positive_functions=len(equal_positive))


# ---- 5.4 expressibility and the literal-support criterion ----------------------------------------
def monotone_tables(vars_):
    n = 1 << vars_
    for bits in range(1 << n):
        if all((bits >> x) & 1 <= (bits >> (x | (1 << j))) & 1 for x in range(n) for j in range(vars_)):
            yield bits


def expressibility(samples=3000):
    vars_, atoms = 4, 2
    functions = list(monotone_tables(vars_))
    constants = {0, (1 << 16) - 1}
    bad = bad_ext = bad_support = support_checked = 0
    feasible = constant_only = 0
    for _ in range(samples):
        obs = [(rng.randrange(16), rng.randrange(2), rng.randrange(2)) for _ in range(rng.randint(1, 5))]
        P, Z = [], []
        for x, p, n in obs:
            (P if p else Z).append(x)
            (Z if n else P).append(J(x, atoms))
        want = lambda f: all((f >> a) & 1 for a in P) and not any((f >> b) & 1 for b in Z)
        consistent = [f for f in functions if want(f)]
        criterion = not any(a & b == a for a in P for b in Z)
        bad += criterion != bool(consistent)
        if not criterion:
            continue
        feasible += 1
        constant_only += all(f in constants for f in consistent)
        low = sum(1 << x for x in range(16) if any(a & x == a for a in P))
        high = sum(1 << x for x in range(16) if not any(x & b == x for b in Z))
        bad_ext += not (want(low) and want(high) and all(low & ~f == 0 and f & ~high == 0 for f in consistent))
        for S in range(16):
            # f depends only on S: its value is unchanged by any coordinate outside S.
            within = any(all((f >> x) & 1 == (f >> (x & S)) & 1 for x in range(16)) for f in consistent)
            hits = all(a & ~b & S for a in P for b in Z)
            support_checked += 1
            bad_support += within != hits
    record("expressibility", samples, bad, expressible=feasible, monotone_functions=len(functions))
    record("extremal_interval", feasible, bad_ext)
    record("literal_support_criterion", support_checked, bad_support)
    report["findings"].append(
        f"With constants removed (the GR-04 bounded universe has none), {constant_only} of {feasible} "
        "'expressible' observation sets are satisfied only by a constant function: the 5.4 criterion needs "
        "TRUE and FALSE, or the extra condition that a non-constant function exists.")


# ---- 5.3 canonical families and weighted minimum cover --------------------------------------------
def family(problems=600):
    bad = targets = members = 0
    for _ in range(problems):
        m = rng.randint(3, 8)
        # Components: (operand set, inline cost). A negated literal costs 2, as in GR-04.
        parts = [(1 << i, 2 if rng.random() < 0.25 else 1) for i in range(m)]
        for _ in range(rng.randint(0, 5)):
            parts.append((rng.randrange(1, 1 << m), 1))
        table = {0: 0}
        for ops, cost in parts:
            for have, c in list(table.items()):
                new = have | ops
                if c + cost < table.get(new, 10 ** 9):
                    table[new] = c + cost
        brute = {}
        for r in range(1, len(parts) + 1):
            for chosen in itertools.combinations(parts, r):
                union = 0
                for ops, _ in chosen:
                    union |= ops
                brute[union] = min(brute.get(union, 10 ** 9), sum(c for _, c in chosen))
        table.pop(0)
        targets += 1
        members += len(table)
        bad += table != brute
    record("minimum_cover_dp", targets, bad, family_members=members)
    laws = broken = 0
    one, zero = frozenset([0]), frozenset()
    join = lambda a, b: frozenset(x | y for x in a for y in b)
    for _ in range(2000):
        a, b, c = (frozenset(rng.randrange(32) for _ in range(rng.randint(0, 4))) for _ in range(3))
        laws += 1
        broken += not (join(a, b | c) == join(a, b) | join(a, c) and join(a, one) == a and join(a, zero) == zero
                       and join(join(a, b), c) == join(a, join(b, c)) and join(a, b) == join(b, a))
    record("family_semiring_laws", laws, broken)
    # join is not idempotent: {x, y} joined with itself contains x|y.
    report["findings"].append("Family join is idempotent in the additive operation only; A join A can exceed A.")


# ---- 5.5 minimum certificates ---------------------------------------------------------------------
def certificates():
    bad = cases = 0
    for f in monotone_tables(4):
        true = [x for x in range(16) if (f >> x) & 1]
        minimal = minimise(true)
        for x in range(16):
            cases += 1
            value = (f >> x) & 1
            # Smallest set of observed coordinates that fixes f over every completion.
            brute = min(bin(S).count("1") for S in range(16)
                        if all((f >> y) & 1 == value for y in range(16) if y & S == x & S))
            if value:
                formula_size = min(bin(m).count("1") for m in minimal if m & x == m)
            else:
                formula_size = min(bin(Z).count("1") for Z in range(16)
                                   if Z & x == 0 and all(Z & m for m in minimal))
            bad += brute != formula_size
    record("minimum_certificates", cases, bad)


# ---- 5.6 delta propagation ------------------------------------------------------------------------
def deltas():
    bad = checked = 0
    for a, b, da, db in itertools.product(range(16), repeat=4):
        for conj in (True, False):
            op = (lambda x, y: x & y) if conj else (lambda x, y: x | y)
            if conj:
                d = (da & b) ^ (a & db) ^ (da & db)
            else:
                d = (da & ~b & 15) ^ (~a & db & 15) ^ (da & db)
            checked += 1
            bad += op(a, b) ^ d != op(a ^ da, b ^ db) or d & ~(da | db) != 0
    record("delta_propagation", checked, bad)


# ---- 5.7 counting ---------------------------------------------------------------------------------
def counting():
    bad = checked = 0
    for w in range(1, 8):
        for T in range(1 << w):
            k = bin(T).count("1")
            pairs = list(itertools.product(range(1 << w), repeat=2))
            checked += 1
            bad += sum(a & b == T for a, b in pairs) != 3 ** (w - k) or sum(a | b == T for a, b in pairs) != 3 ** k
    record("pair_counts", checked, bad)
    bad = checked = 0
    w = 6
    for _ in range(100):
        f = [rng.randrange(4) for _ in range(1 << w)]
        g = [rng.randrange(4) for _ in range(1 << w)]

        def zeta(v, sign):
            v = v[:]
            for bit in range(w):
                for s in range(1 << w):
                    if s >> bit & 1:
                        v[s] += sign * v[s ^ (1 << bit)]
            return v

        union = zeta([a * b for a, b in zip(zeta(f, 1), zeta(g, 1))], -1)
        for T in range(1 << w):
            checked += 1
            bad += union[T] != sum(f[a] * g[b] for a in range(1 << w) for b in range(1 << w) if a | b == T)
            sparse = sum(f[a] * sum(g[b] for b in range(1 << w) if b & T == T and b & (a & ~T) == 0)
                         for a in range(1 << w) if a & T == T)
            bad += sparse != sum(f[a] * g[b] for a in range(1 << w) for b in range(1 << w) if a & b == T)
    record("convolutions", checked, bad)


# ---- 5.8 economics --------------------------------------------------------------------------------
def economics():
    bad = checked = 0
    for r10 in range(50, 130):
        r = r10 / 100
        for c100 in range(0, 50):
            c = c100 / 100
            R = (r - c) / (1 - c)
            checked += 1
            bad += (R <= 0.75 + 1e-12) != (c * 0.25 >= r - 0.75 - 1e-12)
    record("equal_removal_identity", checked, bad)
    report["findings"].append(
        "R(c)=(r-c)/(1-c) moves AWAY from 1 in both directions: common work removed from a population where "
        "the library arm is slower (r>1) makes its ratio worse. Pass III states the r<1 case only.")


antichain_and_duality()
expressibility()
family()
certificates()
deltas()
counting()
economics()
report["total_failures"] = sum(c["failures"] for c in report["controls"].values())
text = json.dumps(report, indent=2)
print(text)
if len(sys.argv) > 1:
    open(sys.argv[1], "w", encoding="utf-8", newline="\n").write(text + "\n")
sys.exit(1 if report["total_failures"] else 0)
