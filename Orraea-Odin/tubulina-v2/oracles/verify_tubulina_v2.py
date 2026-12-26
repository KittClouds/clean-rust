"""Recomputes the results of a v2 gate run without the library. Python standard library only.

usage: verify_tubulina_v2.py tubulina_v2_run_raw.json tubulina_v2_snapshot.bin out.json
"""
import hashlib
import json
import struct
import sys
from fractions import Fraction
from functools import lru_cache
from itertools import combinations

M64 = (1 << 64) - 1
G = 0x9E3779B97F4A7C15
SEED = 0x5455425556320001
total = 0
bad = []


def same(got, want, what):
    global total
    total += 1
    if got != want:
        bad.append(f"{what}: got {str(got)[:120]}, want {str(want)[:120]}")


def mix(root, word):
    z = ((root ^ word) + G) & M64
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ (z >> 27)) * 0x94D049BB133111EB & M64
    return z ^ (z >> 31)


class Dice:
    def __init__(self, seed):
        self.s = seed

    def next(self):
        self.s = (self.s + G) & M64
        return mix(self.s, 0)

    def draw(self, below):
        return self.next() * below >> 64

    def lattice(self):
        return [self.next() for _ in range(13)]


def fingerprint(words):
    h = 0x5455425541300001  # the seed of a001
    for w in words:
        h = mix(h, w & M64)
    return h


def rotl(x, n):
    n %= 64
    return ((x << n) | (x >> (64 - n))) & M64


def old_rule(up, dn, lt, rt):
    return (up & lt) ^ (dn | rt) ^ up ^ rt


def new_rule(up, dn, lt, rt):
    return up ^ dn ^ (lt & rt)


def run(w, ticks, rule, order=(0, 1)):
    w = list(w)
    for _ in range(ticks):
        for g in order:
            for p in range(13):
                lt = w[p - 1] if p else rotl(w[12], 3)
                rt = w[p + 1] if p < 12 else rotl(w[0], 61)
                w[p] ^= rule(rotl(w[p], 63), rotl(w[p], 1), lt, rt) & (0x5555555555555555 << ((p + g) % 2))
    return w


def apart(a, b):
    return sum((x ^ y).bit_count() for x, y in zip(a, b))


def lattice(d):
    r, got = Dice(0x7B20001), [[], []]
    for _ in range(d["spread_16"]["states"]):
        a = r.lattice()
        p, z = r.draw(13), r.draw(64)
        b = list(a)
        b[p] ^= 1 << z
        for k, rule in enumerate((old_rule, new_rule)):
            got[k].append(apart(run(a, 16, rule), run(b, 16, rule)))
    s = d["spread_16"]
    same([sum(got[0]), sum(got[1]), min(got[0]), min(got[1]), sum(y > x for x, y in zip(*got))],
         [s["sum_a001"], s["sum_best"], s["lowest_a001"], s["lowest_best"], s["best_wins"]], "spread")


def note(w):
    places = [p * 64 + z for p in range(13) for z in range(64) if w[p] >> z & 1]
    x = 0
    for q in places:
        x ^= q
    return x | (len(places) & 1) << 10 | 1 << 11


def repair(d):
    start = Dice(0x7B2).lattice()
    same(d["repair_start"], start, "start of the repair")
    w, notes = list(start), []
    for t in range(65):
        notes.append(note(w))
        if t == 3:
            w[0] ^= 1
        if t == 40:
            w[12] ^= 1 << 63
        if t < 64:
            w = run(w, 1, new_rule)
    same(d["repair_notes"], notes, "notes")
    same(d["repair_damaged"], w, "damaged lattice")
    same(d["repair_healed"], run(start, 64, new_rule), "healed lattice")
    same(run(d["repair_healed"], 64, new_rule, (1, 0)), start, "way back")
    r = d["repair"]
    same([r["single_repaired"], r["several_repaired"], r["double_refused"], r["triple_refused"]], [3328, 500, 1000, 1000], "repairs")


def storm(islands, ticks):
    tip, cap, falling, marks, out = 42, 15, False, set(islands), 0
    for _ in range(ticks):
        if not falling:
            cap = max(0, cap - 3)
            falling = cap == 0
        else:
            low = max(2, tip - 6)
            hit = [z for z in marks if low <= z <= tip]
            tip = max(hit, default=low)
            if hit:
                marks.remove(tip)
                cap, falling = 6, False
        out += tip
    return out


def islands(d):
    s = d["islands"]
    score = {c: storm(c, 50) for c in combinations(range(4, 43, 2), 5)}
    best = max(score.values())
    same([len(score), storm((), 50), score[8, 16, 24, 32, 40], best], [s["layouts"], s["score_none"], s["score_every_8"], s["score_best"]], "islands")
    same(sum(v > s["score_every_8"] for v in score.values()), s["better_than_every_8"], "better layouts")
    same(score[tuple(z for z in range(64) if s["best"] >> z & 1)], best, "best layout")


