"""ES-00F component-scaling cells.

Harness generalisation (declared): the AE-04R pairwise recursions (s0_add, s3_add, s3_mult, reconcile_c0_literal.joint_separate_budgets,
curve, J_local) are applied to m components with the same semantics. At m = 2 each generalised recursion is checked against the
admitted pairwise function on the same components (parity field). No new algorithm: frontier allocation is the same max over
allocations as s4, evaluated by exhaustive enumeration of allocations (a harness loop) up to a cap, otherwise by the obvious DP.
"""
from __future__ import annotations

import time
from fractions import Fraction as F
from itertools import product

from es00 import paths  # noqa: F401
from ae04 import exact as X


def library(m, block):
    from r00_adjudication import make_instance, TERR
    lib, i = [], 0
    terrs = list(TERR.items())
    while len(lib) < m:
        tname, cfg = terrs[i % len(terrs)]
        seed = block + i
        prior, target, specs, M = make_instance(seed, cfg)
        i += 1
        if M != 4:
            continue
        lib.append({"territory": tname, "seed": seed, "prior": prior, "target": target,
                    "actions": tuple(X.Action(n, c) for n, c in specs)})
    return lib


def jmap(c):
    return {w: p for w, p in c["prior"]}


def lp(c, b):
    return X.Problem(prior=c["prior"], target=c["target"], actions=c["actions"], budget=b)


def curve(c, B):
    return [X.optimal_value(lp(c, b))[0] for b in range(B + 1)]


def local_key(j):
    return tuple(sorted(j.items(), key=lambda kv: repr(kv[0])))


def factored(lib, B, objective):
    """Exact recursion over the tuple of local joints (generalised s3_add / s3_mult). Memo keyed on local states."""
    m = len(lib)
    acts = [{a.name: a for a in c["actions"]} for c in lib]
    memo = {}
    stats = {"memo": 0, "expanded": 0}

    def term(js):
        S = [sum(j.values()) for j in js]
        acc = [X.terminal_accuracy(j, c["target"]) for j, c in zip(js, lib)]
        if objective == "add":
            tot = F(0)
            for i in range(m):
                p = acc[i]
                for k in range(m):
                    if k != i:
                        p *= S[k]
                tot += p
            return tot
        p = F(1)
        for a in acc:
            p *= a
        return p

    def V(js, avs, b):
        key = (tuple(local_key(j) for j in js), avs, b)
        if key in memo:
            return memo[key]
        best = term(js)
        if b > 0:
            for i in range(m):
                for n in sorted(avs[i]):
                    a = acts[i][n]
                    stats["expanded"] += 1
                    val = F(0)
                    for y in X.outcomes(js[i], a):
                        nj = list(js)
                        nj[i] = X.update(js[i], a, y)
                        na = list(avs)
                        na[i] = avs[i] - {n}
                        val += V(tuple(nj), tuple(na), b - 1)
                    if val > best:
                        best = val
        memo[key] = best
        return best

    v = V(tuple(jmap(c) for c in lib), tuple(frozenset(a) for a in acts), B)
    stats["memo"] = len(memo)
    return v, stats


def joint(lib, budgets, objective):
    """Explicit product-world recursion. budgets: int (shared hard budget) or tuple (separate budgets, C0)."""
    m = len(lib)
    acts = {}
    for i, c in enumerate(lib):
        for a in c["actions"]:
            acts[(i, a.name)] = X.Action(f"{i}:{a.name}", (lambda ch, i=i: (lambda w: ch(w[i])))(a.channel))
    prior = {}
    for combo in product(*[c["prior"] for c in lib]):
        w = tuple(x for x, _ in combo)
        p = F(1)
        for _, q in combo:
            p *= q
        prior[w] = p
    order = {w: k for k, w in enumerate(sorted(prior, key=repr))}
    tg = [(lambda i: (lambda w: lib[i]["target"](w[i])))(i) for i in range(m)]
    memo = {}

    def term(j):
        if objective == "add":
            return sum((X.terminal_accuracy(j, t) for t in tg), F(0))
        both = lambda w: tuple(t(w) for t in tg)  # noqa: E731
        return X.terminal_accuracy(j, both)

    shared = isinstance(budgets, int)

    def V(j, avail, b):
        key = (tuple(sorted((order[w], v) for w, v in j.items())), avail, b)
        if key in memo:
            return memo[key]
        best = term(j)
        for k in sorted(avail):
            i = k[0]
            if shared:
                if b == 0:
                    break
                nb = b - 1
            else:
                if b[i] == 0:
                    continue
                nb = b[:i] + (b[i] - 1,) + b[i + 1:]
            a = acts[k]
            val = sum((V(X.update(j, a, y), avail - {k}, nb) for y in X.outcomes(j, a)), F(0))
            if val > best:
                best = val
        memo[key] = best
        return best

    v = V(prior, frozenset(acts), budgets)
    return v, {"memo": len(memo), "joint_worlds": len(prior)}


