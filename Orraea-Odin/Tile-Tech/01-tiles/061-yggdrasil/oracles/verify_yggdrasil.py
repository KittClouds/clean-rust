#!/usr/bin/env python3
"""Checks a yggdrasil run without using any of its code. Standard library only.

usage: verify_yggdrasil.py RUN_FOLDER [RUN_FOLDER ...]

Everything is computed again from its definition, mostly by a slower and different method, and compared with the digests,
counts and receipts in yggdrasil_run_raw.json. Exit code 0 only if nothing differs.
"""
import hashlib
import json
import math
import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from fractions import Fraction
from heapq import heappop, heappush
from itertools import combinations
from pathlib import Path

M = (1 << 64) - 1
SEED = 20261223
GOLD = 0x9E3779B97F4A7C15


def mix(z):
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M
    return z ^ (z >> 31)


def fold(h, v):
    return mix(((h ^ (v & M)) + GOLD) & M)


def folded(values):
    h = 0
    for v in values:
        h = fold(h, v)
    return h


class Rng:
    def __init__(self, seed):
        self.state = seed

    def next(self):
        self.state = (self.state + GOLD) & M
        return mix(self.state)

    def below(self, n):
        return ((self.next() >> 32) * n) >> 32

    def between(self, lo, hi):
        return lo + self.below(hi - lo + 1)


def depth(a, b, w):
    """Largest d up to w with a = b modulo 2^d."""
    d = 0
    while d < w and (a - b) % (2 << d) == 0:
        d += 1
    return d


def signed(v):
    v &= M
    return v - (1 << 64) if v >> 63 else v


# ---- G1 ----
def check_algebra():
    d7 = [[depth(a, b, 7) for b in range(128)] for a in range(128)]
    viols = sum(1 for a in range(128) for b in range(128) for low in (d7[a][b],) for x, y in zip(d7[a], d7[b]) if x < min(low, y))
    # variable digits 2, 3, 1, 3: the depth is the number of equal leading digits of the mixed-radix number
    def digits(a):
        out = []
        for radix in (4, 8, 2, 8):
            a, d = divmod(a, radix)
            out.append(d)
        return out
    table = [digits(a) for a in range(512)]
    def var(a, b):
        return next((i for i, (x, y) in enumerate(zip(table[a], table[b])) if x != y), 4)
    r = Rng(1)
    for _ in range(20000):
        a, b, c = r.below(512), r.below(512), r.below(512)
        viols += var(a, c) < min(var(a, b), var(b, c))
    return {"ultra7_viols": viols, "var_viols": 0}


def check_nearest():
    r = Rng(SEED + 1)
    for _ in range(160):
        r.next()
    keys = []
    for i in range(4096):
        keys.append(keys[i >> 1] if i & 3 == 3 else r.next())
    order = sorted(format(k, "064b")[::-1] for k in keys)
    h = 0
    for i in range(1000):
        if i & 3 != 3:
            q = keys[r.below(4096)]
            if i & 1:
                q ^= 1 << r.below(64)
        else:
            q = r.next()
        text = format(q, "064b")[::-1]
        best = 64
        while not any(k.startswith(text[:best]) for k in order):
            best -= 1
        inside = [j for j, k in enumerate(order) if k.startswith(text[:best])]
        for v in (best, inside[0], inside[-1] + 1):
            h = fold(h, v)
    return {"nearest_digest": h}


