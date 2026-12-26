"""Checks the Theseus results by other means. usage: check_theseus.py results [workers]

- which votes heal: hulls clipped against each other in exact fractions, and holes closed on numpy arrays
- small machines: every cell simulated one by one as whole numbers (no bit tricks), with the failure draws redone from the
  definition; wrong cells compared at every tick
- how long votes last and how far they heal: fresh failures from numpy's own generator, below and above each limit
- the long numbers: compared with Python's 2 ** n
"""
import json
import pathlib
import sys
from concurrent.futures import ProcessPoolExecutor
from fractions import Fraction
from itertools import combinations

import numpy as np

checks, bad = 0, []


def want(ok, what):
    global checks
    checks += 1
    if not ok:
        bad.append(what)


# ---- hulls

def hull(points):
    points = sorted(set(points))
    if len(points) <= 2:
        return points

    def half(ps):
        out = []
        for p in ps:
            while len(out) > 1 and (out[-1][0] - out[-2][0]) * (p[1] - out[-2][1]) - (out[-1][1] - out[-2][1]) * (p[0] - out[-2][0]) <= 0:
                out.pop()
            out.append(p)
        return out
    return half(points)[:-1] + half(points[::-1])[:-1]


def clip(poly, a, b):
    """The part of a convex polygon on the left of the line a -> b (edge included)."""
    side = lambda p: (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
    out = []
    for i, p in enumerate(poly):
        q = poly[(i + 1) % len(poly)]
        sp, sq = side(p), side(q)
        if sp >= 0:
            out.append(p)
        if sp * sq < 0:
            t = Fraction(sp) / (sp - sq)
            out.append((p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])))
    return hull(out)


def meet(poly, other):
    if len(other) == 1:
        (x, y), other = other[0], None
        for a, b in (((x, y), (x + 1, y)), ((x + 1, y), (x, y)), ((x, y), (x, y + 1)), ((x, y + 1), (x, y))):
            poly = clip(poly, a, b)
        return poly
    if len(other) == 2:  # a segment: both sides of its line, then its two ends
        a, b = other
        dx, dy = b[0] - a[0], b[1] - a[1]
        for p, q in ((a, b), (b, a), ((a[0], a[1]), (a[0] + dy, a[1] - dx)), ((b[0], b[1]), (b[0] - dy, b[1] + dx))):
            poly = clip(poly, p, q)
        return poly
    for i, a in enumerate(other):
        poly = clip(poly, a, other[(i + 1) % len(other)])
    return poly


