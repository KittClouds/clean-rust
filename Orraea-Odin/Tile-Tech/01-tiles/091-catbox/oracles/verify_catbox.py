"""Checks a catbox run without using any of its code or methods.

The library applies gates to a vector of Z[zeta8] numbers and reads parities off the squared magnitudes. This file writes
every state down from its formula, takes means of Pauli strings directly between amplitudes, sums environments out by
counting, and sorts errors of the five-qubit code into cosets of its stabiliser group. Numbers are pairs of a + b sqrt 2
with fractions.
Usage: python -I -B verify_catbox.py RUN_DIR"""
import json, pathlib, sys, hashlib, struct, itertools
from fractions import Fraction as F
from math import comb

run = json.loads((pathlib.Path(sys.argv[1]) / "catbox_run_raw.json").read_text(encoding="utf8"))
checked = wrong = 0


def expect(name, got, want):
    global checked, wrong
    checked += 1
    if got != want:
        wrong += 1
        if wrong <= 20:
            print("MISMATCH", name, "got", got, "want", want)


# ---- numbers: (p + q sqrt 2) + i (r + s sqrt 2) ----
def num(p=0, q=0, r=0, s=0): return (F(p), F(q), F(r), F(s))
def add(x, y): return tuple(a + b for a, b in zip(x, y))
def neg(x): return tuple(-a for a in x)
def conj(x): return (x[0], x[1], -x[2], -x[3])
def rmul(a, b): return (a[0] * b[0] + 2 * a[1] * b[1], a[0] * b[1] + a[1] * b[0])
def mul(x, y):
    a, b, c, d = rmul(x[:2], y[:2]), rmul(x[2:], y[2:]), rmul(x[:2], y[2:]), rmul(x[2:], y[:2])
    return (a[0] - b[0], a[1] - b[1], c[0] + d[0], c[1] + d[1])
def total(xs):
    t = num()
    for x in xs: t = add(t, x)
    return t
def power(x, n):
    t = num(1)
    for _ in range(n): t = mul(t, x)
    return t
def sign(p, q):  # of p + q sqrt 2
    if p >= 0 and q >= 0: return int(p > 0 or q > 0)
    if p <= 0 and q <= 0: return -1
    return (1 if p > 0 else -1) if p * p > 2 * q * q else (1 if q > 0 else -1)

ZERO, ONE, I, HALF, ROOT = num(), num(1), num(0, 0, 1), num(F(1, 2)), num(0, F(1, 2))  # ROOT = 1 / sqrt 2
Z8 = mul(ROOT, num(1, 0, 1))
def z(r): return power(Z8, r % 8)
MINUS = num(-1)


def mean(state, pauli):
    """<state| pauli |state>, pauli = {qubit: letter}; state = {index: amplitude}."""
    out = ZERO
    for x, a in state.items():
        y, c = x, a
        for q, p in pauli.items():
            one = x >> q & 1
            if p != "Z": y ^= 1 << q
            if p == "Z" and one: c = neg(c)
            if p == "Y": c = mul(c, neg(I) if one else I)
        if y in state: out = add(out, mul(conj(state[y]), c))
    return out
def real(x):
    assert x[2] == x[3] == 0, x
    return x[:2]
def cat(n, phase=ONE): return {0: ROOT, (1 << n) - 1: mul(ROOT, phase)}
def xs(n): return {q: "X" for q in range(n)}
def chance(state, test): return real(total(mul(a, conj(a)) for x, a in state.items() if test(x)))


COHERENT, DECOHERED, REVERSED, REPAIRED, VIOLATION, HELD, OVERFLOW, BROKEN = range(8)
REFUSED = lambda status: ((0, 0), 0, status)
def flat(p): return (F(p), F(0))


def cat_parity(a, b, px, pz):
    s = cat(4, z(a))
    alive, dead = chance(s, lambda x: x == 0), chance(s, lambda x: x == 15)
    assert alive == dead == flat(F(1, 2))
    return real(mean(s, xs(4))), 1 | 1 << 16 | 1 << 32, COHERENT

