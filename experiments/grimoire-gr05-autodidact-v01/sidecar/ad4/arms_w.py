"""AD-DF-04 arms on Family W (constructed; never quoted as natural prevalence). Exposed seeds only, no freeze.

    python -B sidecar/ad4/arms_w.py fork|replay|quota|router <out.json> <histories> [smoke]

Protocol, strata and endpoints: GR05-AD-DF-04-FAMILY-W-PROTOCOL.md, committed before the scored runs.
"""
import itertools
import json
import pathlib
import random
import statistics
import sys
import time
from collections import Counter, defaultdict

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ac4 as X  # noqa: E402
import family_w as W  # noqa: E402
import sweep4 as S4  # noqa: E402
from exhaustive_check4 import parse  # noqa: E402
from support import evaluator_equivalent  # noqa: E402
from terms import ATOM, NOT, fmt, size  # noqa: E402

SEEDS = {"fork": 30000, "replay": 30110, "quota": 30170, "router": 30200}
SMOKE = {"fork": 30900, "replay": 30910, "quota": 30920, "router": 30930}
NATURAL_TESTS = 30210
BACKGROUND, T1_PER_SIDE, DOSES, N_T3, N_T2E = 60, 3, (1, 2, 3, 5), 10, 5
PREVALENCE, STREAM, SLOTS = (0.02, 0.05, 0.15), 600, (8, 6, 4)
TIERS = ("T3", "T_test", "T2_heldout", "natural")
SIDES = ("primal", "dual")
P_T, T2_T = "(a&(b|(c&(a|d))))", "(a&(!(a&b)&((c&(d|!a))|(!b&(a|e)))))"
mean, ci, rng_for = S4.mean, S4.ci, S4.rng_for


# ------------------------------------------------------------------------------------------------ material
class World:
    def __init__(self):
        self.c = c = W.Ctx()
        self.sup, self.n = c.sup, c.n
        self.cen_laws = [(x["l"], x["r"]) for x in c.base.laws]
        F = W.FILL

        def inert(t):
            return c.saves(c.cen, t) == 0 and c.l8(X.flat(t)) == 0
        self.t1 = []
        for y, z, w in itertools.product(("x", "!x", "x&y"), ("x", "!x", "x|y"), ("x", "!x", "x&y")):
            t = W.build(P_T, ["a", F[y], F[z], F[w]])
            if (y, z, w) != ("x", "x", "x") and c.saves(c.cen, t) == 0 and c.l8(X.flat(t)) > 0:
                self.t1.append((f"Y={y},Z={z},W={w}", t))
        self.t2 = [(f"D={d},E={e}", t) for d in F for e in F for t in [W.build(T2_T, ["a", "a", "a", F[d], F[e]])] if inert(t)]
        self.t3 = []
        for u, v, w, k in itertools.product(("x|y", "x|(y&z)"), ("x|y", "x|(y&z)"), ("x", "!x", "x|y"), ("x", "x&y", "x|y")):
            t = W.build(fmt(W.D[0]), [W.U_FILL[u], W.U_FILL[v], F[w], F[k]])
            if len(S4.atoms(t)) <= 8 and inert(t) and c.saves(c.rP, t) == 0:
                self.t3.append((f"U={u},V={v},W={w},K={k}", t))
        self.ttest = W.build(fmt(W.D[0]), ["(a|b)", "(a|b)", "a", "a"])
        self.natural = [t for _f, t in S4.run3.flat(S4.run3.make_tests(NATURAL_TESTS, 10, S4.run3.NATURAL_FAMILIES))]
        s = "(!!a&(b|(c&(a|d))))", "(a&(b|c))"          # P* needing a double negation, which census7 always removes: never fires
        self.sham = {"primal": tuple(map(parse, s)), "dual": tuple(W.dual(parse(x)) for x in s)}
        assert all(W.equal_on_all_worlds(*v) for v in self.sham.values())

    def draw(self, rng, pool, k, side):
        return [(lab, W.disguise(rng, t if side == "primal" else W.dual(t))) for lab, t in rng.sample(pool, min(k, len(pool)))]

    def rules(self, laws):
        return X.Rules(self.cen_laws + [(x["l"], x["r"]) for x in laws])


class Learner(X.ACLearner):
    """ACLearner whose gap construction can exclude chosen laws while they stay in the library (arm B)."""
    blocked = frozenset()

    def _rebuild(self):
        super()._rebuild()
        if self.blocked:
            self.census_rules = X.Rules([(x["l"], x["r"]) for x in self.laws if id(x) not in self.blocked])

    def block(self, laws):
        self.blocked, self.gap_uses_learned = frozenset(id(x) for x in laws), False
        self._rebuild()