def rush(r):
    tip = 48 + r.draw(17)
    tau = set()
    for _ in range(12):
        p = r.draw(13)
        tau.add((p, 1 + r.draw(tip - 1)))
    motors, taken = [], set()
    while len(motors) < 32:
        up = len(motors) < 16
        p, z = r.draw(13), r.draw(16)
        cell = (p, z if up else tip - 1 - z)
        if cell not in taken and not (up and cell in tau):
            taken.add(cell)
            motors.append([up, *cell])
    return tip, tau, motors


def drive(tip, tau, motors, look_up, look_down):
    at = {i: (p, z) for i, (_, p, z) in enumerate(motors)}
    cells = set(at.values())
    waiting = ticks = tick = side = moves = 0
    while at and tick < 400:
        moved = 0
        for i in sorted(at):
            p, z = at[i]
            up = motors[i][0]
            d = 1 if up else -1
            lanes = [(p, z + d), ((p + 1) % 13, z + d + 3 * (p == 12)), ((p - 1) % 13, z + d - 3 * (p == 0))]

            def closed(c):
                return not 0 <= c[1] < tip or c in tau
            if not 0 <= z + d < tip or up and all(map(closed, lanes)):
                cells.remove(at.pop(i))
                continue

            def free(c, look):
                n = 0
                while n < look and 0 <= c[1] + n * d < tip and (c[0], c[1] + n * d) not in cells and not (up and (c[0], c[1] + n * d) in tau):
                    n += 1
                return n
            look = look_up if up else look_down
            runs = [free(c, max(look, 1)) for c in lanes[:3 if look else 1]]
            if max(runs):
                k = runs.index(max(runs))
                cells.remove(at[i])
                at[i] = lanes[k]
                cells.add(at[i])
                moved += 1
                side += k > 0
        tick += 1
        waiting += len(at) - moved
        ticks += len(at)
        moves += moved
    return waiting, len(at), ticks, side, moves


def traffic(d):
    rows = d["traffic"]["rows_look_kinesin_look_dynein_waiting_stuck_ticks"]
    r, sums, first = Dice(3 << 32), [[0, 0, 0] for _ in rows], []
    for n in range(d["traffic"]["checked_first"]):
        scene = rush(r)
        for k, row in enumerate(rows):
            w = drive(*scene, row[0], row[1])
            sums[k] = [a + b for a, b in zip(sums[k], w)]
            if n < 3:
                first.append([32 - w[1] | w[1] << 16 | w[3] << 32, w[0], w[4] + w[0], 32])
    same(sums, d["traffic"]["sums_of_first"], "traffic")
    same([r[:4] for r in d["receipts"] if r[9] == 2 and r[10] != 6], first, "traffic receipts")


def times_zeta(x, k):
    for _ in range(k % 8):
        x = (-x[3], x[0], x[1], x[2])
    return x


