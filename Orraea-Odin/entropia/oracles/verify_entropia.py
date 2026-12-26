"""Second implementation of ENTROPIA-a001, written against the definitions and not against the Odin source.
Numbers are exact elements of Q(zeta_8) with Fraction coefficients: no shared exponent, no sqrt(2) shifts. Gates are
2x2 matrices, density matrices come from the double sum over the traced-out index, purity is Tr(rho * rho).
Usage: verify_entropia.py entropia_run_raw.json entropia_snapshot.bin out.json"""
import hashlib, json, pathlib, struct, sys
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
Z = (F(0), F(1), F(0), F(0)); S = (F(0), F(1, 2), F(0), F(-1, 2))       # zeta, 1/sqrt(2)
def power(x, k):
    r = I
    for _ in range(k): r = mul(r, x)
    return r
HAD, NOT = ((S, S), (S, neg(S))), ((O, I), (I, O))
def phase(r): return ((I, O), (O, power(Z, r & 7)))

def gate(v, m, q, ctrl=None):
    w = list(v)
    for x in range(len(v)):
        if ctrl is not None and not x >> ctrl & 1: continue
        b = x >> q & 1; y = x ^ (1 << q)
        w[x] = add(mul(m[b][b], v[x]), mul(m[b][1 - b], v[y]))
    return w
def start(n, i=0): return [I if x == i else O for x in range(1 << n)]
def rho_on(v, keep):
    """Block of the reduced matrix on the listed basis values of the low bits; all higher bits are traced out."""
    low = 1 if max(keep) < 2 and len(keep) == 2 and keep == (0, 1) else 2
    return [[total(mul(v[e << low | a], conj(v[e << low | b])) for e in range(len(v) >> low)) for b in keep] for a in keep]
def mat(a, b): return [[add(mul(a[i][0], b[0][j]), mul(a[i][1], b[1][j])) for j in (0, 1)] for i in (0, 1)]
def trace(m): return add(m[0][0], m[1][1])
def agreement(v, m): return total(mul(a, conj(a)) for x, a in enumerate(v) if (x & 1) == (x >> m & 1))
def knowledge(v, m):
    r = [[[O, O], [O, O]] for _ in (0, 1)]
    for x, a in enumerate(v):
        f = x >> m & 1
        for g in (0, 1): r[x & 1][f][g] = add(r[x & 1][f][g], mul(a, conj(v[x & ~(1 << m) | g << m])))
    if trace(r[0]) != trace(r[1]): return "PARTIAL"
    if r[0] == r[1]: return "NONE"
    return "FULL" if mat(r[0], r[1]) == [[O, O], [O, O]] else "PARTIAL"

raw = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
done, wrong, first = {}, 0, []
def same(what, ok):
    global wrong
    done[what] = done.get(what, 0) + 1
    if not ok:
        wrong += 1
        if len(first) < 20: first.append(f"{what} #{done[what]}")

def rho_same(what, native, m):
    d = 1 << native["sde"]
    a = [[real(*native["r00"], d), tuple(F(c, d) for c in native["r01"])], [None, real(*native["r11"], d)]]
    leak = add(I, neg(trace(m)))
    ok = native["status"] == "OK_EXACT" and a[0][0] == m[0][0] and a[1][1] == m[1][1] and a[0][1] == m[0][1] and conj(a[0][1]) == m[1][0]
    ok = ok and real(*native["purity"], d * d) == trace(mat(m, m)) and real(*native["coherence"], d * d) == mul(m[0][1], m[1][0])
    same(what, ok and real(*native["leak"], d) == leak)

# 1. Collisions
v = gate(start(7), HAD, 0); begin = v
for k in range(7):
    if k: v = gate(v, HAD, k, 0)
    m = rho_on(v, (0, 1)); rho_same("collision matrices", raw["collision"]["curve"][k], m)
    same("collision law", trace(mat(m, m)) == real(2**k + 1, 0, 2**(k + 1)) and mul(m[0][1], m[1][0]) == real(1, 0, 2**(k + 2)))
for k in range(6, 0, -1): v = gate(v, HAD, k, 0)
same("collision reversal", (v == begin) and raw["collision"]["reversed_exactly"])

# 2. Records in the environment
def branched(undo=0):
    w = begin
    for m in list(range(1, 7)) + list(range(1, undo + 1)): w = gate(w, NOT, m, 0)
    return w
scr = branched()
for m in range(1, 7): scr = gate(scr, HAD, m)
par = begin
for m in range(1, 6): par = gate(par, HAD, m)
for q in range(6): par = gate(par, NOT, 6, q)
for name, w, p, any_basis in (("BRANCHED", branched(), 1, ["FULL"] * 6), ("LOST_ONE", branched(5), None, ["NONE"] * 5 + ["FULL"]),
                              ("UNCOMPUTED", branched(6), F(1, 2), ["NONE"] * 6), ("SCRAMBLED", scr, F(1, 2), ["FULL"] * 6), ("PARITY", par, F(1, 2), ["NONE"] * 6)):
    n = raw["darwinism"][name]; rho_same("record matrices", n["rho"], rho_on(w, (0, 1)))
    for i in range(6):
        a = agreement(w, i + 1)
        same("fragment agreement", real(*n["agreement"][i], 1 << n["rho"]["sde"]) == a and (p is None or a == (F(p), 0, 0, 0)))
        same("fragment knowledge in any basis", n["any_basis"][i] == knowledge(w, i + 1) == any_basis[i])

