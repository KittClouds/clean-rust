"""Written without looking at the library's code paths: other data structures, plain definitions. Usage: python no_mistakes.py <what speak.exe said>
Checks (1) the rungs are the true past, (2) walks and their truth, (3) the shadow by school arithmetic and the two clocks for all sizes,
(4) which holes a book can grow back, by positions alone, (5) the worst place of the law: life comes round after 2n ticks on a small sheet."""
import sys, collections
said = collections.defaultdict(list)
for l in open(sys.argv[1]):
    w = l.split()
    said[w[0]].append(w[1:])
bad = 0
def expect(ok, what):
    global bad
    if not ok:
        bad += 1
        print('WRONG:', what)
class Dice:
    def __init__(s, x): s.x = x
    def roll(s): s.x = (s.x * 1664525 + 1013904223) % 2**32; return s.x
    def below(s, n): return (s.roll() >> 8) % n
def fnv(vs, h=1):
    for v in vs: h = ((h ^ (v & 0xffffffff)) * 16777619) & 0xffffffff
    return h
# 1. A sheet is a dictionary by tick. The past is found one tick at a time.
ladder = lambda k, full: [0, 1, 2] + sum(([2**j] * (j > 1) + [3 * 2**(j - 1)] * (j < k and (full or j in (1, k - 1))) for j in range(1, k + 1)), [])
for k, kind, want in said['settle']:
    k, kind = int(k), int(kind); W = 2**k; n = W * W - 1; d = Dice(k)
    at = {0: [d.roll() for _ in range(n)], 1: [d.roll() for _ in range(n)]}
    for t in range(2, 2**k + 1):
        a, b = at[t - 1], at[t - 2]
        at[t] = [b[p] ^ a[(p + 1) % n] ^ a[p - 1] ^ a[(p + W) % n] ^ a[p - W] for p in range(n)]
    expect(fnv(v for t in ladder(k, kind) for v in at[t]) == int(want), f'rungs {k} {kind}')