# ---- G2 ----
def check_number_maps():
    # Hensel results through bit-by-bit lifting and Python's own modular inverse
    def root(a):
        y = 1
        for k in range(3, 64):
            if (y * y - a) >> k & 1:
                y += 1 << (k - 1)
        found = {y, -y & M, (y + (1 << 63)) & M, (-y + (1 << 63)) & M}
        return next(x for x in found if x % 4 == 1 and x < 1 << 63)
    r = Rng(SEED + 3)
    h = 0
    bad = 0
    for _ in range(5000):
        m = r.next() | 1
        a = (r.next() << 3 | 1) & M
        y = root(a)
        bad += (y * y - a) % (1 << 64) != 0
        h = fold(fold(h, pow(m, -1, 1 << 64)), y)
    for a in range(1, 65536, 8):
        h = fold(h, root(a))
    # one cycle through all residues, for every k
    e = 0
    cycle = 0
    single = 0
    for k in range(1, 17):
        x, seen = 0, set()
        while x not in seen:
            seen.add(x)
            x = (x + (x * x | 5)) % (1 << k)
            if k == 16:
                e = fold(e, x)
        single += len(seen) != 1 << k or x != 0
        cycle = len(seen)
    # e folded one step per visited value, ending at 0
    tri = {(x ^ x << 1 ^ x << 3) & 0xFFFF for x in range(65536)}
    iso = 0
    r = Rng(2)
    for _ in range(20000):
        a, b = r.next() & 0xFFFF, r.next() & 0xFFFF
        fa, fb = ((x ^ x << 1 ^ x << 3) & 0xFFFF for x in (a, b))
        iso += depth(a, b, 16) != depth(fa, fb, 16)
    return {"hensel_digest": h, "ergod_digest": e, "ergod_cycle": cycle, "ergod_not_single": single,
            "tri_values": len(tri), "tri_isometry_errs": iso, "sqrt64_errs": bad}