# 3. Decoherence-free pair: amplitudes written down directly
for r in range(8):
    for name, other, second in (("COLLECTIVE", 2, 2), ("UNENCODED", 0, 2), ("INDEPENDENT", 2, 3)):
        w = [O] * 16
        w[1 if other else 0], w[2 if other else 1] = S, mul(S, power(Z, r))
        w = gate(gate(w, NOT, 2, 0), NOT, second, 1)
        m = rho_on(w, (1, 2) if other else (0, 1)); rho_same("protected pair", raw["dfs"][name][r], m)
        same("protected pair purity", trace(mat(m, m)) == real(1, 0, 1 if name == "COLLECTIVE" else 2))

# 4. Channel in both forms
K = (((I, O), (O, S)), ((O, O), (O, S)))
dag = lambda m: [[conj(m[j][i]) for j in (0, 1)] for i in (0, 1)]
def channel(m):
    a, b = (mat(mat(k, m), dag(k)) for k in K)
    return [[add(a[i][j], b[i][j]) for j in (0, 1)] for i in (0, 1)]
a, b = (mat(dag(k), k) for k in K)
same("Kraus operators are complete", [[add(a[i][j], b[i][j]) for j in (0, 1)] for i in (0, 1)] == [[I, O], [O, I]])
for r in range(8):
    psi = [S, mul(S, power(Z, r)), O, O]
    want = channel(rho_on(psi, (0, 1)))
    same("both forms agree", want == rho_on(gate(psi, HAD, 1, 0), (0, 1)))
    rho_same("Kraus matrices", raw["kraus"]["kraus"][r], want); rho_same("Stinespring matrices", raw["kraus"]["stinespring"][r], want)
for bit in (0, 1): rho_same("pointer states", raw["kraus"]["pointer"][bit], [[I if bit == i == j else O for j in (0, 1)] for i in (0, 1)] if bit else [[I, O], [O, O]])
same("no octant mismatches reported", raw["kraus"]["octant_mismatches"] == 0)

# 5. Random circuits
for c in raw["circuits"]:
    v = start(c["n"], c["start"])
    for kind, q, t in c["gates"]:
        v = gate(v, HAD, q) if kind == 0 else gate(v, phase(t), q) if kind == 1 else gate(v, NOT, q) if kind == 2 else gate(v, NOT if kind == 3 else HAD, t, q)
    s = c["sde"]; scale = mul(real(1, 0, 1 << (s >> 1)), S if s & 1 else I)
    same("circuit amplitudes", len(v) == len(c["amps"]) and all(mul(tuple(map(F, x)), scale) == y for x, y in zip(c["amps"], v)))
    same("exponent is the smallest", s == 0 or any((x[0] ^ x[2] | x[1] ^ x[3]) & 1 for x in c["amps"]))
    rho_same("circuit matrices", c["rho"], rho_on(v, (0, 1)))
    if c["n"] > 1:
        rho_same("circuit pair blocks", c["dfs"], rho_on(v, (1, 2)))
        for m, (u, w, k) in enumerate(c["fragments"], 1):
            same("circuit fragment agreement", real(u, w, 1 << s) == agreement(v, m)); same("circuit fragment knowledge", k == knowledge(v, m))

# 6. Arithmetic
def sign(u, v):
    su, sv = (u > 0) - (u < 0), (v > 0) - (v < 0)
    if su * sv >= 0: return su or sv
    return su if u * u > 2 * v * v else sv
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

# 7. Receipts and snapshot
U = 2**64 - 1
def mix(h, w):
    z = ((h ^ (w & U)) + 0x9E3779B97F4A7C15) & U
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & U; z = (z ^ z >> 27) * 0x94D049BB133111EB & U
    return z ^ z >> 31
data = pathlib.Path(sys.argv[2]).read_bytes()
same("snapshot digest", hashlib.sha256(data[:-32]).digest() == data[-32:] and len(data) == 96 + 64 * len(raw["receipts"]))
root = raw["seed"]
for i, r in enumerate(raw["receipts"]):
    res, aux, pu, pv, epoch, origin, sde, ops, organ, status, flags, magic = r
    same("receipt bytes in the snapshot", struct.pack("<QQqqQQiIBBHI", *r) == data[64 + 64 * i:128 + 64 * i])
    for w in (epoch, organ | status << 8 | flags << 16 | magic << 32, sde & 0xFFFFFFFF | ops << 32, res, aux, pu, pv): root = mix(root, w)
    same("receipt chain", epoch == i + 1 and root == origin)
    if status < 5: same("receipt purity between 1/2 and 1", sign(2 * pu - 4**sde, 2 * pv) >= 0 and sign(4**sde - pu, -pv) >= 0)
    else: same("refusals carry no result", res == aux == pu == pv == 0)
same("snapshot header", struct.unpack("<IIQQQ4Q", data[:64]) == (0x454E4331, 1, len(raw["receipts"]), raw["seed"], root, 0, 0, 0, 0))

out = dict(verdict="PASS" if not wrong else "FAIL", total=sum(done.values()), mismatches=wrong, first=first, comparisons=done)
pathlib.Path(sys.argv[3]).write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8", newline="\n")
print(out["verdict"], out["total"], "comparisons,", wrong, "mismatches", first)
sys.exit(bool(wrong))
