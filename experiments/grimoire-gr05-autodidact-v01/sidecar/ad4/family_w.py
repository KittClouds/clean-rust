"""AD-DF-04 probe 2: Family W (P* -> D*) preflight and acquisition (owner GO 2026-12-16). Exposed seeds only; no sweep arm.

    python -B sidecar/ad4/family_w.py <out.json> [instances=300]

A CONSTRUCTED curriculum around the one natural hit; it says nothing about natural prevalence.
  P*   X & (Y | (Z & (X | W))) -> X & (Y | Z)                              9 -> 5
  D*   !(U & V) & ((W & (K | !U)) | !V) -> !(V & (U | !W))                14 -> 7
  T2   A & !(A & B) & ((C & (D | !A)) | (!B & (A | E))), D and E over the filler grid
  T3   D* left side with |-rooted U and V, over small fillers
and the &/| dual of each. Every instance gets random atom names, operand order and bracketing. The whole grid is run, including
fillers expected to fail: the pass rate is the result. Renamings are one canonical task, so distinct shapes are counted.
"""
import itertools
import json
import pathlib
import random
import sys
import time
from collections import Counter, defaultdict

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import sweep4 as S4  # noqa: E402
from chasm_search4 import equal_on_all_worlds  # noqa: E402
from exhaustive_check4 import parse  # noqa: E402
from terms import AND, ATOM, NOT, OR, atom, binop, fmt, neg, size, substitute  # noqa: E402

SEEDS = {"tier1": 30960, "tier2": 30961, "tier3": 30962, "background_check": [30300, 30329]}
P = parse("(a&(b|(c&(a|d))))"), parse("(a&(b|c))")
D = parse("(!(a&b)&((c&(d|!a))|!b))"), parse("!(b&(a|!c))")
FILL = {"x": "a", "!x": "!a", "x&y": "(a&b)", "x|y": "(a|b)", "x&!y": "(a&!b)", "x|!y": "(a|!b)", "!x&!y": "(!a&!b)", "!x|!y": "(!a|!b)",
        "!(x&y)": "!(a&b)", "!(x|y)": "!(a|b)"}
U_FILL = {"x|y": "(a|b)", "x|!y": "(a|!b)", "x|(y&z)": "(a|(b&c))"}
C = X.Cost


def dual(t):
    if t[0] == ATOM:
        return t
    return neg(dual(t[1])) if t[0] == NOT else binop(AND if t[0] == OR else OR, dual(t[1]), dual(t[2]))


def build(template, fillers):
    """Substitutes fillers (over disjoint fresh atoms) for the template's atoms a, b, c, ... in order."""
    env, nxt = {}, 0
    for i, f in enumerate(fillers):
        t = parse(f)
        k = max(S4.atoms(t)) + 1
        env[i] = substitute(t, {j: atom(nxt + j) for j in range(k)})
        nxt += k
    return substitute(parse(template), env)


def disguise(rng, t):
    """Random names, operand order and bracketing."""
    names = sorted(S4.atoms(t))
    m = dict(zip(names, rng.sample(range(12), len(names))))

    def go(n):
        if n[0] == ATOM:
            return (ATOM, m[n[1]])
        if n[0] == NOT:
            return neg(go(n[1]))
        xs = [go(a) for a in n[1]]
        while len(xs) > 1:
            b = xs.pop(rng.randrange(len(xs)))
            xs.append(binop(n[0], xs.pop(rng.randrange(len(xs))), b))
        return xs[0]
    return go(X.flat(t))


def grid(rng, shapes, n):
    """n instances cycling through every (label, term) and its dual."""
    full = [(lab, side, t if side == "primal" else dual(t)) for lab, t in shapes for side in ("primal", "dual")]
    out = []
    while len(out) < n:
        rng.shuffle(full)
        out += full
    return [(lab, side, disguise(rng, t)) for lab, side, t in out[:n]], len(full)


def key(l, r):
    c, pairs = X.canon(X.flat(l))
    return c, X.canon(X.flat(l))[0] and X.rename(X.flat(r), {a: i for i, a in pairs})