def clone(L):
    N = Learner.__new__(Learner)
    N.__dict__.update(L.__dict__)
    N.laws, N.gaps, N.law_ids = list(L.laws), list(L.gaps), dict(L.law_ids)
    N.pool = {k: {**v, "support": set(v["support"])} for k, v in L.pool.items()}
    N.rejected, N.stats, N.acq = dict(L.rejected), dict(L.stats), X.Cost().add(L.acq)
    N.rng = random.Random()
    N.rng.setstate(L.rng.getstate())
    N._rebuild()
    return N


def teach_parent(w, L, rng):
    """Tier-1 stage: varied non-atomic tasks of both polarities. Every law acquired here counts as a parent."""
    n0 = len(L.laws)
    for side in SIDES:
        for _, t in w.draw(rng, w.t1, T1_PER_SIDE, side):
            L.step(t)
    return list(range(n0, len(L.laws)))


def descendants(L, parents, start):
    """Laws acquired after `start` whose gap normal form used a parent, directly or through another descendant."""
    ids = set(parents)
    for i in range(start, len(L.laws)):
        if ids & set(L.laws[i]["lineage"].get("parent_rewrites_of_gap", [])):
            ids.add(i)
    return ids - set(parents)


def score(w, rules, targets, local8=False):
    cost, per, bad = X.Cost(), [], 0
    for t in targets:
        a = X.answer(rules, t, cost, w.sup if local8 else None)
        ok = evaluator_equivalent(t, a, random.Random(0), samples=32)
        bad += not ok
        per.append(size(t) - size(a) if ok else 0)
    return {"saved": mean(per), "per": per, "unsound": bad, "matches": cost.matches, "lookups": cost.lookups}


def stratum(w, rules, t2, t3):
    """Fixed before scoring: Contaminated if the background library shortens P*, a Tier-2 task or a Tier-3 target of this history."""
    hit = {"P*": any(w.c.saves(rules, t) > 0 for t in (W.P[0], W.dual(W.P[0]))), "T2": any(w.c.saves(rules, t) > 0 for t in t2),
           "T_test": any(w.c.saves(rules, t) > 0 for t in (w.ttest, W.dual(w.ttest))), "T3_varied": any(w.c.saves(rules, t) > 0 for t in t3)}
    return ("contaminated" if any(hit.values()) else "clean"), hit


def background(w, seed):
    L = Learner(w.sup, seed=seed)
    for t in S4.background(seed, BACKGROUND):
        L.step(t)
    return L


# ------------------------------------------------------------------------------------------------ A-E
def fork_history(w, seed):
    base = background(w, seed)
    r = rng_for(seed, 0, "material")
    train = [x for p in zip(*(w.draw(r, w.t2, max(DOSES), s) for s in SIDES)) for x in p]     # alternating polarity
    seen = {lab for lab, _ in train}
    t2e = [x for s in SIDES for x in w.draw(r, [x for x in w.t2 if x[0] not in seen], N_T2E, s)]
    t3v = [x for s in SIDES for x in w.draw(r, w.t3, N_T3, s)]
    T3, T2E, TT = [t for _, t in t3v], [t for _, t in t2e], [w.ttest, W.dual(w.ttest)]
    strat, why = stratum(w, base.rules, [t for _, t in train + t2e], T3)
    Ls = {a: clone(base) for a in "ABE"}
    for L in Ls.values():
        par = teach_parent(w, L, rng_for(seed, BACKGROUND, "tier1"))
    names = {w.c.name(Ls["A"].laws[i]) for i in par}
    Ls["B"].block([Ls["B"].laws[i] for i in par])
    for i in par:
        side = SIDES[Ls["E"].laws[i]["l"][0] != W.P[0][0]]
        Ls["E"].laws[i] = {"l": w.sham[side][0], "r": w.sham[side][1], "family": "sham", "lineage": {}}
    Ls["E"]._rebuild()
    start = len(Ls["A"].laws)
    row = {"seed": seed, "stratum": strat, "why": why, "background_laws": len(base.laws) - w.n, "parents": sorted(names),
           "P_acquired": {"primal": "P*" in names, "dual": "P*dual" in names}, "doses": {}}
    targets = {"T3": T3, "T_test": TT, "T2_heldout": T2E, "natural": w.natural}
    row["base"] = {k: score(w, base.rules, v) for k, v in targets.items()}
    row["base+Local8"] = {k: score(w, base.rules, v, True) for k, v in targets.items()}
    for k in range(1, max(DOSES) + 1):
        for _, t in train[2 * k - 2:2 * k]:
            for L in Ls.values():
                L.step(t)
        if k not in DOSES:
            continue
        A, D = Ls["A"], descendants(Ls["A"], par, start)
        libs = {"A": A.rules, "B": Ls["B"].rules, "C": w.rules([x for i, x in enumerate(A.laws) if i >= w.n and i not in D]),
                "D": w.rules([x for i, x in enumerate(A.laws) if i >= w.n and i not in par]), "E": Ls["E"].rules}
        row["doses"][k] = {"descendants": len(D), "descendant_names": sorted(w.c.name(A.laws[i]) for i in D),
                           "new_laws": {a: len(Ls[a].laws) - start for a in "ABE"}, "new_names_B": sorted(w.c.name(x) for x in Ls["B"].laws[start:]),
                           "train_D_fillers": dict(Counter(lab.split(",")[0] for lab, _ in train[:2 * k])),
                           "is_derived_0": all(W.equal_on_all_worlds(A.laws[i]["l"], A.laws[i]["r"]) for i in D),
                           **{t: {a: score(w, R, v) for a, R in libs.items()} for t, v in targets.items()}}
    row["t3_labels"] = [lab for lab, _ in t3v]
    return row


