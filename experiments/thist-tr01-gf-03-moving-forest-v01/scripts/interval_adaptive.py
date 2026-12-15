"""R02-C intervals, adaptive precision, and certificate economics.

Observers, each returning an enclosure [lo, hi] of d = d(o, W·o) or a refusal:
  I-P   outward-rounded FP64 interval product of the UNCOMPILED p-chart word.
  I-R   outward-rounded FP64 interval evaluation of the RAPIDITY-COMPILED word. Rapidities are intervals and
        propagate through the sums. A merge is taken only when the two displacements are EXACTLY parallel
        (checked with Fractions on the binary64 inputs), so the decision is rigorous; the interval axis is never used
        for the parallel test (its normalisation width would make a 1e-15 test undecidable).
  M-N   adaptive precision, NAIVE rule: evaluate at 30, 60, 120, ... digits and stop when two successive levels agree
        to 1e-12 relative. Kept as a control: it is shown to be unsound (see results).
  M-C   adaptive precision, CONDITIONING-AWARE rule: measure the largest intermediate entry of the uncompiled product
        at 30 digits, start at (log10 growth + 30) digits, and stop when that level and twice it agree to 1e-12.
        The stopping rule is still heuristic (agreement, not a bound); its accuracy is checked against EX.
  EX    exact rational reference (results/fixtures-v2.json, Fractions). Used as the oracle for containment and error.

Rounding model. Python float + - * / and sqrt are IEEE correctly rounded, so widening each result outward by one
ulp (math.nextafter) encloses the real result of that operation. cosh/sinh/asinh/atanh are not certified; they are
widened by LIBM_ULPS ulps. That is an ASSUMPTION about the C library, declared in the output. A containment
failure against EX would be a bug in an enclosure; the run counts them and reports the number.

Pair decisions (ScoreObservation use): over all pairs of fixtures, disjoint enclosures give a resolved order;
the order is checked against EX (wrong_resolved must be 0). Overlapping enclosures are unresolved and fall back to
the exact rational comparison, which is counted.

Usage: python -I -B interval_adaptive.py <fixtures-v2.json> <out.jsonl> <summary.json>
"""
import json
import math
import sys
import time
from fractions import Fraction as F

import mpmath as mp

sys.set_int_max_str_digits(0)

LIBM_ULPS = 8
DPS_LADDER = [30, 60, 120, 240, 480, 960]


def up(x):
    return math.nextafter(x, math.inf)


def dn(x):
    return math.nextafter(x, -math.inf)


def widen_up(x, k):
    for _ in range(k):
        x = up(x)
    return x


def widen_dn(x, k):
    for _ in range(k):
        x = dn(x)
    return x


class Overflow(Exception):
    pass


class I:
    __slots__ = ("lo", "hi")

    def __init__(self, lo, hi):
        if lo != lo or hi != hi:
            raise Overflow("nan")
        if math.isinf(lo) or math.isinf(hi):
            raise Overflow("inf")
        self.lo, self.hi = lo, hi

    @staticmethod
    def pt(x):
        return I(x, x)

    def __add__(a, b):
        return I(dn(a.lo + b.lo), up(a.hi + b.hi))

    def __sub__(a, b):
        return I(dn(a.lo - b.hi), up(a.hi - b.lo))

    def __mul__(a, b):
        c = (a.lo * b.lo, a.lo * b.hi, a.hi * b.lo, a.hi * b.hi)
        return I(dn(min(c)), up(max(c)))

    def __truediv__(a, b):
        if b.lo <= 0.0 <= b.hi:
            raise ZeroDivisionError("interval divisor contains zero")
        c = (a.lo / b.lo, a.lo / b.hi, a.hi / b.lo, a.hi / b.hi)
        return I(dn(min(c)), up(max(c)))

    def neg(a):
        return I(-a.hi, -a.lo)

    def contains(a, x):
        return a.lo <= x <= a.hi

    def width(a):
        return a.hi - a.lo


def i_sq(a):
    """Square of an interval: a straddling interval squares to [0, max]."""
    if a.lo >= 0:
        return I(dn(a.lo * a.lo), up(a.hi * a.hi))
    if a.hi <= 0:
        return I(dn(a.hi * a.hi), up(a.lo * a.lo))
    return I(0.0, up(max(a.lo * a.lo, a.hi * a.hi)))


def i_sqrt(a):
    """Square root, used only on sums of squares (non-negative). A lower bound that the outward widening pushed
    below zero is clamped at 0: a valid enclosure of a non-negative quantity."""
    if a.hi < 0:
        raise ValueError("sqrt of a negative interval")
    lo = max(a.lo, 0.0)
    return I(widen_dn(math.sqrt(lo), 1) if lo > 0 else 0.0, widen_up(math.sqrt(a.hi), 1))