class Ctx:
    def __init__(self):
        S4.run3.configure(4)
        self.sup = S4.run3.get_support()
        self.base = X.ACLearner(self.sup)
        self.n = len(self.base.laws)
        self.cen = self.base.census_rules
        laws = [(x["l"], x["r"]) for x in self.base.laws]
        Pd, Dd = tuple(map(dual, P)), tuple(map(dual, D))
        self.known = {"P*": P, "P*dual": Pd, "D*": D, "D*dual": Dd}
        self.lhs = {X.canon(X.flat(l))[0]: n for n, (l, _r) in self.known.items()}
        self.rP, self.rD = X.Rules(laws + [P, Pd]), X.Rules(laws + [D, Dd])

    def saves(self, rules, t):
        f = X.flat(t)
        return X.nsize(f) - X.nsize(rules.nf(f, C()))

    def l8(self, f):
        b = X.improve(self.sup, f, C())
        return 0 if b is None else X.nsize(f) - X.nsize(b)

    def name(self, law):
        """Recognised if the left side is the known law's up to names, order and bracketing and the right side is equal and as short."""
        n = self.lhs.get(X.canon(X.flat(law["l"]))[0])
        return n if n and size(law["r"]) == size(self.known[n][1]) and equal_on_all_worlds(law["l"], law["r"]) else fmt(law["l"]) + " -> " + fmt(law["r"])

    def learner(self, with_p=True, blocked=False):
        L = X.ACLearner(self.sup, gap_uses_learned=not blocked)
        if with_p:
            L.step(P[0])
            L.step(dual(P[0]))
            assert sorted(self.name(x) for x in L.laws[self.n:]) == ["P*", "P*dual"]
        return L


def tally(rows, gates):
    by = defaultdict(lambda: [0, 0])
    for r in rows:
        by[r["shape"]][1] += 1
        by[r["shape"]][0] += r["pass"]
    return {"instances": len(rows), "distinct_canonical": len({r["canon"] for r in rows}), **{g: sum(r[g] for r in rows) for g in gates},
            "pass": sum(r["pass"] for r in rows), "pass_rate": sum(r["pass"] for r in rows) / len(rows),
            "shapes": len(by), "shapes_passing": sorted(s for s, (a, b) in by.items() if a == b), "shapes_failing": sorted(s for s, (a, b) in by.items() if a == 0),
            "shapes_mixed": sorted(s for s, (a, b) in by.items() if 0 < a < b)}


