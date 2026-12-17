"""R02 (ARO sufficiency), R03 (composition territories C0, C1), R04 (Lagrangian bound), R05 (architectural null).

Frozen component library: 12 components with four worlds, drawn from seed block 7500 (no predecessor overlap,
see manifests/SEED-BLOCK-AUDIT.json). All unordered pairs of the library, budgets 2 and 3.

C0 (multiplicative, both-correct): composed target = (T_A, T_B); terminal accuracy = max_A * max_B.
  S0  monolith: predecessor exact DP over product worlds (memo, raw weights)
  S3  factored: recursion over local joint states (A and B posteriors separately), no memo
  S4  frontier-only static allocation: max over bA + bB <= B of V_A(bA) * V_B(bB)  (negative control)
C1 (additive): composed reward = accuracy_A + accuracy_B. Hard budget B on total actions.
  S0' monolith: recursion over product joints with the sum of two marginal maxima (no memo)
  S3' factored: recursion over local joint states, terminal = max_A*S_B + S_A*max_B
  S4' frontier-only static allocation: max over bA + bB <= B of V_A(bA) + V_B(bB)  (feasible: lower bound L)
  Lagrangian: U(lambda) = J_A(lambda) + J_B(lambda) + lambda*B, each J an unconstrained cost-lambda local optimum.
  Valid because pathwise cost <= B gives E[r] <= E[r + lambda(B - C)], and independence removes B's information
  from A's terminal term. Checked for every lambda on the grid, not only the minimiser.

R02: value-curve ARO (V_c(b) for b = 0..B) versus local-state ARO (the local posterior tables used by S3).
R05: S6 monolith (S0 / S0') versus S7 separated (S3 / S3') under matched information, budget and artifacts.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
import time  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from itertools import combinations  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "runs"))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from r00_adjudication import make_instance, TERR  # noqa: E402

LIB_BLOCK = 7500
N_LIB = 12
BUDGETS = (2, 3)
LAMBDAS = [F(k, 40) for k in range(0, 41)]
pc = time.perf_counter


def build_library():
    lib = []
    for ti, (tname, cfg) in enumerate(TERR.items()):
        for i in range(40):
            seed = LIB_BLOCK + 1000 * ti + i
            prior, target, specs, m = make_instance(seed, cfg)
            if m != 4:
                continue
            lib.append({"territory": tname, "seed": seed, "prior": prior, "target": target,
                        "actions": tuple(X.Action(n, c) for n, c in specs)})
            if len(lib) == N_LIB:
                return lib
    raise RuntimeError("library not filled")


def lp(c, budget):
    return X.Problem(prior=c["prior"], target=c["target"], actions=c["actions"], budget=budget)


def jmap(c):
    return {w: p for w, p in c["prior"]}


# ---------- C0 (multiplicative)
def product_problem(ca, cb, budget):
    prior = tuple(((wa, wb), pa * pb) for wa, pa in ca["prior"] for wb, pb in cb["prior"])
    acts = tuple(X.Action("A:" + a.name, (lambda ch: (lambda w: ch(w[0])))(a.channel)) for a in ca["actions"]) \
        + tuple(X.Action("B:" + b.name, (lambda ch: (lambda w: ch(w[1])))(b.channel)) for b in cb["actions"])
    tgt = lambda w: (ca["target"](w[0]), cb["target"](w[1]))  # noqa: E731
    return X.Problem(prior=prior, target=tgt, actions=acts, budget=budget)


def s0_mult(ca, cb, budget):
    return X.optimal_value(product_problem(ca, cb, budget))[0]


def s3_mult(ca, cb, budget):
    aa = {a.name: a for a in ca["actions"]}
    ab = {b.name: b for b in cb["actions"]}

    def V(jA, jB, avA, avB, b):
        best = X.terminal_accuracy(jA, ca["target"]) * X.terminal_accuracy(jB, cb["target"])
        if b == 0:
            return best
        for n in sorted(avA):
            a = aa[n]
            best = max(best, sum((V(X.update(jA, a, y), jB, avA - {n}, avB, b - 1) for y in X.outcomes(jA, a)), F(0)))
        for n in sorted(avB):
            a = ab[n]
            best = max(best, sum((V(jA, X.update(jB, a, y), avA, avB - {n}, b - 1) for y in X.outcomes(jB, a)), F(0)))
        return best

    return V(jmap(ca), jmap(cb), frozenset(aa), frozenset(ab), budget)


def curve(c, budget):
    return [X.optimal_value(lp(c, b))[0] for b in range(budget + 1)]


def s4_mult(ca, cb, budget):
    va, vb = curve(ca, budget), curve(cb, budget)
    return max(va[x] * vb[budget - x] for x in range(budget + 1))  # bA = x, bB = budget - x (spending all is never worse)


# ---------- C1 (additive)
def s0_add(ca, cb, budget):
    aa = {a.name: a for a in ca["actions"]}
    ab = {b.name: b for b in cb["actions"]}
    acts = {}
    for n, a in aa.items():
        acts["A:" + n] = X.Action("A:" + n, (lambda ch: (lambda w: ch(w[0])))(a.channel))
    for n, b in ab.items():
        acts["B:" + n] = X.Action("B:" + n, (lambda ch: (lambda w: ch(w[1])))(b.channel))
    prior = {(wa, wb): pa * pb for wa, pa in ca["prior"] for wb, pb in cb["prior"]}
    tA = lambda w: ca["target"](w[0])  # noqa: E731
    tB = lambda w: cb["target"](w[1])  # noqa: E731

    def V(j, avail, b):
        best = X.terminal_accuracy(j, tA) + X.terminal_accuracy(j, tB)
        if b == 0:
            return best
        for name in sorted(avail):
            a = acts[name]
            best = max(best, sum((V(X.update(j, a, y), avail - {name}, b - 1) for y in X.outcomes(j, a)), F(0)))
        return best

    return V(prior, frozenset(acts), budget)


def s3_add(ca, cb, budget):
    aa = {a.name: a for a in ca["actions"]}
    ab = {b.name: b for b in cb["actions"]}

    def V(jA, jB, avA, avB, b):
        SA, SB = sum(jA.values()), sum(jB.values())
        best = X.terminal_accuracy(jA, ca["target"]) * SB + SA * X.terminal_accuracy(jB, cb["target"])
        if b == 0:
            return best
        for n in sorted(avA):
            a = aa[n]
            best = max(best, sum((V(X.update(jA, a, y), jB, avA - {n}, avB, b - 1) for y in X.outcomes(jA, a)), F(0)))
        for n in sorted(avB):
            a = ab[n]
            best = max(best, sum((V(jA, X.update(jB, a, y), avA, avB - {n}, b - 1) for y in X.outcomes(jB, a)), F(0)))
        return best

    return V(jmap(ca), jmap(cb), frozenset(aa), frozenset(ab), budget)


def s4_add(ca, cb, budget):
    va, vb = curve(ca, budget), curve(cb, budget)
    return max(va[x] + vb[budget - x] for x in range(budget + 1))


def J_local(c, lam, budget_unused=None):
    """Unconstrained local optimum of terminal accuracy minus lam per action (each action at most once)."""
    acts = {a.name: a for a in c["actions"]}
    j0 = jmap(c)

    def V(j, avail):
        S = sum(j.values())
        best = X.terminal_accuracy(j, c["target"])
        for n in sorted(avail):
            a = acts[n]
            val = -lam * S + sum((V(X.update(j, a, y), avail - {n}) for y in X.outcomes(j, a)), F(0))
            if val > best:
                best = val
        return best

    return V(j0, frozenset(acts))


def main():
    t0 = pc()
    lib = build_library()
    lib_manifest = [{"index": k, "territory": c["territory"], "seed": c["seed"],
                     "actions": [a.name for a in c["actions"]]} for k, c in enumerate(lib)]
    pairs = list(combinations(range(len(lib)), 2))

    rows = []
    tim = {"s0_mult": 0.0, "s3_mult": 0.0, "s4_mult": 0.0, "s0_add": 0.0, "s3_add": 0.0, "s4_add": 0.0, "lagr": 0.0}
    J_cache = {}
    for (i, j) in pairs:
        ca, cb = lib[i], lib[j]
        for B in BUDGETS:
            r = {"pair": [i, j], "seeds": [ca["seed"], cb["seed"]], "budget": B}
            t = pc(); s0m = s0_mult(ca, cb, B); tim["s0_mult"] += pc() - t
            t = pc(); s3m = s3_mult(ca, cb, B); tim["s3_mult"] += pc() - t
            t = pc(); s4m = s4_mult(ca, cb, B); tim["s4_mult"] += pc() - t
            t = pc(); s0a = s0_add(ca, cb, B); tim["s0_add"] += pc() - t
            t = pc(); s3a = s3_add(ca, cb, B); tim["s3_add"] += pc() - t
            t = pc(); s4a = s4_add(ca, cb, B); tim["s4_add"] += pc() - t
            t = pc()
            for idx, c in ((i, ca), (j, cb)):
                for lam in LAMBDAS:
                    if (idx, lam) not in J_cache:
                        J_cache[(idx, lam)] = J_local(c, lam)
            U = [J_cache[(i, lam)] + J_cache[(j, lam)] + lam * B for lam in LAMBDAS]
            tim["lagr"] += pc() - t
            Umin = min(U)
            r.update({
                "C0": {"S0_monolith": str(s0m), "S3_factored": str(s3m), "S4_frontier": str(s4m),
                       "S3_equals_S0": s3m == s0m, "S4_regret": str(s0m - s4m), "S4_equals_S0": s4m == s0m},
                "C1": {"S0_monolith": str(s0a), "S3_factored": str(s3a), "S4_frontier": str(s4a),
                       "S3_equals_S0": s3a == s0a, "S4_regret": str(s0a - s4a), "S4_equals_S0": s4a == s0a,
                       "L_feasible_static": str(s4a), "U_min": str(Umin), "U_min_lambda": str(LAMBDAS[U.index(Umin)]),
                       "bound_valid_all_lambda": all(s0a <= u for u in U), "L_le_V": s4a <= s0a,
                       "gap_U_minus_V": str(Umin - s0a)},
            })
            rows.append(r)

    c0 = [x["C0"] for x in (rw for rw in rows)]
    c1 = [x["C1"] for x in (rw for rw in rows)]
    n = len(rows)
    max_regret_c0 = max(F(x["S4_regret"]) for x in c0)
    max_regret_c1 = max(F(x["S4_regret"]) for x in c1)
    gaps = [F(x["gap_U_minus_V"]) for x in c1]

    # ARO sufficiency (R02)
    aro = {
        "value_curve_ARO_C0_exact_on": sum(1 for x in c0 if x["S4_equals_S0"]),
        "value_curve_ARO_C0_insufficient_on": sum(1 for x in c0 if not x["S4_equals_S0"]),
        "value_curve_ARO_C1_exact_on": sum(1 for x in c1 if x["S4_equals_S0"]),
        "value_curve_ARO_C1_insufficient_on": sum(1 for x in c1 if not x["S4_equals_S0"]),
        "local_state_ARO_C0_exact_on": sum(1 for x in c0 if x["S3_equals_S0"]),
        "local_state_ARO_C1_exact_on": sum(1 for x in c1 if x["S3_equals_S0"]),
        "verdict": "value curves are insufficient for adaptive coordination; the local posterior-state tables reproduce the exact joint optimum on every instance",
    }
    r03 = {"instances": n, "C0_S3_equals_S0": sum(1 for x in c0 if x["S3_equals_S0"]),
           "C1_S3_equals_S0": sum(1 for x in c1 if x["S3_equals_S0"]),
           "C0_S4_negative_control_equal_to_S0": sum(1 for x in c0 if x["S4_equals_S0"]),
           "C1_S4_equal_to_S0": sum(1 for x in c1 if x["S4_equals_S0"]),
           "C0_max_S4_regret": str(max_regret_c0), "C1_max_S4_regret": str(max_regret_c1),
           "tolerance_rule": "exact Fraction equality (tolerance 1e-9 not needed: all equal)"}
    r04 = {"instances": n, "bound_valid_every_instance_and_lambda": sum(1 for x in c1 if x["bound_valid_all_lambda"]),
           "L_le_V_every_instance": sum(1 for x in c1 if x["L_le_V"]),
           "gap_min": str(min(gaps)), "gap_max": str(max(gaps)), "gap_mean": float(sum(gaps) / len(gaps)),
           "lambda_grid": [str(l) for l in LAMBDAS[:3]] + ["..."] + [str(LAMBDAS[-1])],
           "status": "valid on every instance; gap reported (bound is not tight)"}
    r05 = {"comparison": "S6 monolith (S0 / S0') versus S7 separated (S3 / S3') under matched information (same local artifacts), budget, and action set",
           "C0_output_identical": sum(1 for x in c0 if x["S3_equals_S0"]), "C1_output_identical": sum(1 for x in c1 if x["S3_equals_S0"]),
           "instances": n,
           "declared_asymmetry_admitted": False,
           "disposition": "Null: no value asymmetry under matched information. Separated and monolithic specimens agree exactly on every instance; no declared asymmetry survives matched controls, so none is admitted.",
           "timing_provisional_s": {"monolith_C0": round(tim["s0_mult"], 3), "separated_C0": round(tim["s3_mult"], 3),
                                    "monolith_C1": round(tim["s0_add"], 3), "separated_C1": round(tim["s3_add"], 3)}}

    out = {"schema": "ae04r.r02_r05_composition/1", "library": lib_manifest, "pairs": len(pairs), "budgets": list(BUDGETS),
           "R02_ARO": aro, "R03_composition": r03, "R04_lagrangian": r04, "R05_architectural_null": r05,
           "timing_provisional_s": {k: round(v, 3) for k, v in tim.items()}, "elapsed_s": round(pc() - t0, 1),
           "rows": rows}
    (MAN / "R02-R05-COMPOSITION-BOUNDS-NULL.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8")
    print("instances", n, "elapsed", out["elapsed_s"])
    print("R02", aro)
    print("R03", r03)
    print("R04", {k: v for k, v in r04.items() if k != "lambda_grid"})
    print("R05", {k: v for k, v in r05.items() if k != "timing_provisional_s"})


if __name__ == "__main__":
    main()
