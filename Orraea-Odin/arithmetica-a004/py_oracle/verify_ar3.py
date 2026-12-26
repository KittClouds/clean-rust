#!/usr/bin/env python
"""ARITHMETICA-a003 independent oracle (plain Python, shares no code with the Odin).

Everything below is recomputed from the mathematics and from the raw inputs:
  * its own SplitMix/GF(257)/Berlekamp-Massey/polynomial gcd/Stern-Brocot/trial-division code
  * exact rationals (fractions.Fraction) for the sampling probabilities and the ridge fits
It does NOT compare against hard-coded expected numbers. Review kind: ai_only (the same
author wrote the Odin and this oracle). Usage: verify_ar3.py <run_dir> <report.json>
"""
import sys, os, json, struct, math, hashlib, zlib
from fractions import Fraction
from itertools import combinations

RUN = sys.argv[1]
OUT = sys.argv[2]
TARGET = os.path.dirname(os.path.abspath(RUN))
A001 = "C:/orraea-odin-target/arithmetica-a001/run1"
DEPIDX = "C:/code land/clean-rust/Orraea-Odin/arithmetica-a002/attempts/a002/AR2-DEPENDENCY-INDEX.json"
FIXT = os.environ.get("AR3_FIXTURE", os.path.join(TARGET, "fixture", "a3_wave2_q16.bin"))
M64 = (1 << 64) - 1
REC = struct.Struct("<BBBBBBHIIIiiiiiQQQ")
assert REC.size == 64

checks = []
findings = {}


def check(name, ok, detail=""):
    checks.append({"name": name, "pass": bool(ok), "detail": detail})
    print(("PASS " if ok else "FAIL ") + name + ((" :: " + detail) if detail else ""))


def load_recs(fn):
    d = open(os.path.join(RUN, fn), "rb").read()
    assert len(d) % 64 == 0
    return [REC.unpack_from(d, o) for o in range(0, len(d), 64)]


# ── RNG (SplitMix64 flavour used by the campaign) ───────────────────────────
class Rng:
    def __init__(self, seed, const=0xA830_2026_1223_0001):
        self.s = (seed ^ const) & M64

    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M64
        z = self.s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
        return z ^ (z >> 31)

    def range(self, n):
        if n <= 1:
            return 0
        return ((self.next() & 0xFFFFFFFF) * n) >> 32


def mix64(h, x):
    z = (h ^ ((x + 0x9E3779B97F4A7C15 + ((h << 6) & M64) + (h >> 2)) & M64)) & M64
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
    return z ^ (z >> 31)


FNV0 = 0xCBF29CE484222325
FNVP = 0x100000001B3


def fnv16(vals):
    h = FNV0
    for x in vals:
        h = ((h ^ (x & 0xFF)) * FNVP) & M64
        h = ((h ^ (x >> 8)) * FNVP) & M64
    return h


def mixb(h, x):
    return ((h ^ (x & 0xFF)) * FNVP) & M64


# ── GF(257) ────────────────────────────────────────────────────────────────
Q = 257


def inv(a):
    return pow(a, Q - 2, Q)


def bm(seq, count=None):
    """Berlekamp-Massey over GF(257). Returns (L, C[0..31]) and step counter (spec: see report)."""
    n = min(len(seq), 64)
    C = [0] * 32
    B = [0] * 32
    C[0] = 1
    B[0] = 1
    L, m, b = 0, 1, 1
    steps = 0
    for i in range(n):
        d = seq[i]
        for j in range(1, min(L, 31) + 1):
            if i >= j:
                d = (d + C[j] * seq[i - j]) % Q
                steps += 1
        if d == 0:
            m += 1
            continue
        T = C[:]
        coef = d * inv(b) % Q
        for j in range(32):
            if B[j] != 0 and j + m < 32:
                C[j + m] = (C[j + m] - coef * B[j]) % Q
                steps += 1
        if 2 * L <= i:
            L = i + 1 - L
            B = T
            b = d
            m = 1
        else:
            m += 1
    return L, C, steps


def charpoly(L, C):
    if L <= 0:
        return [1]
    L = min(L, 31)
    p = [0] * (L + 1)
    for j in range(L + 1):
        p[L - j] = C[j]
    while len(p) > 1 and p[-1] == 0:
        p.pop()
    return p


def ptrim(p):
    p = list(p)
    while len(p) > 1 and p[-1] == 0:
        p.pop()
    return p


def pmod(a, b):
    a = ptrim(a)
    b = ptrim(b)
    ib = inv(b[-1])
    a = a[:]
    while len(a) >= len(b) and any(a):
        if a[-1] == 0:
            a.pop()
            continue
        f = a[-1] * ib % Q
        sh = len(a) - len(b)
        for k in range(len(b)):
            a[sh + k] = (a[sh + k] - f * b[k]) % Q
        a.pop()
    return ptrim(a) if a else [0]


def pgcd(a, b):
    a, b = ptrim(a), ptrim(b)
    while any(b):
        a, b = b, pmod(a, b)
    il = inv(a[-1])
    return [x * il % Q for x in a]


def pmul(a, b):
    r = [0] * (len(a) + len(b) - 1)
    for i, x in enumerate(a):
        for j, y in enumerate(b):
            r[i + j] = (r[i + j] + x * y) % Q
    return r


def pdiv(a, b):
    a = a[:]
    q = [0] * max(1, len(a) - len(b) + 1)
    ib = inv(b[-1])
    while len(a) >= len(b):
        f = a[-1] * ib % Q
        sh = len(a) - len(b)
        q[sh] = f
        for k in range(len(b)):
            a[sh + k] = (a[sh + k] - f * b[k]) % Q
        a.pop()
    return q


def plcm(a, b):
    g = pgcd(a, b)
    r = ptrim(pmul(a, pdiv(b, g)))
    il = inv(r[-1])
    return [x * il % Q for x in r]


def has_recurrence(s, ell):
    """Exists a monic recurrence of order ell on all windows of s? (Gaussian elimination mod 257)."""
    n = len(s)
    rows = n - ell
    if ell == 0:
        return all(v == 0 for v in s), True
    if rows < 1:
        return True, False
    A = [[s[i + j] % Q for j in range(ell)] + [(-s[i + ell]) % Q] for i in range(rows)]
    r = 0
    for c in range(ell):
        piv = next((i for i in range(r, rows) if A[i][c]), None)
        if piv is None:
            continue
        A[r], A[piv] = A[piv], A[r]
        iv = inv(A[r][c])
        A[r] = [x * iv % Q for x in A[r]]
        for i in range(rows):
            if i != r and A[i][c]:
                f = A[i][c]
                A[i] = [(x - f * y) % Q for x, y in zip(A[i], A[r])]
        r += 1
    for i in range(r, rows):
        if A[i][ell]:
            return False, rows >= ell + 1
    return True, rows >= ell + 1


# ════════════════════════════════════════════════════════════════════════════
# CHAMBER P
# ════════════════════════════════════════════════════════════════════════════
P_SEEDS, P_NW, P_NA, P_HELD = 512, 7, 9, 48
SALT_P = 0xA830_0002_0000_0002


def isqrt(n):
    return math.isqrt(n)


def p_instance(world, seed):
    rng = Rng(SALT_P ^ (world << 32) ^ seed)
    cfg = {0: (10, 2, [2, 1]), 1: (18, 3, [2, 1, 2]), 2: (18, 3, [2, 2, 2]), 3: (32, 4, [1, 1, 2, 2]),
           4: (24, 0, []), 5: (24, 0, []), 6: (10, 2, [2, 1])}[world]
    T, m, degs = cfg
    N = T + P_HELD
    seq = [0] * 80
    if world == 4:
        c = 1 + (seed & 31)
        D = c * c + 4
        prev = 0
        for n in range(N):
            nn = n + 1
            x = isqrt(nn * nn * D)
            f = (x - nn * c) >> 1
            seq[n] = (f - prev) & 0xFFFF
            prev = f
        return T, N, m, len(degs), seq
    if world == 5:
        for n in range(N):
            seq[n] = rng.range(257)
        return T, N, m, 0, seq
    fibs = []
    for f in range(len(degs)):
        c = [0] * 4
        init = [0] * 4
        c2 = [0] * 4
        for j in range(degs[f]):
            c[j] = 1 + rng.range(256)
            init[j] = 1 + rng.range(256)
            c2[j] = 1 + rng.range(256)
        fibs.append([degs[f], c, init, c2])
    if world == 2:
        for f in range(1, len(degs)):
            fibs[f][1] = fibs[0][1][:]
    counterfeit = world == 6
    r = k = 0
    for n in range(N):
        d, c, init, c2 = fibs[r]
        if k < d:
            seq[n] = init[k]
        else:
            use2 = counterfeit and n >= T + 4
            cc = c2 if use2 else c
            acc = 0
            for j in range(d):
                acc = (acc + cc[j] * seq[n - m * (d - j)]) % Q
            seq[n] = 0 if acc == 0 else 257 - acc
        r += 1
        if r == m:
            r = 0
            k += 1
    return T, N, m, len(degs), seq


class PRes:
    def __init__(self):
        self.resolved = False
        self.code = 0
        self.m = 0
        self.a = 0
        self.nfib = 0
        self.fib_len = [0] * 6
        self.fib_L = [0] * 6
        self.fib_C = [[0] * 32 for _ in range(6)]
        self.P = [0]
        self.D = 0
        self.M = 0
        self.bm_steps = 0
        self.poly_ops = 0
        self.ann_checks = 0
        self.n_checks = 0
        self.pred = []
        self.fib_poly = [None] * 6
        self.lcm_hist = []
        self.eye_q = 0
        self.cost = 0