def coin_parity(a, b, px, pz):
    s = {15 if a else 0: ONE}
    return real(mean(s, xs(4))), 1 << 16 if a else 1, DECOHERED

def damp(k, b, px, pz):
    if not 1 <= k <= 6: return REFUSED(OVERFLOW)
    # comb(k, w) environments hold w ones and put i^w on the dead branch
    c = mul(num(F(1, 2 ** (k + 1))), total(mul(num(comb(k, w)), z(2 * w)) for w in range(k + 1)))
    m = real(mul(c, conj(c)))
    level = next(n for n in range(99) if m == flat(F(1, 2 ** n)))
    return (F(1, 2) + 2 * m[0], F(0)), level, DECOHERED

def photon(a, q, px, pz):
    if q > 4: return REFUSED(OVERFLOW)
    return real(mean({0: ROOT, 31 | (32 if a else 0): ROOT}, xs(5))), 0, DECOHERED if a else COHERENT

def heisenberg(k, b, px, pz):
    return (real(mean(cat(k, z(k)), xs(k))), 0, COHERENT) if 1 <= k <= 6 else REFUSED(OVERFLOW)

def neighbours(x, n): return sum(((x >> q ^ x >> (q + 1)) & 1) << q for q in range(n - 1))

def ecc(fault, repair, px, pz):
    if fault > 3 and fault != 7: return REFUSED(OVERFLOW)
    flip = 0 if fault == 7 else 1 << fault
    s = {x ^ flip: a for x, a in cat(4).items()}
    seen = {neighbours(x, 4) for x in s}
    assert len(seen) == 1
    if repair:  # the lightest flip with this syndrome
        fix = min((e for e in range(16) if neighbours(e, 4) in seen), key=lambda e: bin(e).count("1"))
        s = {x ^ fix: a for x, a in s.items()}
    s = {x: mul(a, z(bin(x).count("1"))) for x, a in s.items()}
    return real(mean(s, xs(4))), seen.pop(), REPAIRED if repair and flip else COHERENT

def friend_sealed(leak, b, px, pz):
    s = {0: ROOT, 15 if leak else 7: ROOT}
    assert chance(s, lambda x: x >> 1 & 1 == x >> 2 & 1) == flat(1)
    return real(mean(s, xs(3))), 2 | 1 << 32, DECOHERED if leak else COHERENT

def friend_reversed(leak, b, px, pz):
    # both friends' copies undone: atom |0>+|1> and the phone, which holds a copy if it leaked. The last H maps the
    # atom's X onto Z, so the chance of zero is (1 + <X>) / 2 before it.
    s = {0: ROOT, 9 if leak else 1: ROOT}
    m = real(mean(s, {0: "X"}))
    p = ((1 + m[0]) / 2, m[1] / 2)
    return p, int(p == flat(1)), REVERSED if p == flat(1) else DECOHERED

def singlet(leak): return {0b01100: ROOT, 0b00011 | (0b10000 if leak else 0): neg(ROOT)}  # signs are a global phase apart

def verdict(s): return VIOLATION if sign(s[0] - 2, s[1]) > 0 or sign(-s[0] - 2, -s[1]) > 0 else HELD

def axis(w):  # cos and sin of w octants
    c = z(w)
    return {"X": (c[0], c[1], F(0), F(0)), "Y": (c[2], c[3], F(0), F(0))}

def undo_all(leak, b, px, pz):
    s, out = singlet(leak), ZERO
    for i, (wa, wb) in enumerate([(4, 1), (4, 7), (6, 1), (6, 7)]):
        # undoing a friend carries X and Y of the particle to the same letter times X of the friend
        e = total(mul(mul(ca, cb), mean(s, {0: pa, 1: "X", 2: pb, 3: "X"})) for pa, ca in axis(wa).items() for pb, cb in axis(wb).items())
        out = add(out, neg(e) if i == 3 else e)
    return real(out), 2 | 2 << 16 | 1 << 32, verdict(real(out))