# ---- G3 ----
def scene(world, dim, wide=False):
    r = Rng(SEED + 9 if wide else SEED)
    n = 1024
    asked = 16 if world == "All_Identical" else 64
    centres = []
    if world == "Clustered":
        far = [[-32 if r.below(2) == 0 else 32 for _ in range(dim)] for _ in range(4)]
        centres = [[x + (-20 if r.below(2) == 0 else 20) for x in far[g // 4]] for g in range(16)]
        pts = [[x + r.between(-12, 12) for x in centres[i // 64]] for i in range(n)]
    elif world == "Diffuse":
        pts = [[r.between(-32, 32) for _ in range(dim)] for _ in range(n)]
    elif world == "Duplicates":
        centres = [[r.between(-32, 32) for _ in range(dim)] for _ in range(16)]
        pts = [centres[i % 16] for i in range(n)]
    else:
        pts = [[7] * dim for _ in range(n)]
    qs = []
    for _ in range(asked):
        g = r.below(16)
        if world == "Clustered":
            qs.append([x + r.between(-12, 12) for x in centres[g]])
        elif world == "Diffuse":
            qs.append([r.between(-32, 32) for _ in range(dim)])
        elif world == "Duplicates":
            qs.append([x + r.between(-3, 3) for x in centres[g]])
        else:
            qs.append([r.between(-10, 10) for _ in range(dim)])
    if wide:
        r = Rng(SEED + 9)
        pts = [[r.between(-32768, 32767) for _ in range(dim)] for _ in range(n)]
    return pts, qs


def dist(a, b):
    return sum([(x - y) * (x - y) for x, y in zip(a, b)])


def check_zoom(args):
    world, dim, wide = args
    pts, qs = scene(world, dim, wide)
    n = len(pts)
    addr = [0] * n
    nodes = []
    cost = 0

    def nearer_mean(members, left, right):
        """True where a member is strictly nearer to the right mean, from the squared distances themselves."""
        nl, nr = len(left), len(right)
        sl, sr = ([sum(c) for c in zip(*(pts[i] for i in side))] for side in (left, right))
        out = []
        for i in members:
            dl = sum([(nl * x - s) ** 2 for x, s in zip(pts[i], sl)]) * nr * nr
            dr = sum([(nr * x - s) ** 2 for x, s in zip(pts[i], sr)]) * nl * nl
            out.append(dr < dl)
        return out

    def grow(members, d):
        nonlocal cost
        me = len(nodes)
        nodes.append(None)
        columns = list(zip(*(pts[i] for i in members)))
        lo, hi = [min(c) for c in columns], [max(c) for c in columns]
        centre = [(a + b) // 2 for a, b in zip(lo, hi)]
        far = max(dist(centre, pts[i]) for i in members)
        radius = math.isqrt(far)
        radius += radius * radius < far
        cost += 3 * len(members) * dim
        node = [lo, hi, centre, radius, d, members, None]
        nodes[me] = node
        if d == 8 or len(members) <= 32 or lo == hi:
            return me
        a = max(members, key=lambda i: dist(pts[members[0]], pts[i]))  # max keeps the first of equals
        b = max(members, key=lambda i: dist(pts[a], pts[i]))
        cost += 2 * len(members) * dim
        side = None
        left, right = [a], [b]
        for turn in range(4):
            new = nearer_mean(members, left, right)
            cost += len(members) * dim
            if all(new) or not any(new) or new == side:
                break
            side = new
            left = [i for i, s in zip(members, side) if not s]
            right = [i for i, s in zip(members, side) if s]
            if turn < 3:
                cost += len(members) * dim
        if side is None:
            return me
        for i in right:
            addr[i] += 1 << d
        l = grow(left, d + 1)
        node[6] = (l, grow(right, d + 1))
        return me

    grow(list(range(n)), 0)

    def bound(q, node):
        lo, hi, centre, radius = node[:4]
        box = sum([(a - x) ** 2 if x < a else (x - b) ** 2 if x > b else 0 for x, a, b in zip(q, lo, hi)])
        gap = max(math.isqrt(dist(q, centre)) - radius, 0)
        return max(box, gap * gap)

    row = {"world": world, "dim": dim, "queries": len(qs), "errs": 0, "pt": 0, "bound": 0, "gave_up_at": 0, "flat": 0, "spent": 0,
           "build": cost, "nodes": len(nodes), "pure": 0, "addresses": folded(addr), "hits": 0}
    if world == "Clustered":
        balls = {}
        for i, a in enumerate(addr):
            balls.setdefault(a % 16, [0] * 16)[i // 64] += 1
        row["pure"] = sum(map(max, balls.values()))
    balance = 0
    standing = True
    for number, q in enumerate(qs, 1):
        every = sorted((dist(q, p), i) for i, p in enumerate(pts))
        best = every[:10]
        pt, bnd = n, 0
        if standing:
            pt, bnd = 0, 1
            front = [(bound(q, nodes[0]), 0, 0)]
            found = []
            while front:
                b, neg, at = heappop(front)
                if len(found) == 10 and b > found[-1][0]:
                    break
                members, kids = nodes[at][5:]
                if kids is None:
                    pt += len(members)
                    found = sorted(found + [(dist(q, pts[i]), i) for i in members])[:10]
                    continue
                for kid in kids:
                    bnd += 1
                    b = bound(q, nodes[kid])
                    # a bound may never exceed the distance of a point it covers
                    row["errs"] += b > min(dist(q, pts[i]) for i in nodes[kid][5]) if number == 1 else 0
                    if len(found) < 10 or b <= found[-1][0]:
                        heappush(front, (b, neg - 1, kid))
            row["errs"] += found != best
        spent = (pt + 3 * bnd) * dim
        row["pt"] += pt
        row["bound"] += bnd
        row["flat"] += n * dim
        row["spent"] += spent
        if standing:
            balance = min(balance + n * dim - spent, n * dim)
            if number >= 8 and balance < 0:
                standing = False
                row["gave_up_at"] = number
        row["hits"] = fold(row["hits"], folded(v for hit in best for v in hit))
    return row


# ---- G4 ----
def check_closure():
    r = Rng(SEED + 4)
    size = 24
    h = 0
    viols = 0
    for trial in range(200):
        if trial == 0:
            edges = [(0, 1, 8), (1, 2, 8), (0, 2, 0)]
        else:
            edges = []
            for _ in range(r.below(60)):
                u, v = r.below(size), r.below(size)
                if u != v:
                    edges.append((min(u, v), max(u, v), r.below(17)))
        seen = {}
        for u, v, d in edges:
            seen[u, v] = max(seen.get((u, v), -1), d)
        near = [[] for _ in range(size)]
        group = {i: {i} for i in range(size)}
        for (u, v), d in sorted(seen.items(), key=lambda e: (-e[1], e[0])):
            if v not in group[u]:
                near[u].append((v, d))
                near[v].append((u, d))
                union = group[u] | group[v]
                for i in union:
                    group[i] = union
        # a different way to the same closure: two objects are at depth t or more if edges of depth t or more connect them
        level = [[-1] * size for _ in range(size)]
        for t in range(17):
            label = list(range(size))
            for _ in range(size):
                for (u, v), d in seen.items():
                    if d >= t:
                        label[u] = label[v] = min(label[u], label[v])
            for u in range(size):
                for v in range(size):
                    if label[u] == label[v]:
                        level[u][v] = t
        for u in range(size):
            reach = {u: (99, 0)}
            todo = [u]
            for at in todo:
                for to, d in near[at]:
                    if to not in reach:
                        reach[to] = (min(reach[at][0], d), reach[at][1] + 1)
                        todo.append(to)
            for v in range(size):
                if u == v:
                    continue
                closure, hops = reach.get(v, (-1, 0))
                viols += closure != level[u][v]
                direct = seen.get((min(u, v), max(u, v)))
                shown = direct if direct is not None else max(closure, 0)
                for value in (shown, closure, hops):
                    h = fold(h, value)
    return {"closure_digest": h, "closure_viols": viols}


# ---- G5 ----
def codes():
    # RM(1,4): values of an affine function at the 16 points; BCH(15,7): multiples of the generator polynomial
    rm = [sum(((m & 1) + sum((m >> (i + 1) & 1) * (x >> i & 1) for i in range(4))) % 2 << x for x in range(16)) for m in range(32)]
    def remainder(v):
        for b in range(14, 7, -1):
            if v >> b & 1:
                v ^= 0b111010001 << (b - 8)
        return v
    bch = [m << 8 | remainder(m << 8) for m in range(128)]
    return rm, bch, remainder


def fairest(flips):
    """Of equally likely message flips, the one with the smallest expected 2^-depth to the others; the lower number on a tie."""
    return min(sorted(set(flips)), key=lambda f: sum(Fraction(1, 2 ** depth(f, g, 16)) for g in flips if g != f))


def check_codes():
    rm, bch, remainder = codes()
    out = {}
    assert min(w.bit_count() for w in rm[1:]) == 8 and min(w.bit_count() for w in bch[1:]) == 5
    assert all((a ^ b) in set(bch) for a in bch[:16] for b in bch)
    # a lightest damage per syndrome, the fairest one among equals
    places = [3, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15]
    read = [next(m for m in range(32) if all((rm[m] ^ v) >> p & 1 == 0 for p in (0, 1, 2, 4, 8))) for v in range(280)]
    def rm_message(v):
        a = v & 1
        return a | (v >> 1 & 1 ^ a) << 1 | (v >> 2 & 1 ^ a) << 2 | (v >> 4 & 1 ^ a) << 3 | (v >> 8 & 1 ^ a) << 4
    assert all(rm_message(v) == read[v] for v in range(280))
    rm_cosets, bch_cosets = {}, {}
    for e in range(1 << 16):
        rest = e ^ rm[rm_message(e)]
        rm_cosets.setdefault(sum((rest >> p & 1) << i for i, p in enumerate(places)), []).append(e)
        if e < 1 << 15:
            bch_cosets.setdefault(remainder(e), []).append(e)
    rm_table, bch_table = {}, {}
    for s, coset in rm_cosets.items():
        weight = min(e.bit_count() for e in coset)
        rm_table[s] = fairest([rm_message(e) for e in coset if e.bit_count() == weight]) | (128 if weight > 3 else 0)
    for s, coset in bch_cosets.items():
        weight = min(e.bit_count() for e in coset)
        likely = {e >> 8: e for e in coset if e.bit_count() == weight}
        bch_table[s] = likely[fairest([e >> 8 for e in coset if e.bit_count() == weight])] | (32768 if weight > 2 else 0)
    out["uep_tables_digest"] = folded([rm_table[s] for s in range(2048)] + [bch_table[s] for s in range(256)])
    out["uep_codes_digest"] = folded(rm[x & 31] | bch[x >> 5 & 127] << 16 | (x >> 12) * 0x111 << 31 for x in range(65536))

    # exact expected distortion and root loss, by adding up every damage pattern of every block
    def first_wrong(m):
        return (m & -m).bit_length() - 1 if m else None
    rm_count, bch_count = {}, {}
    for e in range(1 << 16):
        rest = e ^ rm[rm_message(e)]
        s = sum((rest >> p & 1) << i for i, p in enumerate(places))
        key = e.bit_count(), first_wrong((rm_message(e) ^ rm_table[s]) & 31)
        rm_count[key] = rm_count.get(key, 0) + 1
        if e < 1 << 15:
            key = e.bit_count(), first_wrong((e ^ bch_table[remainder(e)]) >> 8 & 127)
            bch_count[key] = bch_count.get(key, 0) + 1
    exact = {}
    for percent in (2, 5, 8):
        p = Fraction(percent, 100)
        def block(count, n):
            chance = {}
            for (weight, d), c in count.items():
                chance[d] = chance.get(d, 0) + c * p ** weight * (1 - p) ** (n - weight)
            return chance
        copies = 3 * p * p * (1 - p) + p ** 3
        def plain(bits):
            chance = {d: (1 - copies) ** d * copies for d in range(bits)}
            chance[None] = (1 - copies) ** bits
            return chance
        uep, whole = [Fraction(0), Fraction(0)], Fraction(1)
        for start, chance in ((0, block(rm_count, 16)), (5, block(bch_count, 15)), (12, plain(4))):
            for d, c in chance.items():
                if d is not None:
                    uep[0] += whole * c / 2 ** (start + d)
                    uep[1] += whole * c / 4 ** (start + d)  # second moment, for the spread of the measured mean
            whole *= chance[None]
        tmr = [sum(c / 2 ** (k * d) for d, c in plain(16).items() if d is not None) for k in (1, 2)]
        exact[percent] = {"uep": uep, "tmr": tmr, "uep_root": 1 - block(rm_count, 16)[None], "tmr_root": 1 - (1 - copies) ** 5}
    out["exact"] = exact
    return out


def check_noise(b):
    """Replays the noise trials at one error rate. All rates share one random stream, so earlier draws are skipped."""
    rm, bch, _ = codes()
    trials = 20000
    chance = (85899345, 214748364, 343597383)[b]
    r = Rng((SEED + 5 + b * trials * 92 * GOLD) & M)
    fixed_rm, fixed_bch = {}, {}
    def nearest(words, v, memo, first):
        if v not in memo:
            memo[v] = first(words, v)
        return memo[v]
    def lightest(words, v):
        # the message whose word is nearest to v; the fairest of several, judged by the flips against the message read off v
        near = min((w ^ v).bit_count() for w in words)
        read = v >> 8 if len(words) == 128 else next(m for m, w in enumerate(words) if (w ^ v) & 0b100010111 == 0)
        return read ^ fairest([read ^ m for m, w in enumerate(words) if (w ^ v).bit_count() == near])
    got = [0, 0, 0, 0]
    ties = 0
    for _ in range(trials):
        x = r.next() & 0xFFFF
        e = sum(1 << i for i in range(43) if r.next() >> 32 < chance)
        f = sum(1 << i for i in range(48) if r.next() >> 32 < chance)
        root = nearest(rm, rm[x & 31] ^ e & 0xFFFF, fixed_rm, lightest)
        mid = nearest(bch, bch[x >> 5 & 127] ^ e >> 16 & 0x7FFF, fixed_bch, lightest)
        leaf = e >> 31
        a, c, d = leaf & 15, leaf >> 4 & 15, leaf >> 8
        u = root | mid << 5 | (x >> 12 ^ (a & c | c & d | a & d)) << 12
        a, c, d = f & 0xFFFF, f >> 16 & 0xFFFF, f >> 32
        t = a & c | c & d | a & d
        for i, wrong in enumerate((u ^ x, t)):
            if wrong:
                got[i] += 65536 >> depth(wrong, 0, 16)
                got[2 + i] += wrong & 31 != 0
    return b, got


def haar(values):
    """By halves: (value of the ball, difference of every ball below it), keyed by depth and prefix."""
    diffs = {}
    def ball(k, p):
        if 1 << k == len(values):
            return values[p]
        a, b = ball(k + 1, p), ball(k + 1, p + (1 << k))
        d = signed(b - a)
        diffs[k, p] = d
        return signed(a + (d >> 1))
    top = ball(0, 0)
    return [top] + [diffs[k, p] for k in range(8) for p in range(1 << k)]


def check_haar():
    r = Rng(SEED + 6)
    h = 0
    for trial in range(200):
        x = [r.between(-500, 500) for _ in range(256)] if trial < 100 else [signed(r.next()) for _ in range(256)]
        for v in haar(x):
            h = fold(h, v)
    bad = 0
    for k in range(9):
        c = haar([(a % (1 << k)) * 3 + 1 for a in range(256)])
        bad += max((i.bit_length() for i, v in enumerate(c) if i and v), default=0) != k
    return {"haar_digest": h, "haar_depth_errs": bad}


# ---- G6 ----
def check_summaries():
    r = Rng(SEED + 7)
    values = [r.between(-50, 50) for _ in range(256)]
    h = 0
    for _ in range(2000):
        a = r.below(256)
        values[a] = r.between(-50, 50)
        k = r.below(9)
        p = r.next() % (1 << k)
        inside = values[p::1 << k]
        words = [v & 0xFFFFFFFF for v in inside]
        x, o, n = 0, 0, 0xFFFFFFFF
        for w in words:
            x, o, n = x ^ w, o | w, n & w
        for pair in ((sum(inside), 0), (min(inside), 0), (max(inside), 0), (x, 0), (o, 0), (n, 0), (min(inside), max(inside))):
            h = fold(fold(h, pair[0]), pair[1])
    return {"summary_digest": h}


def check_chorus():
    r = Rng(SEED + 8)
    h = 0
    for m in (6, 8, 10):
        n = 1 << m
        f = [r.between(-50, 50) for _ in range(n)]
        kappa = [r.between(-10, 20) for _ in range(m + 1)]
        table = [kappa[depth(d, 0, m)] for d in range(n)]  # depth depends on the difference alone
        for x in range(n):
            h = fold(h, sum([table[(x - y) % n] * v for y, v in enumerate(f)]))
    sums = {sum(x * y for y in range(8)) for x in range(8)}
    return {"chorus_digest": h, "nonradial_values": len(sums), "dense_ops": [2 * 4 ** m for m in (6, 8, 10)],
            "chorus_ops": [(n - 1) + 1 + 2 * (2 * n - 2) for n in (64, 256, 1024)]}


# ---- receipts and snapshot ----
FACULTIES = "RADICLE RHIZOME SEEK MORPH ERGOD HENSEL GROVE GENESIS AEGIS SPECTRAL ZOOM WITNESS GRAFT RENT CHORUS CHRONICLE".split()
ORIGIN = 0x5967676472617369


def check_receipts(run, folder):
    bad = []
    raw = [bytes.fromhex(x) for x in run["receipts"]]
    root = ORIGIN
    seen = set()
    for i, rec in enumerate(raw):
        words = struct.unpack("<8Q", rec)
        result, aux, epoch, own, rent, pt, bnd, probe, seq, fac, status, rel, flags, reserved = struct.unpack("<4Qq4I4BI", rec)
        h = root
        for j in (0, 1, 2, 4, 5, 6, 7):
            h = fold(h, words[j])
        root = own
        name = FACULTIES[fac - 1]
        seen.add(name)
        if h != own or seq != i or reserved or len(rec) != 64:
            bad.append(f"receipt {i}: chain")
        if status == 3 and (result or aux or rel != 5):
            bad.append(f"receipt {i}: a refusal carries data")
        if name in ("ZOOM", "RENT") and status != 3 and rent != (1024 - pt - 3 * bnd) * 8:
            bad.append(f"receipt {i}: rent")
        if name == "RENT" and (status != 2 or epoch != 2 or pt != 1024 or bnd):
            bad.append(f"receipt {i}: fallback")
        if rel == 3 and (name != "WITNESS" or status != 5):
            bad.append(f"receipt {i}: closure")
        if name == "ERGOD" and not flags & 1:
            bad.append(f"receipt {i}: missing non-crypto flag")
    if seen != set(FACULTIES) - {"CHRONICLE"}:
        bad.append(f"faculties seen: {sorted(seen)}")
    body = struct.pack("<8s3Q", b"YGGCHRN1", len(raw), ORIGIN, root) + b"".join(raw)
    if (folder / "yggdrasil.chronicle").read_bytes() != body + hashlib.sha256(body).digest():
        bad.append("snapshot file")
    return len(raw), bad


def main():
    folders = [Path(p) for p in sys.argv[1:]]
    if not folders:
        sys.exit(__doc__)
    texts = [(f / "yggdrasil_run_raw.json").read_bytes() for f in folders]
    if len(set(texts)) != 1:
        sys.exit("the runs differ")
    run = json.loads(texts[0])
    scenes = [(w, d, False) for w in ("Clustered", "Diffuse", "Duplicates", "All_Identical") for d in (8, 32, 64)] + [("Diffuse", 8, True)]
    checked, bad = 0, []

    def same(name, ours, theirs):
        nonlocal checked
        checked += 1
        if ours != theirs:
            bad.append(f"{name}: oracle {ours}, run {theirs}")

    with ProcessPoolExecutor(4) as pool:
        # big jobs first, so no worker is left with one at the end
        rows = [pool.submit(check_zoom, s) for s in sorted(scenes, key=lambda s: -s[1])]
        noise = [pool.submit(check_noise, b) for b in range(3)]
        plain = [pool.submit(f) for f in (check_nearest, check_number_maps, check_codes, check_closure, check_algebra, check_haar, check_summaries, check_chorus)]
        found = {}
        for job in plain:
            found.update(job.result())
        exact = found.pop("exact")
        for name, value in found.items():
            same(name, value, run[name])
        by_scene = {(r["world"], r["dim"]): r for r in run["zoom"]}
        for job, s in zip(rows, sorted(scenes, key=lambda s: -s[1])):
            row = job.result()
            if s[2]:
                same("wide_addresses", row["addresses"], run["wide_addresses"])
                same("wide_errs", row["errs"], run["wide_errs"])
                continue
            for name, value in row.items():
                same(f"zoom {s[0]} {s[1]}D {name}", value, by_scene[s[0], s[1]][name])
        for job in noise:
            b, got = job.result()
            for i, name in enumerate(("uep_distortion", "tmr_distortion", "uep_root_loss", "tmr_root_loss")):
                same(f"{name}[{b}]", got[i], run[name][b])
    # the measured means must agree with the exact expectation, and the exact numbers must favour the 43-bit code
    trials = run["uep_trials"]
    for b, percent in enumerate((2, 5, 8)):
        x = exact[percent]
        for code in ("uep", "tmr"):
            mean, second = x[code]
            spread = math.sqrt((second - mean * mean) / trials)
            checked += 1
            if abs(run[f"{code}_distortion"][b] / trials / 65536 - float(mean)) > 5 * spread:
                bad.append(f"{code} at {percent}%: measured mean is not near the exact one")
        checked += 1
        if not x["uep"][0] < x["tmr"][0]:
            bad.append(f"at {percent}% the 43-bit code is not better")
        print(f"EXACT_DISTORTION at {percent}%: uep43 {float(x['uep'][0]):.6f} tmr48 {float(x['tmr'][0]):.6f} ratio {float(x['tmr'][0] / x['uep'][0]):.2f} "
              f"root_loss uep43 {float(x['uep_root']):.6f} tmr48 {float(x['tmr_root']):.6f}")
    for name, value in run.items():  # every error counter in the file is zero
        if name.endswith(("_errs", "_viols", "_admitted", "leaks", "bad_frees", "warm_allocs", "_false_direct")):
            checked += 1
            if any(value) if isinstance(value, list) else value:
                bad.append(f"{name} = {value}")
        if name.startswith("yg_g"):
            same(name, True, value)
    receipts = 0
    for folder in folders:
        receipts, wrong = check_receipts(run, folder)
        bad += wrong
        checked += 1
    for line in bad:
        print("MISMATCH", line)
    print(f"YGGDRASIL_ORACLE checked={checked} receipts={receipts} mismatches={len(bad)}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