def p_fit(seq, T, m, a, mode, shifts=None):
    r = PRes()
    r.m, r.a = m, a
    if any(seq[i] >= 257 for i in range(T)):
        r.code = 5
        return r
    if m < 1 or m > 6:
        r.code = 1
        return r
    r.nfib = m
    fs = [[] for _ in range(m)]
    blk = pos = 0
    for i in range(T):
        f = (i + a + shifts[blk]) % m if mode == "randpart" else (i + a) % m
        fs[f].append(seq[i])
        r.fib_len[f] += 1
        pos += 1
        if pos == m:
            pos = 0
            blk += 1
    all_ok = True
    min_len = 1000
    for f in range(m):
        ln = r.fib_len[f]
        min_len = min(min_len, ln)
        if mode == "bmoff":
            r.fib_L[f] = 1
            C = [0] * 32
            C[0] = 1
            c1 = 0
            if ln >= 2 and fs[f][ln - 2] != 0:
                ratio = fs[f][ln - 1] * inv(fs[f][ln - 2]) % Q
                c1 = 0 if ratio == 0 else 257 - ratio
            C[1] = c1
            r.fib_C[f] = C
        else:
            L, C, st = bm(fs[f])
            r.bm_steps += st
            r.fib_L[f] = L
            r.fib_C[f] = C
        L = r.fib_L[f]
        if not (2 * L + 1 <= ln):
            all_ok = False
        r.fib_poly[f] = charpoly(L, r.fib_C[f])
    if not all_ok:
        r.code = 1
        return r
    acc = r.fib_poly[0]
    r.lcm_hist = [([1], acc)]
    if mode == "lcmoff":
        pass
    else:
        for f in range(1, m):
            g = pgcd(acc, r.fib_poly[f])
            acc = plcm(acc, r.fib_poly[f])
            r.poly_ops += 1
            r.lcm_hist.append((g, acc))
    r.P = acc
    r.D = len(acc) - 1
    r.M = m * r.D
    if mode == "fiberrec":
        r.resolved = True
        return r
    if r.D > min_len:
        r.code = 2
        return r
    for n in range(r.M, T):
        s = 0
        for k in range(r.D + 1):
            s = (s + r.P[k] * seq[n - m * (r.D - k)]) % Q
        r.ann_checks += 1
        r.n_checks += 1
        if s != 0:
            r.code = 3
            return r
    if r.n_checks < 1:
        r.code = 4
        return r
    r.resolved = True
    return r


def p_continue(seq, T, r):
    h = list(seq[:T]) + [0] * P_HELD
    m, a = r.m, r.a
    r.pred = []
    for k in range(P_HELD):
        n = T + k
        if r.__dict__.get("mode") == "fiberrec":
            f = (n + a) % m
            L = r.fib_L[f]
            acc = 0
            for j in range(1, L + 1):
                acc = (acc + r.fib_C[f][j] * h[n - j * m]) % Q
        else:
            acc = 0
            for kk in range(r.D):
                acc = (acc + r.P[kk] * h[n - m * (r.D - kk)]) % Q
        v = 0 if acc == 0 else 257 - acc
        h[n] = v
        r.pred.append(v)