def summarise_fork(rows):
    out = {"histories": len(rows), "P_both_polarities": sum(all(r["P_acquired"].values()) for r in rows),
           "why": dict(Counter(k for r in rows for k, v in r["why"].items() if v)),
           "base": {t: mean([r["base"][t]["saved"] for r in rows]) for t in TIERS},
           "base+Local8": {t: mean([r["base+Local8"][t]["saved"] for r in rows]) for t in TIERS}, "doses": {}}
    for k in DOSES:
        d = [r["doses"][k] for r in rows]
        x = {"acquired_rate": {"A (lineage)": mean([a["descendants"] > 0 for a in d]), **{f"{b} (any new law)": mean([a["new_laws"][b] > 0 for a in d]) for b in "BE"}},
             "orphans_universal": all(a["is_derived_0"] for a in d), "unsound": sum(v["unsound"] for a in d for t in TIERS for v in a[t].values())}
        for t in TIERS:
            x[t] = {"saved": {a: mean([r[t][a]["saved"] for r in d]) for a in "ABCDE"}, "matches": {a: mean([r[t][a]["matches"] for r in d]) for a in "ABCDE"},
                    **{f"A-{b}": ci([r[t]["A"]["saved"] - r[t][b]["saved"] for r in d]) for b in "BCDE"}}
        x["T3_D_over_A"] = sum(a["T3"]["D"]["saved"] for a in d) / max(1e-9, sum(a["T3"]["A"]["saved"] for a in d))
        x["T3_targets_solved_A"] = mean([mean([p > 0 for p in a["T3"]["A"]["per"]]) for a in d])
        out["doses"][k] = x
    return out


# ------------------------------------------------------------------------------------------------ AC gap keys (R2)
def occurrence_keys(n):
    """For each pair of equal subterms of a flattened term: (operator at the lowest common ancestor, sorted operator paths below)."""
    occ = defaultdict(list)

    def walk(x, path):
        occ[x].append(path)
        for j, a in enumerate(() if x[0] == ATOM else (x[1],) if x[0] == NOT else x[1]):
            walk(a, path + ((x[0], j),))
    walk(n, ())
    out = defaultdict(set)
    for x, ps in occ.items():
        for p, q in itertools.combinations(ps, 2):
            i = 0
            while i < min(len(p), len(q)) and p[i] == q[i]:
                i += 1
            out[x].add((p[i][0], tuple(o for o, _ in p[i + 1:]), tuple(o for o, _ in q[i + 1:])))
    return out


def norm_key(k):
    return (k[0], *sorted(k[1:]))


def witness_keys(n):
    return frozenset(norm_key(k) for ks in occurrence_keys(n).values() for k in ks)


def query(law):
    """Necessary condition for the law to match anywhere: each pair of occurrences of a repeated variable must appear, either as
    written or, if the variable binds a group of g-operands, with g appended to every path that does not already end in g."""
    alts = []
    for x, ks in occurrence_keys(X.flat(law[0])).items():
        if x[0] != ATOM:
            continue
        for top, p, q in ks:
            opt = {norm_key((top, p, q))}
            for g in (2, 3):
                opt.add(norm_key((top, *(z if (z[-1] if z else top) == g else z + (g,) for z in (p, q)))))
            alts.append(opt)
    return alts


def may_match(q, keys):
    return all(opt & keys for opt in q)


# ------------------------------------------------------------------------------------------------ R0-R4
RARMS = ("R0", "R1", "R2", "R3", "R4")
DENSITY, N_FWD = (1, 3), 5


