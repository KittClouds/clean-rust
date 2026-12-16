"""AD-DF-04 Family V: many distinct chasm shapes behind the parent law the learner actually acquires.

    python -B sidecar/ad4/family_v.py <out.json> [shapes=60] [seed=30800]

Exposed seeds only (block 30000-30999). Design and preflight; no sweep arm is run here.

Shape   T2 = (U & V) & ((U | W) & X). Learned P_9 rewrites it to V & (U & X), so S = U & X becomes one subtree.
        D0 = (S -> S*), S* the Local8 representative of S, with the atoms of S read as variables. It is fixed by the
        generator, before and independently of any learner.
        T3 = Z & (an instance of D0's left side with compound operands over fresh atoms), Z a fresh operand. This is the
        position S has after P_9, whose result is V & S.
        T3_bare = the same kind of instance without Z: a stricter transfer test, reported but not primary.
        decoy = T2 with the second U replaced by an atom permutation U2 of it (same shallow descriptor, P_9 blocked).
Gates   test the target and the solver state only, always with the full normaliser and the LEARNED parent:
  G1 canonical form computable, more than 4 essential atoms       G2 census7 saves 0 on T2
  G3 Local8 saves 0 on T2                                         G4 census7 + P shrinks T2
  G5 Local8 still improves that normal form                       G6 census7 + P does not change S (D0 not derivable)
  G7 T3 and T3_bare: census7, Local8, census7 + P each save 0;
     D0 saves > 0                                                 G8 decoy ties the descriptor; census7 + P and Local8
                                                                     save 0 on it
  and D0 is strictly shrinking and distinct (up to renaming) from that of every shape already accepted.
Whether a learner acquires a descendant is NOT a gate. It is measured afterwards on all accepted shapes.
"""
import itertools
import json
import pathlib
import random
import sys
import time
from collections import Counter

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import chasm4 as C  # noqa: E402
import run3  # noqa: E402
import sweep4 as S4  # noqa: E402
from calib4 import descriptor  # noqa: E402
from canon4 import CanonTooLarge, atoms, canon_rule, to_canonical  # noqa: E402
from gen import random_term  # noqa: E402
from learner3 import M3  # noqa: E402
from pattern import Cost, index_rules, normalize2, rebuild, shrinking  # noqa: E402
from terms import fmt, size, substitute  # noqa: E402

A, AND_, OR_ = C.A, C.AND_, C.OR_
T3_TRIES, MAX_ATOMS = 40, 8


class Solver:
    """census7 and census7 + learned P_9, with exact Local8."""

    def __init__(self):
        run3.configure(4)
        self.sup = run3.get_support()
        self.base = S4.Fork(M3["exp"], self.sup)
        self.census_idx = self.base.idx
        self.p = S4.acquire_parent(self.base, "learned", random.Random(30899))
        self.p_idx = self.base.idx
        lit = S4.fork(self.base)
        lit.replace_law(self.p, *C.P9_pattern(), "parent-literal")
        self.literal_idx = lit.idx

    def nf(self, t, idx):
        return normalize2(t, idx, Cost())

    def local8(self, t):
        return self.sup.improve(t, Cost())

    def inert(self, t, *idxs):
        return all(size(self.nf(t, i)) == size(t) for i in idxs) and self.local8(t) is None

    def minimal(self, t):
        return self.nf(t, self.p_idx) == t and self.local8(t) is None


def make_t3(rng, sv, L, R, context):
    d0 = index_rules([(L, R)])
    vs = sorted(atoms(L))
    for _ in range(T3_TRIES):
        left, env, nxt = MAX_ATOMS - len(vs) - context, {}, 0
        for v in rng.sample(vs, len(vs)):
            k = min(rng.choice((1, 1, 2, 3)), left + 1)
            left -= k - 1
            names = list(range(nxt, nxt + k))
            nxt += k
            t = A(names[0])
            for n in names[1:]:
                t = (AND_ if rng.random() < 0.5 else OR_)(t, A(n))
            env[v] = t
        try:
            inst = substitute(L, env)
            t = to_canonical(AND_(A(nxt), inst) if context else inst)[0]
        except CanonTooLarge:
            continue
        if sv.inert(t, sv.census_idx, sv.p_idx) and size(sv.nf(t, d0)) < size(t):
            return t
    return None