def turned(leak):  # Bob's particle turned by 45 degrees about X before his friend looks
    same, other = mul(HALF, add(ONE, Z8)), mul(HALF, add(ONE, neg(Z8)))
    s = {}
    for a, bob, amp in ((1, 0, neg(ROOT)), (0, 1, ROOT)):
        for flip, c in ((0, same), (1, other)):
            p = bob ^ flip
            s[a | a << 1 | p << 2 | p << 3 | (a << 4 if leak else 0)] = mul(amp, c)
    return s

def ask(leak, b, px, pz):
    s = turned(leak)
    alice = [({1: "Z"}, ONE), ({0: "Y", 1: "X"}, ONE)]  # a quarter turn about X takes Z to Y, its reverse to -Y
    bob = [({3: "Z"}, ONE), ({2: "Y", 3: "X"}, MINUS)]
    out = ZERO
    for i, (pa, ca) in enumerate(alice):
        for j, (pb, cb) in enumerate(bob):
            e = mul(mul(ca, cb), mean(s, {**pa, **pb}))
            out = add(out, e if i and j else neg(e))
    return real(out), 0, verdict(real(out))

def leggett(n, peek, px, pz):
    if n not in (3, 4): return REFUSED(OVERFLOW)
    stay, hop = mul(HALF, add(ONE, Z8)), mul(HALF, add(ONE, neg(Z8)))
    def corr(t):
        if peek:  # looked at every step: a two-state chain, whose correlators multiply
            c = add(mul(stay, conj(stay)), neg(mul(hop, conj(hop))))
            return real(power(c, t))
        paths = {0: ZERO, 1: ZERO}  # sum over paths, amplitudes
        for path in itertools.product((0, 1), repeat=t):
            amp, at = ONE, 0
            for p in path:
                amp, at = mul(amp, stay if p == at else hop), p
            paths[at] = add(paths[at], amp)
        return real(add(mul(paths[0], conj(paths[0])), neg(mul(paths[1], conj(paths[1])))))
    one, far = corr(1), corr(n - 1)
    k = tuple((n - 1) * a - b for a, b in zip(one, far))
    beyond = sign(k[0] - (n - 2), k[1]) > 0 or (n == 4 and sign(-k[0] - 2, -k[1]) > 0)
    return k, n - 2, VIOLATION if beyond else HELD

def cat3(fault, b, px, pz):
    if fault > 6: return REFUSED(OVERFLOW)
    if 1 <= fault <= 3: return flat(1), {1: 1, 2: 3, 3: 2}[fault], REPAIRED
    s = cat(3, MINUS if fault else ONE)
    return real(mean(s, xs(3))), 0, COHERENT

def letters(w): return tuple("IXZY"[(x > 0) + 2 * (z_ > 0)] for x, z_ in w)
def cosets():
    def times(p, q): return tuple((a[0] ^ b[0], a[1] ^ b[1]) for a, b in zip(p, q))
    code = {"I": (0, 0), "X": (1, 0), "Z": (0, 1), "Y": (1, 1)}
    word = lambda t: tuple(code[c] for c in t)
    group = {word("IIIII")}
    for g in ("XZZXI", "IXZZX", "XIXZZ", "ZXIXZ"): group |= {times(h, word(g)) for h in group}
    assert len(group) == 16
    logical = [word("IIIII"), word("XXXXX"), word("ZZZZZ"), word("YYYYY")]
    left, families = set(itertools.product(code.values(), repeat=5)), []
    while left:
        e = min(left)
        family = [[letters(times(times(e, l), h)) for h in group] for l in logical]
        left -= {times(times(e, l), h) for l in logical for h in group}
        families.append(family)
    assert len(families) == 16
    return families
FAMILIES = cosets()

