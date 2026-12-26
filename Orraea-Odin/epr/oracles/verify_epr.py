"""Second implementation of EPR-a001, written against the definitions and not against the Odin source.
Numbers are exact elements of Q(zeta_8) with Fraction coefficients. A correlation is <psi| A x B |psi> with explicit 2x2
matrices applied to the state vector. The largest CHSH value is searched in the other order (over A's pair first), and
compared with the Horodecki bound over all directions, the only place where floating point is used (as a rough check).
Werner matrices come from the 4x4 density matrix, the swapped states from projections onto the four Bell states.
Usage: verify_epr.py epr_run_raw.json epr_snapshot.bin out.json"""
import hashlib, itertools, json, math, pathlib, random, struct, sys
from fractions import Fraction as F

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
def uv(x):
    assert x[2] == 0 and x[1] == -x[3], "not real"
    return x[0], x[1]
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
ROOT = {0: (F(0), F(0)), 1: (F(1), F(0)), -1: (F(-1), F(0)), 2: (F(0), F(1)), -2: (F(0), F(-1))}  # entries of directions times sqrt(2)
XY = [(2, 0, 0), (1, 1, 0), (0, 2, 0), (-1, 1, 0), (-2, 0, 0), (-1, -1, 0), (0, -2, 0), (1, -1, 0)]
DIRS = XY + [(0, 0, 2), (0, 0, -2), (1, 0, 1), (1, 0, -1), (-1, 0, 1), (-1, 0, -1), (0, 1, 1), (0, 1, -1), (0, -1, 1), (0, -1, -1)]

def gate(v, m, q, ctrl=None):
    w = list(v)
    for x in range(len(v)):
        if ctrl is not None and not x >> ctrl & 1: continue
        b = x >> q & 1; y = x ^ (1 << q)
        w[x] = add(mul(m[b][b], v[x]), mul(m[b][1 - b], v[y]))
    return w
def start(n, i=0): return [I if x == i else O for x in range(1 << n)]
def inner(v, w): return total(mul(conj(a), b) for a, b in zip(v, w) if a != O and b != O)
def matrix(v, qa, qb):
    left = [gate(v, p, qa) for p in PAULI]; right = [gate(v, p, qb) for p in PAULI]  # Paulis are their own adjoints
    return [[uv(inner(l, r)) for r in right] for l in left]
def rmul(x, y): return x[0] * y[0] + 2 * x[1] * y[1], x[0] * y[1] + x[1] * y[0]
def radd(*xs): return sum(x[0] for x in xs), sum(x[1] for x in xs)
def rneg(x): return -x[0], -x[1]
def big(xs):
    best = None
    for x in xs:
        if best is None or sign(x[0] - best[0], x[1] - best[1]) > 0: best = x
    return best