def make_decoy(rng, sv, U, V, W, X, t2):
    names = sorted(atoms(U))
    perms = [p for p in itertools.permutations(names)][1:]
    rng.shuffle(perms)
    want = descriptor(t2)
    for p in perms:
        U2 = rebuild(U, dict(zip(names, p)))
        if U2 == U:
            continue
        try:
            t = to_canonical(AND_(AND_(U, V), AND_(OR_(U2, W), X)))[0]
        except CanonTooLarge:
            continue
        if descriptor(t) == want and sv.inert(t, sv.census_idx, sv.p_idx):
            return t
    return None


def propose(rng, sv, funnel, seen):
    funnel["proposed"] += 1
    k = rng.choice((2, 3, 4))
    U = random_term(rng, list(range(k)), rng.randint(3, 7))
    X = random_term(rng, list(range(k)), rng.randint(3, 7))
    if not (sv.minimal(U) and sv.minimal(X)):
        return None
    funnel["operands_minimal"] += 1
    S = AND_(U, X)
    S_star = sv.local8(S)
    if S_star is None or not shrinking(S, S_star):
        return None
    funnel["S_reducible_by_Local8"] += 1
    if sv.nf(S, sv.p_idx) != S:
        return None
    funnel["G6"] += 1
    key = canon_rule(S, S_star)[0]
    if key in seen:
        return None
    funnel["distinct_D0"] += 1
    nv = rng.choice((2, 3))
    V = random_term(rng, list(range(k, k + nv)), rng.randint(3, 5))
    W = A(k + nv)
    if not sv.minimal(V):
        return None
    funnel["V_minimal"] += 1
    try:
        t2 = to_canonical(C.P9_lhs(U, V, W, X))[0]
    except CanonTooLarge:
        return None
    if len(sv.sup.analyse(t2)[3]) <= sv.sup.bound:
        return None
    funnel["G1"] += 1
    if size(sv.nf(t2, sv.census_idx)) != size(t2):
        return None
    funnel["G2"] += 1
    if sv.local8(t2) is not None:
        return None
    funnel["G3"] += 1
    a = sv.nf(t2, sv.p_idx)
    if size(a) >= size(t2):
        return None
    funnel["G4"] += 1
    b = sv.local8(a)
    if b is None:
        return None
    funnel["G5"] += 1
    t3, bare = make_t3(rng, sv, S, S_star, True), make_t3(rng, sv, S, S_star, False)
    if t3 is None or bare is None:
        return None
    funnel["G7"] += 1
    decoy = make_decoy(rng, sv, U, V, W, X, t2)
    if decoy is None:
        return None
    funnel["G8"] += 1
    seen.add(key)
    lit = sv.nf(t2, sv.literal_idx)
    d0 = index_rules([(S, S_star)])
    return {"D0": (S, S_star), "T2": t2, "T3": t3, "T3_bare": bare, "decoy": decoy, "U": U, "V": V, "X": X,
            "sizes": {"T2": size(t2), "after_P": size(a), "after_gap": size(b), "T3": size(t3),
                      "T3_after_D0": size(sv.nf(t3, d0)), "S": size(S), "S_star": size(S_star)},
            "literal_P_gap_open": sv.local8(lit) is not None}


def generate(sv, seed, n, cap=400_000, seen=None):
    rng, funnel, seen, out = random.Random(seed), Counter(), set() if seen is None else seen, []
    while len(out) < n and funnel["proposed"] < cap:
        s = propose(rng, sv, funnel, seen)
        if s:
            out.append(s)
    return out, funnel


def learnability(sv, s):
    """Outcome, not a gate. A learner holding only census7 + P_9 sees T2 once; then Tier-3 with and without descendants."""
    F = S4.fork(sv.base)
    F.step(s["T2"])
    D = S4.descendants(F, sv.p)
    B = S4.fork(sv.base)
    B.block_in_gaps([(B.laws[sv.p]["l"], B.laws[sv.p]["r"])])
    nb = len(B.laws)
    B.step(s["T2"])
    full = S4.evaluate(F.library(), sv.sup, [s["T3"]], "A")
    noD = S4.evaluate(S4.drop_ids(F, D), sv.sup, [s["T3"]], "C")
    bare = S4.evaluate(F.library(), sv.sup, [s["T3_bare"]], "bare")
    orphan = S4.evaluate(S4.drop_ids(F, {sv.p}), sv.sup, [s["T3"]], "D")
    return {"descendants": [fmt(F.laws[i]["l"]) + " -> " + fmt(F.laws[i]["r"]) for i in sorted(D)],
            "sound": all(S4.sound_on_all_worlds(F.laws[i]["l"], F.laws[i]["r"]) for i in D),
            "blocked_arm_new_laws": len(B.laws) - nb, "T3_saved": full["saved"], "T3_bare_saved": bare["saved"], "T3_saved_without_D": noD["saved"],
            "T3_saved_without_P": orphan["saved"], "unsound": full["unsound"] + bare["unsound"] + noD["unsound"] + orphan["unsound"],
            "keys": [repr(canon_rule(F.laws[i]["l"], F.laws[i]["r"])[0]) for i in sorted(D)]}