def frontier_allocation(curves, B, objective):
    """max over sum b_i <= B of sum (or product) of local frontier values: exact DP over components (same quantity as s4)."""
    best = {0: F(0) if objective == "add" else F(1)}
    for cv in curves:
        nb = {}
        for used, val in best.items():
            for b in range(0, B - used + 1):
                v = val + cv[b] if objective == "add" else val * cv[b]
                if used + b not in nb or v > nb[used + b]:
                    nb[used + b] = v
        best = nb
    return max(best.values())


def J_local(c, lam):
    acts = {a.name: a for a in c["actions"]}

    def V(j, avail):
        S = sum(j.values())
        best = X.terminal_accuracy(j, c["target"])
        for n in sorted(avail):
            a = acts[n]
            val = -lam * S + sum((V(X.update(j, a, y), avail - {n}) for y in X.outcomes(j, a)), F(0))
            if val > best:
                best = val
        return best

    return V(jmap(c), frozenset(acts))


def comp(method, m, B, objective, block):
    lib = library(m, block)
    out = {"method": method, "m": m, "B": B, "objective": objective, "explicit_joint_entries": 4 ** m, "product_entries": 4 * m}
    t = time.perf_counter()
    if method == "local_C0":                       # independent planning, separate budgets B each
        v = sum((X.optimal_value(lp(c, B))[0] for c in lib), F(0))
        st = {}
    elif method == "joint_C0":
        v, st = joint(lib, tuple([B] * m), "add")
    elif method == "joint_shared":
        v, st = joint(lib, B, objective)
    elif method == "factored_shared":
        v, st = factored(lib, B, objective)
    elif method == "frontier_shared":
        t0 = time.perf_counter()
        curves = [curve(c, B) for c in lib]
        st = {"curves_s": time.perf_counter() - t0}
        v = frontier_allocation(curves, B, objective)
    elif method == "lagrangian_shared":
        lams = [F(k, 20) for k in range(0, 21)]
        Js = [[J_local(c, lam) for lam in lams] for c in lib]
        U = [sum((Js[i][k] for i in range(m)), F(0)) + lams[k] * B for k in range(len(lams))]
        v = min(U)
        st = {"lambda_grid": 21, "argmin_lambda": str(lams[U.index(v)])}
    else:
        raise ValueError(method)
    out.update({"value": str(v), "value_f": float(v), "plan_s": time.perf_counter() - t, **st})
    if m == 2:  # parity against the admitted pairwise code
        import r02_r05_composition as C
        import reconcile_c0_literal as C0
        a, b = lib
        ref = {"joint_C0": lambda: C0.joint_separate_budgets(a, b, B, B)[0],
               "local_C0": lambda: X.optimal_value(lp(a, B))[0] + X.optimal_value(lp(b, B))[0],
               "joint_shared": lambda: C.s0_add(a, b, B) if objective == "add" else C.s0_mult(a, b, B),
               "factored_shared": lambda: C.s3_add(a, b, B) if objective == "add" else C.s3_mult(a, b, B),
               "frontier_shared": lambda: C.s4_add(a, b, B) if objective == "add" else C.s4_mult(a, b, B)}.get(method)
        if ref:
            out["parity_with_admitted_pairwise"] = ref() == v
    return out