def make_decoy(w, rng, t):
    """Same leaves at permuted positions: shallow descriptor unchanged, P*, Local8 and census7 inert."""
    base = X.canon(X.flat(t))[0]
    tr = X.tree(base)
    want = S4.descriptor(tr)
    leaves = []

    def collect(x):
        if x[0] == ATOM:
            leaves.append(x[1])
        else:
            for a in x[1:]:
                collect(a)
    collect(tr)
    for _ in range(4000):
        i, j = rng.sample(range(len(leaves)), 2)
        ls = list(leaves)
        ls[i], ls[j] = ls[j], ls[i]
        it = iter(ls)

        def put(x):
            return (ATOM, next(it)) if x[0] == ATOM else W.neg(put(x[1])) if x[0] == NOT else (x[0], put(x[1]), put(x[2]))
        n = X.canon(X.flat(put(tr)))[0]
        if n != base and S4.descriptor(X.tree(n)) == want and w.c.saves(w.c.rP, X.tree(n)) == 0 and w.c.l8(n) == 0:
            return W.disguise(rng, X.tree(n))
    return None


def select(arm, bank, new_laws, fold, before):
    if arm == "R0":
        return [], {}
    if arm == "R1":
        return bank, {}
    qs = [query(x) for x in new_laws]
    exact = [b for b in bank if any(may_match(q, b["keys"]) for q in qs)]
    if arm == "R2":
        return exact, {}
    qk = [S4.vec_k(S4.descriptor(X.tree(X.canon(X.flat(l))[0]))) for l, _ in new_laws]
    ranked = sorted(bank, key=lambda b: (-max((fold.score(b["folded"], q) for q in qk), default=0), b["episode"]))
    chosen = {repr(b["desc"]) for b in ranked[:len(exact)]}
    woken = [b for b in bank if repr(b["desc"]) in chosen]
    if arm == "R3":
        return woken, {}
    groups, out, unknown, nodes = defaultdict(list), [], 0, 0
    for b in woken:
        groups[repr(b["desc"])].append(b)
    for g in groups.values():
        if len({b["residual"] for b in g}) == 1:
            out += g
            continue
        unknown += len(g)
        for b in g:
            nodes += size(b["raw"])
            if any(may_match(q, witness_keys(before.nf(X.canon(X.flat(b["raw"]))[0], X.Cost()))) for q in qs):
                out.append(b)
    return sorted(out, key=lambda b: b["episode"]), {"unknown": unknown, "reread_nodes": nodes}


def clear_caches():
    for f in (X.flat, X.tree, X.nsize, X.canon):
        if hasattr(f, "cache_clear"):
            f.cache_clear()