# 2. Walks, with coordinates instead of places
R = [(1, 0), (0, 1), (-1, 0), (0, -1)]
i = 0
for run in range(300):
    d = Dice(run); W = 32
    dead = [d.below(100) < 25 + run % 14 for _ in range(1024)]
    a, b = d.below(1023), d.below(1023)
    dead[a] = dead[b] = False; dead[1023] = True
    free = {(p % W, p // W) for p in range(1024) if not dead[p]}
    A, B = (a % W, a // W), (b % W, b // W)
    seen, todo = {A}, [A]
    while todo:
        x, y = todo.pop()
        for u, v in R:
            q = (x + u, y + v)
            if q in free and q not in seen: seen.add(q); todo.append(q)
    dist = lambda c: abs(c[0] - B[0]) + abs(c[1] - B[1])
    for left in (0, 1):
        c, head, path, out, turns = A, 0, [], None, 0
        while out is None:
            if c == B: out = 1; break
            use = [w for w in ((0 if B[0] > c[0] else 2) if B[0] != c[0] else None, (1 if B[1] > c[1] else 3) if B[1] != c[1] else None) if w is not None]
            can = [w for w in use if (c[0] + R[w][0], c[1] + R[w][1]) in free]
            if can:
                head = head if head in can and head & 1 else can[0]
                path.append(head); c = (c[0] + R[head][0], c[1] + R[head][1]); continue
            hit, best, turns, first = c, dist(c), 0, None
            s = -1 if left else 1
            head = (use[0] - s) % 4
            while True:
                for t in (s, 0, -s, -2 * s):
                    w = (head + t) % 4
                    if (c[0] + R[w][0], c[1] + R[w][1]) in free: break
                else: out = 0; break
                if first is not None: turns += t
                if (c, w) == (hit, first): out = 0; break
                if first is None: first = w
                head = w; path.append(w); c = (c[0] + R[w][0], c[1] + R[w][1])
                if dist(c) < best: break
        row = [int(x) for x in said['walk'][i]]; i += 1
        expect(out == (B in seen), f'truth {run}')
        expect(row == [run, left, out, len(path), fnv(path), turns if out == 0 else 0], f'walk {run} {left}: {row} {[out, len(path), turns]}')
# 3. The field, by polynomials as whole numbers
POLY = {5: (0x409, 13, 1), 6: (0x1053, 23, 1), 7: (0x4443, 11, 1), 8: (0x1100B, 7, 11), 9: (0x40081, 5, 1), 10: (0x100009, 13, 23)}
def mul(k, x, y):
    v = 0
    while y:
        if y & 1: v ^= x
        y >>= 1; x <<= 1
        if x >> 2 * k: x ^= POLY[k][0]
    return v
def pw(k, x, e):
    v = 1
    while e:
        if e & 1: v = mul(k, v, x)
        x = mul(k, x, x); e >>= 1
    return v
def factors(m): return {p for p in range(2, m + 1) if m % p == 0 and all(p % q for q in range(2, int(p**.5) + 1))} if m < 5000 else {p for p in range(2, 2000) if m % p == 0 and all(p % q for q in range(2, int(p**.5) + 1))}
for k in POLY:
    n = 4**k - 1; q = 2**k
    left = n
    for p in factors(n):
        while left % p == 0: left //= p
        expect(pw(k, 2, n // p) != 1, f'2 is not a generator, k {k}')
    expect(left == 1 and pw(k, 2, n) == 1, f'factors of {n}')
    for e, clock in ((POLY[k][1], q + 1), (POLY[k][2], q - 1)):
        b = pw(k, 2, e); t = b ^ pw(k, b, n - 1) ^ pw(k, b, q) ^ pw(k, pw(k, b, q), n - 1)
        x, y, m = t, 1, 1   # (1, 0) -> (t, 1): count until it comes back
        while (x, y) != (1, 0): x, y = mul(k, t, x) ^ y, x; m += 1
        expect(m == clock, f'clock {k}: {m} instead of {clock}')
        expect(pw(k, b, n) == 1 and all(pw(k, b, n // p) != 1 for p in factors(n)), f'two places look alike to eye {e}, k {k}') if clock == q + 1 else None
for k, tick, *v in said['shadow']:
    k, tick = int(k), int(tick); W = 2**k; n = W * W - 1; d = Dice(k)
    now = [d.roll() for _ in range(n)]; old = [d.roll() for _ in range(n)]
    for _ in range(tick): now, old = [old[p] ^ now[(p + 1) % n] ^ now[p - 1] ^ now[(p + W) % n] ^ now[p - W] for p in range(n)], now
    want = []
    for e in POLY[k][1:]:
        b = pw(k, 2, e)
        for line in (now, old):
            s, x = [0] * (2 * k), 1
            for c in line:
                for j in range(2 * k):
                    if x >> j & 1: s[j] ^= c
                x = mul(k, x, b)
            want += s
    expect([int(x) for x in v] == want, f'shadow {k} {tick}')
# 4. What grows back is a question of positions only
def grows(k, full, hole):
    W = 2**k; n = W * W - 1; T = ladder(k, full); have = set(T)
    gone = {(t, y * W + x) for t in T for x in range(hole) for y in range(hole) if y * W + x < n}
    laws = [(t, 2**j) for t in T for j in range(k) if t - 2**j in have and t + 2**j in have]
    lines = [((t - s, p), (t + s, p), (t, (p + s) % n), (t, (p - s) % n), (t, (p + s * W) % n), (t, (p - s * W) % n)) for t, s in laws for p in range(n)]
    while True:
        new = {m[0] for m in ([c for c in l if c in gone] for l in lines) if len(m) == 1}
        if not new: return not gone
        gone -= new
        lines = [l for l in lines if any(c in gone for c in l)]
for k in (5, 6):
    w = 2**k
    expect(grows(k, 0, w // 2) and not grows(k, 0, w * 5 // 8), f'thin book, k {k}')
    expect(grows(k, 1, w * 3 // 4) and not grows(k, 1, w * 13 // 16), f'full book, k {k}')
# 5. Life comes round (k = 3 is too small for the library, but it is the same law): every single cell has the period 2n or a part of it
W, n = 8, 63
now, old = [int(p == 0) for p in range(n)], [0] * n
s0 = (now, old)
for t in range(1, 2 * n + 1):
    now, old = [old[p] ^ now[(p + 1) % n] ^ now[p - 1] ^ now[(p + W) % n] ^ now[p - W] for p in range(n)], now
expect((now, old) == s0, 'life does not come round')
print(f"no_mistakes: {sum(map(len, said.values()))} lines, {bad} wrong")
sys.exit(bad > 0)