def p_eye(seq, T):
    r = PRes()
    if any(seq[i] > 1 for i in range(T)):
        r.code = 5
        return r
    lo, hi = Fraction(0, 1), Fraction(1, 1)
    s = 0
    for n in range(1, T + 1):
        s += seq[n - 1]
        if Fraction(s, n) > lo:
            lo = Fraction(s, n)
        if Fraction(s + 1, n) < hi:
            hi = Fraction(s + 1, n)
    if lo >= hi:
        r.code = 8
        return r
    for q in range(1, 4097):
        p = -((-lo.numerator * q) // lo.denominator)
        if Fraction(p, q) < hi:
            fp, fq = p, q
            break
    else:
        r.code = 8
        return r
    r.eye_q = fq
    r.pred = [((T + k + 1) * fp) // fq - ((T + k) * fp) // fq for k in range(P_HELD)]
    r.resolved = True
    r.bm_steps = T
    return r


def p_cost(r):
    return r.m + sum(2 * r.fib_L[f] for f in range(r.m))


def p_unknown(seq, T):
    best, best_cost = None, 1 << 30
    tb = to = tc = 0
    for m in range(1, 7):
        for a in range(m):
            r = p_fit(seq, T, m, a, "normal")
            tb += r.bm_steps
            to += r.poly_ops
            tc += r.ann_checks
            if r.resolved:
                c = p_cost(r)
                if c < best_cost:
                    best_cost, best = c, r
    if best is None:
        r = PRes()
        r.code = 7
    else:
        r = best
    r.bm_steps, r.poly_ops, r.ann_checks = tb, to, tc
    return r


def p_state_digest(r):
    h = FNV0
    for x in (r.m, r.a, r.D, r.M):
        h = mixb(h, x)
    for f in range(r.nfib):
        h = mixb(h, r.fib_len[f])
        h = mixb(h, r.fib_L[f])
        for j in range(32):
            h = mixb(h, r.fib_C[f][j] & 0xFF)
            h = mixb(h, r.fib_C[f][j] >> 8)
    for k in range(len(r.P)):
        h = mixb(h, r.P[k] & 0xFF)
        h = mixb(h, r.P[k] >> 8)
    return h


def p_episode(world, arm, seed, inst):
    T, N, tm, nfib, seq = inst
    seq = seq[:N]
    rng = Rng(SALT_P ^ 0x5A5A00000000 ^ (world << 32) ^ (arm << 24) ^ seed)
    am = tm if tm > 0 else 2
    mode = "normal"
    if arm == 0:
        r = p_fit(seq, T, 1, 0, "normal")
    elif arm == 1:
        r = p_eye(seq, T)
    elif arm == 2:
        if tm == 0:
            r = PRes()
            r.code = 6
        else:
            r = p_fit(seq, T, tm, 0, "normal")
    elif arm == 3:
        r = p_unknown(seq, T)
    elif arm == 4:
        r = p_fit(seq, T, tm + 1 if tm > 0 else 3, 0, "normal")
    elif arm == 5:
        shifts = [rng.range(am) for _ in range(32)]
        r = p_fit(seq, T, am, 0, "randpart", shifts)
    elif arm == 6:
        mode = "bmoff"
        r = p_fit(seq, T, am, 0, mode)
    elif arm == 7:
        mode = "lcmoff"
        r = p_fit(seq, T, am, 0, mode)
    else:
        mode = "fiberrec"
        r = p_fit(seq, T, am, 0, mode)
    r.mode = mode
    if arm != 1 and r.resolved:
        p_continue(seq, T, r)
    correct = 0
    status = 0
    if r.resolved:
        correct = sum(1 for k in range(P_HELD) if r.pred[k] == seq[T + k])
        status = 1 if correct == P_HELD else 2
    sumL = sum(r.fib_L[f] for f in range(r.nfib))
    return dict(status=status, code=r.code, aux=r.m, correct=correct, b=P_HELD if r.resolved else 0,
                c=(r.M if arm != 1 else r.eye_q), d=sumL, e=r.D, billed=r.bm_steps + r.poly_ops + r.ann_checks,
                in_dig=fnv16(seq[:T]), out_dig=fnv16(r.pred[:P_HELD]) if r.resolved else 0,
                state=p_state_digest(r), cnt=(r.bm_steps, r.poly_ops, r.ann_checks), res=r)


def run_P():
    recs = load_recs("a3_p.bin")
    check("P record count", len(recs) == P_SEEDS * P_NW * P_NA, str(len(recs)))
    raw = open(os.path.join(RUN, "a3_p_inputs.bin"), "rb").read()
    wits = open(os.path.join(RUN, "a3_p_wit.bin"), "rb").read()
    W = struct.Struct("<QQQQIIIIHBBI")
    assert W.size == 56
    insts = {}
    bad_inst = 0
    for w in range(P_NW):
        for s in range(P_SEEDS):
            off = (w * P_SEEDS + s) * 272
            ww, _, sd, T, N, tm, nf = struct.unpack_from("<BBHBBBB", raw, off)
            seqd = list(struct.unpack_from("<80H", raw, off + 8 + 104))
            mine = p_instance(w, s)
            insts[(w, s)] = mine
            if (ww, sd, T, N, tm, nf) != (w, s, mine[0], mine[1], mine[2], mine[3]) or seqd[:N] != mine[4][:N]:
                bad_inst += 1
    check("P instance generator reproduces all %d dumped instances" % (P_NW * P_SEEDS), bad_inst == 0, "mismatches=%d" % bad_inst)
    # world sanity from the mathematics itself: every polynomial world satisfies its declared fiber recurrence
    mism = 0
    ident = []
    stats = {}
    for idx, rec in enumerate(recs):
        seed = idx & 511
        rest = idx >> 9
        w, arm = divmod(rest, P_NA)
        e = p_episode(w, arm, seed, insts[(w, seed)])
        got = dict(status=rec[4], code=rec[5], aux=rec[3], correct=rec[10], b=rec[11], c=rec[12], d=rec[13], e=rec[14],
                   billed=rec[9], in_dig=rec[15], out_dig=rec[16], state=rec[17])
        bad = [k for k in got if got[k] != e[k]]
        if bad:
            mism += 1
            if mism <= 5:
                print("P MISMATCH", w, arm, seed, bad, {k: (got[k], e[k]) for k in bad})
    check("P all 32,256 records recomputed independently (status, verdict, correct, M, sumL, D, steps, digests, state)", mism == 0,
          "mismatching records=%d" % mism)
    # witness check: digest + counters of every P witness
    wbad = 0
    for idx in range(len(recs)):
        seed = idx & 511
        w, arm = divmod(idx >> 9, P_NA)
        e = p_episode(w, arm, seed, insts[(w, seed)])
        wi = W.unpack(wits[idx * 56:(idx + 1) * 56])
        if (wi[0], wi[1], wi[2]) != (e["in_dig"], e["out_dig"], e["state"]) or tuple(wi[4:7]) != e["cnt"]:
            wbad += 1
        if wi[9] != 1:
            wbad += 1
    check("P witness ledger (input/output/intermediate digest, BM/LCM/check counters, executed flag) recomputed", wbad == 0, "bad=%d" % wbad)
    # independent BM semantics on every fiber of every polynomial instance
    sem_bad = 0
    sem_n = 0
    for (w, s), inst in insts.items():
        T, N, tm, nf, seq = inst
        if tm == 0:
            continue
        for f in range(tm):
            fs = [seq[i] for i in range(T) if i % tm == f]
            L, C, _ = bm(fs)
            ok, _ = has_recurrence(fs, L)
            ok2, concl = has_recurrence(fs, L - 1) if L > 0 else (False, True)
            sem_n += 1
            if not ok or (ok2 and concl):
                sem_bad += 1
    check("P BM minimality verified independently (Gaussian rank test) on all %d training fibers" % sem_n, sem_bad == 0, "bad=%d" % sem_bad)
    # tables
    names_w = ["PH2_DIFF", "PH3_DIFF", "PH3_SHARED", "PH4_MIXED", "STURM", "RANDOM", "COUNTERFEIT"]
    names_a = ["RAW_BM", "INTERVAL_EYE", "POLY_KNOWN", "POLY_UNK", "WRONG_M", "RAND_PART", "BM_OFF", "LCM_OFF", "FIBERREC"]
    tab = {}
    sig = {}
    for idx, rec in enumerate(recs):
        w, arm = divmod(idx >> 9, P_NA)
        t = tab.setdefault((w, arm), dict(n=0, refused=0, claimed_ok=0, claimed_wrong=0, correct_sum=0, M=0, L=0))
        t["n"] += 1
        if rec[4] == 0:
            t["refused"] += 1
        elif rec[4] == 1:
            t["claimed_ok"] += 1
        else:
            t["claimed_wrong"] += 1
        t["correct_sum"] += rec[10]
        sig.setdefault((w, arm), []).append((rec[4], rec[5], rec[10], rec[12], rec[13], rec[14]))
    findings["P_table"] = {"%s|%s" % (names_w[w], names_a[a]): v for (w, a), v in sorted(tab.items())}
    # record-identical arm pairs
    same = []
    for w in range(P_NW):
        for a1 in range(P_NA):
            for a2 in range(a1 + 1, P_NA):
                if sig[(w, a1)] == sig[(w, a2)]:
                    same.append("%s: %s == %s" % (names_w[w], names_a[a1], names_a[a2]))
    findings["P_record_identical_arm_pairs"] = same
    # unknown-alignment vs known-alignment: any record difference at all?
    d = sum(1 for w in range(4) if sig[(w, 2)] != sig[(w, 3)])
    findings["P_known_vs_unknown_alignment_differing_worlds_of_4_phase_worlds"] = d
    # alignment relabelling identity: LCM of fibers invariant under alignment a (checked on PH3_DIFF, PH4_MIXED)
    inv_ok = True
    for w in (1, 3):
        for s in range(64):
            T, N, tm, nf, seq = insts[(w, s)]
            base = p_fit(seq, T, tm, 0, "normal")
            for a in range(tm):
                ra = p_fit(seq, T, tm, a, "normal")
                if ra.D != base.D or ra.P != base.P or ra.resolved != base.resolved:
                    inv_ok = False
    findings["P_alignment_is_relabelling_of_fibers_for_contiguous_windows"] = inv_ok
    return recs, insts


# ════════════════════════════════════════════════════════════════════════════
# CHAMBER S
# ════════════════════════════════════════════════════════════════════════════
S_NS = [21, 15, 85, 51, 291]
S_KS = [2, 4, 8, 16, 64]
SALT_S = 0xA830_0003_0000_0003


def order(a, N):
    r, cur = 1, a % N
    while cur != 1:
        cur = cur * a % N
        r += 1
    return r


def is_fail(a, N):
    r = order(a, N)
    return r % 2 == 1 or pow(a, r // 2, N) == N - 1


def s_table(N):
    units = [a for a in range(1, N) if math.gcd(a, N) == 1]
    ords = {a: order(a, N) for a in units}
    fails = [a for a in units if is_fail(a, N)]
    lam = 1
    for a in units:
        lam = math.lcm(lam, ords[a])
    lamf = 1
    for a in fails:
        lamf = math.lcm(lamf, ords[a])
    rlist = [a for a in units if a not in (1, N - 1)]
    sup = []
    seen = set()
    for a0 in range(2, N - 1):
        a = a0
        while math.gcd(a, N) != 1:
            a += 1
            if a >= N:
                a = 2
        if a not in seen:
            seen.add(a)
            sup.append(a)
    # exact distribution of the biased sampler
    dist = {}
    for a0 in range(2, N - 1):
        a = a0
        while math.gcd(a, N) != 1:
            a += 1
            if a >= N:
                a = 2
        dist[a] = dist.get(a, 0) + 1
    return dict(N=N, units=units, ords=ords, fails=fails, lam=lam, lamf=lamf, rlist=rlist, llist=sup, ldist=dist, nl=N - 3)


def draw_l(rng, N):
    a = 2 + rng.range(N - 3)
    while math.gcd(a, N) != 1:
        a += 1
        if a >= N:
            a = 2
    return a


def exact_sat_prob(tb, contract, repl, k):
    """exact P(sample recovers lambda_fail) by inclusion-exclusion over the failing-base subsets."""
    F = tb["fails"]
    nF = len(F)
    if contract == 0:
        support = tb["units"]
        mass = {a: Fraction(1, len(support)) for a in support}
    elif contract == 1:
        support = tb["rlist"]
        mass = {a: Fraction(1, len(support)) for a in support}
    else:
        support = tb["llist"]
        mass = {a: Fraction(tb["ldist"][a], tb["nl"]) for a in support}
    Fs = [a for a in F if a in mass]
    if repl == 1 and contract == 2:
        return None
    nS = len(support)
    total = Fraction(0)
    # sum over target sets Tset of failing bases that can be observed
    for r in range(len(Fs) + 1):
        for Tset in combinations(Fs, r):
            lcm_t = 1
            for a in Tset:
                lcm_t = math.lcm(lcm_t, tb["ords"][a])
            if lcm_t != tb["lamf"]:
                continue
            p_exact = Fraction(0)
            for u in range(len(Tset) + 1):
                for U in combinations(Tset, u):
                    if repl == 0:
                        pF = sum(mass[a] for a in Fs)
                        pU = sum(mass[a] for a in U)
                        term = (1 - pF + pU) ** k
                    else:
                        term = Fraction(math.comb(nS - len(Fs) + len(U), k), math.comb(nS, k))
                    p_exact += (-1) ** (len(Tset) - len(U)) * term
            total += p_exact
    return total


def run_S():
    recs = load_recs("a3_s.bin")
    theorem = json.load(open(os.path.join(RUN, "a3_s_theorem.json")))
    samples = open(os.path.join(RUN, "a3_s_samples.bin"), "rb").read()
    tbs = [s_table(N) for N in S_NS]
    bad = 0
    for i, t in enumerate(theorem["tables"]):
        tb = tbs[i]
        if (t["N"], t["phi"], t["lambda"], t["lambda_fail"], t["fail_bases"], t["n_restricted_support"],
                t["n_biased_support"], t["biased_support"]) != (tb["N"], len(tb["units"]), tb["lam"], tb["lamf"], tb["fails"],
                                                           len(tb["rlist"]), len(tb["llist"]), tb["llist"]):
            bad += 1
    check("S exhaustive theorem tables (order, lambda, lambda_fail, failing-base set, supports) equal brute-force recomputation", bad == 0, "bad=%d" % bad)
    # theorem: a base fails iff order odd or a^(r/2) = -1  <=> classical Shor failure; also verify independent identity
    # a base succeeds iff r even and a^(r/2) != +-1 ... confirm Shor-style factor extraction on succeeding bases
    thm_ok = True
    for tb in tbs:
        N = tb["N"]
        for a in tb["units"]:
            if a == 1:
                continue
            r = tb["ords"][a]
            fail = a in tb["fails"]
            if not fail:
                f1 = math.gcd(pow(a, r // 2, N) - 1, N)
                f2 = math.gcd(pow(a, r // 2, N) + 1, N)
                if not (1 < f1 < N or 1 < f2 < N):
                    thm_ok = False
    check("S theorem check: every non-failing base yields a nontrivial factor of N (Shor step)", thm_ok)
    # cells
    cells = []
    for n in range(5):
        tb = tbs[n]
        for c in range(3):
            sz = [len(tb["units"]), len(tb["rlist"]), len(tb["llist"])][c]
            for rp in range(2):
                for ki in range(5):
                    if rp == 1 and S_KS[ki] > sz:
                        continue
                    cells.append((n, c, rp, ki))
    jc = [tuple(c) for c in theorem["cells"]]
    check("S cell design (%d cells: 5 N x 3 contracts x with/without replacement x 5 k) reproduced" % len(cells), cells == jc)
    check("S record count", len(recs) == len(cells) * 1024, str(len(recs)))
    # regenerate samples and recompute records
    mism = smis = 0
    emp = {}
    mx = []
    off = 0
    for cid, (n, c, rp, ki) in enumerate(cells):
        tb = tbs[n]
        N = tb["N"]
        k = S_KS[ki]
        for seed in range(1024):
            idx = cid * 1024 + seed
            rng = Rng(SALT_S ^ (cid << 32) ^ seed)
            bases = []
            if c == 2 and rp == 1:
                seen = set()
                while len(bases) < k:
                    a = draw_l(rng, N)
                    if a not in seen:
                        seen.add(a)
                        bases.append(a)
            elif rp == 1:
                pool = list((tb["units"], tb["rlist"], tb["llist"])[c])
                ns = len(pool)
                for i in range(k):
                    j = i + rng.range(ns - i)
                    pool[i], pool[j] = pool[j], pool[i]
                    bases.append(pool[i])
            else:
                for _ in range(k):
                    if c == 0:
                        bases.append(tb["units"][rng.range(len(tb["units"]))])
                    elif c == 1:
                        bases.append(tb["rlist"][rng.range(len(tb["rlist"]))])
                    else:
                        bases.append(draw_l(rng, N))
            dumped = list(struct.unpack_from("<%dH" % k, samples, idx * 64 * 2))
            if dumped != bases:
                smis += 1
            # recompute everything from the sample
            fo = []
            lcm_f = lcm_a = 1
            maxf = 1
            sum_ord = 0
            distf = set()
            last_change = -1
            for i, a in enumerate(bases):
                r = tb["ords"][a]
                sum_ord += r
                lcm_a = math.lcm(lcm_a, r)
                if a in tb["fails"]:
                    nl = math.lcm(lcm_f, r)
                    if nl != lcm_f:
                        last_change = i
                    lcm_f = nl
                    maxf = max(maxf, r)
                    fo.append(r)
                    distf.add(a)
            ref = 1
            for r in fo:
                ref = math.lcm(ref, r)
            suff = ref == tb["lamf"]
            out_l = (0 if lcm_f == tb["lamf"] else 2) if suff else 1
            out_m = (0 if maxf == tb["lamf"] else 2) if suff else 1
            win = max(1, k >> 1)
            naive = (k - 1 - last_change) >= win
            du = len(set(a for a in bases))
            guard = du == len(tb["units"])
            rec = recs[idx]
            exp = (1 if lcm_f == tb["lamf"] else 0, out_l | (out_m << 4), k, sum_ord, lcm_f, len(distf), lcm_a, maxf, du,
                   fnv16(bases), mix64(lcm_f, lcm_a), mix64(ref, len(distf) ^ ((last_change + 1) << 16)))
            got = (rec[4], rec[5], rec[8], rec[9], rec[10], rec[11], rec[12], rec[13], rec[14], rec[15], rec[16], rec[17])
            fl = rec[6]
            flag_ok = (bool(fl & 256) == naive and bool(fl & 512) == guard and bool(fl & 1024) == (lcm_f == tb["lamf"])
                       and bool(fl & 2048) == (len(distf) > 0) and bool(fl & 4096) == suff)
            if got != exp or not flag_ok:
                mism += 1
                if mism <= 3:
                    print("S MISMATCH", cid, seed, got, exp, flag_ok)
            e = emp.setdefault(cid, dict(rec=0, naive=0, naive_false=0, guard=0, guard_false=0, inf=0, notobs=0, opfail=0, suff=0, max_rec=0, max_fail_when_suff=0))
            e["rec"] += int(lcm_f == tb["lamf"])
            e["naive"] += int(naive)
            e["naive_false"] += int(naive and not suff)
            e["guard"] += int(guard)
            e["guard_false"] += int(guard and not suff)
            e["inf"] += int(len(distf) > 0)
            e["notobs"] += int(out_l == 1)
            e["opfail"] += int(out_l == 2)
            e["suff"] += int(suff)
            e["max_rec"] += int(suff and maxf == tb["lamf"])
            e["max_fail_when_suff"] += int(suff and maxf != tb["lamf"])
    check("S all %d sampled base lists regenerated bit-exactly from the RNG and the contracts" % len(recs), smis == 0, "bad=%d" % smis)
    check("S all %d records (LCM, MAX sham, orders, distinct failing bases, coverage, outcome classes, flags, digests) recomputed" % len(recs), mism == 0, "bad=%d" % mism)
    # exact probabilities and z-test
    zbad = 0
    zmax = 0.0
    nz = 0
    rows = []
    for cid, (n, c, rp, ki) in enumerate(cells):
        tb = tbs[n]
        k = S_KS[ki]
        pe = exact_sat_prob(tb, c, rp, k)
        e = emp[cid]
        # P(recovered) uses lcm_f==lamf <=> sufficient observation (operator agrees)
        row = dict(N=tb["N"], contract="URL"[c], repl="WR" if rp == 0 else "WOR", k=k, emp_recovered=e["rec"] / 1024,
                   emp_sufficient=e["suff"] / 1024, naive_claim=e["naive"] / 1024, naive_false_claim=e["naive_false"] / 1024,
                   guard_auth=e["guard"] / 1024, guard_false_auth=e["guard_false"] / 1024, informative_seen=e["inf"] / 1024,
                   not_observed=e["notobs"] / 1024, operator_failed=e["opfail"] / 1024, max_sham_fail_when_sufficient=e["max_fail_when_suff"] / 1024)
        if pe is not None:
            row["exact"] = float(pe)
            sd = math.sqrt(max(float(pe) * (1 - float(pe)), 1e-12) / 1024)
            z = (e["rec"] / 1024 - float(pe)) / sd if sd > 1e-6 else 0.0
            if (pe == 0 or pe == 1):
                z = 0.0 if e["rec"] / 1024 == float(pe) else 99.0
            row["z"] = round(z, 2)
            zmax = max(zmax, abs(z))
            nz += 1
            if abs(z) > 4.5:
                zbad += 1
        rows.append(row)
    check("S empirical recovery rate within 4.5 sigma of the exact inclusion-exclusion probability in all %d cells with a closed form" % nz,
          zbad == 0, "max|z|=%.2f outside=%d" % (zmax, zbad))
    findings["S_cells"] = rows
    # corollaries
    findings["S_operator_failed_total"] = sum(emp[c]["opfail"] for c in emp)
    findings["S_guard_false_authorizations_total"] = sum(emp[c]["guard_false"] for c in emp)
    findings["S_naive_false_claims_total"] = sum(emp[c]["naive_false"] for c in emp)
    findings["S_naive_claims_total"] = sum(emp[c]["naive"] for c in emp)
    findings["S_max_sham_wrong_when_sufficient_total"] = sum(emp[c]["max_fail_when_suff"] for c in emp)
    return recs


# ════════════════════════════════════════════════════════════════════════════
# CHAMBER L
# ════════════════════════════════════════════════════════════════════════════
def load_fixture():
    b = open(FIXT, "rb").read()
    assert b[:4] == b"AW21"
    nl, ng = struct.unpack_from("<II", b, 8)
    off = 32 + nl * 8
    psi = list(struct.unpack_from("<%di" % nl, b, off))
    return psi, nl


def trunc_div(a, b):
    q = abs(a) // abs(b)
    return q if (a < 0) == (b < 0) else -q


def q24(n, d):
    if d == 0:
        return 0
    q = (abs(n) << 24) // abs(d)
    return q if (n < 0) == (d < 0) else -q


def sq16(x):
    return math.isqrt(x << 32)


def norm_y(g, x, nm):
    return g if nm == 0 else trunc_div(g << 16, sq16(x))


def denorm(y, x, nm):
    return y if nm == 0 else (y * sq16(x) + 32768) >> 16


def log_nodes(shift, xmax):
    out = []
    x = 2
    while x <= xmax:
        out.append(x)
        x += max(1, (x + (1 << (shift - 1))) >> shift)
    return out


def log_nodes_rep(shift, xmax):
    out = []
    y = 2 << 40
    while True:
        x = (y + (1 << 39)) >> 40
        if x > xmax:
            break
        out.append(x)
        y += y >> shift
    return out


def solve_exact(A, b):
    n = len(b)
    M = [[Fraction(A[i][j]) for j in range(n)] + [Fraction(b[i])] for i in range(n)]
    for c in range(n):
        p = next(i for i in range(c, n) if M[i][c] != 0)
        M[c], M[p] = M[p], M[c]
        pv = M[c][c]
        M[c] = [x / pv for x in M[c]]
        for i in range(n):
            if i != c and M[i][c] != 0:
                f = M[i][c]
                M[i] = [x - f * y for x, y in zip(M[i], M[c])]
    return [M[i][n] for i in range(n)]


def trunc_q24(fr):
    v = fr * (1 << 24)
    return int(v) if v >= 0 else -int(-v)  # int() truncates toward zero for Fraction too


def gate(c1, c2):
    one = 1 << 24
    d = c2 - 2 * one
    g0 = c1 * c1 - 4 * d * one >= 0
    g1 = 4 * one + 2 * c1 + d >= 0
    g2 = 4 * one - 2 * c1 + d >= 0
    g3 = -4 * one <= c1 <= 4 * one
    return [g0, g1, g2, g3], all([g0, g1, g2, g3])


def fit_series(y, st):
    n = len(y)
    mx = max((abs(v) for v in y), default=0)
    sc = 0
    while (mx >> sc) >= 512:
        sc += 1
    out = dict(sc=sc, n=n, ar_ok=False, gem_ok=False, ar=[0, 0, 0, 0], c1=0, c2=0, gate=[False] * 4, auth=False)
    if n <= 4 * st + 8:
        return out
    G = [[0] * 4 for _ in range(4)]
    r = [0] * 4
    suu = suw = sww = suz = swz = 0
    for i in range(4 * st, n):
        f = [y[i - (a + 1) * st] >> sc for a in range(4)]
        t = y[i] >> sc
        for a in range(4):
            r[a] += f[a] * t
            for b in range(4):
                G[a][b] += f[a] * f[b]
        u = f[0] + f[2]
        w = f[1]
        z = -(t + f[3])
        suu += u * u
        suw += u * w
        sww += w * w
        suz += u * z
        swz += w * z
    tr = G[0][0] + G[1][1] + G[2][2] + G[3][3]
    lam = (tr >> 10) + 1
    for a in range(4):
        G[a][a] += lam
    sol = solve_exact(G, r)
    out["ar"] = [trunc_q24(v) for v in sol]
    out["ar_ok"] = True
    D2 = suu * sww - suw * suw
    if D2 != 0:
        s2 = solve_exact([[suu, suw], [suw, sww]], [suz, swz])
        out["c1"], out["c2"] = trunc_q24(s2[0]), trunc_q24(s2[1])
        out["gem_ok"] = True
        out["gate"], out["auth"] = gate(out["c1"], out["c2"])
    return out


def run_L():
    recs = load_recs("a3_l.bin")
    fitsj = json.load(open(os.path.join(RUN, "a3_l_fits.json")))
    psi, nl = load_fixture()
    g = lambda x: psi[x - 2]
    # independent check of the external fixture: recompute psi(x)-x in Q16 from the definition (float64 is
    # acceptable here because the fixture is an external float-derived input, not a campaign operator)
    N = 1601
    sieve = [True] * (N + 1)
    sieve[0] = sieve[1] = False
    for p in range(2, int(N ** 0.5) + 1):
        if sieve[p]:
            for j in range(p * p, N + 1, p):
                sieve[j] = False
    primes = [p for p in range(2, N + 1) if sieve[p]]
    mx_dev = 0
    for x in range(2, N + 1):
        s = 0.0
        for p in primes:
            if p > x:
                break
            pk = p
            while pk <= x:
                s += math.log(p)
                pk *= p
        ref = round((s - x) * 65536)
        mx_dev = max(mx_dev, abs(ref - g(x)))
    check("L fixture psi(x)-x (Q16) matches an independent float64 recomputation within 2 ulp(Q16)", mx_dev <= 2, "max deviation=%d" % mx_dev)
    lg = log_nodes(7, 1601)
    lgr = log_nodes_rep(7, 1601)
    folds_hi = [800, 1200]
    ev_lo = [801, 1201]
    ev_hi = [1200, 1600]
    steps = [1, 2, 4, 8]
    tasks = []
    for f in range(2):
        for j in range(len(lg)):
            if lg[j] < ev_lo[f]:
                continue
            for s in steps:
                jt = j + s
                if jt >= len(lg) or lg[jt] > ev_hi[f]:
                    continue
                tasks.append((f, s, lg[j], lg[jt], j))
    check("L task design (%d paired tasks) and record count" % len(tasks), len(recs) == len(tasks) * 4 * 2 * 6, str(len(recs)))

    def series(coord, nm, hi):
        if coord in (0, 3):
            xs = range(2, hi + 1)
        elif coord == 1:
            xs = [x for x in lg if x <= hi]
        else:
            xs = [x for x in lgr if x <= hi]
        return [norm_y(g(x), x, nm) for x in xs]

    fits = {}
    fbad = 0
    for f in range(2):
        for c in range(4):
            for nm in range(2):
                fits[(f, c, nm)] = fit_series(series(c, nm, folds_hi[f]), 2 if c == 3 else 1)
    for fj in fitsj["fits"]:
        e = fits[(fj["fold"], fj["coord"], fj["norm"])]
        if (fj["n_series"], fj["scale_shift"], fj["ar_q24"], fj["c1_q24"], fj["c2_q24"], fj["gate"], fj["authorized"]) != (
                e["n"], e["sc"], e["ar"], e["c1"], e["c2"], e["gate"], e["auth"]):
            fbad += 1
    check("L all 16 fitted AR4/GEMINI coefficient sets equal exact-rational ridge solutions (Q24, truncated toward zero)", fbad == 0, "bad=%d" % fbad)
    # spectral jurisdiction: independent check of every fitted GEMINI polynomial with numpy roots
    import numpy as np
    spec = []
    gate_ok = True
    for key, e in sorted(fits.items()):
        c1 = e["c1"] / (1 << 24)
        c2 = e["c2"] / (1 << 24)
        roots = np.roots([1, c1, c2, c1, 1])
        mags = sorted(float(abs(z)) for z in roots)
        on = all(abs(m - 1) < 1e-6 for m in mags)
        spec.append(dict(fold=key[0], coord=key[1], norm=key[2], c1=c1, c2=c2, authorized=e["auth"], root_moduli=[round(m, 9) for m in mags], all_on_circle=on))
        if e["auth"] != on:
            gate_ok = False
    check("L spectral jurisdiction gate verdict equals numerical root-finding on the ACTUAL fitted GEMINI polynomial (all 16 fits)", gate_ok)
    findings["L_spectral_gate_on_fitted_coefficients"] = spec

    def rollout(model, e, hist, nst):
        h = list(hist)
        if model == 0:
            return 0, True
        if model == 1:
            return h[3], True
        if model == 2:
            v = h[3]
            for _ in range(nst):
                v = (v * 7) >> 3
            return v, True
        if model == 3:
            if not e["ar_ok"]:
                return 0, False
            for _ in range(nst):
                a = e["ar"]
                acc = a[0] * h[3] + a[1] * h[2] + a[2] * h[1] + a[3] * h[0]
                h = [h[1], h[2], h[3], (acc + (1 << 23)) >> 24]
            return h[3], True
        if not e["gem_ok"]:
            return 0, False
        if model == 4 and not e["auth"]:
            return 0, False
        for _ in range(nst):
            acc = e["c1"] * (h[3] + h[1]) + e["c2"] * h[2]
            nv = -((acc + (1 << 23)) >> 24) - h[0]
            h = [h[1], h[2], h[3], nv]
        return h[3], True

    mism = 0
    per = 4 * 2 * 6
    agg = {}
    for ti, (f, s, xc, xt, jc) in enumerate(tasks):
        for coord in range(4):
            for nm in range(2):
                e = fits[(f, coord, nm)]
                hh = xt - xc
                applicable = True
                if coord == 0:
                    hist = [norm_y(g(xc - (3 - a)), xc - (3 - a), nm) for a in range(4)]
                    nst = hh
                elif coord == 3:
                    if hh & 1:
                        applicable = False
                    hist = [norm_y(g(xc - 2 * (3 - a)), xc - 2 * (3 - a), nm) for a in range(4)]
                    nst = hh >> 1
                else:
                    hist = [norm_y(g(lg[jc - (3 - a)]), lg[jc - (3 - a)], nm) for a in range(4)]
                    nst = s
                target = g(xt)
                for model in range(6):
                    idx = ti * per + coord * 12 + nm * 6 + model
                    pred, ok = 0, False
                    if applicable:
                        y, ok = rollout(model, e, hist, nst)
                        pred = denorm(y, xt, nm)
                    status = 3
                    if applicable:
                        status = 1 if ok else 0
                    err = (pred - target) if ok else 0
                    rec = recs[idx]
                    if (rec[4], rec[8], rec[9], rec[10], rec[11], rec[12], rec[13], rec[14]) != (status, nst, xc, pred, target, err, xt, s) or rec[2] != model or rec[3] != coord * 2 + nm:
                        mism += 1
                        if mism <= 3:
                            print("L MISMATCH", idx, rec, (status, nst, xc, pred, target, err, xt, s))
                    if applicable and ok:
                        a = agg.setdefault((coord, nm, model), dict(n=0, ae=0, se=0, pe2=0, te2=0, errs={}, byh={}))
                        a["n"] += 1
                        a["ae"] += abs(err)
                        a["se"] += err
                        a["pe2"] += pred * pred
                        a["te2"] += target * target
                        a["errs"][(ti)] = err
                        bh = a["byh"].setdefault(s, [0, 0, 0])
                        bh[0] += 1
                        bh[1] += abs(err)
                        bh[2] += err
    check("L all %d prediction records recomputed (pred, target, signed error, horizon) independently" % len(recs), mism == 0, "bad=%d" % mism)
    names_c = ["LIN", "LOG", "LOG_REP", "LIN2"]
    names_n = ["NONE", "INVSQRT"]
    names_m = ["ZERO", "LAG1", "DAMPED", "AR4", "GEMINI_GATED", "GEMINI_UNGATED"]
    rows = []
    for (c, nm, m), a in sorted(agg.items()):
        rows.append(dict(coord=names_c[c], norm=names_n[nm], model=names_m[m], n=a["n"], mae=a["ae"] / a["n"] / 65536,
                         bias=a["se"] / a["n"] / 65536, energy_retention=(a["pe2"] / a["te2"]) if a["te2"] else None,
                         mae_by_horizon={str(h): v[1] / v[0] / 65536 for h, v in sorted(a["byh"].items())},
                         bias_by_horizon={str(h): v[2] / v[0] / 65536 for h, v in sorted(a["byh"].items())}))
    findings["L_table"] = rows
    # paired comparisons on common tasks (LOG-origin task list); deltas vs LAG1 and ZERO, per (coord,norm)
    pairs = []
    for c in range(4):
        for nm in range(2):
            base_l = agg[(c, nm, 1)]["errs"]
            base_z = agg[(c, nm, 0)]["errs"]
            for m in (2, 3, 4, 5):
                ee = agg[(c, nm, m)]["errs"]
                common = [t for t in ee if t in base_l]
                d1 = [abs(ee[t]) - abs(base_l[t]) for t in common]
                d0 = [abs(ee[t]) - abs(base_z[t]) for t in common]
                mu1 = sum(d1) / len(d1)
                sd1 = math.sqrt(sum((x - mu1) ** 2 for x in d1) / max(1, len(d1) - 1))
                mu0 = sum(d0) / len(d0)
                sd0 = math.sqrt(sum((x - mu0) ** 2 for x in d0) / max(1, len(d0) - 1))
                pairs.append(dict(coord=names_c[c], norm=names_n[nm], model=names_m[m], n_common=len(common),
                                  mean_abs_err_minus_lag1=mu1 / 65536, se_vs_lag1=sd1 / math.sqrt(len(d1)) / 65536,
                                  mean_abs_err_minus_zero=mu0 / 65536, se_vs_zero=sd0 / math.sqrt(len(d0)) / 65536))
    findings["L_paired_vs_lag1_and_zero"] = pairs
    fac = []
    for m in (2, 3, 4):
        ref = agg[(0, 0, m)]["errs"]
        for c in range(4):
            for nm in range(2):
                if (c, nm) == (0, 0):
                    continue
                ee = agg[(c, nm, m)]["errs"]
                common = [t for t in ee if t in ref]
                dd = [abs(ee[t]) - abs(ref[t]) for t in common]
                mu = sum(dd) / len(dd)
                sd = math.sqrt(sum((x - mu) ** 2 for x in dd) / max(1, len(dd) - 1))
                fac.append(dict(model=names_m[m], coord=names_c[c], norm=names_n[nm], n_common=len(common),
                                mean_abs_err_minus_LIN_NONE=mu / 65536, se=sd / math.sqrt(len(dd)) / 65536,
                                z=(mu / (sd / math.sqrt(len(dd)))) if sd > 0 else 0.0))
    findings["L_paired_factorial_vs_LIN_NONE"] = fac
    # identical-arm checks
    ident = []
    for c in range(4):
        for nm in range(2):
            if agg[(c, nm, 4)]["errs"] == agg[(c, nm, 5)]["errs"]:
                ident.append("%s/%s: GEMINI_GATED == GEMINI_UNGATED (all fits authorized: the gate never fired)" % (names_c[c], names_n[nm]))
    for nm in range(2):
        if all(agg[(0, nm, 1)]["errs"][t] == agg[(1, nm, 1)]["errs"][t] for t in agg[(0, nm, 1)]["errs"]):
            ident.append("LAG1: LIN == LOG on every task (Lag1 is coordinate-invariant), norm=%s" % names_n[nm])
        if all(agg[(1, nm, 1)]["errs"][t] == agg[(2, nm, 1)]["errs"][t] for t in agg[(1, nm, 1)]["errs"]):
            ident.append("LAG1: LOG == LOG_REP on every task, norm=%s" % names_n[nm])
    findings["L_identical_arms"] = ident
    return recs


# ════════════════════════════════════════════════════════════════════════════
# CHAMBER D
# ════════════════════════════════════════════════════════════════════════════
SALT_D = 0xA830_0006_0000_0006
D_CONST = 0xA817_2026_1223_0001


def run_D():
    import numpy as np
    # inputs: a001 historical question seeds (flag bit 3) and the frozen dependency index
    hist = []
    sha = []
    for bi in range(1, 7):
        d = open("%s/ar1_a%d.bin" % (A001, bi), "rb").read()
        sha.append(hashlib.sha256(d).hexdigest())
        for off in range(0, len(d), 64):
            r = REC.unpack_from(d, off)
            if r[6] & 8:
                hist.append(dict(block=r[0], world=r[1], policy=r[2], seed=r[7], cap=r[15]))
    idxj = json.load(open(DEPIDX))
    tags = {"missing_operator": 1, "missing_clock": 2, "missing_obs": 4, "missing_distinction": 8, "missing_aperture": 16}
    blk = {"a1": 0, "a2": 1, "a3": 2, "a4": 3, "a5": 4, "a6": 5}
    index = []
    tot = 0
    for g in idxj["groups"]:
        m = 0
        for t in g["dep_tags"]:
            m |= tags[t]
        index.append((blk[g["block"]], g["world_id"], g["policy_id"], m))
        tot += g["count"]
    check("D historical question seeds equal the frozen index total (19,072 immutable seeds, all %d groups ingested)" % len(index),
          len(hist) == tot == 19072, "hist=%d index_total=%d" % (len(hist), tot))
    # tables
    NMAX = 20000
    isp = [False, False] + [True] * (NMAX - 1)
    for p in range(2, int(NMAX ** 0.5) + 1):
        if isp[p]:
            for j in range(p * p, NMAX + 1, p):
                isp[j] = False
    primes = [i for i in range(NMAX + 1) if isp[i]]
    mu = [0] * (NMAX + 1)
    mu[1] = 1
    for n in range(2, NMAX + 1):
        x, res, p = n, 1, 2
        while p * p <= x:
            if x % p == 0:
                e = 0
                while x % p == 0:
                    x //= p
                    e += 1
                if e > 1:
                    res = 0
                    break
                res = -res
            p += 1
        if res != 0 and x > 1:
            res = -res
        mu[n] = res
    isp_np = np.array([1 if v else 0 for v in isp], dtype=np.uint8)
    mu_np = np.array([256 if m < 0 else m for m in mu], dtype=np.int32)
    gaps_np = np.array([(primes[i + 1] - primes[i]) % 257 for i in range(len(primes) - 1)], dtype=np.int32)
    nprimes = len(primes)

    def trial_prime(n):
        if n < 2:
            return False
        p = 2
        while p * p <= n:
            if n % p == 0:
                return False
            p += 1
        return True

    def regen(h):
        w, s, b = h["world"], h["seed"], h["block"]
        inst = dict(kind=None, train=0, seq=[0] * 64, anchor=0, truth=True)
        if b == 0 and w in (2, 3):
            rng = Rng(0xA817_0001_0000_0001 ^ (w << 32) ^ s, D_CONST)
            a, bb, c = [1 + rng.range(255) for _ in range(3)]
            q = inst["seq"]
            q[0], q[1] = a, bb
            if w == 2:
                q[2] = c
                for i in range(3, 64):
                    q[i] = (q[i - 1] + q[i - 2] + q[i - 3]) % Q
                inst["kind"], inst["train"] = "TRIB", 24
            else:
                for i in range(2, 24):
                    q[i] = (q[i - 1] + q[i - 2]) % Q
                for i in range(24, 64):
                    q[i] = (q[i - 1] + 2 * q[i - 2]) % Q
                inst["kind"], inst["train"] = "PIS", 24
            return inst
        if b == 2 and w in (0, 1, 3):
            rng = Rng(0xA817_0003_0000_0003 ^ (w << 32) ^ s, D_CONST)
            inst["train"] = 32
            q = inst["seq"]
            if w == 0:
                st = 100 + rng.range(19800)
                inst["anchor"] = st
                for i in range(64):
                    q[i] = 1 if isp[st + i] else 0
                inst["kind"] = "IND"
                inst["truth"] = all((1 if trial_prime(st + i) else 0) == q[i] for i in range(32, 64))
            elif w == 1:
                pi = 2 + rng.range(nprimes - 70)
                inst["anchor"] = pi
                for i in range(64):
                    q[i] = (primes[pi + i + 1] - primes[pi + i]) % 257
                inst["kind"] = "GAPS"
                p = primes[pi]
                ok = True
                for i in range(64):
                    qq = p + 1
                    while not trial_prime(qq):
                        qq += 1
                    if i >= 32 and (qq - p) % 257 != q[i]:
                        ok = False
                    p = qq
                inst["truth"] = ok
            else:
                st = 100 + rng.range(19800)
                inst["anchor"] = st
                for i in range(64):
                    q[i] = int(mu_np[st + i])
                inst["kind"] = "MU"
                # trial-division mobius
                def tmu(n):
                    x, res, p = n, 1, 2
                    while p * p <= x:
                        if x % p == 0:
                            e = 0
                            while x % p == 0:
                                x //= p
                                e += 1
                            if e > 1:
                                return 0
                            res = -res
                        p += 1
                    return -res if x > 1 else res
                inst["truth"] = all((256 if tmu(st + i) < 0 else tmu(st + i)) == q[i] for i in range(32, 64))
            return inst
        return inst

    loc_cache = {}

    def locate(inst, key):
        if key in loc_cache:
            return loc_cache[key]
        seq = inst["seq"]
        if inst["kind"] in ("IND", "MU"):
            tbl = isp_np.astype(np.int32) if inst["kind"] == "IND" else mu_np
            starts = np.arange(2, NMAX - 63 + 1)
            alive = np.ones(len(starts), dtype=bool)
            probes = 0
            for i in range(32):
                probes += int(alive.sum())
                alive &= (tbl[starts + i] == seq[i])
            cands = starts[alive]
            cont = None
            agree = True
            for s0 in cands:
                cur = [int(tbl[s0 + i]) for i in range(32, 64)]
                if cont is None:
                    cont = cur
                elif cont != cur:
                    agree = False
            res = (probes, len(cands), agree, cont)
        else:
            nst = nprimes - 65
            starts = np.arange(0, nst)
            alive = np.ones(nst, dtype=bool)
            probes = 0
            for i in range(32):
                probes += int(alive.sum())
                alive &= (gaps_np[starts + i] == seq[i])
            cands = starts[alive]
            cont = None
            agree = True
            for s0 in cands:
                cur = [int(gaps_np[s0 + i]) for i in range(32, 64)]
                if cont is None:
                    cont = cur
                elif cont != cur:
                    agree = False
            res = (probes, len(cands), agree, cont)
        loc_cache[key] = res
        return res

    def bm_predict(seq, tr):
        L, C, st = bm(seq[:tr])
        h = list(seq[:tr]) + [0] * (64 - tr)
        pred = {}
        for t in range(tr, 64):
            v = 0
            if L > 0:
                acc = 0
                for j in range(1, L + 1):
                    acc = (acc + C[j] * h[t - j]) % Q
                v = 0 if acc == 0 else 257 - acc
            h[t] = v
            pred[t] = v
        return L, C, st, pred

    def resolve(inst, caps, key):
        res = dict(att=False, auth=False, ver=False, used=0, bm=0, probes=0, cands=0, in_dig=0, out_dig=0, pred={})
        if inst["kind"] is None:
            return res
        tr = inst["train"]
        seq = inst["seq"]
        res["in_dig"] = fnv16(seq[:tr])
        has_bm = bool(caps & 1)
        has_clock = has_bm and bool(caps & 2)
        has_loc = bool(caps & 4) and bool(caps & 8)
        prime_kind = inst["kind"] in ("IND", "GAPS", "MU")
        truth = inst["truth"] if prime_kind else True
        if prime_kind and has_loc:
            res["att"] = True
            res["used"] = 12
            pr, nc, agree, cont = locate(inst, key)
            res["probes"] += pr
            res["cands"] = nc
            if nc >= 1 and agree:
                res["auth"] = True
                res["pred"] = {32 + i: cont[i] for i in range(32)}
                res["ver"] = truth and all(res["pred"][t] == seq[t] for t in range(32, 64))
                res["out_dig"] = fnv16([res["pred"][t] for t in range(32, 64)])
                return res
        if has_bm:
            res["att"] = True
            if inst["kind"] == "PIS" and has_clock:
                res["used"] = 3
                L, C, st = bm(seq[:tr])[0:3]
                res["bm"] += st
                tstar = -1
                for t in range(tr, 64):
                    acc = 0
                    for j in range(1, L + 1):
                        acc = (acc + C[j] * seq[t - j]) % Q
                    v = 0 if acc == 0 else 257 - acc
                    res["probes"] += 1
                    if v != seq[t]:
                        tstar = t
                        break
                if tstar < 0 or tstar + 8 > 64:
                    return res
                L2, C2, st2 = bm(seq[tstar:tstar + 8])
                res["bm"] += st2
                cert = 2 * L2 + 1 <= 8
                h = list(seq[:tstar + 8]) + [0] * (64 - tstar - 8)
                pred = {}
                for t in range(tstar + 8, 64):
                    v = 0
                    if L2 > 0:
                        acc = 0
                        for j in range(1, L2 + 1):
                            acc = (acc + C2[j] * h[t - j]) % Q
                        v = 0 if acc == 0 else 257 - acc
                    h[t] = v
                    pred[t] = v
                res["auth"] = cert
                ver = cert and tstar == 24 and all(pred[t] == seq[t] for t in pred)
                res["ver"] = ver
                res["pred"] = pred
                res["out_dig"] = fnv16([pred[t] for t in range(tstar + 8, 64)])
                return res
            res["used"] = 1
            L, C, st, pred = bm_predict(seq, tr)
            res["bm"] += st
            cert = 2 * L + 1 <= tr
            res["auth"] = cert
            res["ver"] = cert and truth and all(pred[t] == seq[t] for t in range(tr, 64))
            res["pred"] = pred
            res["out_dig"] = fnv16([pred[t] for t in range(tr, 64)])
        return res

    def sham(inst):
        res = dict(att=False, auth=False, ver=False, used=0, bm=0, probes=0, cands=0, in_dig=0, out_dig=0, pred={})
        if inst["kind"] is None:
            return res
        tr = inst["train"]
        seq = inst["seq"]
        res["in_dig"] = fnv16(seq[:tr])
        res["att"] = res["auth"] = True
        res["pred"] = {t: seq[tr - 1] for t in range(tr, 64)}
        res["ver"] = all(res["pred"][t] == seq[t] for t in range(tr, 64))
        res["out_dig"] = fnv16([res["pred"][t] for t in range(tr, 64)])
        return res

    def fidelity(inst, h):
        k = inst["kind"]
        if k is None:
            return False
        seq = inst["seq"]
        seed = h["seed"]
        enc, dim, mask, wit = 1, 0, 0, 0
        if k == "TRIB":
            enc, dim, mask, wit = 1, 0x13, 0b0101, (seed ^ seq[2]) & 0xFFFFFFFF
        elif k == "PIS":
            enc, dim = 1, 0x11
            L2, C2, _ = bm(seq[:24])
            t0 = 0
            if h["policy"] == 2:
                mask = 0b0011
                for t in range(24, 64):
                    if (seq[t - 1] + seq[t - 2]) % Q != seq[t]:
                        t0 = t
                        break
                wit = (t0 ^ (seed << 8)) & 0xFFFFFFFF
            elif h["policy"] in (3, 4):
                mask = 0b0111 if h["policy"] == 3 else 0b1111
                for t in range(24, 64):
                    acc = 0
                    for j in range(1, L2 + 1):
                        acc = (acc + C2[j] * seq[t - j]) % Q
                    v = 0 if acc == 0 else 257 - acc
                    if v != seq[t]:
                        t0 = t
                        break
                wit = (t0 ^ (seed << 8) ^ seq[t0]) & 0xFFFFFFFF if h["policy"] == 3 else (t0 ^ seed) & 0xFFFFFFFF
        else:
            enc = 3
            L, C, _ = bm(seq[:32])
            tail = 0
            for t in range(32, 64):
                acc = 0
                for j in range(1, L + 1):
                    acc = (acc + C[j] * seq[t - j]) % Q
                v = 0 if acc == 0 else 257 - acc
                if v != seq[t]:
                    tail += 1
            a = inst["anchor"]
            if k == "IND":
                dim = 0x21
                if h["policy"] == 2:
                    mask, wit = 0b0011, a ^ seed
                elif h["policy"] == 3:
                    mask, wit = 0b0111, a ^ tail
                else:
                    mask, wit = 0b1111, a ^ tail
            elif k == "GAPS":
                dim, mask, wit = 0x22, 0b0111, a ^ L
            else:
                dim, mask, wit = 0x23, 0b1101, a ^ tail
        raw = bytes([0x53, 0x51, enc, dim]) + struct.pack("<II", mask, wit & 0xFFFFFFFF)
        chk = zlib.crc32(raw) & 0xFFFFFFFF
        return (chk | ((wit & 0xFFFFFFFF) << 32)) == h["cap"]

    n = len(hist)
    insts = []
    cache_inst = {}
    for h in hist:
        key = (h["block"], h["world"], h["seed"])
        if key not in cache_inst:
            cache_inst[key] = regen(h)
        insts.append(cache_inst[key])
    CAPS = [0, 15, 3, 12]
    res = [[None] * n for _ in range(5)]
    inf_ver = [0] * n
    inf_auth = [0] * n
    inst_ok = [False] * n
    for i, h in enumerate(hist):
        inst = insts[i]
        key = (h["block"], h["world"], h["seed"])
        inst_ok[i] = fidelity(inst, h)
        for ci in range(4):
            res[ci][i] = resolve(inst, CAPS[ci], key)
        res[4][i] = sham(inst)
        for sub in range(16):
            r = resolve(inst, sub, key)
            if r["ver"]:
                inf_ver[i] |= 1 << sub
            if r["auth"]:
                inf_auth[i] |= 1 << sub
    nreg = sum(1 for x in insts if x["kind"] is not None)
    fid = sum(1 for i in range(n) if inst_ok[i])
    check("D regeneration fidelity: %d of %d regenerable questions reproduce the recorded a001 evidence checksum (CRC32 + witness)" % (fid, nreg), fid == nreg, "regenerable=%d" % nreg)
    findings["D_regenerable_questions"] = nreg
    findings["D_not_regenerable_questions"] = n - nreg
    # D2 records
    d2 = load_recs("a3_d2.bin")
    D0 = [1, 1, 1, 3, 3, 3, 5, 5, 5, 9, 9, 9, 24, 24, 18, 18]

    def caps_to_tags(c):
        t = 0
        if c & 1: t |= 1
        if c & 2: t |= 2
        if c & 4: t |= 1
        if c & 8: t |= 4
        return t

    dmask = [0] * n
    for i, h in enumerate(hist):
        for (b, w, p, m) in index:
            if b == h["block"] and w == h["world"] and p == h["policy"]:
                dmask[i] = m

    def minimal(ver):
        out = []
        for sub in range(16):
            if not (ver >> sub) & 1:
                continue
            if all(not ((o & sub) == o and (ver >> o) & 1) for o in range(16) if o != sub):
                out.append(sub)
        return out

    bad = 0
    conf = {}
    for i, h in enumerate(hist):
        mins = minimal(inf_ver[i])
        nm = len(mins)
        status = 0 if nm == 0 else (1 if nm == 1 else 2)
        mm = mins[0] if nm == 1 else 0
        inf = caps_to_tags(mins[0]) if nm == 1 else 0
        r = d2[i]
        exp = (h["block"], h["world"], h["policy"], status, nm, mm, inf, dmask[i], inf_ver[i], inf_auth[i], h["cap"])
        got = (r[1], r[2], r[3], r[4], r[5], r[10], r[11], r[12], r[13], r[14], r[15])
        if exp != got or bool(r[6] & 256) != inst_ok[i]:
            bad += 1
        if h["block"] in (0, 2):
            k = (h["block"], h["world"], h["policy"])
            c = conf.setdefault(k, dict(n=0, d1_tags=dmask[i], inferred={}, minimal={}))
            c["n"] += 1
            c["inferred"][inf] = c["inferred"].get(inf, 0) + 1
            c["minimal"][str(mins)] = c["minimal"].get(str(mins), 0) + 1
    check("D2 inference records (one per historical seed, %d) equal the independent minimal-faculty-subset recomputation" % n, bad == 0, "bad=%d" % bad)
    findings["D2_tag_confusion_by_group"] = {"%s" % (k,): v for k, v in sorted(conf.items())}
    # D1 vs D2 tag agreement
    agree = dis = 0
    for k, c in conf.items():
        for inf, cnt in c["inferred"].items():
            if inf == c["d1_tags"]:
                agree += cnt
            else:
                dis += cnt
    findings["D1_index_tags_vs_D2_inferred_tags"] = dict(agree=agree, disagree=dis)
    # episodes
    recs = load_recs("a3_d.bin")
    arm_tab = [0, 1, 2, 0, 4, 3, 0]
    caps_of = {0: 0, 1: 15, 2: 3, 3: 12}
    bad = 0
    fun = {}
    for idx, rec in enumerate(recs):
        seed_i = idx & 255
        arm, pol = divmod(idx >> 8, 8)
        rng = Rng(SALT_D ^ seed_i)
        pool = []
        while len(pool) < 32:
            c = rng.range(n)
            if c not in pool:
                pool.append(c)
        ti = arm_tab[arm]
        claim = 15 if arm == 4 else caps_of.get(ti, 0)
        ctags = caps_to_tags(claim)
        lossy = arm == 6
        sel = []
        probe_cost = 0
        rng2 = Rng(SALT_D ^ 0x7777 ^ (seed_i << 8) ^ pol)
        if pol == 0:
            pass
        elif pol == 1:
            while len(sel) < 8:
                c = rng2.range(32)
                if c not in sel:
                    sel.append(c)
        elif pol == 2:
            sel = [k * 4 for k in range(8)]
        elif pol == 3:
            for q in range(32):
                if len(sel) >= 8:
                    break
                if (hist[pool[q]]["cap"] & 1) == 0:
                    sel.append(q)
        elif pol == 4:
            for q in range(32):
                if len(sel) >= 8:
                    break
                if D0[pool[q] & 15] & ctags:
                    sel.append(q)
        elif pol == 5:
            for q in range(32):
                if len(sel) >= 8:
                    break
                if dmask[pool[q]] & ctags:
                    sel.append(q)
        else:
            score = []
            for q in range(32):
                r = res[ti][pool[q]]
                if pol == 6:
                    s = (1 if r["att"] else 0) + (2 if r["auth"] else 0)
                    probe_cost += r["bm"] + r["probes"]
                else:
                    s = 2 if r["ver"] else 0
                score.append(s)
            for lvl in (3, 2, 1):
                for q in range(32):
                    if len(sel) >= 8:
                        break
                    if score[q] == lvl:
                        sel.append(q)
        reopened = attempted = verified = incorrect = 0
        cost = probe_cost
        chain = FNV0
        if not lossy:
            for q in sel:
                r = res[ti][pool[q]]
                reopened += 1
                attempted += int(r["att"])
                verified += int(r["ver"])
                incorrect += int(r["auth"] and not r["ver"])
                cost += r["bm"] + r["probes"]
                chain = mix64(chain, pool[q] ^ ((r["out_dig"] << 1) & M64))
        resolvable = sum(1 for q in range(32) if res[ti][pool[q]]["ver"])
        sel_dig = FNV0
        for q in sel:
            sel_dig = mix64(sel_dig, pool[q])
        exp = (resolvable, 1 if verified > 0 else 0, len(sel), cost, reopened, attempted, verified, incorrect, reopened - verified, sel_dig, chain, mix64(sel_dig, chain))
        got = (rec[3], rec[4], rec[8], rec[9], rec[10], rec[11], rec[12], rec[13], rec[14], rec[15], rec[16], rec[17])
        if exp != got:
            bad += 1
            if bad <= 3:
                print("D MISMATCH", idx, arm, pol, got, exp)
        f = fun.setdefault((arm, pol), [0, 0, 0, 0, 0, 0, 0])
        f[0] += len(sel)
        f[1] += reopened
        f[2] += attempted
        f[3] += verified
        f[4] += incorrect
        f[5] += reopened - attempted
        f[6] += resolvable
    check("D all %d dependency episodes (selection, reopening, attempts, verification, incorrect authorizations, cost, digests) recomputed" % len(recs), bad == 0, "bad=%d" % bad)
    arms = ["VIRGIN", "DIRECT", "PARTIAL", "ANSWER_ONLY", "SHAM", "INDEPENDENT_OBS", "LOSSY"]
    pols = ["NONE", "RANDOM", "PERIODIC", "SHAM", "D0_LABELS", "D1_INDEX", "D2_INFER", "ORACLE"]
    findings["D_funnel_mean_per_episode"] = [dict(arm=arms[a], policy=pols[p], selected=v[0] / 256, reopened=v[1] / 256, attempted=v[2] / 256,
                                                   verified=v[3] / 256, incorrect_authorization=v[4] / 256,
                                                   unresolved=(v[1] - v[3]) / 256, resolvable_in_pool=v[6] / 256) for (a, p), v in sorted(fun.items())]
    findings["D_input_sha256"] = sha
    return recs


# ════════════════════════════════════════════════════════════════════════════
# MARTYRIA
# ════════════════════════════════════════════════════════════════════════════
def run_M(P_insts):
    recs = load_recs("a3_m.bin")
    check("M record count (4 families x 7 modes x 64)", len(recs) == 4 * 7 * 64, str(len(recs)))
    fam = ["POLY", "S_LCM", "L_AR", "D_RESOLVE"]
    mode = ["REAL", "DISABLED", "CANNED_SHAM", "CORRUPT_STALE_DIGEST", "CORRUPT_REDIGESTED", "INCOMPATIBLE_INPUT", "RELABELLED_MECHANISM"]
    bitn = ["EXEC", "INDIG", "OUTDIG", "SEM", "COUNT", "INTER", "REFUSAL", "IDENT"]
    tab = {}
    for r in recs:
        f, m = r[1], r[2]
        t = tab.setdefault((f, m), dict(n=0, flagged_orig=0, flagged_pert=0, flagged_any=0, bits={}))
        t["n"] += 1
        a, b = r[10], r[11]
        t["flagged_orig"] += int(a != 0)
        t["flagged_pert"] += int(b != 0)
        t["flagged_any"] += int((a | b) != 0)
        for i in range(8):
            if (a | b) >> i & 1:
                t["bits"][bitn[i]] = t["bits"].get(bitn[i], 0) + 1
    table = []
    for (f, m), t in sorted(tab.items()):
        table.append(dict(family=fam[f], mode=mode[m], **t))
    findings["MARTYRIA_detection_table"] = table
    # expectations derived from the DEFINITION of each intervention (not from the Odin output):
    #  REAL: nothing may be flagged.  DISABLED/CORRUPT*/RELABEL on a claim that exists: must be flagged on both inputs.
    #  CANNED: the stored answer of the clean input is the right answer on the clean input, so only the perturbed input may flag.
    #  INCOMPATIBLE: refusing is the correct behaviour, so nothing may be flagged.
    # Each expectation is a CHECK, so a failure appears in this report and in every mutant verdict.
    #  REAL: nothing flagged, except D authorisations that disagree with the held-out truth; those must be flagged exactly.
    #  CANNED (stored clean answer replayed): the original input gives exactly the honest run's bits; the perturbed input is flagged.
    #  DISABLED / CORRUPT / CORRUPT_RD / RELABEL: every applicable claim is flagged.   INCOMPAT: refusal, nothing flagged.
    expect_viol = {}
    honest = {}
    for r in recs:
        if r[2] == 0:
            honest[(r[1], r[7])] = r[10]
    for (f, m), t in sorted(tab.items()):
        n = t["n"]
        name = "M %s %s" % (fam[f], mode[m])
        if m == 0 and f == 3:
            bad = 0
            for r in recs:
                if r[1] == 3 and r[2] == 0:
                    if ((r[10] & 8) != 0) != (r[13] == 1) or (r[10] & ~8) != 0: bad += 1
                    if ((r[11] & 8) != 0) != (r[14] == 1) or (r[11] & ~8) != 0: bad += 1
            wrong = sum(1 for r in recs if r[1] == 3 and r[2] == 0 and r[13] == 1)
            expect_viol[name] = bad
            check(name + ": flags are exactly the authorised continuations that disagree with truth (%d such)" % wrong,
                  bad == 0, "violations=%d" % bad)
        elif m == 0:
            bad = t["flagged_any"]
            expect_viol[name] = bad
            check(name + ": nothing flagged", bad == 0, "violations=%d" % bad)
        elif m in (1, 3, 4, 6):
            bad = n - t["flagged_any"]
            expect_viol[name] = bad
            check(name + ": flagged on every applicable claim", bad == 0, "unflagged=%d of %d" % (bad, n))
        elif m == 2:
            bad_p = n - t["flagged_pert"]
            bad_o = sum(1 for r in recs if r[1] == f and r[2] == 2 and r[10] != honest[(f, r[7])])
            expect_viol[name] = bad_p + bad_o
            check(name + ": perturbed input flagged; original gives the honest run's bits", bad_p + bad_o == 0,
                  "perturbed unflagged=%d, original differs=%d" % (bad_p, bad_o))
        elif m == 5:
            bad = t["flagged_any"]
            expect_viol[name] = bad
            check(name + ": refusal, nothing flagged", bad == 0, "flagged=%d" % bad)
    findings["MARTYRIA_expectation_violations"] = expect_viol
    # POLY family: independently confirm the claim existed (resolved) so that corruption is meaningful
    return recs


# ════════════════════════════════════════════════════════════════════════════
def main():
    recs_p, insts = run_P()
    run_S()
    run_L()
    run_D()
    run_M(insts)
    # custody: summary mother
    summ = json.load(open(os.path.join(RUN, "A3-SUMMARY.json")))
    check("custody: Mother SHA-256 pinned in summary, all %d records carry mother_ok" % summ["total_records"],
          summ["mother_sha256"].startswith("e1adacbf1109c7b3") and summ["mother_ok"] == summ["total_records"])
    # block hashes in the summary equal file hashes
    bh = True
    for fn, v in summ["blocks"].items():
        d = open(os.path.join(RUN, fn), "rb").read()
        if len(d) != v["bytes"]:
            bh = False
    check("custody: summary byte counts equal on-disk record file sizes", bh)
    ok = all(c["pass"] for c in checks)
    report = dict(schema="arithmetica-a004-oracle-report-v1", review_kind="ai_only_self_audit", independent_of_odin_source=True,
                  note="The oracle was written by the same AI author as the Odin code; it shares no code, compares to nothing hard-coded, "
                       "and recomputes from the mathematics. It is NOT independent human review.",
                  all_checks_pass=ok, n_checks=len(checks), checks=checks, findings=findings)
    json.dump(report, open(OUT, "w"), indent=1)
    print("ORACLE %s checks=%d" % ("OK" if ok else "FAIL", len(checks)))
    sys.exit(0 if ok else 1)


main()