def replay_history(w, seed, order):
    base = background(w, seed)
    r = rng_for(seed, 0, "material")
    pool = [x for p in zip(*(w.draw(r, w.t2, max(DENSITY) + N_FWD, s) for s in SIDES)) for x in p]
    T3, TT = [t for s in SIDES for _, t in w.draw(r, w.t3, N_T3, s)], [w.ttest, W.dual(w.ttest)]
    strat, why = stratum(w, base.rules, [t for _, t in pool], T3)
    nat = S4.background(f"{seed}:stream", 49)
    out = {"seed": seed, "stratum": strat, "why": why, "density": {}, "direct_Local8": score(w, base.rules, T3, True)["saved"], "base": score(w, base.rules, T3)["saved"]}
    for dens in DENSITY:
        pre = pool[:2 * dens]
        dr = rng_for(seed, dens, "decoy")
        dec = [(lab, d) for lab, t in pre for d in [make_decoy(w, dr, t)] if d is not None]
        stream = [("tier2", *x) for x in pre] + [("decoy", *x) for x in dec]
        stream += [("natural", "", t) for t in nat[:40 - len(stream)]]
        rng_for(seed, dens, "order").shuffle(stream)
        stream += [("natural", "", t) for t in nat[40:49]]
        L, bank, fold, write = clone(base), S4.Witnesses(rng_for(seed, dens, "bank")), S4.Fold(), defaultdict(float)
        for ep, (kind, lab, raw) in enumerate(stream, 1):
            if L.step(raw) is not None:
                continue
            res = L.rules.nf(X.canon(X.flat(raw))[0], X.Cost())
            if X.nsize(res) <= 8:                          # Local8 has certified it minimal, so it is not blocked
                continue
            t0 = time.perf_counter()
            keys = witness_keys(res)
            t1 = time.perf_counter()
            d = S4.descriptor(X.tree(res))
            folded = fold.write(d)
            t2 = time.perf_counter()
            write["R2"] += t1 - t0
            write["R3"] += t2 - t1
            bank.add({"episode": ep, "kind": kind, "label": lab, "raw": raw, "residual": res, "keys": keys, "motif": tuple(sorted(keys)), "desc": d, "folded": folded, "text": fmt(raw)})
        write["R3"] += write["R2"]                     # R3 sets its budget from R2's count, so it pays for both indexes
        write["R4"] = write["R3"]
        B, before, pre_n = bank.all(), L.rules, len(L.laws)
        par = teach_parent(w, L, rng_for(seed, 50, "tier1"))
        start = len(L.laws)
        new = [(L.laws[i]["l"], L.laws[i]["r"]) for i in par]
        PR = X.Rules(new)
        unlock = {b["episode"] for b in B if PR.nf(b["residual"], X.Cost()) != b["residual"]}
        arms = {}
        for arm in order:
            F = clone(L)
            c0 = F.acq.as_dict()
            clear_caches()
            t0 = time.perf_counter()
            chosen, info = select(arm, B, new, fold, before)
            for b in chosen:
                F.step(b["raw"])
            sec = time.perf_counter() - t0
            c1, D = F.acq.as_dict(), descendants(F, par, start)
            eps = {b["episode"] for b in chosen}
            useful = sum(score(w, w.rules([F.laws[i]]), T3 + TT)["saved"] > 0 for i in D)
            s0, tt = score(w, F.rules, T3), score(w, F.rules, TT)
            curve, bad = [s0["saved"]], s0["unsound"] + tt["unsound"]
            for k in range(N_FWD):
                a = 2 * max(DENSITY) + 2 * k
                for _, t in pool[a:a + 2]:
                    F.step(t)
                s = score(w, F.rules, T3)
                curve.append(s["saved"])
                bad += s["unsound"]
            arms[arm] = {"woken": len(chosen), "true_wakes": len(eps & unlock), "false_wakes": len(eps - unlock), "missed": len(unlock - eps), "descendants": len(D), "useful": useful,
                         "D_names": sorted(w.c.name(F.laws[i]) for i in D), "curve": curve, "T_test": tt["saved"], "unsound": bad, "wake_seconds": sec,
                         "write_seconds": write[arm], "billed": {q: c1[q] - c0[q] for q in ("checks", "lookups", "candidates", "matches", "sig_evals")}, **info}
        out["density"][dens] = {"bank": len(B), "bank_kinds": dict(Counter(b["kind"] for b in B)), "decoys_built": len(dec), "unlockable": len(unlock), "parents": len(par), "laws_before_P": pre_n - w.n,
                                "spine_intact": all(fmt(b["raw"]) == b["text"] for b in B), "pre_D_fillers": dict(Counter(lab.split(",")[0] for lab, _ in pre)), "arms": arms}
    return out


def summarise_replay(rows):
    out = {"histories": len(rows), "base": mean([r["base"] for r in rows]), "direct_Local8": mean([r["direct_Local8"] for r in rows]), "density": {}}
    for k in DENSITY:
        d = [r["density"][k] for r in rows]
        o = {"bank": mean([x["bank"] for x in d]), "unlockable": mean([x["unlockable"] for x in d]),
             "bank_kinds": {q: mean([x["bank_kinds"].get(q, 0) for x in d]) for q in ("tier2", "decoy", "natural")},
             "spine_intact": all(x["spine_intact"] for x in d), "arms": {}}

        def tot(z):
            return z["wake_seconds"] + z["write_seconds"]
        for a in RARMS:
            v = [x["arms"][a] for x in d]
            s = {q: mean([z[q] for z in v]) for q in ("woken", "true_wakes", "false_wakes", "missed", "descendants", "useful", "wake_seconds", "write_seconds", "T_test")}
            s["descendant_rate"], s["unsound"] = mean([z["descendants"] > 0 for z in v]), sum(z["unsound"] for z in v)
            s["billed"] = {q: mean([z["billed"][q] for z in v]) for q in v[0]["billed"]}
            s["reread_nodes"] = mean([z.get("reread_nodes", 0) for z in v])
            s["curve"] = [mean([z["curve"][i] for z in v]) for i in range(N_FWD + 1)]
            s["minus_R0"] = [ci([x["arms"][a]["curve"][i] - x["arms"]["R0"]["curve"][i] for x in d]) for i in range(N_FWD + 1)]
            s["minus_R2_at_51"] = ci([x["arms"][a]["curve"][0] - x["arms"]["R2"]["curve"][0] for x in d])
            s["seconds_minus_R2"] = ci([tot(x["arms"][a]) - tot(x["arms"]["R2"]) for x in d])
            s["useful_per_second"] = sum(z["useful"] for z in v) / max(1e-9, sum(map(tot, v)))
            o["arms"][a] = s
        out["density"][k] = o
    return out


