"""Second implementation of ANAMNESIS-KODI-a001, written against the definitions and not against the Odin source.
Numbers are exact elements of Q(zeta_8) with Fraction coefficients. The code words come from the stabilizer projector
applied to |00000>, syndromes from expectation values, recoherence from density arguments on the whole vector, the lattice
from single 2x2 blocks with a lookup table, decision trees from a search over sets, and past fibers from comparing code
words instead of running anything backwards.
Usage: verify_ak.py ak_run_raw.json ak_snapshot.bin out.json"""
import hashlib, itertools, json, pathlib, struct, sys
from fractions import Fraction as F
from functools import lru_cache

O, I = (F(0),) * 4, (F(1), F(0), F(0), F(0))
def add(x, y): return tuple(a + b for a, b in zip(x, y))
def mul(x, y):
    if x == O or y == O: return O
    r = [F(0)] * 7
    for i, a in enumerate(x):
        if a:
            for j, b in enumerate(y): r[i + j] += a * b
    return tuple(r[k] - (r[k + 4] if k < 3 else 0) for k in range(4))
def conj(x): return (x[0], -x[3], -x[2], -x[1])
def neg(x): return tuple(-a for a in x)
def total(xs):
    t = O
    for x in xs: t = add(t, x)
    return t
def real(u, v, den=1): return (F(u, den), F(v, den), F(0), F(-v, den))  # u + v*sqrt(2), sqrt(2) = zeta - zeta^3
def sign(u, v):
    su, sv = (u > 0) - (u < 0), (v > 0) - (v < 0)
    if su * sv >= 0: return su or sv
    return su if u * u > 2 * v * v else sv
Z = (F(0), F(1), F(0), F(0)); S = (F(0), F(1, 2), F(0), F(-1, 2)); IM = (F(0), F(0), F(1), F(0))
def power(x, k):
    r = I
    for _ in range(k): r = mul(r, x)
    return r
HAD, NOT = ((S, S), (S, neg(S))), ((O, I), (I, O))
def phase(r): return ((I, O), (O, power(Z, r & 7)))
PAULI = (NOT, ((O, neg(IM)), (IM, O)), ((I, O), (O, neg(I))))
def gate(v, m, q, ctrl=None):
    w = list(v)
    for x in range(len(v)):
        if ctrl is not None and not x >> ctrl & 1: continue
        b = x >> q & 1; y = x ^ (1 << q)
        w[x] = add(mul(m[b][b], v[x]), mul(m[b][1 - b], v[y]))
    return w
def start(n, i=0): return [I if x == i else O for x in range(1 << n)]
def inner(v, w): return total(mul(conj(a), b) for a, b in zip(v, w) if a != O and b != O)

def string(v, s, q0=0):
    for k, c in enumerate(s):
        if c != "I": v = gate(v, PAULI["XYZ".index(c)], q0 + k)
    return v
