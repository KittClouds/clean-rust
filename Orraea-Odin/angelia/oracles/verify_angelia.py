"""Checks a run of angelia by another method: density matrices (no notes picked, damage as a mixture), in arithmetic modulo a
prime in which w = e^(i pi/4) exists. A value (u + v sqrt 2) / 2^k is compared modulo the prime.
Usage: python -I -B verify_angelia.py RUN_DIR"""
import hashlib, itertools, json, struct, sys
from pathlib import Path

P = 2**64 - 2**32 + 1
W = pow(7, (P - 1) // 8, P)
assert pow(W, 4, P) == P - 1
inv = lambda x: pow(x, P - 2, P)
I2, SQ = inv(2), (W + inv(W)) % P
assert SQ * SQ % P == 2
ISQ = inv(SQ)
IM = W * W % P
M64 = 2**64 - 1

def mix64(x):
    z = (x + 0x9E3779B97F4A7C15) & M64
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
    return z ^ z >> 31

# A gate is (matrix, matrix with w replaced by 1/w): the second is the complex conjugate.
H = [[ISQ, ISQ], [ISQ, P - ISQ]]
def phase(r): return ([[1, 0], [0, pow(W, r % 8, P)]], [[1, 0], [0, pow(W, -r % 8, P)]])
X, Z = [[0, 1], [1, 0]], [[1, 0], [0, P - 1]]
Y, Yc = [[0, P - IM], [IM, 0]], [[0, IM], [P - IM, 0]]

class Rho:
    """rho[row][column] of n qubits, qubit q is bit q."""
    def __init__(s, n):
        s.n, s.N = n, 1 << n
        s.m = [[0] * s.N for _ in range(s.N)]
        s.m[0][0] = 1
    def copy(s):
        c = Rho.__new__(Rho); c.n, c.N, c.m = s.n, s.N, [r[:] for r in s.m]; return c
    def one(s, q, g, conj=None):
        b, conj = 1 << q, conj or g
        for i in range(s.N):
            if i & b: continue
            r0, r1 = s.m[i], s.m[i | b]
            s.m[i] = [(g[0][0] * x + g[0][1] * y) % P for x, y in zip(r0, r1)]
            s.m[i | b] = [(g[1][0] * x + g[1][1] * y) % P for x, y in zip(r0, r1)]
        for r in s.m:
            for i in range(s.N):
                if i & b: continue
                x, y = r[i], r[i | b]
                r[i], r[i | b] = (conj[0][0] * x + conj[0][1] * y) % P, (conj[1][0] * x + conj[1][1] * y) % P
        return s
    def h(s, q): return s.one(q, H)
    def turn(s, q, r): return s.one(q, *phase(r))
    def spell(s, q, w):
        for r in w: s.h(q).turn(q, r)
        return s
    def unspell(s, q, w):
        for r in reversed(w): s.turn(q, -r).h(q)
        return s
    def cx(s, c, t):
        f = lambda i: i ^ (1 << t) if i >> c & 1 else i
        s.m = [[s.m[f(i)][f(j)] for j in range(s.N)] for i in range(s.N)]
        return s
    def cz(s, a, b):
        g = lambda i: i >> a & i >> b & 1
        s.m = [[-x % P if g(i) != g(j) else x for j, x in enumerate(r)] for i, r in enumerate(s.m)]
        return s
    def share(s, a, b): return s.h(a).cx(a, b)
    def ask(s, a, b): return s.cx(a, b).h(a)
    def look(s, q):
        """Somebody reads qubit q and forgets the answer."""
        s.m = [[x if (i ^ j) >> q & 1 == 0 else 0 for j, x in enumerate(r)] for i, r in enumerate(s.m)]
        return s
    def hurt(s, q, weights):
        """A mixture of nothing, X, Z, XZ. The weights are not divided by their sum."""
        parts = []
        for kind, w in enumerate(weights):
            c = s.copy()
            if kind & 1: c.one(q, X)
            if kind & 2: c.one(q, Z)
            parts.append((w, c.m))
        s.m = [[sum(w * m[i][j] for w, m in parts) % P for j in range(s.N)] for i in range(s.N)]
        return s
    def chance(s, mask=0, value=0): return sum(s.m[i][i] for i in range(s.N) if i & mask == value) % P
    def mean(s, q, g):
        """The arrow of one qubit along X, Y or Z, for real g; Y is given as is."""
        t = 0
        for i in range(s.N):
            for a in (0, 1):
                j = i & ~(1 << q) | a << q
                t += g[i >> q & 1][a] * s.m[j][i]
        return t % P

def word(seed):
    z = mix64(seed & M64)
    return [z >> 8 * i & 7 for i in range(4)]
def direction(d): return [0] * 4 if d == 0 else [4, 0, 0, 0] if d == 25 else [1 + (d - 1) // 8, (d - 1) % 8, 0, 0]
def entangle(s, a, b, seed): return s.spell(a, word(4 * seed)).spell(b, word(4 * seed + 1)).cx(a, b).spell(a, word(4 * seed + 2)).spell(b, word(4 * seed + 3))
def at(a, b, kind): return (kind & 1) << b | (kind >> 1) << a
AXES = [[0] * 4, [4, 0, 0, 0]] + [[2, r, 0, 0] for r in (0, 2, 4, 6)]

def score(p, seen=3, guess=0):
    """Teleportation with the friend's turn done as a gate controlled by the note, which is never read."""
    total = 0
    for w in AXES:
        s = Rho(3).spell(0, w).share(1, 2).hurt(1, p).ask(0, 1)
        if seen & 1: s.cx(1, 2)
        elif guess & 1: s.one(2, X)
        if seen & 2: s.cz(0, 2)
        elif guess & 2: s.one(2, Z)
        total += s.unspell(2, w).chance(4, 0)
    return total % P

def main():
    run = Path(sys.argv[1])
    j = json.loads((run / "angelia_run_raw.json").read_text(encoding="utf-8"))
    bad, seen = [], set()
    def same(name, value):
        u, v, k = j[name]
        seen.add(name)
        if (u + v * SQ - value * pow(2, k, P)) % P: bad.append(name)

    for t in range(40):  # what the message itself shows, and that all of it arrives
        s = entangle(Rho(2), 0, 1, 0x414E0000 + t)
        for i, value in enumerate((s.mean(1, X), s.mean(1, Y), s.mean(1, Z))): same(f"g2.message{t}.{i}", value)
        if t < 6:
            s = entangle(Rho(4), 0, 1, 0x414E0000 + t).share(2, 3).ask(1, 2)
            early = s.copy()
            if [early.mean(3, g) for g in (X, Y, Z)] != [0, 0, 0]: bad.append(f"early {t}")
            s.cx(2, 3).cz(1, 3)
            want = entangle(Rho(2), 0, 1, 0x414E0000 + t)
            for a in range(4):
                for b in range(4):
                    full = lambda x: (x & 1) | (x >> 1) << 3
                    if sum(s.m[full(a) | r << 1][full(b) | r << 1] for r in range(4)) % P != want.m[a][b]: bad.append(f"arrives {t}")
    for d in range(26):
        s = Rho(2).share(0, 1).unspell(0, direction(d)).look(0).spell(0, direction(d)).ask(0, 1)
        same(f"g3.after_thief.{d}", s.chance(3, 0))
    # Worn pairs: both classics give the weights of the pair, here for pairs the gates did not single out.
    for p in ((16, 0, 0, 0), (9, 4, 2, 1), (1, 2, 5, 8), (4, 4, 4, 4), (0, 7, 0, 9)):
        s = Rho(4).share(0, 1).share(2, 3).hurt(2, p).ask(1, 2).cx(2, 3).cz(1, 3).ask(0, 3)
        if [s.chance(9, at(0, 3, k)) for k in range(4)] != list(p): bad.append(f"teleport errors {p}")
        for message in range(4):
            c = Rho(2).share(0, 1).hurt(0, p)
            if message & 1: c.one(0, X)
            if message & 2: c.one(0, Z)
            c.ask(0, 1)
            if [c.chance(3, at(0, 1, message ^ k)) for k in range(4)] != list(p): bad.append(f"coding errors {p}")
    # Without a pair: the best over 26 directions, compared as real numbers for the choice and exactly for the value.
    real = lambda u, v, k: (u + v * 2**0.5) / 2**k
    for f in (4, 8, 10, 13, 16):
        r = 16 - f
        same(f"g5.worn{f}", score((f, r // 3, r // 3, r - 2 * (r // 3))))
    arrows = []
    for d in range(26):
        s = Rho(1).spell(0, direction(d))
        arrows.append([s.mean(0, g) for g in (X, Y, Z)])
    dots = {}
    for d in range(26):
        # Mean score of looking along n and answering a or b: (3 + n.a) / 6 + (3 - n.b) / 6 over 2, times 6. Best a = n, b = -n.
        options = [sum(x * y for x, y in zip(arrows[d], a)) % P for a in arrows]
        if 1 not in options or P - 1 not in options: bad.append(f"look {d}: no best answer")
        same(f"g5.look.{d}", (3 + 1 + 3 + 1) * I2)
        if real(*j[f"g5.look.{d}"]) > real(*j["g5.teleport_without"]) + 1e-12: bad.append(f"look {d}")
    same("g5.teleport_without", 4)
    same("g5.coding_without", 2)
    for seen_bits, guess in itertools.product(range(4), range(4)): same(f"g6.seen{seen_bits}", score((1, 0, 0, 0), seen_bits, guess))  # no guess does better
    # T on the pair, the friend does nothing and hopes.
    s = Rho(4).share(2, 3).turn(3, 1).share(0, 1).ask(1, 2).turn(3, -1).ask(0, 3)
    same("g7.lucky", s.chance(9, 0))
    s = Rho(6).share(0, 1).share(2, 3).share(4, 5).ask(1, 2).cx(2, 4).cz(1, 4).ask(4, 5).cx(5, 3).cz(4, 3).ask(0, 3)
    same("g7.note_by_coding", s.chance(9, 0))
    for e in range(17):  # merging: by the matrices for some, by the known formula for all
        f = 48 - 3 * e
        want = (f * f + e * e, 2 * e * e, 2 * f * e, 2 * e * e)
        for k in range(4): same(f"g8.bad{e}.{k}", want[k])
        if e in (0, 3, 8, 13):
            s = Rho(4).share(0, 1).share(2, 3).hurt(0, (f, e, e, e)).hurt(2, (f, e, e, e)).cx(0, 2).cx(1, 3)
            s.cx(2, 3).ask(0, 1)
            for k in range(4): same(f"g8.bad{e}.{k}", s.chance(11, at(0, 1, k)))
    names = {n for n in j if "." in n}
    if names != seen: bad.append(f"not looked at: {sorted(names - seen)[:5]}")

    data = (run / "angelia_snapshot.bin").read_bytes()
    magic, version, n, head = struct.unpack_from("<IHHQ", data)
    root, C = 0x414E47454C494131, 0
    for i in range(n):
        words = struct.unpack_from("<8Q", data, 16 + 64 * i)
        for w in words[:7]: root = mix64(root ^ w)
        if root != words[7] or words[6] != i + 1 or words[0] & 0xFFFFFFFF != 0x31414E31: bad.append(f"receipt {i}")
        C += 1
    if root != head or f"{root:016x}" != j["chain_head"] or n != j["records"] or len(data) != 48 + 64 * n: bad.append("chain")
    if hashlib.sha256(data[:-32]).digest() != data[-32:]: bad.append("digest")
    for b in bad[:20]: print("MISMATCH", b)
    print(f"CHECKER VALUES={len(seen)} RECEIPTS={C} MISMATCHES={len(bad)}")
    return 1 if bad else 0

if __name__ == "__main__": sys.exit(main())