def poly(code, log_den, px, pz):
    if code > 7 or log_den > 12: return REFUSED(OVERFLOW)
    d = 2 ** log_den
    x, zz = F(px, d), F(pz, d)
    i = 1 - x - zz
    if i < 0: return REFUSED(BROKEN)
    if code == 0: good = i
    elif code in (1, 2):
        n = 2 * code + 1
        good = sum(comb(n, m) * x ** m * i ** (n - m) for m in range(code + 1))
    elif code == 3: good = i ** 5 + 5 * i ** 4 * (1 - i)
    elif code in (4, 5):
        n = 2 * (code - 4) + 3
        good = sum(comb(n, m) * x ** m * ((i + zz) ** (n - m) + (i - zz) ** (n - m)) / 2 for m in range(n // 2 + 1))
    else:
        p, good = {"I": i, "X": x, "Z": zz, "Y": 0}, 0
        for family in FAMILIES:
            mass = [sum(p[w[0]] * p[w[1]] * p[w[2]] * p[w[3]] * p[w[4]] for w in coset) for coset in family]
            lightest = min(range(4), key=lambda k: min(5 - w.count("I") for w in family[k]))
            good += max(mass) if code == 7 else mass[lightest]
    return flat(1 - good), 0, DECOHERED

def poincare(t, b, px, pz):
    s = {}
    for box in (0, 8):
        s[box] = HALF
        s[box | 7] = mul(HALF, z(2 * t) if box else ONE)
    return real(mean(s, xs(3))), 0, COHERENT if t % 4 else REVERSED

def bath(t, b, px, pz):
    if t > 12: return REFUSED(OVERFLOW)
    c = total(mul(num(F(comb(t, u) * comb(t, w), 4 ** t)), z(2 * (u - w))) for u in range(t + 1) for w in range(t + 1))
    return real(c), 0, DECOHERED if t else COHERENT

EXPERIMENTS = [cat_parity, coin_parity, damp, photon, heisenberg, ecc, friend_sealed, friend_reversed, undo_all, ask, leggett, cat3, poly, poincare, bath]
ORGANS = [0, 0, 1, 1, 2, 2, 3, 3, 3, 3, 4, 5, 5, 6, 6]

# ---- receipts and their chain ----
M64 = 2 ** 64 - 1
def mix(h, w):
    t = (h ^ w) * 0x9E3779B97F4A7C15 & M64
    t = (t ^ t >> 32) * 0xD6E8FEB86659FD93 & M64
    t ^= t >> 29
    return ((t << 23 | t >> 41) + 0x632BE59BD9B4E019) & M64
MAGIC = 0x43424F31
def link(root, r, epoch):
    aux, result, u, v, shift, ops, organ, status = r[:8]
    for w in (result, aux, u & M64, v & M64, epoch, shift & 0xFFFFFFFF | ops << 32, organ | status << 8 | MAGIC << 32): root = mix(root, w)
    return root

root, by_request = 0, {}
for n, r in enumerate(run["receipts"], 1):
    aux, result, u, v, shift, ops, organ, status, epoch, sealed = r
    op, a, b, px, pz = aux & 255, aux >> 8 & 255, aux >> 16 & 255, aux >> 32 & 65535, aux >> 48
    value, second, state = EXPERIMENTS[op](a, b, px, pz)
    name = f"{EXPERIMENTS[op].__name__}{a, b, px, pz}"
    expect(name + " value", (F(u, 2 ** shift), F(v, 2 ** shift)), value)
    expect(name + " result", result, second)
    expect(name + " status", status, state)
    expect(name + " organ", organ, ORGANS[op])
    expect(name + " epoch", epoch, n)
    root = link(root, r, n)
    expect(name + " root", sealed, root)
    by_request[aux] = r

# ---- facts ----
facts = run["facts"]
expect("macrorealist_bounds", facts["macrorealist_bounds"], [
    max(p * q + q * r - p * r for p, q, r in itertools.product((1, -1), repeat=3)),
    max(abs(p * q + q * r + r * s - p * s) for p, q, r, s in itertools.product((1, -1), repeat=4))])
gain = poly(3, 10, 128, 1)[0][0] / poly(2, 10, 128, 1)[0][0]
expect("cat5_gain_hundredths", facts["cat5_gain_hundredths"], [int(gain * 100 + F(1, 2))])

norms = {(a * a + b * b + c * c + d * d, a * (b - d) + c * (b + d)) for a, b, c, d in itertools.product(range(-8, 9), repeat=4) if a * a + b * b + c * c + d * d <= 64}
def error(p):
    t = (3 * p[0] - 64, 3 * p[1])
    return t if sign(*t) >= 0 else (-t[0], -t[1])
def nearest(options):
    best = (0, 0)
    for p in sorted(options):
        e, f = error(p), error(best)
        if sign(e[0] - f[0], e[1] - f[1]) < 0: best = p
    return list(best)
expect("nearest_to_one_third_over_64", facts["nearest_to_one_third_over_64"], nearest(p for p in norms if (64 - p[0], -p[1]) in norms))
# with more qubits both chances and their mirror images under sqrt 2 -> -sqrt 2 only have to be at least zero
box = [(u, v) for u in range(65) for v in range(-46, 47) if all(sign(*t) >= 0 for t in ((u, v), (u, -v), (64 - u, -v), (64 - u, v)))]
expect("nearest_with_more_qubits_over_64", facts["nearest_with_more_qubits_over_64"], nearest(box))

def least_depth(amps):  # smallest k with every amplitude times sqrt(2)^k whole
    k = 0
    while True:
        # whole means (a + b z + c z^2 + d z^3): re = a + (b - d) / sqrt 2, im = c + (b + d) / sqrt 2
        ok = all(t[0].denominator == t[2].denominator == (2 * t[1]).denominator == (2 * t[3]).denominator == 1 and (2 * t[1] + 2 * t[3]) % 2 == 0 for t in amps)
        if ok: return k
        amps, k = [mul(t, num(0, 1)) for t in amps], k + 1
p, q, depth = ONE, ZERO, 0
while True:
    p, q = mul(ROOT, add(p, q)), mul(ROOT, add(p, neg(q)))
    if least_depth([p, q]) > 61: break
    q, depth = mul(q, Z8), depth + 1
expect("depth_until_refusal", abs(facts["depth_until_refusal"][0] - depth) <= 1, True)  # the library refuses before it tries to reduce

# ---- the snapshot, byte by byte ----
req = lambda op, a=0, b=0, px=0, pz=0: op | a << 8 | b << 16 | px << 32 | pz << 48
SAMPLE = [req(0, 1), req(1, 1), req(2, 6), req(3, 1, 3), req(4, 4), req(5, 2, 1), req(6), req(7, 1), req(8), req(9, 1), req(10, 3), req(11, 4), req(12, 7, 10, 128, 1), req(13, 2), req(14, 3), req(2, 9)]
file_magic = int.from_bytes(b"CATBOX01", "little")
root, body = mix(file_magic, 77), b""
for n, aux in enumerate(SAMPLE, 1):
    r = [aux] + (by_request[aux] if aux in by_request else by_request[req(2, 7)])[1:8]
    root = link(root, r, n)
    body += struct.pack("<QQqqQQiIBBHI", r[1], r[0], r[2], r[3], n, root, r[4], r[5], r[6], r[7], 0, MAGIC)
image = struct.pack("<QIIQQ", file_magic, 1, len(SAMPLE), 77, root) + body
image += hashlib.sha256(image).digest()
h = 0
for byte in image: h = mix(h, byte)
expect("snapshot", facts["snapshot"], [len(image), h - 2 ** 64 if h >> 63 else h])

for g in run["gates"]: expect(g["gate"], g["failures"], 0)
print(f"CHECKED={checked} MISMATCHES={wrong} RECEIPTS={len(run['receipts'])} NOT_COVERED=hot_calls, the gate count and the choice of denominator in each receipt")
sys.exit(0 if wrong == 0 and checked > 900 else 1)