def table(t):
    """2 * E(a, b) scaled to whole numbers"""
    d = math.lcm(*(c.denominator for row in t for x in row for c in x))
    k = [[(int(x[0] * d), int(x[1] * d)) for x in row] for row in t]
    n = lambda e: (0, e // 2) if e in (2, -2) else (e, 0)
    return [[radd(*(rmul(rmul(n(a[i]), k[i][j]), n(b[j])) for i in range(3) for j in range(3) if a[i] and b[j])) for b in DIRS] for a in DIRS], 2 * d
def replies(tab):
    """For A's directions a0, a1 the best sum over B's two directions"""
    return {(a0, a1): radd(big([(x[0] + y[0], x[1] + y[1]) for x, y in zip(tab[a0], tab[a1])]), big([(x[0] - y[0], x[1] - y[1]) for x, y in zip(tab[a0], tab[a1])]))
            for a0 in range(18) for a1 in range(18)}
def fl(x): return float(x[0]) + float(x[1]) * math.sqrt(2)
def horodecki(t):
    m = [[fl(x) for x in row] for row in t]
    g = [[sum(m[k][i] * m[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
    q = (g[0][0] + g[1][1] + g[2][2]) / 3
    p = math.sqrt(max(0.0, sum((g[i][j] - (q if i == j else 0)) ** 2 for i in range(3) for j in range(3)) / 6))
    if p < 1e-12: return 2 * math.sqrt(2 * q)
    h = [[(g[i][j] - (q if i == j else 0)) / p for j in range(3)] for i in range(3)]
    det = sum(h[0][i] * (h[1][(i + 1) % 3] * h[2][(i + 2) % 3] - h[1][(i + 2) % 3] * h[2][(i + 1) % 3]) for i in range(3))
    low = q + 2 * p * math.cos(math.acos(max(-1.0, min(1.0, det / 2))) / 3 + 2 * math.pi / 3)
    return 2 * math.sqrt(max(0.0, 3 * q - low))

raw = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
done, wrong, first = {}, 0, []
def same(what, ok):
    global wrong
    done[what] = done.get(what, 0) + 1
    if not ok:
        wrong += 1
        if len(first) < 20: first.append(f"{what} #{done[what]}")
def scaled(x, d): return F(x[0], d), F(x[1], d)
def label(s, scale=1):
    s = s if sign(*s) >= 0 else rneg(s)
    return "OK_NO_VIOLATION" if sign(s[0] - 2 * scale, s[1]) <= 0 else "OK_ABOVE_QUANTUM" if sign(s[0], s[1] - 2 * scale) > 0 else "OK_NONLOCAL"

def corr_same(what, native, t):
    d = 1 << native["sde"]
    same(what, native["status"] == "OK" and [scaled(x, d) for x in native["t"]] == [x for row in t for x in row])
def chsh_same(what, native, t, reach=False):
    tab, d = table(t); best = big(replies(tab).values())
    s = scaled(native["value"], 1 << native["shift"]); a0, a1, b0, b1 = native["settings"]
    at = radd(tab[a0][b0], tab[a0][b1], tab[a1][b0], rneg(tab[a1][b1]))
    same(what, s == scaled(best, d) == scaled(at, d) and native["status"] == label(s))
    h = horodecki(t)
    same(what + ", bound over all directions", fl(s) <= h + 1e-9 and (not reach or abs(fl(s) - h) < 1e-9))
def mono_same(native, tb, tc):
    (b, d), (c, e) = table(tb), table(tc); rb, rc = replies(b), replies(c)
    sums = {k: radd(scaled(rmul(rb[k], rb[k]), d * d), scaled(rmul(rc[k], rc[k]), e * e)) for k in rb}
    best = big(sums.values()); lar, sab, sac = native["parts"]; one = 1 << native["shift"]; a = tuple(native["a"])
    q = 1 << native["shift"] // 2
    same("monogamy", native["status"] == "OK_BOUND_HELD" and scaled(lar, one) == best == sums[a] and sign(8 - best[0], -best[1]) >= 0
         and scaled(sab, q) == scaled(rb[a], d) and scaled(sac, q) == scaled(rc[a], e))
def amps_same(what, c, v):
    s = c["sde"]; scale = mul(real(1, 0, 1 << (s >> 1)), S if s & 1 else I)
    same(what, len(v) == len(c["amps"]) and all(mul(tuple(map(F, x)), scale) == y for x, y in zip(c["amps"], v)))

same("measurement directions", [[tuple(map(F, x)) for x in d] for d in raw["directions"]] == [[ROOT[e] for e in d] for d in DIRS])

# 1. Werner states from the 4x4 matrix
psi = [O, S, neg(S), O]
def kron(a, b): return [[mul(a[x & 1][y & 1], b[x >> 1][y >> 1]) for y in range(4)] for x in range(4)]  # a on qubit 0
for a, w in enumerate(raw["werner"]):
    p = F(a, 64)
    rho = [[add(mul((p, 0, 0, 0), mul(psi[x], conj(psi[y]))), real((1 - p) / 4 if x == y else 0, 0)) for y in range(4)] for x in range(4)]
    t = []
    for i in range(3):
        t.append([])
        for j in range(3):
            op = kron(PAULI[i], PAULI[j]); t[i].append(uv(total(mul(rho[x][y], op[y][x]) for x in range(4) for y in range(4))))
    corr_same("Werner matrices", w["corr"], t); chsh_same("Werner CHSH", w["chsh"], t, True)
    same("Werner threshold at 1/sqrt(2)", (w["chsh"]["status"] == "OK_NONLOCAL") == (2 * a * a > 64 * 64))
same("Werner steps", len(raw["werner"]) == 65)

# 2. GHZ and all local strategies
ghz = [O] * 8; ghz[0] = ghz[7] = S
m = raw["mermin"]; want = []
for ops in ((0, 0, 0), (0, 1, 1), (1, 0, 1), (1, 1, 0)):
    v = ghz
    for q, i in enumerate(ops): v = gate(v, PAULI[i], q)
    want.append(uv(inner(ghz, v)))
for w, n in zip(want, m["corr"]): same("GHZ correlations", scaled(n, 1 << n[2]) == w)
same("Mermin value", m["value"] == 4 and radd(want[0], *map(rneg, want[1:])) == (4, 0))
vals, hits = [], []
for x0, y0, x1, y1, x2, y2 in itertools.product((1, -1), repeat=6):
    got = (x0 * x1 * x2, x0 * y1 * y2, y0 * x1 * y2, y0 * y1 * x2)
    vals.append(got[0] - sum(got[1:])); hits.append(sum((g, 0) == w for g, w in zip(got, want)))
same("local strategies", (m["local_max"], m["plus2"], m["minus2"], m["all_four"], m["best_hits"]) == (max(map(abs, vals)), vals.count(2), vals.count(-2), hits.count(4), max(hits)))

# 3. Named states, random circuits
sg = lambda b: [O if (x >> (3 - b) & 1) or (x & 1) == (x >> b & 1) else (S if x & 1 else neg(S)) for x in range(8)]
for c, v in zip(raw["monogamy"], (sg(1), ghz, start(3), sg(2)), strict=True):
    s = c["sde"]; n = [mul(tuple(map(F, x)), mul(real(1, 0, 1 << (s >> 1)), S if s & 1 else I)) for x in c["amps"]]
    same("named states up to a sign", n == v or list(map(neg, n)) == v)
    mono_same(c["mono"], matrix(v, 0, 1), matrix(v, 0, 2))
for c in raw["circuits"]:
    v = start(c["n"], c["start"])
    for kind, q, t in c["gates"]:
        v = gate(v, HAD, q) if kind == 0 else gate(v, phase(t), q) if kind == 1 else gate(v, NOT, q) if kind == 2 else gate(v, NOT, t, q)
    amps_same("circuit amplitudes", c, v)
    ts = {}
    for p in c["pairs"]:
        t = ts[tuple(p["q"])] = matrix(v, *p["q"])
        corr_same("circuit correlations", p["corr"], t); chsh_same("circuit CHSH", p["chsh"], t)
    same("all pairs present", len(ts) == math.comb(c["n"], 2))
    if c["n"] > 2: mono_same(c["mono"], ts[0, 1], ts[0, 2])

# 4. Boxes and losses. Membership in the local polytope: all eight CHSH expressions, written out with probabilities.
for r in raw["boxes"]:
    c, big8, n, st = r[:16], r[16], r[17], r[18]
    rows = [c[4 * k:4 * k + 4] for k in range(4)]; sums = {sum(x) for x in rows}
    if len(sums) != 1 or min(c) < 0 or not sum(c): want = "REFUSED_INPUT"
    elif any(rows[2 * x][2 * a] + rows[2 * x][2 * a + 1] != rows[2 * x + 1][2 * a] + rows[2 * x + 1][2 * a + 1] for x in (0, 1) for a in (0, 1)) or \
         any(rows[y][b] + rows[y][2 + b] != rows[2 + y][b] + rows[2 + y][2 + b] for y in (0, 1) for b in (0, 1)): want = "REFUSED_SIGNALING"
    else:
        e = [F(x[0] + x[3] - x[1] - x[2], sum(x)) for x in rows]
        s = max(sum(a * b for a, b in zip(g, e)) for g in itertools.product((1, -1), repeat=4) if math.prod(g) == -1)
        want = label((s, F(0))); same("largest CHSH of a box", F(big8, n) == s)
    same("class of a box", st == want)
R = random.Random(59); lossy = list(itertools.product((-1, 0, 1), repeat=4)); worst = F(0)
for k in range(6000):  # unequal weights, more strategies than the exhaustive run in the program
    ms = [(R.choice(lossy), R.randint(1, 50)) for _ in range(R.randint(2, 7))]
    if k % 3 == 0: ms = [(s, R.randint(1, 50)) for s in ((1, 0, 1, 1), (1, 1, 1, 0), (-1, 1, 0, -1), (0, -1, -1, 1))] + ms[:k % 2]
    pairs = [[sum(w for s, w in ms if s[x] and s[2 + y]) for y in (0, 1)] for x in (0, 1)]
    if not all(map(all, pairs)): continue
    e = [[F(sum(w * s[x] * s[2 + y] for s, w in ms), pairs[x][y]) for y in (0, 1)] for x in (0, 1)]
    eta = min(F(pairs[x][y], sum(w for s, w in ms if s[k])) for x in (0, 1) for y in (0, 1) for k in (x, 2 + y))
    s = abs(e[0][0] + e[0][1] + e[1][0] - e[1][1]); worst = max(worst, (s + 2) * eta)
    same("bound for local models with losses", (s + 2) * eta <= 4)
same("that bound is reached", worst > F(39, 10))
lm = raw["loss_models"]
same("all loss models tried", lm["tried"] == sum(math.comb(80 + k, k) for k in range(1, 5)) and lm["accepted"] == 0 and lm["highest_times_12"] == 48)
for u, v, sh, p, n, st in raw["loss_verdicts"]:
    s = scaled((u, v), 1 << sh); s = s if sign(*s) >= 0 else rneg(s)
    if sign(s[0] - 4, s[1]) > 0: want = "REFUSED_INPUT"
    else:
        want = label(s); limit = F(4 * n, p) - 2
        if want != "OK_NO_VIOLATION" and sign(s[0] - limit, s[1]) <= 0: want = "REFUSED_SELECTION_BIAS"
    same("verdicts with losses", st == want)

# 5. Swapping: project B and C of |psi>|psi> onto each Bell state
four = [mul(psi[x & 3], psi[x >> 2]) for x in range(16)]
zero = [[(F(0), F(0))] * 3] * 3
sw = raw["swapping"]; corr_same("A and D before", sw["before"], matrix(four, 0, 3)); same("no correlation before", matrix(four, 0, 3) == zero)
states = []
for k, r in enumerate(sw["results"]):
    b1, c2 = k & 1, k >> 1
    bell = {(0, c2): S, (1, 1 - c2): neg(S) if b1 else S}
    ad = [total(mul(conj(f), four[a | b << 1 | c << 2 | d << 3]) for (b, c), f in bell.items()) for d in (0, 1) for a in (0, 1)]
    same("chance of a result is 1/4", inner(ad, ad) == real(1, 0, 4))
    ad = [add(x, x) for x in ad]; states.append(matrix(ad, 0, 1))
    corr_same("A and D after a result", r["corr"], states[-1]); chsh_same("A and D CHSH", r["chsh"], states[-1], True)
    same("S = 2*sqrt(2) after every result", scaled(r["chsh"]["value"], 1 << r["chsh"]["shift"]) == (0, 2))
mean = [[tuple(sum(s[i][j][c] for s in states) / 4 for c in (0, 1)) for j in range(3)] for i in range(3)]
corr_same("A and D without the result", sw["after"], mean); same("no signal", mean == zero)

# 7. Arithmetic
for u1, v1, u2, v2, s, ok in raw["comparisons"]:
    du, dv = u1 - u2, v1 - v2
    fits = du * dv >= 0 or (du * du < 2**127 and 2 * dv * dv < 2**127)
    same("comparisons", ok == fits and (not ok or s == sign(du, dv)))
for u, v, n in raw["wide_signs"]: same("wide signs", n == (sign(u, v) < 0))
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
    res, aux, vu, vv, epoch, origin, sh, ops, organ, status, flags, magic = r
    same("receipt bytes in the snapshot", struct.pack("<QQqqQQiIBBHI", *r) == data[64 + 64 * i:128 + 64 * i])
    for w in (epoch, organ | status << 8 | flags << 16 | magic << 32, sh & 0xFFFFFFFF | ops << 32, res, aux, vu, vv): root = mix(root, w)
    same("receipt chain", epoch == i + 1 and root == origin)
    if status >= 5: same("refusals carry no result", res == aux == vu == vv == 0)
same("snapshot header", struct.unpack("<IIQQQ4Q", data[:64]) == (0x45504331, 1, len(raw["receipts"]), raw["seed"], root, 0, 0, 0, 0))

out = dict(verdict="PASS" if not wrong else "FAIL", total=sum(done.values()), mismatches=wrong, first=first, comparisons=done)
pathlib.Path(sys.argv[3]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
print(out["verdict"], out["total"], "comparisons,", wrong, "mismatches", first)
sys.exit(bool(wrong))