def letters(x, z, n): return "".join("IXZY"[(x >> q & 1) | (z >> q & 1) << 1] for q in range(n))
def fault(f, n): return "I" * n if f == 0 else "I" * ((f - 1) // 3) + "XYZ"[(f - 1) % 3] + "I" * (n - 1 - (f - 1) // 3)
def plus(v, w): return [add(a, b) for a, b in zip(v, w)]
def times(c, v): return [mul(c, a) for a in v]
HALF, MINUS = real(1, 0, 2), neg(I)

raw = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
done, wrong, first = {}, 0, []
def same(what, ok):
    global wrong
    done[what] = done.get(what, 0) + 1
    if not ok:
        wrong += 1
        if len(first) < 20: first.append(f"{what} #{done[what]}")
def scaled(x, d): return F(x[0], d), F(x[1], d)
def amps_same(what, c, v):
    s = c["sde"]; scale = mul(real(1, 0, 1 << (s >> 1)), S if s & 1 else I)
    same(what, len(v) == len(c["amps"]) and all(mul(tuple(map(F, x)), scale) == y for x, y in zip(c["amps"], v)))



# 1. Codes
STAB5 = ("XZZXI", "IXZZX", "XIXZZ", "ZXIXZ")
TABLE = {1: "1X", 2: "4Z", 3: "2X", 4: "2Z", 5: "0Z", 6: "3X", 7: "2Y", 8: "0X", 9: "3Z", 10: "1Z", 11: "1Y", 12: "4X", 13: "0Y", 14: "4Y", 15: "3Y"}
fixes = [letters(x, z, 5) for x, z in raw["synd5"]]
same("syndrome table as specified", fixes == ["IIIII"] + ["I" * int(TABLE[k][0]) + TABLE[k][1] + "I" * (4 - int(TABLE[k][0])) for k in range(1, 16)])
zero = start(5)
for g in STAB5: zero = times(HALF, plus(zero, string(zero, g)))
zero = [mul(a, real(4, 0)) for a in zero]  # the projection has norm 1/16
same("projected code word has norm 1", inner(zero, zero) == I)
one = string(zero, "XXXXX")
for supp, negs, w in ((0x69969669, 0x69829048, zero), (0x96696996, 0x12094196, one)):
    same("code word tables", w == [(real(-1 if negs >> x & 1 else 1, 0, 4) if supp >> x & 1 else O) for x in range(32)])
def logical(a, b, r): return times(S, plus(a, times(power(Z, r), b)))
def syndrome(v, gens, q0=0):
    e = [inner(v, string(v, g, q0)) for g in gens]
    assert all(x in (I, MINUS) for x in e), "not an eigenvector"
    return sum((x == MINUS) << k for k, x in enumerate(e))
plusses = [real(0, 1, 4)] * 8; minuses = [mul(a, power(MINUS, bin(x).count("1"))) for x, a in enumerate(plusses)]
fix3 = {syndrome(string(logical(plusses, minuses, 1), "I" * q + "Z" + "I" * (2 - q)), ("XXI", "IXX")): q for q in range(3)}
for r, f, syn, match, st in raw["phase3"]:
    v = logical(plusses, minuses, r); w = string(v, fault(f, 3)); s = syndrome(w, ("XXI", "IXX"))
    if s: w = gate(w, PAULI[2], fix3[s])
    m = sum(a == b for a, b in zip(v, w))
    same("phase-flip code", (syn, match) == (s, m) and st == ("REFUSED_CORRUPTED" if m < 8 else "OK_REPAIRED" if s else "OK_EXACT"))
    if fault(f, 3).count("Z"): same("phase faults repaired", m == 8 and s > 0)
words = [logical(zero, one, r) for r in range(8)]
for c in raw["code5"]:
    v = words[c["r"]]; w = string(v, fault(c["f"], 5)); amps_same("faulty perfect-code states", c["faulty"], w)
    s = syndrome(w, STAB5); same("single faults repaired", s == c["syndrome"] and c["matching"] == 32 and string(w, fixes[s]) == v)
same("128 single faults", len({(c["r"], c["f"]) for c in raw["code5"]}) == 128)
for x, z, syn, hurt in raw["pairs5"]:
    # The product of fault and repair is one fixed operator; it is enough to apply it to the eight states.
    p = letters(x, z, 5); s = syndrome(string(words[1], p), STAB5); after = [string(string(v, p), fixes[s]) for v in words]
    bad = sum(a != v for a, v in zip(after, words))
    same("double faults", (syn, hurt) == (s, bad) and syndrome(after[1], STAB5) == 0)
    if p == "XXIII": same("XXIII ruins all eight states", s == 9 and all(inner(a, v) == O for a, v in zip(after, words)))
same("all 90 double faults", len(raw["pairs5"]) == 90 == len({(x, z) for x, z, _, _ in raw["pairs5"]}))

# 2. Recoherence on six qubits, S on qubit 0
joint = [mul(S, (one if x & 1 else zero)[x >> 1]) for x in range(64)]
def chance(v):
    w = v
    for q in range(1, 6): w = gate(w, NOT, q, 0)
    w = gate(w, HAD, 0); return total(mul(a, conj(a)) for a in w[::2])
for f, mode, num, den, syn, st in raw["recoherence"]:
    v = string(joint, fault(f, 5), 1); s = syndrome(v, STAB5, 1)
    if mode != "RAW": v = string(v, fixes[s], 1)
    if mode == "PROJECTED":
        over = [inner(zero, v[b::2]) for b in (0, 1)]; v = [mul(over[x & 1], zero[x >> 1]) for x in range(64)]
        weight = inner(v, v); same("chance of the projection is 1/2", weight == HALF); d0 = tuple(2 * a for a in chance(v))
    else: d0 = chance(v)
    want = F(1, 2) if mode == "PROJECTED" else F(1) if mode == "REPAIRED" or fault(f, 5).strip("I") in ("", "X") else F(0)
    same("recoherence", syn == s and d0 == (want, 0, 0, 0) and F(num, den) == want and den == (32 if mode == "PROJECTED" else 16) and st == ("OK_REPAIRED" if s and mode != "RAW" else "OK_EXACT"))

# 3. Lattice, block by block
def rule(a, b, c, d):
    a1 = a ^ (b & c) ^ d; b1 = b ^ (c | a1); c1 = c ^ (a1 & b1); d1 = d ^ b1 ^ c1
    return d1, a1, b1, c1
RULE = [sum(v << i for i, v in enumerate(rule(x & 1, x >> 1 & 1, x >> 2 & 1, x >> 3 & 1))) for x in range(16)]
same("the rule is a permutation", sorted(RULE) == list(range(16)))
def cells(off): return [[8 * ((y + off + j) % 8) + (x + off + i) % 8 for j in (0, 1) for i in (0, 1)] for y in range(0, 8, 2) for x in range(0, 8, 2)]
FORWARD = [[[sum((RULE[x] >> i & 1) << p[i] for i in range(4)) for x in range(16)] for p in cells(o)] for o in (0, 1)]
PLACES = (cells(0), cells(1))
def step(s, t):
    n = 0
    for (p, q, r, u), tab in zip(PLACES[t & 1], FORWARD[t & 1]): n |= tab[(s >> p & 1) | (s >> q & 1) << 1 | (s >> r & 1) << 2 | (s >> u & 1) << 3]
    return n
VAULT = (0, 1, 2, 3, 8, 9, 10, 11)
now = [sum((o >> i & 1) << VAULT[i] for i in range(8)) for o in range(256)]; books = {}
for t in range(16):
    now = [step(s, t) for s in now]; books[t + 1] = now
spec = {2: 1, 4: 3, 8: 16, 12: 14, 16: 15}; STEPS = list(spec)
for c in raw["census"]:
    w = books[c["steps"]]; same("code words of the lattice", c["words"] == w)
    d = [((w[i] ^ w[j]).bit_count(), i, j) for i in range(256) for j in range(i + 1, 256)]; low = min(d)
    same("census", low == (c["d_min"], *c["pair"]) and low[0] == spec[c["steps"]] and c["pairs_at_min"] == sum(x[0] == low[0] for x in d) and c["radius"] == (low[0] - 1) // 2 and c["reversal_errors"] == 0)
same("census is complete", [c["steps"] for c in raw["census"]] == STEPS and raw["toward_neighbours"] == {"tried": 195840, "wrong": 0})
for k, w, radius, origin, dist, ties, st, o1, s1 in raw["decodes"]:
    ds = [(w ^ x).bit_count() for x in books[STEPS[k]]]; m = min(ds)
    want = "REFUSED_AMBIGUOUS_TIE" if ds.count(m) > 1 else "OK_EXACT" if m == 0 else "OK_REPAIRED" if m <= radius else "REFUSED_CORRUPTED"
    same("decoding", (origin, dist, ties, st) == (ds.index(m), m, ds.count(m), want))
    same("quick check", (s1 == "OK_UNIQUE_ORIGIN") == (m == 0) and (m or o1 == ds.index(0)))

# 4. Questions and past fibers
def exact(sig, n):
    @lru_cache(None)
    def deep(group):
        if len(group) == 1: return 0
        splits = {frozenset(s for s in group if s >> q & 1) for q in range(n)}
        return min(1 + max(deep(y), deep(group - y)) for y in splits if y and y != group)
    return deep(frozenset(sig))
def greedy(group, n):
    if len(group) == 1: return 0
    y = min(((max(len(a), len(group) - len(a)), q, a) for q in range(n) for a in [[s for s in group if s >> q & 1]] if 0 < len(a) < len(group)), key=lambda t: t[:2])[2]
    return 1 + max(greedy(y, n), greedy([s for s in group if s not in y], n))
def fixed(sig, n): return next(k for k in range(n + 1) if len({s % 2**k for s in sig}) == len(sig))
rows = raw["questions"]; above = 0
for i, q in enumerate(rows):
    sig, n = q["signatures"], q["n"]
    if len(set(sig)) < len(sig): same("questions that cannot be resolved", q["status"] == ["REFUSED_FIBER_OPEN"] * 3); continue
    t = (exact(sig, n), greedy(sig, n), fixed(sig, n)); same("question depths", t == (q["exact"], q["greedy"], q["fixed"]))
    if i < 500:
        same("exact <= greedy <= fixed among the 500", t[0] <= t[1] <= t[2] and 6 <= len(sig) <= 10 and 5 <= n <= 8); above += t[1] > t[0]
same("question totals", len(rows) == 503 and raw["question_totals"] == {"cases": 500, "violations": 0, "greedy_above_fixed": 0, "greedy_above_exact": above} and above > 0)
same("known cases", [(q["exact"], q["greedy"]) for q in rows[500:502]] == [(3, 4), (4, 5)] and rows[501]["fixed"] == 4)
for i, f in enumerate(raw["fibers"]):
    w = books[4]; keep = ~f["erased"]; fits = [o for o in range(256) if (w[o] ^ w[f["origin"]]) & keep == 0]
    at = [c for c in range(64) if f["erased"] >> c & 1]
    depth = exact([sum((w[o] >> c & 1) << k for k, c in enumerate(at)) for o in fits], 10) if 1 < len(fits) <= 12 else 0
    same("past fibers", len(at) == 10 and f["fits"] == fits and f["count"] == len(fits) and f["origin"] in fits and f["depth"] == depth and f["status"] == ("OK_UNIQUE_ORIGIN" if len(fits) == 1 else "REFUSED_FIBER_OPEN"))

# 5. Witnesses: expectation values of Z on S times Z, X or Y on a fragment
copies = [S if x in (0, 127) else O for x in range(128)]
parity = [real(1, 0, 8) if x.bit_count() % 2 == 0 else O for x in range(128)]  # the parity of the fragments is S: 64 states of weight 1/64
moved = copies
for m in range(1, 7): moved = gate(moved, HAD, m)
for name, v, want in (("BRANCHED", copies, [2, 1, 1]), ("SCRAMBLED", moved, [1, 2, 1]), ("PARITY", parity, [1, 1, 1])):
    n = raw["witness"][name]; zs = gate(v, PAULI[2], 0)
    for m in range(1, 7):
        got = [add(I, inner(zs, gate(v, PAULI[p], m))) for p in (2, 0, 1)]  # 1 + <Z Z>, 1 + <Z X>, 1 + <Z Y>
        same("agreement in three bases", got == [(F(a), 0, 0, 0) for a in n["halves"][m - 1]] and n["halves"][m - 1] == want)
        # Joint matrix of the other five for S = 0 and S = 1
        def side(s):
            out = {}
            for left in (0, 1):
                part = [(x & ~(1 << m), v[x]) for x in range(128) if x & 1 == s and x >> m & 1 == left and v[x] != O]
                for (x, a), (y, b) in itertools.product(part, part):
                    k = (x >> 1, y >> 1); out[k] = add(out.get(k, O), mul(a, conj(b)))
            return {k: a for k, a in out.items() if a != O}
        same("five fragments together", (side(0) == side(1)) == n["any_five_know_nothing"][m - 1] == (name == "PARITY"))
    same("parity of six", n["parity_of_six_is_s"] == all(a == O or x.bit_count() % 2 == 0 for x, a in enumerate(v)) == (name == "PARITY"))

# 6. Random circuits
for c in raw["circuits"]:
    v = start(c["n"], c["start"])
    for kind, q, t in c["gates"]:
        v = gate(v, HAD, q) if kind == 0 else gate(v, phase(t), q) if kind == 1 else gate(v, NOT, q) if kind == 2 else gate(v, NOT, t, q) if kind == 3 else gate(v, PAULI[2], q) if kind == 4 else string(v, letters(q, t, c["n"]))
    amps_same("circuit amplitudes", c, v)

# 7. Arithmetic
for u1, v1, u2, v2, s, ok in raw["comparisons"]:
    du, dv = u1 - u2, v1 - v2
    fits = du * dv >= 0 or (du * du < 2**127 and 2 * dv * dv < 2**127)
    same("comparisons", ok == fits and (not ok or s == sign(du, dv)))
R2 = real(0, 1)
for x, y, p, s, cx, (u, v), even in raw["products"]:
    fx, fy = tuple(map(F, x)), tuple(map(F, y))
    same("ring products", tuple(map(F, p)) == mul(fx, fy) and tuple(map(F, s)) == mul(fx, R2) and tuple(map(F, cx)) == conj(fx) and real(u, v) == mul(fx, conj(fx))
         and even == all(c.denominator == 1 for c in mul(fx, S)))


# 8. Receipts and snapshot
U = 2**64 - 1
def mix(h, w):
    z = ((h ^ (w & U)) + 0x9E3779B97F4A7C15) & U
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & U; z = (z ^ z >> 27) * 0x94D049BB133111EB & U
    return z ^ z >> 31
data = pathlib.Path(sys.argv[2]).read_bytes()
same("snapshot digest", hashlib.sha256(data[:-32]).digest() == data[-32:] and len(data) == 96 + 64 * len(raw["receipts"]))
root = raw["seed"]
for i, r in enumerate(raw["receipts"]):
    res, aux, num, den, epoch, origin, depth, fiber, ops, organ, status, flags, magic = r
    same("receipt bytes in the snapshot", struct.pack("<QQqqQQHHIBBHI", *r) == data[64 + 64 * i:128 + 64 * i])
    for w in (epoch, organ | status << 8 | flags << 16 | magic << 32, depth | fiber << 16 | ops << 32, res, aux, num, den): root = mix(root, w)
    same("receipt chain", epoch == i + 1 and root == origin)
    if status >= 3: same("refusals carry no result", res == aux == num == den == 0)
same("snapshot header", struct.unpack("<IIQQQ4Q", data[:64]) == (0x414B4331, 1, len(raw["receipts"]), raw["seed"], root, 0, 0, 0, 0))

out = dict(verdict="PASS" if not wrong else "FAIL", total=sum(done.values()), mismatches=wrong, first=first, comparisons=done)
pathlib.Path(sys.argv[3]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
print(out["verdict"], out["total"], "comparisons,", wrong, "mismatches", first)
sys.exit(bool(wrong))