# ------------------------------------------------------------------------------------------------ rare quota (M8)
class Counting(X.Rules):
    """Rules that log, per law, how often it fires and how many nodes each firing removes."""

    def __init__(self, laws):
        super().__init__(laws)
        self.fires, self.nodes = Counter(), Counter()

    def root(self, n, cost):
        hit = super().root(n, cost)
        if hit:
            self.fires[hit[1]] += 1
            self.nodes[hit[1]] += X.nsize(n) - X.nsize(hit[0])
        return hit


def mixed_stream(w, seed, prev, n):
    """Half the chasm tasks are Tier-1 and half Tier-2, alternating polarity, shuffled into natural tasks."""
    nat = S4.background(f"{seed}:mix", n - round(prev * n))
    r = rng_for(seed, int(prev * 100), "chasm")
    chasm = []
    for i in range(round(prev * n)):
        pool, side = (w.t1, w.t2)[i % 2], SIDES[(i // 2) % 2]
        chasm.append((("tier1", "tier2")[i % 2], w.draw(r, pool, 1, side)[0][1]))
    s = [("natural", t) for t in nat] + chasm
    r.shuffle(s)
    return s


def keep(ids, order, k):
    return set(sorted(ids, key=lambda i: (-order[i], i))[:k])


def quota_history(w, seed):
    r = rng_for(seed, 0, "material")
    T3, TT = [t for s in SIDES for _, t in w.draw(r, w.t3, N_T3, s)], [w.ttest, W.dual(w.ttest)]
    T2E = [t for s in SIDES for _, t in w.draw(r, w.t2, N_T2E, s)]
    out = {"seed": seed, "prevalence": {}}
    for prev in PREVALENCE:
        s = mixed_stream(w, seed, prev, STREAM)
        L = Learner(w.sup, seed=seed)
        for _, t in s:
            L.step(t)
        R = Counting([(x["l"], x["r"]) for x in L.laws])
        for _, t in s:
            R.nf(X.canon(X.flat(t))[0], X.Cost())
        ids = range(w.n, len(L.laws))
        solo = {i: w.rules([L.laws[i]]) for i in ids}
        tail = {i for i in ids if any(w.c.saves(solo[i], t) > 0 for t in T3 + TT)}             # evaluator-side labels, never used to rank
        par = {i for i in ids if any(w.c.saves(solo[i], t) > 0 for t in T2E)}
        per_fire = {i: R.nodes[i] / R.fires[i] if R.fires[i] else 0 for i in ids}
        p = {"learned": len(ids), "tail_laws_D": len(tail), "parent_laws_P": len(par), "D_fires": sum(R.fires[i] for i in tail), "slots": {}}
        for K in SLOTS:
            core = keep(ids, R.fires, K - K // 4)
            sets = {"frequency": keep(ids, R.fires, K), "hybrid": core | keep([i for i in ids if i not in core], per_fire, K // 4),
                    "total_nodes": keep(ids, R.nodes, K), "unlimited": set(ids)}
            p["slots"][K] = {nm: {"kept": len(S), "D_kept": len(S & tail), "P_kept": len(S & par), **{tn: score(w, w.rules([L.laws[i] for i in sorted(S)]), v)["saved"]
                             for tn, v in (("T3", T3), ("T_test", TT), ("T2", T2E), ("natural", w.natural))}} for nm, S in sets.items()}
        out["prevalence"][prev] = p
    return out


def summarise_quota(rows):
    out = {"histories": len(rows), "prevalence": {}}
    for prev in PREVALENCE:
        d = [r["prevalence"][prev] for r in rows]
        o = {q: mean([x[q] for x in d]) for q in ("learned", "tail_laws_D", "parent_laws_P", "D_fires")}
        o["histories_over_budget"] = {K: sum(x["learned"] > K for x in d) for K in SLOTS}
        for K in SLOTS:
            v = [x["slots"][K] for x in d]
            o[f"K={K}"] = {"mean": {a: {q: mean([x[a][q] for x in v]) for q in v[0][a]} for a in v[0]},
                           "hybrid-frequency": {q: ci([x["hybrid"][q] - x["frequency"][q] for x in v]) for q in ("D_kept", "P_kept", "T3", "T2", "natural")},
                           "hybrid-total_nodes": {q: ci([x["hybrid"][q] - x["total_nodes"][q] for x in v]) for q in ("D_kept", "T3", "T2", "natural")}}
        out["prevalence"][prev] = o
    return out


# ------------------------------------------------------------------------------------------------ router (M9, M10)
def try_rule(l, r, i, n):
    if l[0] != n[0]:
        return None
    if n[0] == NOT:
        for e in X.match(l[1], n[1], {}):
            return X.subst(r, e), i
        return None
    if len(l[1]) <= len(n[1]):
        for e, left in X._args(n[0], l[1], n[1], {}, False):
            return X.mk(n[0], (X.subst(r, e),) + left), i
    return None


class Always(X.Rules):
    """No root index: every rule that is small enough is tried at every node."""

    def __init__(self, laws):
        super().__init__(laws)
        self.all = sorted((e for v in self.by.values() for e in v), key=lambda e: e[2])

    def root(self, n, cost):
        for l, r, i, sz in self.all:
            if sz > X.nsize(n):
                continue
            cost.matches += 1
            hit = try_rule(l, r, i, n)
            if hit:
                return hit
        return None


def features(n):
    """(size, NOT count, binary AND count, binary OR count, operands at the root)."""
    cnt = [0, 0, 0]

    def go(x):
        if x[0] == ATOM:
            return
        if x[0] == NOT:
            cnt[0] += 1
            go(x[1])
        else:
            cnt[x[0] - 1] += len(x[1]) - 1
            for a in x[1]:
                go(a)
    go(n)
    return X.nsize(n), cnt[0], cnt[1], cnt[2], len(n[1]) if n[0] > NOT else 1


CAP = 32


class Routed(X.Rules):
    """Transposed bit planes: plane[f][v] holds the rules whose requirement on feature f is at most v. ANDing five planes gives the
    candidates in one pass. Every requirement is a lower bound preserved by substitution, so no matching rule is dropped."""

    def __init__(self, laws):
        super().__init__(laws)
        self.planes = {}
        for op, es in self.by.items():
            req = [features(e[0]) for e in es]
            self.planes[op] = [[sum(1 << j for j, q in enumerate(req) if min(q[f], CAP) <= v) for v in range(CAP + 1)] for f in range(5)]

    def candidates(self, n):
        pl = self.planes.get(n[0])
        if pl is None:
            return 0
        m = -1
        for f, v in enumerate(features(n)):
            m &= pl[f][min(v, CAP)]
            if not m:
                return 0
        return m

    def root(self, n, cost):
        m, es = self.candidates(n), self.by.get(n[0], ())
        while m:
            j = (m & -m).bit_length() - 1
            m &= m - 1
            cost.matches += 1
            l, r, i, _ = es[j]
            hit = try_rule(l, r, i, n)
            if hit:
                return hit
        return None


def subterms(n):
    yield n
    for a in () if n[0] == ATOM else (n[1],) if n[0] == NOT else n[1]:
        yield from subterms(a)


def router_history(w, seed, wide):
    out = {"seed": seed, "prevalence": {}}
    r = rng_for(seed, 0, "tail")
    for prev in PREVALENCE:
        L = Learner(w.sup, seed=seed)
        for _, t in mixed_stream(w, seed, prev, STREAM):
            L.step(t)
        G, i = Learner(w.sup, seed=seed), 0                        # generic offline rival: natural tasks only, same Local8 lookups
        gen = S4.background(f"{seed}:offline", 2 * STREAM)
        while i < len(gen) and G.acq.lookups < L.acq.lookups:
            G.step(gen[i])
            i += 1
        n_tail = round(prev * 200)
        tail = [w.draw(r, (w.t2, w.t3)[j % 2], 1, SIDES[(j // 2) % 2])[0][1] for j in range(n_tail)]
        nat = S4.background(f"{seed}:eval", 200 - n_tail)
        mine = [(x["l"], x["r"]) for x in L.laws]
        res = {"learned": len(L.laws) - w.n, "offline_learned": len(G.laws) - w.n, "offline_tasks": i, "lookups": [L.acq.lookups, G.acq.lookups], "library": {}}
        quality = (("learned (routed)", Routed(mine), False), ("learned+Local8", Routed(mine), True), ("census7+Local8", w.c.cen, True),
                   ("offline", G.rules, False), ("offline+Local8", G.rules, True), ("census7 only (routed)", Routed(w.cen_laws), False))
        res["quality"] = {nm: {"tail": score(w, R, tail, l8)["saved"], "natural": score(w, R, nat, l8)["saved"]} for nm, R, l8 in quality}
        times = defaultdict(list)                                  # running cost of each rival on the same 200 tasks
        for rep in range(5):
            for nm, R, l8 in quality[rep:] + quality[:rep]:
                clear_caches()
                t0 = time.perf_counter()
                for t in tail + nat:
                    X.answer(R, t, X.Cost(), w.sup if l8 else None)
                times[nm].append(time.perf_counter() - t0)
        res["serve_seconds"] = {k: statistics.median(v) for k, v in times.items()}
        for lname, laws in (("history", mine), ("wide", mine + wide)):
            st = {"always": Always(laws), "indexed": X.Rules(laws), "routed": Routed(laws)}
            secs, outs, matches = defaultdict(list), {}, {}
            names = list(st)
            for rep in range(5):
                for nm in names[(rep + seed) % 3:] + names[:(rep + seed) % 3]:
                    clear_caches()
                    cost = X.Cost()
                    t0 = time.perf_counter()
                    o = [X.answer(st[nm], t, cost) for t in tail + nat]
                    secs[nm].append(time.perf_counter() - t0)
                    outs[nm], matches[nm] = o, cost.matches
            total = found = 0
            for t in (tail + nat)[:40]:
                for n in subterms(X.canon(X.flat(t))[0]):
                    if n[0] == ATOM:
                        continue
                    m = st["routed"].candidates(n)
                    for j, (l, rr, k, _) in enumerate(st["routed"].by.get(n[0], ())):
                        if try_rule(l, rr, k, n):
                            total += 1
                            found += m >> j & 1
            med = {k: statistics.median(v) for k, v in secs.items()}
            res["library"][lname] = {"rules": len(laws), "seconds": med, "matches": matches, "same_output": outs["always"] == outs["routed"] == outs["indexed"], "recall": [found, total],
                                     "routed/always": med["routed"] / med["always"], "routed/indexed": med["routed"] / med["indexed"]}
        out["prevalence"][prev] = res
    return out


def summarise_router(rows):
    out = {"histories": len(rows), "prevalence": {}}
    for prev in PREVALENCE:
        d = [r["prevalence"][prev] for r in rows]
        q = d[0]["quality"]
        me = "learned (routed)"
        o = {"learned": mean([x["learned"] for x in d]), "offline_learned": mean([x["offline_learned"] for x in d]), "offline_tasks": mean([x["offline_tasks"] for x in d]),
             "quality": {a: {t: mean([x["quality"][a][t] for x in d]) for t in ("tail", "natural")} for a in q},
             "serve_seconds": {a: mean([x["serve_seconds"][a] for x in d]) for a in q},
             "learned_minus_seconds": {a: ci([x["serve_seconds"][me] - x["serve_seconds"][a] for x in d]) for a in q if a != me},
             "learned_minus": {a: {t: ci([x["quality"][me][t] - x["quality"][a][t] for x in d]) for t in ("tail", "natural")} for a in q if a != me}, "library": {}}
        for lib in ("history", "wide"):
            v = [x["library"][lib] for x in d]
            o["library"][lib] = {"rules": mean([x["rules"] for x in v]), "seconds": {a: mean([x["seconds"][a] for x in v]) for a in v[0]["seconds"]}, "matches": {a: mean([x["matches"][a] for x in v]) for a in v[0]["matches"]},
                                 "routed/always": ci([x["routed/always"] for x in v]), "routed/indexed": ci([x["routed/indexed"] for x in v]), "same_output": all(x["same_output"] for x in v),
                                 "recall": [sum(x["recall"][i] for x in v) for i in (0, 1)]}
        out["prevalence"][prev] = o
    return out


def main(mode, out, n, smoke):
    t0 = time.perf_counter()
    w = World()
    seeds = [(SMOKE if smoke else SEEDS)[mode] + h for h in range(n)]
    assert all(30000 <= s <= 30999 for s in seeds)
    wide = []
    if mode == "router":
        d = json.loads((pathlib.Path(__file__).resolve().parents[2] / "receipts4/natural-rate-exposed-a001.json").read_text(encoding="utf-8"))
        wide = [tuple(map(parse, x["law"].split(" -> "))) for x in d["laws"]]
    rows = []
    for h, s in enumerate(seeds):
        if mode == "fork":
            rows.append(fork_history(w, s))
        elif mode == "replay":
            rows.append(replay_history(w, s, RARMS[h % 5:] + RARMS[:h % 5]))
        elif mode == "quota":
            rows.append(quota_history(w, s))
        else:
            rows.append(router_history(w, s, wide))
        print(h, round(time.perf_counter() - t0), flush=True)
    f = {"fork": summarise_fork, "replay": summarise_replay, "quota": summarise_quota, "router": summarise_router}[mode]
    if mode in ("fork", "replay"):
        S = {k: f([r for r in rows if r["stratum"] == k]) for k in ("clean", "contaminated") if any(r["stratum"] == k for r in rows)}
    else:
        S = f(rows)
    res = {"stage": f"AD-DF-04 Family W {mode} sweep (CONSTRUCTED curriculum, exposed, no fresh seed, no freeze)", "smoke": smoke, "seeds": [seeds[0], seeds[-1]],
           "pools": {"tier1": len(w.t1), "tier2": len(w.t2), "tier3": len(w.t3)}, "summary": S, "seconds": round(time.perf_counter() - t0, 1), "rows": rows}
    pathlib.Path(out).write_text(json.dumps(res) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"pools": res["pools"], "seconds": res["seconds"], "summary": S}))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], int(sys.argv[3]), "smoke" in sys.argv)
