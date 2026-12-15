"""Mandatory analytical witnesses W1-W5 for AE-04R (exact, Fraction arithmetic).

Each witness states its pre-registered expectation (contracts/AE04R-STATISTICAL-PRECOMMITMENT.json).
W1 and W2 are searches over a declared finite family; a match is a construction that realises the
expectation, reported as such (it demonstrates a mechanism, it is not population evidence). A search
that does not realise the expectation is reported as not reproduced, with the closest instance.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import math  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from itertools import combinations, permutations, product  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from ae04r import tabular as T  # noqa: E402


def bit_problem(M, pool, budget, target):
    """pool: tuple of (bit vector over M worlds, reliability Fraction). Uniform prior, binary outcomes."""
    prior = tuple((w, F(1, M)) for w in range(M))
    acts = []
    for k, (bits, r) in enumerate(pool):
        def ch(w, bits=bits, r=r):
            b = bits[w]
            return {b: F(1)} if r == 1 else {b: r, 1 - b: 1 - r}
        acts.append(X.Action(f"a{k}", ch))
    return X.Problem(prior=prior, target=target, actions=tuple(acts), budget=budget)


def fixed_best(prob):
    names = [a.name for a in prob.actions]
    best, arg = None, None
    for L in range(0, prob.budget + 1):
        for seq in permutations(names, L):
            v = X.fixed_design_value(prob, seq)
            if best is None or v > best:
                best, arg = v, seq
    return best, arg


# ---------- W1: adaptive advantage over the best fixed design (expected fixed 0.9, adaptive 0.95, delta 0.05)
def w1():
    hits, best = [], None
    searched = 0
    for M in (3, 4):
        target = lambda w: w  # noqa: E731  (identify)
        bitvecs = [bv for bv in product((0, 1), repeat=M) if 0 < sum(bv) < M]
        cands = [(bv, r) for bv in bitvecs for r in (F(1), F(9, 10))]
        for n_act in (2, 3):
            for budget in (2, 3):
                for combo in combinations(cands, n_act):
                    prob = bit_problem(M, combo, budget, target)
                    f, arg = fixed_best(prob)
                    a, _ = X.optimal_value(prob)
                    searched += 1
                    rec = {"M": M, "n_actions": n_act, "budget": budget, "fixed": str(f), "adaptive": str(a),
                           "delta": str(a - f), "fixed_sequence": list(arg) if arg else [],
                           "pool": [[list(bv), str(r)] for bv, r in combo]}
                    if best is None or (a - f) > F(best["delta"]):
                        best = rec
                    if f == F(9, 10) and a == F(19, 20):
                        hits.append(rec)
    exact = hits[0] if hits else None
    return {"id": "W1", "expected": {"fixed": "0.9", "adaptive": "0.95", "delta": "0.05"},
            "family": "uniform prior, identify target, binary channels with reliability 1 or 9/10, M in {3,4}, 2-3 actions, budget 2-3",
            "searched_instances": searched, "exact_realisation_found": exact is not None,
            "exact_realisation": exact, "largest_delta_found": best,
            "status": "realised_by_construction_in_family" if exact else "not_reproduced_in_family",
            "caveat": "A realisation is a mechanism witness inside the declared family, not evidence about a population."}


# ---------- W2: greedy target-risk fails against the optimum (expected greedy 0.4, optimal 1.0)
def w2(reliabilities=(F(1), F(9, 10)), n_acts=(3, 4)):
    M = 4
    target = lambda w: w  # noqa: E731
    bitvecs = [bv for bv in product((0, 1), repeat=M) if 0 < sum(bv) < M]
    cands = [(bv, r) for bv in bitvecs for r in reliabilities]
    found = None
    searched = 0
    closest = None
    for n_act in n_acts:
        for combo in combinations(cands, n_act):
            prob = bit_problem(M, combo, 2, target)
            opt, _ = X.optimal_value(prob)
            if opt != 1:
                continue
            g, _ = X.greedy_policy_value(prob, "target_risk")
            gi, _ = X.greedy_policy_value(prob, "info_gain")
            searched += 1
            rec = {"n_actions": n_act, "budget": 2, "optimal": str(opt), "greedy_target_risk": str(g),
                   "greedy_info_gain": str(gi),
                   "pool": [[list(bv), str(r)] for bv, r in combo]}
            if closest is None or abs(g - F(2, 5)) < abs(F(closest["greedy_target_risk"]) - F(2, 5)):
                closest = rec
            if g == F(2, 5) and found is None:
                found = rec
    return {"id": "W2", "expected": {"optimal": "1.0", "greedy_target_risk": "0.4"},
            "family": "uniform prior over 4 worlds, identify target, binary channels (reliability 1 or 9/10), 3-4 actions, budget 2; only instances with optimum 1 considered",
            "searched_instances_with_optimum_1": searched, "exact_realisation_found": found is not None,
            "exact_realisation": found, "closest_to_0.4": closest,
            "status": "realised_by_construction_in_family" if found else "not_reproduced_in_family",
            "caveat": "Mechanism witness inside the declared family."}


# ---------- W3: XOR pairwise independence (I(T;A)=I(T;B)=0, I(T;A,B)=1 bit)
def w3():
    joint = {}
    for a, b in product((0, 1), repeat=2):
        t = a ^ b
        joint[(t, a, b)] = F(1, 4)

    def mi(which):
        # I(T; S) in bits from the exact joint over (t, s); S is A, B, or (A, B)
        pt, ps, pts = {}, {}, {}
        for (t, a, b), p in joint.items():
            s = {"A": (a,), "B": (b,), "AB": (a, b)}[which]
            pt[t] = pt.get(t, F(0)) + p
            ps[s] = ps.get(s, F(0)) + p
            pts[(t, s)] = pts.get((t, s), F(0)) + p
        val = 0.0
        for (t, s), p in pts.items():
            val += float(p) * math.log2(float(p) / (float(pt[t]) * float(ps[s])))
        return val

    i_a, i_b, i_ab = mi("A"), mi("B"), mi("AB")
    return {"id": "W3", "expected": {"I_T_A": 0, "I_T_B": 0, "I_T_AB_bits": 1},
            "observed": {"I_T_A": round(i_a, 12), "I_T_B": round(i_b, 12), "I_T_AB_bits": round(i_ab, 12)},
            "status": "reproduced" if abs(i_a) < 1e-12 and abs(i_b) < 1e-12 and abs(i_ab - 1) < 1e-12 else "not_reproduced",
            "meaning": "Pairwise-independent inputs can be jointly perfectly informative: no single-input score ranks the pair."}


# ---------- W4: non-admissible relabelling (target not moved with its world) is refused, not silently transported
def w4():
    M = 4
    prior = tuple(F(1, M) for _ in range(M))
    tgt = (0, 0, 1, 1)
    ch = {"x": (((0, F(1)),), ((0, F(1)),), ((1, F(1)),), ((1, F(1)),)),
          "y": (((0, F(9, 10)), (1, F(1, 10))), ((1, F(9, 10)), (0, F(1, 10))), ((0, F(9, 10)), (1, F(1, 10))), ((1, F(9, 10)), (0, F(1, 10))))}
    base = T.TabProblem(prior, tgt, ("x", "y"), ch, 2)
    key0, canon0, wmap0, nmap0 = T.canonical(base)
    table, root = T.build_table(canon0.to_problem(), canon0.budget, {i: i for i in range(M)})
    # admissible relabelling: move the world, its prior, its target and its channel values together
    perm = [2, 0, 3, 1]
    adm = T.TabProblem(tuple(prior[perm[j]] for j in range(M)), tuple(tgt[perm[j]] for j in range(M)), base.acts,
                       {a: tuple(base.ch[a][perm[j]] for j in range(M)) for a in base.acts}, 2)
    k_adm, _, _, _ = T.canonical(adm)
    # Non-admissible: the target stays put while world, prior and channels move (all 24 world orders).
    refused = 0          # key differs from the base key: reuse refused
    iso_by_key = 0       # key equal although target was not moved: the problem is isomorphic (symmetric base), so reuse is exact
    silent_wrong = 0     # key equal but forced value differs from the optimum: would be a silent false reuse (must be 0)
    forced_right = 0     # key refused but a forced walk happens to match the optimum (coincidence, not reuse)
    forced_wrong = 0     # key refused and forced walk differs: shows the guard is load-bearing
    forced_error = 0
    cases = []
    from itertools import permutations as _perms
    n_bad = 0
    for p in _perms(range(M)):
        if list(p) == list(range(M)):
            continue
        n_bad += 1
        bad = T.TabProblem(tuple(prior[p[j]] for j in range(M)), tgt,
                           base.acts, {a: tuple(base.ch[a][p[j]] for j in range(M)) for a in base.acts}, 2)
        kb, _, wm, nm = T.canonical(bad)
        opt_bad = X.optimal_value(bad.to_problem())[0]
        if kb != key0:
            refused += 1
        else:
            iso_by_key += 1
        try:
            fv = T.transported_walk(bad, table, wm, nm)[0]
            if kb == key0:
                silent_wrong += int(fv != opt_bad)
            elif fv == opt_bad:
                forced_right += 1
            else:
                forced_wrong += 1
                if len(cases) < 3:
                    cases.append({"order": list(p), "forced": str(fv), "optimum": str(opt_bad)})
        except Exception:  # noqa: BLE001
            forced_error += 1
    return {"id": "W4", "expected": "admissible relabelling reuses exactly; non-admissible one is refused by the key, or is isomorphic and then exact (no silent wrong transport)",
            "admissible_key_matches_base": k_adm == key0,
            "non_admissible_orders": n_bad, "refused_by_key": refused, "key_equal_isomorphic": iso_by_key,
            "silent_wrong_values": silent_wrong,
            "forced_transport_right_by_coincidence": forced_right, "forced_transport_wrong": forced_wrong,
            "forced_transport_error": forced_error, "forced_wrong_examples": cases,
            "base_root": str(root),
            "status": "reproduced" if (k_adm == key0 and silent_wrong == 0) else "not_reproduced",
            "reading": "Every non-admissible order is either refused or isomorphic, and no silent wrong value occurs. A forced walk on a refused problem is wrong in some orders, so the key guard is load-bearing."}


# ---------- W5: zero-value composition (a worthless component changes nothing)
def w5():
    # component A: world a in {0,1}, uniform; noiseless query of a
    # component B: world b in {0,1}, uniform; noiseless query of b; composite target depends on a only
    worlds = [(a, b) for a in (0, 1) for b in (0, 1)]
    prior = tuple(((a, b), F(1, 4)) for a, b in worlds)
    tgt = lambda w: w[0]  # noqa: E731
    xa = X.Action("xA", lambda w: {w[0]: F(1)})
    xb = X.Action("xB", lambda w: {w[1]: F(1)})
    res = {}
    for budget in (1, 2):
        comp = X.Problem(prior=prior, target=tgt, actions=(xa, xb), budget=budget)
        only_a = X.Problem(prior=prior, target=tgt, actions=(xa,), budget=budget)
        only_b = X.Problem(prior=prior, target=tgt, actions=(xb,), budget=budget)
        res[f"budget{budget}"] = {"composed": str(X.optimal_value(comp)[0]), "A_alone": str(X.optimal_value(only_a)[0]),
                                  "B_alone": str(X.optimal_value(only_b)[0])}
    ok = all(v["composed"] == v["A_alone"] and v["B_alone"] == "1/2" for v in res.values())
    return {"id": "W5", "expected": "composed value equals A alone (B worthless); B alone equals the prior accuracy 1/2",
            "observed": res, "status": "reproduced" if ok else "not_reproduced"}


def main():
    w2_wide = w2(reliabilities=(F(1), F(9, 10), F(4, 5), F(3, 4)), n_acts=(3,))
    w2_wide["id"] = "W2-wide"
    w2_base = w2()
    out = {"schema": "ae04r.analytical_witnesses/1", "authority": "proposed", "qualification": "HOLD",
           "witnesses": [w3(), w4(), w5(), w1(), w2_base, w2_wide]}
    (MAN / "ANALYTICAL-WITNESSES-AE04R.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    for w in out["witnesses"]:
        print(w["id"], w["status"], {k: v for k, v in w.items() if k in ("observed", "exact_realisation_found", "searched_instances", "searched_instances_with_optimum_1", "non_admissible_refused", "admissible_key_matches_base", "largest_delta_found", "closest_to_0.4", "forced_transport_of_non_admissible_value", "non_admissible_optimum", "base_root")})


if __name__ == "__main__":
    main()
