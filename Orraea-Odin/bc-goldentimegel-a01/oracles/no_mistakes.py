"""python no_mistakes.py said.txt : judges what the library said, from the definitions alone and with other means.
A place is (outer x, outer y, inner x, inner y). A layer's past is made by going through all the ticks one by one, never by leaps. Which losses can be brought
back is found with plain sets. Whether there is a way, and how long the shortest is, with one flood over the whole picture. Nests of two layers, sides 64 to 256."""
import sys
M = 0xffffffff
def mix(a, b, c):
    v = (a * 2654435761 + b * 40503 + c * 7919) & M; v ^= v >> 15; v = v * 2246822519 & M; v ^= v >> 13; v = v * 3266489917 & M; return v ^ v >> 16
def times(k): return sorted({0, 1, 2} | {1 << j for j in range(1, k + 1)} | {3 << j - 1 for j in range(1, k)})
def past(now, before, k): # one ring of 4^k - 1 places, all ticks up to 2^k ago
    n, s, out = 4 ** k - 1, 2 ** k, [now, before]
    while len(out) <= s:
        a, b = out[-1], out[-2]
        out.append([b[p] ^ a[(p + 1) % n] ^ a[p - 1] ^ a[(p + s) % n] ^ a[(p - s) % n] for p in range(n)])
    return [out[t] for t in times(k)]
class Nest:
    def __init__(s, i, k0, k1):
        s.i, s.k, s.n, s.small = i, (k0, k1), (4 ** k0 - 1, 4 ** k1 - 1), 4 ** k0; s.total = 4 ** (k0 + k1)
        s.free = [{(b, a): mix(b * s.small + a, r, i) for b in range(s.n[1]) for a in range(s.n[0])} for r in (0, 1)]
    def cells(s): # rung -> list over all places
        r0, r1 = len(times(s.k[0])), len(times(s.k[1])); out = [[0] * s.total for _ in range(r0 + r1 - 2)]
        for b in range(s.n[1]):
            for r, line in enumerate(past(*[[f[b, a] for a in range(s.n[0])] for f in s.free], s.k[0])): out[r][b * s.small:b * s.small + s.n[0]] = line
        for a in range(s.n[0]):
            for r, line in enumerate(past(*[[f[b, a] for b in range(s.n[1])] for f in s.free], s.k[1])):
                if r > 1: out[r0 + r - 2][a::s.small] = line + [0]
        return out
    def sum(s):
        h = 2166136261
        for line in s.cells():
            for c in line: h = (h ^ c) * 16777619 & M
        return h
    def checks(s): # every group of six cells (rung, place) that adds up to nothing
        for layer, k in enumerate(s.k):
            T, n, side = times(k), s.n[layer], 2 ** k; first = len(times(s.k[0])) if layer else 2
            row = lambda r: r if r < 2 else first + r - 2
            step, other, far = (1, s.small, s.n[1]) if layer == 0 else (s.small, 1, s.n[0])
            for m, t in enumerate(T):
                for j in range(k):
                    d = 1 << j
                    if t - d not in T or t + d not in T: continue
                    e, l = row(T.index(t - d)), row(T.index(t + d))
                    for o in range(far):
                        for p in range(n): yield [(e, o * other + p * step), (l, o * other + p * step)] + [(row(m), o * other + (p + q) % n * step) for q in (d, -d, d * side, -d * side)]
    def can_grow(s, lost): # what is left when everything has grown that can
        sits, open_ = {}, []
        for c in s.checks():
            m = [x for x in c if x in lost]
            if m:
                open_.append(set(m))
                for x in m: sits.setdefault(x, []).append(len(open_) - 1)
        todo = [i for i, m in enumerate(open_) if len(m) == 1]
        while todo:
            m = open_[todo.pop()]
            if len(m) != 1: continue
            x = next(iter(m)); lost.discard(x)
            for i in sits[x]:
                open_[i].discard(x)
                if len(open_[i]) == 1: todo.append(i)
        return len(lost)
    def xy(s, p): a, b = p % s.small, p // s.small; u, v = 2 ** s.k[0], 2 ** s.k[1]; return b % v * u + a % u, b // v * u + a // u
wrong = lines = 0; nest = None; world = None
def bad(l, why):
    global wrong; wrong += 1; print('WRONG', l, why)
for l in open(sys.argv[1]):
    what, *v = l.split(); v = [int(x) for x in v]
    if what == 'nest': nest = Nest(*v[:3]) if v[3] == 0 else None
    if nest is None: continue
    lines += 1
    if what == 'nest':
        if (v[4], v[5]) != (len(nest.cells()), nest.sum()): bad(l, nest.sum())
    if what == 'written':
        for i in range(60):
            p = mix(i, 1, 11) % nest.total; at = (p // nest.small, p % nest.small)
            if at in nest.free[0]: nest.free[i & 1][at] ^= mix(i, 2, 12)
        if v[2] != nest.sum(): bad(l, nest.sum())
    if what == 'heal':
        _, kind, much, whole, right, left = v
        if whole != right: bad(l, 'whole is not the same as right')
        if kind < 2 and nest.k[0] < 5:
            R = len(nest.cells()) if kind == 0 else len(times(nest.k[0])) + len(times(nest.k[1])) - 2; lost = set()
            for b in range(nest.n[1]):
                if kind == 1 and mix(b, 77, 101) % 1000 >= much: continue
                for a in range(nest.n[0]):
                    p = b * nest.small + a
                    for r in range(R):
                        if kind == 1 or mix(p, r, 100) % 1000 < much: lost.add((r, p))
            n = nest.can_grow(lost)
            if n != left or whole != (n == 0): bad(l, f'{n} cells cannot grow back')
    if what == 'way':
        _, percent, start, goal, there, steps, heard = v
        if world != (nest.i, percent):
            world = nest.i, percent; alive = {}
            for p in range(nest.total):
                if (p // nest.small, p % nest.small) in nest.free[0] and mix(p, percent, 21) % 100 >= percent: alive[nest.xy(p)] = p
            asked = None
        if asked != goal:
            asked, far, todo = goal, {nest.xy(goal): 0}, [nest.xy(goal)]
            for x, y in todo:
                for q in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if q in alive and q not in far: far[q] = far[x, y] + 1; todo.append(q)
        d = far.get(nest.xy(start))
        if (d is not None) != bool(there) or there and (steps < d or (steps - d) % 2 or steps > 4 * d + 40): bad(l, d)
print(f'no_mistakes: {lines} lines, {wrong} wrong'); sys.exit(wrong > 0)