def root2(x, n):
    x = tuple(c << (n // 2) for c in x)
    return (x[1] - x[3], x[0] + x[2], x[1] + x[3], x[2] - x[0]) if n % 2 else x


def walk(d):
    for row in d["long_walks"]:
        w = {(q, s): (0, 0, 0, 0) for q in range(13) for s in (-1, 1)}
        w[6, -1] = w[6, 1] = (1, 0, 0, 0)
        for _ in range(row["steps"]):
            new = {}
            for q in range(13):
                a, b = w[q, -1], w[q, 1]
                new[(q - 1) % 13, -1] = times_zeta(tuple(x + y for x, y in zip(a, b)), -row["seam"] if q == 0 else 0)
                new[(q + 1) % 13, 1] = times_zeta(tuple(x - y for x, y in zip(a, b)), row["seam"] if q == 12 else 0)
            w = new
        for i, x in enumerate(row["amps"]):
            same(root2(tuple(x), row["steps"] + 1 - row["sde"]), w[i // 2, 1 if i % 2 else -1], f"walk {row['seam']} amplitude {i}")
        same(max(abs(c) for x in row["amps"] for c in x), row["largest"], "largest coefficient")
    for u, v, sign in d["signs"]:
        a, b = u * abs(u), -2 * v * abs(v)
        same(sign, (a > b) - (a < b), "sign")


def routes(d):
    for seam, lost, route, z in d["routes"]:
        phase = seam % 4
        same([route, z], [0, 48] if lost else [1 + phase, 15 + 8 * phase], "route")


def models(d):
    r, good = Dice(0x7B20005), [0] * 4
    for _ in range(d["recall"]["trials"]):
        value = r.next() >> 58
        copies = [sum((value & 1 << k) * ((r.next() >> 32) * 100 >> 32 >= 15) for k in range(6)) for _ in range(4)]
        a, b, c, e = copies
        for i, x in enumerate((a, a & b | a & c | b & c, a | b | c, a | b | c | e)):
            good[i] += x == value
    q = d["recall"]
    same(good, [q["raw"], q["voted"], q["any_of_3"], q["any_of_4"]], "recall")
    keep = 1 - Fraction(15, 100) ** 3
    same(round(10000 * ((1 + keep) / 2) ** 6), 9899, "expected recall")
    for gain, any3, vote in d["bit_errors"]:
        out = []
        for need in (1, 2):
            wrong = Fraction(0)
            for bits in range(8):
                n = bits.bit_count()
                lost, made = Fraction(15, 100), Fraction(gain, 100)
                wrong += (1 - lost) ** n * lost ** (3 - n) * (n < need) + made**n * (1 - made) ** (3 - n) * (n >= need)
            out.append(wrong * 10**6)
        same([any3, vote], out, "bit error")
    for pump, share, *e in d["condensate"]:
        x = [16 << 20] * 8
        for _ in range(120):
            x = [v + (pump << 20) for v in x]
            for k in range(1, 8):
                m = min(x[0] * x[k] >> 30, x[k])
                x[0], x[k] = x[0] + m, x[k] - m
            x = [v - (v >> (2 if k else 3)) for k, v in enumerate(x)]
        same(e, x, f"condensate {pump}")
        same(share, (20000 * x[0] + sum(x)) // (2 * sum(x)), "share")


def seam(d):
    for row in d["seam_modes"]:
        b, s = row["bonds"], row["seam"]
        psi = [complex(*x) for x in row["mode"]]
        assert max(abs(x) for x in psi) < 1 << 40  # so the products below are exact in floating point
        for j in range(13):
            before = psi[j - 1] * (b[j - 1] if j else 1j * -s)
            after = psi[(j + 1) % 13] * (b[j] if j < 12 else 1j * s)
            if j == 0:
                before = psi[12] * (-1j * s)
            same(before + after, 0, "zero mode")
        same(any(psi), True, "the mode is not empty")
    same(list(d["seam_counts"].values()), [1000, 1000, 1000], "rings")


def receipts(d, blob):
    root, body = SEED, b""
    for i, r in enumerate(d["receipts"]):
        res, aux, num, den, epoch, got, tip, cap, act, organ, status, version, flags, ops, magic = r
        h = mix(root, i + 1)
        for word in (tip | cap << 8 | act << 16 | organ << 24 | status << 32 | version << 40 | flags << 48, ops | magic << 32, res, aux, num & M64, den & M64):
            h = mix(h, word)
        same([epoch, got, magic, version, flags], [i + 1, h, 0x54554231, 1, 0], f"receipt {i}")
        root = h
        body += struct.pack("<QQqqQQBBBBBBHII", *r)
    head = struct.pack("<IIQQQ", 0x54554331, 1, len(d["receipts"]), SEED, root) + bytes(32)
    same(blob == head + body + hashlib.sha256(head + body).digest(), True, "snapshot")
    ok = [r for r in d["receipts"] if r[10] < 6]
    same([r[:4] for r in ok if r[9] == 0], [[fingerprint(d["repair_healed"]), 40 << 16 | 12 << 8 | 63, 2, 64]], "repair receipt")
    same([r[:2] for r in ok if r[9] == 3][4:], [x[2:] for x in d["routes"]], "route receipts")
    same([r[:4] for r in ok if r[9] == 4], [[d["recall"]["any_of_3"], d["recall"]["any_of_4"], d["recall"]["any_of_3"], 10000]], "recall receipt")
    same([r[:4] for r in ok if r[9] == 5], [[fingerprint(e), p, e[0], sum(e)] for p, _, *e in d["condensate"]], "condensate receipts")
    same([r[:4] for r in ok if r[9] == 7], [[0, abs(m[12][0]), m[0][0], m[12][0]] for m in (x["mode"] for x in d["seam_modes"])], "seam receipts")


raw, snap, out = sys.argv[1:4]
d = json.load(open(raw, encoding="utf-8"))
same(d["seed"], SEED, "seed")
for part in (lattice, repair, islands, traffic, walk, routes, models, seam):
    part(d)
receipts(d, open(snap, "rb").read())
json.dump({"total": total, "mismatches": len(bad), "first": bad[:5]}, open(out, "w", encoding="utf-8", newline="\n"), indent=1)
print("PASS" if not bad else "FAIL", total, "comparisons,", len(bad), "mismatches", bad[:5])
sys.exit(bool(bad))