def main(out, n):
    t0 = time.perf_counter()
    c = Ctx()
    res = {"stage": "AD-DF-04 Family W preflight and acquisition (exposed, constructed, no fresh seed, no freeze, no sweep)", "seeds": SEEDS,
           "identities_all_worlds": {k: equal_on_all_worlds(*v) for k, v in c.known.items()},
           "census7_plus_P_saves_on_D_lhs": [c.saves(c.rP, D[0]), c.saves(c.rP, dual(D[0]))]}

    # Tier-1: one task each, fresh learner
    rng = random.Random(SEEDS["tier1"])
    shapes = [(f"Y={y},Z={z},W={w}", build("(a&(b|(c&(a|d))))", ["a", FILL[y], FILL[z], FILL[w]])) for y, z, w in itertools.product(("x", "!x", "x&y"), ("x", "!x", "x|y"), ("x", "!x", "x&y"))]
    atomic = shapes[0]
    inst, _ = grid(rng, [atomic], n // 3)
    more, _ = grid(rng, shapes, n - len(inst))
    rows = []
    for lab, side, t in inst + more:
        L = c.learner(with_p=False)
        L.step(t)
        got = [c.name(x) for x in L.laws[c.n:]]
        want = "P*" if side == "primal" else "P*dual"
        uses = c.saves(L.rules, P[0] if side == "primal" else dual(P[0])) == 4
        rows.append({"shape": lab, "side": side, "canon": repr(X.canon(X.flat(t))[0]), "size": size(t), "census7_0": c.saves(c.cen, t) == 0,
                     "Local8_gap": c.l8(X.flat(t)) > 0, "acquires_P": want in got, "library_solves_atomic_P": uses, "laws": got, "pass": want in got})
    res["tier1"] = {"atomic": tally(rows[:len(inst)], ("census7_0", "Local8_gap", "acquires_P", "library_solves_atomic_P")),
                    "varied": tally(rows[len(inst):], ("census7_0", "Local8_gap", "acquires_P", "library_solves_atomic_P")), "rows": rows}

    # Tier-2: full D x E grid
    rng = random.Random(SEEDS["tier2"])
    shapes = [(f"D={d},E={e}", build("(a&(!(a&b)&((c&(d|!a))|(!b&(a|e)))))", ["a", "a", "a", FILL[d], FILL[e]])) for d in FILL for e in FILL]
    inst, full = grid(rng, shapes, n)
    withP, noP, blocked, rows = c.learner(), c.learner(with_p=False), c.learner(blocked=True), []
    for lab, side, t in inst:
        f = X.flat(t)
        a = c.rP.nf(f, C())
        r = {"shape": lab, "side": side, "canon": repr(X.canon(f)[0]), "census7_0": c.saves(c.cen, t) == 0, "Local8_0": c.l8(f) == 0, "P_fires": a != f, "unlock": c.l8(a) > 0,
             "sizes": [X.nsize(f), X.nsize(a), X.nsize(a) - c.l8(a)]}
        r["pass"] = r["census7_0"] and r["Local8_0"] and r["P_fires"] and r["unlock"]
        for nm, proto in (("with_P", withP), ("no_P", noP), ("P_blocked_in_gaps", blocked)):
            L = X.ACLearner.__new__(X.ACLearner)
            L.__dict__.update(proto.__dict__)
            L.laws, L.gaps, L.pool, L.law_ids = list(proto.laws), [], {k: {**v, "support": set(v["support"])} for k, v in proto.pool.items()}, dict(proto.law_ids)
            L.stats, L.rng = dict(proto.stats), random.Random(0)
            L._rebuild()
            m = len(L.laws)
            L.step(t)
            r[nm] = [c.name(x) for x in L.laws[m:]]
        want = "D*" if side == "primal" else "D*dual"
        r["acquires_D"] = want in r["with_P"]
        rows.append(r)
    ok = [r for r in rows if r["pass"]]
    res["tier2"] = {"grid_size_with_duals": full, **tally(rows, ("census7_0", "Local8_0", "P_fires", "unlock")),
                    "among_passing": {"n": len(ok), "distinct_canonical": len({r["canon"] for r in ok}), "acquires_D": sum(r["acquires_D"] for r in ok),
                                      "laws_learned": dict(Counter(x for r in ok for x in r["with_P"])), "learns_without_P": sum(bool(r["no_P"]) for r in ok),
                                      "learns_with_P_blocked_in_gaps": sum(bool(r["P_blocked_in_gaps"]) for r in ok), "sizes": dict(Counter(str(r["sizes"]) for r in ok))}, "rows": rows}

    # Tier-3: |-rooted U and V; answered by the learned library (P* and D* acquired from tasks), with and without each law
    rng = random.Random(SEEDS["tier3"])
    shapes = [(f"U={u},V={v},W={w},K={k}", build(fmt(D[0]), [U_FILL[u], U_FILL[v], FILL[w], FILL[k]])) for u in U_FILL for v in U_FILL for w in ("x", "!x", "x|y") for k in ("x", "x&y")]
    inst, _ = grid(rng, shapes[:1], n // 3)
    more, _ = grid(rng, shapes, n - len(inst))
    L = c.learner()
    t2 = build("(a&(!(a&b)&((c&(d|!a))|(!b&(a|e)))))", ["a"] * 5)
    L.step(t2)
    L.step(dual(t2))
    learned = {c.name(x): (x["l"], x["r"]) for x in L.laws[c.n:]}
    cen_laws = [(x["l"], x["r"]) for x in L.laws[:c.n]]
    onlyD = X.Rules(cen_laws + [v for k, v in learned.items() if k.startswith("D*")])
    onlyP = X.Rules(cen_laws + [v for k, v in learned.items() if k.startswith("P*")])
    rows = []
    for lab, side, t in inst + more:
        r = {"shape": lab, "side": side, "canon": repr(X.canon(X.flat(t))[0]), "size": size(t), "census7_0": c.saves(c.cen, t) == 0, "Local8_0": c.l8(X.flat(t)) == 0,
             "P_0": c.saves(onlyP, t) == 0, "P_then_Local8_0": c.l8(onlyP.nf(X.flat(t), C())) == 0, "D_saves": c.saves(onlyD, t), "P_and_D_saves": c.saves(L.rules, t),
             "sound": equal_on_all_worlds(t, X.tree(L.rules.nf(X.flat(t), C())))}
        r["D_positive"] = r["D_saves"] > 0
        r["pass"] = r["census7_0"] and r["Local8_0"] and r["P_0"] and r["D_positive"] and r["sound"]
        rows.append(r)
    g = ("census7_0", "Local8_0", "P_0", "P_then_Local8_0", "D_positive", "sound")
    res["tier3"] = {"library": sorted(learned), "spec_shape": {**tally(rows[:len(inst)], g), "D_saves": dict(Counter(r["D_saves"] for r in rows[:len(inst)]))},
                    "varied": {**tally(rows[len(inst):], g), "D_saves": dict(sorted(Counter(r["D_saves"] for r in rows[len(inst):]).items()))}, "rows": rows}

    # Would the sweep's natural background already contain the parent or the descendant?
    seen = Counter()
    for s in range(SEEDS["background_check"][0], SEEDS["background_check"][1] + 1):
        B = X.ACLearner(c.sup, seed=s)
        for t in S4.background(s, S4.BACKGROUND):
            B.step(t)
        got = {c.name(x) for x in B.laws[c.n:]}
        seen["histories"] += 1
        seen["knows_P_or_dual"] += bool(got & {"P*", "P*dual"})
        seen["knows_D_or_dual"] += bool(got & {"D*", "D*dual"})
        seen["T2_barrier_already_broken"] += c.saves(B.rules, t2) > 0 or c.saves(B.rules, dual(t2)) > 0
    res["background_60_tasks"] = dict(seen)
    res["seconds"] = round(time.perf_counter() - t0, 1)
    pathlib.Path(out).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: ({a: b for a, b in v.items() if a != "rows"} if isinstance(v, dict) else v) for k, v in res.items()}, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 300)