def i_asinh(a):
    return I(widen_dn(math.asinh(a.lo), LIBM_ULPS), widen_up(math.asinh(a.hi), LIBM_ULPS))


def i_atanh(a):
    if a.hi >= 1.0 or a.lo <= -1.0:
        raise Overflow("atanh domain")
    return I(widen_dn(math.atanh(a.lo), LIBM_ULPS), widen_up(math.atanh(a.hi), LIBM_ULPS))


def i_cosh(a):
    if a.lo >= 0:
        lo, hi = math.cosh(a.lo), math.cosh(a.hi)
    elif a.hi <= 0:
        lo, hi = math.cosh(a.hi), math.cosh(a.lo)
    else:
        lo, hi = 1.0, max(math.cosh(a.lo), math.cosh(a.hi))
    return I(widen_dn(lo, LIBM_ULPS), widen_up(hi, LIBM_ULPS))


def i_sinh(a):
    return I(widen_dn(math.sinh(a.lo), LIBM_ULPS), widen_up(math.sinh(a.hi), LIBM_ULPS))


# ------------------------------------------------------------------------------------------------ word utilities

def invert_word_json(word):
    out = []
    for g in reversed(word):
        if g["k"] == "b":
            out.append({"k": "b", "p": [-x for x in g["p"]]})
        else:
            m = g["m"]
            r = g["r"]
            out.append({"k": "r", "m": m, "r": [r[(k % m) * m + k // m] for k in range(m * m)]})
    return out


def rel_word(w1, w2):
    return invert_word_json(w1) + list(w2)


def boost_interval_matrix(p):
    m = len(p)
    P = [I.pt(x) for x in p]
    s2 = I.pt(0.0)
    for x in P:
        s2 = s2 + i_sq(x)
    one = I.pt(1.0)
    two = I.pt(2.0)
    den = one - s2
    G = [[None] * (m + 1) for _ in range(m + 1)]
    G[0][0] = (one + s2) / den
    for i in range(m):
        G[0][i + 1] = two * P[i] / den
        G[i + 1][0] = G[0][i + 1]
        for j in range(m):
            diag = one if i == j else I.pt(0.0)
            G[i + 1][j + 1] = diag + two * P[i] * P[j] / den
    return G


def rot_matrix(m, r):
    G = [[I.pt(0.0)] * (m + 1) for _ in range(m + 1)]
    G[0][0] = I.pt(1.0)
    for i in range(m):
        for j in range(m):
            G[i + 1][j + 1] = I.pt(float(r[i * m + j]))
    return G


def imat_mul(A, B):
    n = len(A)
    C = [[None] * n for _ in range(n)]
    for i in range(n):
        for j in range(n):
            acc = None
            for k in range(n):
                t = A[i][k] * B[k][j]
                acc = t if acc is None else acc + t
            C[i][j] = acc
    return C


def ident(m):
    n = m + 1
    return [[I.pt(1.0 if i == j else 0.0) for j in range(n)] for i in range(n)]


def distance_interval_from_matrix(M, m):
    """d = asinh |x_s| with x = M·o (first column); the spatial parts are enclosed before the norm."""
    s = None
    for i in range(1, m + 1):
        t = i_sq(M[i][0])
        s = t if s is None else s + t
    return i_asinh(i_sqrt(s))


def observer_I_P(rel, m):
    M = ident(m)
    for g in rel:
        G = boost_interval_matrix(g["p"]) if g["k"] == "b" else rot_matrix(g["m"], g["r"])
        M = imat_mul(M, G)
    return distance_interval_from_matrix(M, m), len(rel)


# ---------------------------------------------------------------------------------- rapidity-interval compile

class RB:
    """Interval rapidity boost. `p` keeps the exact binary64 displacement for the exact parallel test."""

    def __init__(self, axis, tau, p):
        self.axis = axis
        self.tau = tau
        self.p = p


def rb_from_p(p):
    P = [I.pt(x) for x in p]
    n2 = I.pt(0.0)
    for x in P:
        n2 = n2 + i_sq(x)
    nrm = i_sqrt(n2)
    axis = [x / nrm for x in P]
    tau = i_atanh(nrm) * I.pt(2.0)
    return RB(axis, tau, list(p))


def exact_parallel_sign(p, q):
    """+1 / -1 when p and q are exactly parallel as binary64 vectors (exact arithmetic); None otherwise."""
    P = [F(x) for x in p]
    Q = [F(x) for x in q]
    for i in range(len(P)):
        for j in range(len(P)):
            if P[i] * Q[j] != P[j] * Q[i]:
                return None
    dot = sum((a * b for a, b in zip(P, Q)), F(0))
    if dot == 0:
        return None
    return 1.0 if dot > 0 else -1.0


def rb_merge(a, b):
    s = exact_parallel_sign(a.p, b.p)
    if s is None:
        return None  # not exactly parallel: the boosts stay separate
    tb = b.tau if s > 0 else b.tau.neg()
    return RB(a.axis, a.tau + tb, a.p)


def rb_matrix(rb, m):
    ct = i_cosh(rb.tau)
    st = i_sinh(rb.tau)
    half = rb.tau * I.pt(0.5)
    cm1 = I.pt(2.0) * i_sinh(half) * i_sinh(half)
    G = [[None] * (m + 1) for _ in range(m + 1)]
    G[0][0] = ct
    for i in range(m):
        G[0][i + 1] = st * rb.axis[i]
        G[i + 1][0] = G[0][i + 1]
        for j in range(m):
            diag = I.pt(1.0 if i == j else 0.0)
            G[i + 1][j + 1] = diag + cm1 * rb.axis[i] * rb.axis[j]
    return G


def observer_I_R(rel, m):
    stack = []
    for g in rel:
        cur = ("b", rb_from_p(g["p"])) if g["k"] == "b" else ("r", g)
        while stack:
            last = stack[-1]
            if last[0] == "b" and cur[0] == "b":
                merged = rb_merge(last[1], cur[1])
                if merged is None:
                    break
                stack.pop()
                cur = ("b", merged)
                if rb_identity_exact(cur[1]):
                    cur = None
                    break
                continue
            if last[0] == "r" and cur[0] == "r":
                a, b = last[1], cur[1]
                mm = a["m"]
                prod = [sum(a["r"][i * mm + k] * b["r"][k * mm + j] for k in range(mm)) for i in range(mm) for j in range(mm)]
                stack.pop()
                cur = ("r", {"k": "r", "m": mm, "r": prod})
                continue
            break
        if cur is not None:
            stack.append(cur)
    M = ident(m)
    for kind, val in stack:
        G = rb_matrix(val, m) if kind == "b" else rot_matrix(val["m"], val["r"])
        M = imat_mul(M, G)
    return distance_interval_from_matrix(M, m), len(stack)


def rb_identity_exact(rb):
    return rb.tau.lo == 0.0 and rb.tau.hi == 0.0


# ------------------------------------------------------------------------------------------ mpmath evaluation

def mp_gen(g, m):
    G = mp.matrix(m + 1, m + 1)
    if g["k"] == "b":
        p = [mp.mpf(x) for x in g["p"]]
        n2 = sum(x * x for x in p)
        den = 1 - n2
        G[0, 0] = (1 + n2) / den
        for i in range(m):
            G[0, i + 1] = 2 * p[i] / den
            G[i + 1, 0] = 2 * p[i] / den
            for j in range(m):
                G[i + 1, j + 1] = (1 if i == j else 0) + 2 * p[i] * p[j] / den
    else:
        G[0, 0] = 1
        for i in range(m):
            for j in range(m):
                G[i + 1, j + 1] = mp.mpf(g["r"][i * m + j])
    return G


def mp_distance(rel, m, dps):
    with mp.workdps(dps):
        M = mp.eye(m + 1)
        for g in rel:
            M = M * mp_gen(g, m)
        s = sum(M[i, 0] ** 2 for i in range(1, m + 1))
        return mp.asinh(mp.sqrt(s))


def mp_growth_digits(rel, m):
    """log10 of the largest intermediate entry of the uncompiled product (30-digit arithmetic)."""
    with mp.workdps(30):
        M = mp.eye(m + 1)
        mx = mp.mpf(1)
        for g in rel:
            M = M * mp_gen(g, m)
            mx = max(mx, max(abs(M[i, j]) for i in range(m + 1) for j in range(m + 1)))
        return float(mp.log10(mx))


def adaptive_naive(rel, m):
    prev = None
    levels = []
    for dps in DPS_LADDER:
        d = mp_distance(rel, m, dps)
        levels.append(dps)
        if prev is not None and abs(d - prev) <= mp.mpf("1e-12") * abs(d):
            return d, dps, levels, True
        prev = d
    return prev, DPS_LADDER[-1], levels, False


def adaptive_conditioned(rel, m):
    growth = mp_growth_digits(rel, m)
    dps0 = max(30, math.ceil(growth) + 30)
    d1 = mp_distance(rel, m, dps0)
    d2 = mp_distance(rel, m, 2 * dps0)
    agreed = abs(d1 - d2) <= mp.mpf("1e-12") * abs(d2)
    return d2, 2 * dps0, [dps0, 2 * dps0], agreed, growth


# ------------------------------------------------------------------------------------------------------- main

def main(fix_path, out_path, summary_path):
    doc = json.load(open(fix_path, encoding="utf-8"))
    out = open(out_path, "w", encoding="utf-8", newline="\n")
    secs = {"I-P": 0.0, "I-R": 0.0, "M-N": 0.0, "M-C": 0.0}
    stats = {k: {"useful": 0, "wide": 0, "refused": 0, "contains_fail": 0} for k in ("I-P", "I-R")}
    rows = []
    for f in doc["fixtures"]:
        m = f["m"]
        rel = rel_word(f["w1"], f["w2"])
        exact_s = f["exact_distance"]
        exact = float(mp.mpf(exact_s))
        row = {"id": f"{f['family']}-{f['param']}-{f['rep']}", "family": f["family"], "param": f["param"],
               "exact": exact, "exact_str": exact_s, "word_in": len(rel)}
        for name, fn in (("I-P", lambda: observer_I_P(rel, m)), ("I-R", lambda: observer_I_R(rel, m))):
            t0 = time.perf_counter()
            try:
                iv, ops = fn()
                dt = time.perf_counter() - t0
                contains = iv.contains(exact)
                rel_w = iv.width() / exact
                useful = contains and rel_w <= 1e-6
                if not contains:
                    stats[name]["contains_fail"] += 1
                stats[name]["useful" if useful else "wide"] += 1
                row[name] = {"status": "ok", "lo": iv.lo, "hi": iv.hi, "rel_width": rel_w,
                             "contains_exact": contains, "useful": useful, "ops_after_compile": ops, "seconds": dt}
            except (Overflow, OverflowError) as e:
                dt = time.perf_counter() - t0
                stats[name]["refused"] += 1
                row[name] = {"status": f"refused:{e}", "seconds": dt}
            secs[name] += dt
        t0 = time.perf_counter()
        dN, dpsN, levN, agreeN = adaptive_naive(rel, m)
        dt = time.perf_counter() - t0
        secs["M-N"] += dt
        errN = float(abs(dN - mp.mpf(exact_s)) / mp.mpf(exact_s))
        row["M-N"] = {"dps_used": dpsN, "levels": levN, "agreed": agreeN, "rel_err_vs_exact": errN,
                      "silent_wrong": agreeN and errN > 1e-6, "seconds": dt}
        t0 = time.perf_counter()
        dC, dpsC, levC, agreeC, growth = adaptive_conditioned(rel, m)
        dt = time.perf_counter() - t0
        secs["M-C"] += dt
        errC = float(abs(dC - mp.mpf(exact_s)) / mp.mpf(exact_s))
        row["M-C"] = {"dps_used": dpsC, "levels": levC, "growth_digits": growth, "agreed": agreeC,
                      "rel_err_vs_exact": errC, "silent_wrong": agreeC and errC > 1e-6, "seconds": dt}
        out.write(json.dumps(row) + "\n")
        rows.append(row)
    out.close()

    decisions = {}
    for name in ("I-P", "I-R"):
        d = {"pairs": 0, "resolved": 0, "unresolved": 0, "wrong_resolved": 0}
        ivs = [(r["exact"], r[name]) for r in rows if r.get(name, {}).get("status") == "ok"]
        for a in range(len(ivs)):
            for b in range(a + 1, len(ivs)):
                ea, ia = ivs[a]
                eb, ib = ivs[b]
                if ea == eb:
                    continue
                d["pairs"] += 1
                lt = ea < eb
                if ia["hi"] < ib["lo"]:
                    d["resolved"] += 1
                    d["wrong_resolved"] += 0 if lt else 1
                elif ib["hi"] < ia["lo"]:
                    d["resolved"] += 1
                    d["wrong_resolved"] += 1 if lt else 0
                else:
                    d["unresolved"] += 1
        decisions[name] = d
    summary = {
        "rounding_model": "IEEE + - * / sqrt widened 1 ulp outward per operation; cosh/sinh/asinh/atanh widened "
                          f"{LIBM_ULPS} ulps (assumption, not certified libm)",
        "interval_merge_rule": "exact Fraction parallel test on the binary64 displacements",
        "stats": stats,
        "pair_decisions": decisions,
        "naive_adaptive_silent_wrong": sum(1 for r in rows if r["M-N"]["silent_wrong"]),
        "conditioned_adaptive_silent_wrong": sum(1 for r in rows if r["M-C"]["silent_wrong"]),
        "naive_adaptive_agreed": sum(1 for r in rows if r["M-N"]["agreed"]),
        "conditioned_adaptive_agreed": sum(1 for r in rows if r["M-C"]["agreed"]),
        "conditioned_max_dps": max(r["M-C"]["dps_used"] for r in rows),
        "conditioned_max_rel_err_vs_exact": max(r["M-C"]["rel_err_vs_exact"] for r in rows),
        "seconds_total": secs,
        "fixtures": len(rows),
    }
    json.dump(summary, open(summary_path, "w", encoding="utf-8"), indent=1)
    print(json.dumps(summary, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
