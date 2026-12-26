"""Works out the results of a run again, with other methods. Python standard library only.

usage: verify_holotsugi.py run.json out.json
"""
import json
import sys
from multiprocessing import Pool

M64 = (1 << 64) - 1
AT = lambda x, y: x % 8 + 8 * (y % 8)
TS = [(AT(x - 1, y), AT(x, y), AT(x + 1, y), AT(x, y + 1)) for y in range(8) for x in range(8)]
MASK = [sum(1 << c for c in t) for t in TS]
MINE = [[i for i, t in enumerate(TS) if c in t] for c in range(64)]


def all_sheets():
    """Every solution of the 64 equations, by elimination."""
    rows = {}
    for m in MASK:
        for top in sorted(rows, reverse=True):
            if m >> top & 1:
                m ^= rows[top]
        if m:
            rows[m.bit_length() - 1] = m
    free = [c for c in range(64) if c not in rows]
    out = []
    for pick in range(1 << len(free)):
        w = sum(1 << c for i, c in enumerate(free) if pick >> i & 1)
        for top in sorted(rows):  # each row then depends on lower cells only
            if (w & rows[top] & ~(1 << top)).bit_count() & 1:
                w |= 1 << top
        out.append(w)
    return out


def smallest_stuck():
    """Fewest lost cells that cannot regrow, by walking round the sheet row by row and adding up the cells."""
    def after(a):
        out = [0]
        for x in range(8):
            n = sum(a >> (x + d) % 8 & 1 for d in (-1, 0, 1))
            out = [b | s << x for b in out for s in ((0,) if n == 0 else (1,) if n == 1 else (0, 1))]
        return out
    then = [after(a) for a in range(256)]
    best = 999
    for start in range(1, 256):
        cost = {start: 0}
        for _ in range(8):
            new = {}
            for a, c in cost.items():
                for b in then[a]:
                    v = c + b.bit_count()
                    if v < new.get(b, 999):
                        new[b] = v
            cost = new
        best = min(best, cost.get(start, 999))
    return best


class Dice:
    def __init__(self, s):
        self.s = s

    def next(self):
        self.s = self.s + 0x9E3779B97F4A7C15 & M64
        z = self.s
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
        return z ^ z >> 31

    def some(self, n, bar=0):
        w = 0
        while w.bit_count() < n:
            w |= (1 << (self.next() & 63)) & ~bar
        return w


def regrow(w, lost):
    """One T after another, in no beat; the end must be the same."""
    todo = set(range(64))
    w &= ~lost
    while todo:
        i = todo.pop()
        gone = MASK[i] & lost
        if gone and gone & gone - 1 == 0:
            if (w & MASK[i]).bit_count() & 1:
                w |= gone
            lost ^= gone
            todo.update(MINE[gone.bit_length() - 1])
    return w, lost


def doubt(w):
    bad = [(w & m).bit_count() & 1 for m in MASK]
    if not any(bad):
        return w, True
    votes = [sum(bad[i] for i in ts) for ts in MINE]
    for bar in (4, 3, 2):
        lost = sum(1 << c for c in range(64) if votes[c] >= bar)
        # the beats matter here, because the Ts may contradict each other
        x, gone = w & ~lost, lost
        while gone:
            say = {}
            for i, m in enumerate(MASK):
                g = m & gone
                if g and g & g - 1 == 0:
                    say[g] = say.get(g, 0) | (x & m).bit_count() & 1
            if not say:
                break
            for g, v in say.items():
                gone ^= g
                x |= g * v
        if lost and not gone and not any((x & m).bit_count() & 1 for m in MASK):
            return x, True
    return w, False


def copies(wrong, lost):
    for x in range(8):
        col = [8 * y + x for y in range(8) if not lost >> (8 * y + x) & 1]
        if 2 * sum(wrong >> c & 1 for c in col) >= len(col):
            return False
    return True