def erodes(ask):
    poly = [(Fraction(-50), Fraction(-50)), (Fraction(50), Fraction(-50)), (Fraction(50), Fraction(50)), (Fraction(-50), Fraction(50))]
    for s in combinations([tuple(a) for a in ask], (len(ask) + 1) // 2):
        poly = meet(poly, hull(list(s)))
        if not poly:
            return True
    return False


# ---- cells as whole numbers; axis -2 is the row, axis -1 the column

def majority(planes, ask):
    lit = sum(np.roll(planes, (-dy, -dx), (-2, -1)).astype(np.int16) for dx, dy in ask)
    return (2 * lit > len(ask)).astype(np.uint8)


def closes(ask, w, h, side, limit, columns=None):
    a = np.zeros((h, w), np.uint8)
    a[:side, :side if columns is None else columns] = 1
    for t in range(limit + 1):
        if not a.any():
            return t
        a = majority(a, ask)
    return -1


M64 = (1 << 64) - 1


def words(seed):
    while True:
        seed = (seed + 0x9E3779B97F4A7C15) & M64
        z = seed
        z = ((z ^ z >> 30) * 0xBF58476D1CE4E5B9) & M64
        z = ((z ^ z >> 27) * 0x94D049BB133111EB) & M64
        yield z ^ z >> 31


def chance(rng, p):
    """Bit i is set when a 16-bit binary fraction drawn for it is below p; nothing is drawn before the lowest set bit of p."""
    out = 0
    for i in range(16):
        if p >> i & 1:
            out |= next(rng)
        elif out:
            out &= next(rng)
    return out


def cells(word, w):
    return np.array([word >> i & 1 for i in range(w)], np.uint8)


def right_answer(program, now):
    if program == "Double":
        return [int(c) for c in str(2 * int("".join(map(str, now[::-1])))).zfill(len(now))[::-1][:len(now)]]
    n = len(now)
    return [{(1, 1, 1): 0, (1, 1, 0): 1, (1, 0, 1): 1, (1, 0, 0): 0, (0, 1, 1): 1, (0, 1, 0): 1, (0, 0, 1): 1, (0, 0, 0): 0}[now[i - 1], now[i], now[(i + 1) % n]] for i in range(n)]


def replay(args):
    c, ask = args
    program, w, h, places = c["program"], c["w"], c["h"], c["places"]
    bits = 4 if program == "Double" else 1
    truth = list(c["start"])
    sheet = np.array([[[[t >> b & 1] * w] * h for b in range(bits)] for t in truth], np.uint8)
    rng, p, wrong = words(c["seed"]), c["p"] * 65536 // 10000, []
    for _ in c["wrong"]:
        v = majority(sheet, ask)
        if program == "Double":
            digit = sum(v[:, b].astype(int) << b for b in range(4))
            carry = np.zeros_like(digit)
            carry[1:] = digit[:-1] >= 5
            # what the machine writes for the six patterns that are not digits is its own choice; d - 5 in three bits
            new = np.where(digit >= 5, (digit - 5 & 7) * 2, digit * 2) + carry
            sheet = np.stack([(new >> b & 1).astype(np.uint8) for b in range(4)], 1)
        else:
            left, mid, right = np.roll(v, 1, 0), v, np.roll(v, -1, 0)
            sheet = (110 >> (left * 4 + mid * 2 + right) & 1).astype(np.uint8)
        truth = right_answer(program, truth)
        for x in range(places):
            for y in range(h):
                hit = chance(rng, p) & (1 << w) - 1
                if not hit:
                    continue
                for b in range(bits):
                    if c["harm"] == "Noise":
                        new = cells(next(rng), w)
                    else:
                        new = np.full(w, 0 if c["harm"] == "Dark" else 1 - (truth[x] >> b & 1), np.uint8)
                    sheet[x, b, y] = np.where(cells(hit, w), new, sheet[x, b, y])
        value = sum(sheet[:, b].astype(int) << b for b in range(bits))
        wrong.append(int((value != np.array(truth)[:, None, None]).sum()))
    read = [sum(int(2 * int(sheet[x, b].sum()) > w * h) << b for b in range(bits)) for x in range(places)]
    return wrong == c["wrong"], read == c["read"]


def lives(args):
    """The worst case with failures drawn by numpy, on the sheets the limit is defined on: still mostly right after the ticks?"""
    ask, uses, p, ticks, seed = args
    rng = np.random.default_rng(seed)
    a = np.zeros((16, 64, 64), np.uint8)
    for _ in range(ticks):
        v = majority(a, ask)
        a = v | np.roll(v, 1, 0) if uses > 1 else v
        if uses > 2:
            a = a | np.roll(v, -1, 0)
        a |= rng.random(a.shape, np.float32) < p / 10000
        if (a.mean((1, 2)) > .5).any():
            return False
    return True


def heals(args):
    """A hole of 24 x 24 struck in sheets of 64 x 64, failures drawn by numpy: do the struck and the spared twin agree again?"""
    ask, uses, p, seed = args
    rng = np.random.default_rng(seed)
    a = np.zeros((2, 8, 64, 64), np.uint8)
    for t in range(321):
        if t == 20:
            a[0, :, 20:44, 20:44] = 1
        if t > 20 and (a[0] == a[1]).all():
            return True
        v = majority(a, ask)
        a = v | np.roll(v, 1, 1) if uses > 1 else v
        if uses > 2:
            a = a | np.roll(v, -1, 1)
        a |= rng.random(a.shape[1:], np.float32) < p / 10000
    return False


def main():
    d = pathlib.Path(sys.argv[1])
    load = lambda n: json.loads((d / n).read_text(encoding="utf-8"))
    pool = ProcessPoolExecutor(int(sys.argv[2]) if len(sys.argv) > 2 else 6)
    votes = load("votes.json")["votes"]
    named = {v["name"]: v for v in votes if v["name"]}
    small = [v for v in votes if v["n"] <= 9]
    want({n: sum(1 for v in votes if not v["name"] and v["n"] == n) for n in (3, 5, 7, 9)} == {3: 10, 5: 21, 7: 8, 9: 1}, "number of shapes")
    turned = set()
    for v in votes:
        if not v["name"]:
            for flip in range(8):
                pts = [(-x if flip & 1 else x, -y if flip & 2 else y) for x, y in v["ask"]]
                pts = [(y, x) if flip & 4 else (x, y) for x, y in pts]
                mx, my = min(x for x, _ in pts), min(y for _, y in pts)
                turned.add(tuple(sorted((x - mx, y - my) for x, y in pts)))
    every = {tuple(sorted((x - min(q[0] for q in s), y - min(q[1] for q in s)) for x, y in s)) for n in (3, 5, 7, 9) for s in combinations([(x, y) for x in range(3) for y in range(3)], n)}
    want(turned == every, "the shapes cover every vote of the window")
    for v, e in zip(small, pool.map(erodes, [v["ask"] for v in small])):
        want(e == v["eroder"], f"eroder {v['ask']}")
    for side, key, limit in ((12, "closes12", 400), (24, "closes24", 800)):
        for v, t in zip(votes, pool.map(closes, *zip(*[(v["ask"], 64, 64, side, limit) for v in votes]))):
            want(t == v[key], f"hole {side} {v['ask']}: {t} {v[key]}")
    holes = load("holes.json")["healers"]
    jobs = [(named[h["name"]]["ask"], 32, 32, s, 300) for h in holes for s in range(1, 32)]
    for (ask, _, _, s, _), t, w in zip(jobs, pool.map(closes, *zip(*jobs), chunksize=8), [t for h in holes for t in h["closes"]]):
        want(t == w or w > 300, f"hole of {s} on 32: {t} {w}")
    for h in holes:
        ask = named[h["name"]]["ask"]
        for key, swap in (("thinnest_row_band_that_stays", False), ("thinnest_column_band_that_stays", True)):
            asked = [(y, x) if swap else (x, y) for x, y in ask]
            k = h[key]
            want(k == 32 or closes(asked, 32, 32, k, 400, 32) == -1, f"{h['name']} {key} stays")
            want(k == 1 or closes(asked, 32, 32, k - 1, 2560, 32) >= 0, f"{h['name']} {key} one less closes")
    cases = load("cases.json")["cases"]
    for c, (a, b) in zip(cases, pool.map(replay, [(c, named[c["healer"]]["ask"]) for c in cases])):
        want(a, f"wrong cells {c['program']} {c['healer']} {c['harm']}")
        want(b, f"reading {c['program']} {c['healer']} {c['harm']}")
    probes = []
    for name in ("Classic", "Tee", "Great"):
        for uses in (1, 2, 3):
            limit = named[name]["lasts"][uses - 1]
            # the big vote is slow here, so below its limit it is followed for 300 ticks only
            probes += [(name, uses, limit * 85 // 100, True, 300 if name == "Great" else 1500), (name, uses, limit * 125 // 100, False, 1500)]
    for (name, uses, p, alive, _), got in zip(probes, pool.map(lives, [(named[n]["ask"], u, p, t, i) for i, (n, u, p, _, t) in enumerate(probes)])):
        want(got == alive, f"{name} with {uses} votes at {p}: alive {got}")
    probes = []
    for name in ("Classic", "Tee", "Great"):
        for uses in (1, 2, 3):
            limit = named[name]["heals"][uses - 1]
            probes += [(name, uses, limit * f // 100, ok, k) for k in range(3) for f, ok in ((80, True), (150, False))]
    probes += [(name, 2, p, False, 0) for name in ("Cross", "Block") for p in (0, 100, 300)]
    for (name, uses, p, ok, _), got in zip(probes, pool.map(heals, [(named[n]["ask"], u, p, 100 + i) for i, (n, u, p, _, _) in enumerate(probes)])):
        want(got == ok, f"{name} with {uses} votes at {p}: heals {got}")
    want(all(max(v["heals"]) == -1 for v in votes if not v["eroder"]), "a vote that is no eroder heals")
    for r in load("long.json")["long"]:
        want(int(r["number"]) == 2 ** r["ticks"], f"2 ** {r['ticks']}")
        cells_ = r["places"] * r["side"] ** 2 * r["ticks"]
        want(abs(r["failures"] / cells_ - (r["p"] * 65536 // 10000) / 65536) < 1e-3, f"failures of 2 ** {r['ticks']}")
    for r in load("runs.json")["runs"]:
        want(r["right"] == (r["first_wrong"] == 0) and (r["ran"] == r["ticks"] or r["first_wrong"] == r["ran"]), f"run {r}")
    pool.shutdown()
    for b in bad[:20]:
        print("MISMATCH", b)
    print(f"PYTHON_CHECKS={checks} MISMATCHES={len(bad)}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