def main(out, n, seed):
    assert 30000 <= seed <= 30999
    t0 = time.perf_counter()
    sv = Solver()
    shapes, funnel = generate(sv, seed, n)
    t_gen = time.perf_counter() - t0
    learn = [learnability(sv, s) for s in shapes]
    k = len(shapes)
    # independent re-check with the arm code path: every gate that the sweeps rely on
    cen = S4.Learner4(M3["census"], sv.sup).library()
    re = {t: S4.evaluate(cen, sv.sup, [s[t] for s in shapes], "c") for t in ("T2", "T3", "T3_bare", "decoy")}
    q = S4.gap_keys(sv.base.laws[sv.p]["l"])
    laws = Counter(x for r in learn for x in r["keys"])
    saved = [r["T3_saved"] for r in learn]
    mean = S4.mean
    summary = {
        "accepted": k, "requested": n, "distinct_T2": len({s["T2"] for s in shapes}),
        "distinct_T3": len({s["T3"] for s in shapes}), "distinct_D0": len({canon_rule(*s["D0"])[0] for s in shapes}),
        "acceptance_rate": k / funnel["proposed"], "funnel": dict(funnel),
        "D0_sound_all_worlds": sum(S4.sound_on_all_worlds(*s["D0"]) for s in shapes),
        "census7_recheck": re, "literal_P_gap_open": sum(s["literal_P_gap_open"] for s in shapes),
        "R2_key_hits_T2": sum(q <= S4.gap_keys(s["T2"]) for s in shapes),
        "R2_key_hits_decoy": sum(q <= S4.gap_keys(s["decoy"]) for s in shapes),
        "mean_sizes": {x: mean([s["sizes"][x] for s in shapes]) for x in shapes[0]["sizes"]},
        "T3_D0_saving_distribution": dict(sorted(Counter(s["sizes"]["T3"] - s["sizes"]["T3_after_D0"] for s in shapes).items()))}
    outcome = {"acquired_descendant": sum(bool(r["descendants"]) for r in learn), "sound": all(r["sound"] for r in learn),
               "acquired_with_P_blocked": sum(r["blocked_arm_new_laws"] > 0 for r in learn),
               "T3_helped": sum(x > 0 for x in saved), "T3_bare_helped": sum(r["T3_bare_saved"] > 0 for r in learn), "T3_saved_mean": mean(saved),
               "T3_saved_without_D_mean": mean([r["T3_saved_without_D"] for r in learn]),
               "T3_saved_without_P_mean": mean([r["T3_saved_without_P"] for r in learn]),
               "T3_saved_distribution": dict(sorted(Counter(saved).items())),
               "unsound": sum(r["unsound"] for r in learn), "distinct_learned_laws": len(laws),
               "learned_laws_shared_by_shapes": sum(c > 1 for c in laws.values())}
    res = {"stage": "AD-DF-04 Family V design preflight (exposed, no fresh seed, no freeze, no sweep)", "seed": seed,
           "parent": fmt(sv.base.laws[sv.p]["l"]) + " -> " + fmt(sv.base.laws[sv.p]["r"]), "summary": summary,
           "learnability_outcome_not_a_gate": outcome, "generate_seconds": round(t_gen, 1),
           "seconds": round(time.perf_counter() - t0, 1),
           "shapes": [{**{x: fmt(s[x]) for x in ("U", "V", "X", "T2", "T3", "T3_bare", "decoy")}, "D0": " -> ".join(map(fmt, s["D0"])),
                       "sizes": s["sizes"], "literal_P_gap_open": s["literal_P_gap_open"],
                       "learn": {a: b for a, b in r.items() if a != "keys"}} for s, r in zip(shapes, learn)]}
    pathlib.Path(out).write_text(json.dumps(res, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"summary": summary, "outcome": outcome, "gen_s": t_gen, "s": res["seconds"]}, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 60, int(sys.argv[3]) if len(sys.argv) > 3 else 30800)