def lost_row(i, n):
    r, a, b, c = Dice(0x48540001 + (i << 32)), 0, 0, 0
    for _ in range(10000):
        r.next()
        gone = r.some(n)
        r.next()
        a += regrow(0, gone)[1] == 0
        b += not any(w & ~gone == 0 for w in WORDS)
        c += copies(0, gone)
    return [n, a, b, c]


def wrong_row(i, n):
    r, t = Dice(0x48540002 + (i << 32)), [0] * 5
    for _ in range(10000):
        r.next()
        w = r.some(n)
        m, sound = doubt(w)
        t[0] += sound and m == 0
        t[1] += sound and m != 0
        other = min([(w ^ x).bit_count() for x in WORDS])  # sheet 0 is the truth, n cells away
        t[2] += n < other
        t[3] += n >= other and [(w ^ x).bit_count() for x in WORDS].count(other) + (n == other) == 1
        t[4] += copies(w, 0)
    return [n, *map(int, t)]


def both_row(i, bad, gone):
    r, a, b = Dice(0x48540003 + (i << 32)), 0, 0
    for _ in range(2000):
        r.next()
        l = r.some(gone)
        w = r.some(bad, l)
        r.next()
        a += all(((w ^ x) & ~l).bit_count() > bad for x in WORDS)
        b += copies(w, l)
    return [bad, gone, a, b]


def few_wrong(_, n):
    all_ = [1] if n == 1 else [1 | 1 << p for p in range(1, 64)] if n == 2 else [1 | 1 << p | 1 << q for p in range(1, 64) for q in range(p + 1, 64)]
    return [n, len(all_), sum(doubt(w) == (0, True) for w in all_)]


RUN = json.load(open(sys.argv[1], encoding="utf-8"))
SHEETS = {w & 255: w for w in all_sheets()}
WORDS = [w for w in SHEETS.values() if w]


def main():
    bad, n = [], 0

    def same(got, want, what):
        nonlocal n
        n += 1
        if got != want:
            bad.append(f"{what}: run {str(got)[:90]}, here {str(want)[:90]}")

    same(len(SHEETS), 256, "number of sheets")
    for v in range(256):
        same(RUN["sheets"][v], SHEETS[v], f"sheet {v}")
    weights = {}
    for w in SHEETS.values():
        weights[w.bit_count()] = weights.get(w.bit_count(), 0) + 1
    same(RUN["weights"], [list(x) for x in sorted(weights.items())], "weights")
    same(RUN["stuck"]["up_to"] + 1, smallest_stuck(), "smallest loss that stays")
    e = RUN["stuck"]["example_of_24"]
    same([e.bit_count(), any((e & m).bit_count() == 1 for m in MASK)], [24, False], "example")
    same(RUN["eight"], [SHEETS[c] for c in b"KINTSUGI"], "eight sheets")
    same(RUN["cells_that_carry_a_bit"], min(SHEETS[1 << i].bit_count() for i in range(8)), "cells of a bit")
    t = RUN["tie_of_12"]
    same(t.bit_count(), 12, "tie")
    same(min((t ^ x).bit_count() for x in WORDS), 12, "tie")
    for h in range(1, 9):
        for w in range(1, 9):
            hole = sum(1 << AT(x, y) for y in range(h) for x in range(w))
            same(RUN["holes"][8 * h + w - 9] > 0, regrow(0, hole)[1] == 0, f"hole {w} x {h}")
    with Pool(6) as pool:
        jobs = [(k, row, pool.apply_async(f, (i, *row[:args]))) for k, f, args in (
            ("wrong", wrong_row, 1), ("lost", lost_row, 1), ("both", both_row, 2), ("all_wrong", few_wrong, 1))
            for i, row in enumerate(RUN[k])]
        for k, row, j in jobs:
            same(row, j.get(), k)
    json.dump({"comparisons": n, "mismatches": len(bad), "first": bad[:5]}, open(sys.argv[2], "w", encoding="utf-8", newline="\n"), indent=1)
    print("PASS" if not bad else "FAIL", n, "comparisons,", len(bad), "mismatches", bad[:3])
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
