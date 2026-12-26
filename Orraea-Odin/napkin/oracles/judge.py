"""Judge of the sweep. The predicted numbers are copied from PREDICTIONS.md; the exact figures are worked out here a second
time from the description there, sharing no code with the Odin or GLSL side."""
import itertools, json, math, random, sys
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from fractions import Fraction as F
from math import comb

SIZE = [(7, 3, 7), (8, 4, 14), (13, 4, 13)]
LINES = [(i, (i + 1) % 7, (i + 3) % 7) for i in range(7)]
SPOT = [(0, 0, 2, 0, 2, 0), (0, 1, 2, 1, 1, 0), (1, 2, 2, 0, 3, 1), (2, 0, 2, 1, 2, 1), (1, 0, 3, 0, 2, 1), (0, 2, 3, 1, 1, 1), (2, 1, 2, 0, 1, 0), (1, 1, 2, 1, 3, 0)]


def cover(size, wiring, m):
    v, k, u = SIZE[size]
    if wiring == 2:
        return 100 * (1 - (1 - comb(k, m) / comb(v, m)) ** u)
    if wiring == 1:
        units = [{(i + s) % v for s in range(k)} for i in range(u)]
    elif size == 1:
        units = [set(q) for q in itertools.combinations(range(8), 4) if q[0] ^ q[1] ^ q[2] ^ q[3] == 0]
        assert len(units) == 14
    else:
        base = [(0, 1, 3), None, (0, 1, 3, 9)][size]
        units = [{(i + s) % v for s in base} for i in range(u)]
    hit = sum(any(set(q) <= x for x in units) for q in itertools.combinations(range(v), m))
    return 100 * hit / comb(v, m)


def heals(law, start):
    """The true picture is all zeros; the law is linear, so every other picture behaves the same."""
    now = list(start)
    for _ in range(12):
        new = list(now)
        for i in range(7):
            votes = [] if now[i] is None else [now[i]]
            if law == 0:
                for ln in LINES:
                    if i in ln:
                        a, b = (now[j] for j in ln if j != i)
                        if a is not None and b is not None:
                            votes.append(a ^ b)
            else:
                votes += [now[j] for j in range(7) if j != i and j % 3 == i % 3 and now[j] is not None]
            if votes:
                top = max(votes.count(x) for x in votes)
                lead = {x for x in votes if votes.count(x) == top}
                if len(lead) == 1:
                    new[i] = lead.pop()
        if new == now:
            break
        now = new
    return now == [0] * 7


def exact_heal(law, bits, lost, wrong):
    wrong = min(wrong, 7 - lost)
    if (2 ** bits - 1) ** wrong > 4000:
        return None
    ok = n = 0
    for gone in itertools.combinations(range(7), lost):
        rest = [i for i in range(7) if i not in gone]
        for bad in itertools.combinations(rest, wrong):
            for d in itertools.product(range(1, 2 ** bits), repeat=wrong):
                s = [0] * 7
                for g in gone:
                    s[g] = None
                for b, x in zip(bad, d):
                    s[b] = x
                ok += heals(law, s)
                n += 1
    return 100 * ok / n


def noisy(size, wiring, m, fn, q, n, trials):
    v, k, u = SIZE[size]
    good, rng = 0, random.Random(str((20261224, size, wiring, m, fn, q, n)))
    for _ in range(trials):
        if wiring == 2:
            units = [rng.sample(range(v), k) for _ in range(u)]
        elif wiring == 1:
            units = [[(i + s) % v for s in range(k)] for i in range(u)]
        elif size == 1:
            units = [q4 for q4 in itertools.combinations(range(8), 4) if q4[0] ^ q4[1] ^ q4[2] ^ q4[3] == 0]
        else:
            units = [[(i + s) % v for s in ((0, 1, 3), 0, (0, 1, 3, 9))[size]] for i in range(u)]
        x = [rng.getrandbits(n) for _ in range(2 * v)]
        want = tuple(sorted(2 * a + rng.randrange(2) for a in rng.sample(range(v), m)))
        full = (1 << n) - 1
        y = full if fn else 0
        for c in want:
            y = y & x[c] if fn else y ^ x[c]
        for i in range(n):
            if rng.random() < q / 8:
                y ^= 1 << i
        best, pick, tab = -1, None, None
        for g in {tuple(sorted(c)) for un in units for c in itertools.combinations(un, m)}:
            for bits in itertools.product(range(2), repeat=m):
                ch = tuple(2 * a + b for a, b in zip(g, bits))
                score, t = 0, []
                for cell in itertools.product(range(2), repeat=m):
                    a = full
                    for c, on in zip(ch, cell):
                        a &= x[c] if on else full ^ x[c]
                    o, al = (a & y).bit_count(), a.bit_count()
                    score += max(o, al - o)
                    t.append(2 * o > al)
                if score > best:
                    best, pick, tab = score, ch, t
        goal = [all(c) if fn else sum(c) % 2 == 1 for c in itertools.product(range(2), repeat=m)]
        good += pick == want and tab == goal
    return 100 * good / trials


def main():
    rows = {}
    TRIALS = int(sys.argv[3]) if len(sys.argv) > 3 else 700
    for line in open(sys.argv[1]).read().splitlines()[1:]:
        p = line.split("\t")
        rows[(p[0],) + tuple(map(int, p[1:7]))] = tuple(map(int, p[7:]))
    assert len(rows) == 820
    W = {r[4] for r in rows.values()}
    assert len(W) == 1
    W = W.pop()
    out, failed = {"worlds_per_cell": W, "worlds": W * 820}, []


    def share(*key):
        r = rows[key + (0,) * (7 - len(key))]
        return 100 * r[0] / r[4]


    def say(name, ok, text):
        print(("HELD   " if ok else "WRONG  ") + name + "  " + text)
        out[name] = {"held": bool(ok), "note": text}
        if not ok:
            failed.append(name)


    # --- exact figures -----------------------------------------------------------------------------------------------------
    PRED_A = {(0, 2): (100, 66.67, 66.01), (0, 3): (20, 20, 18.36), (1, 2): (100, 85.71, 96.58),
              (1, 3): (100, 42.86, 64.57), (2, 2): (100, 50, 64.67), (2, 3): (18.18, 13.64, 16.73)}
    worst = worst_exact = 0
    for (size, m), p in PRED_A.items():
        for wiring in range(3):
            got = share("WIRING", size, wiring, m - 2, 0, 0, 2)
            worst = max(worst, abs(got - p[wiring]))
            worst_exact = max(worst_exact, abs(got - cover(size, wiring, m)))
            print(f"   A1 size {size} m {m} wiring {wiring}: predicted {p[wiring]:6.2f}  exact {cover(size, wiring, m):6.2f}  swept {got:6.2f}")
    say("A1", worst <= 0.3, f"largest distance to the prediction {worst:.3f} points, to the exact figure {worst_exact:.3f}")
    gap = max(abs(share("WIRING", s, w, m, 0, 0, 2) - share("WIRING", s, w, m, 1, 0, 2)) for s in range(3) for w in range(3) for m in range(2))
    say("A2", gap <= 0.3, f"XOR against AND, largest distance {gap:.3f} points")
    bad = sum(r[2] for k, r in rows.items() if k[0] in ("WIRING", "ECHO"))
    say("A3", bad == 0, f"{bad} uncovered targets solved")


    def given(*k):
        r = rows[k]
        return 100 * r[0] / r[1]


    spread = []
    for s, m, f, q, n in itertools.product(range(3), range(2), range(2), range(4), range(3)):
        g = [given("WIRING", s, w, m, f, q, n) for w in range(3)]
        spread.append((max(g) - min(g), (s, m, f, q, n), [round(x, 2) for x in g]))
    spread.sort(reverse=True)
    over = [x for x in spread if x[0] > 5]
    say("A4", not over, f"{len(over)} of {len(spread)} settings apart by more than 5 points; largest {spread[0]}")
    for x in spread[:8]:
        print("   A4", x)
    out["A4_spread"] = spread

    ring_b = [F(200, 3), 50, 40]
    worst = 0
    for z in range(3):
        for t in range(2):
            for u, p in ((0, F(100)), (1, F(ring_b[z]))):
                p = float(p / (2 if t else 1))
                got = share("ECHO", z, u, t, 0, 2)
                worst = max(worst, abs(got - p))
                print(f"   B1 cycle {z} unit {u} open {t}: predicted {p:6.2f}  swept {got:6.2f}")
    say("B1", worst <= 0.3, f"largest distance {worst:.3f} points")

    # --- healing, every case ------------------------------------------------------------------------------------------------
    worst, sure, done = 0, 0, 0
    table = {}
    CASES = list(itertools.product(range(2), range(4), range(7), range(4)))
    pool = ProcessPoolExecutor(8)
    exact = [pool.submit(exact_heal, a, [1, 2, 4, 8][b], c, d) for a, b, c, d in CASES]
    own = [pool.submit(noisy, s, w, m, f, q, [64, 256, 512][n], TRIALS) for s, w, m, f, q, n in SPOT]
    for (law, b, lost, wrong), job in zip(CASES, exact):
        got = share("HEAL", law, b, lost, wrong)
        table[(law, b, lost, wrong)] = got
        e = job.result()
        if e is not None:
            sd = 100 * math.sqrt(max(e / 100 * (1 - e / 100), 1e-12) / W)
            worst = max(worst, abs(got - e))
            sure = max(sure, abs(got - e) / max(sd, 1e-3))
            done += 1
    print(f"   C exact: {done} of 224 cells worked out completely, largest distance {worst:.3f} points, {sure:.1f} standard errors")
    out["C_exact"] = {"cells": done, "largest": worst, "sigmas": sure}
    if worst > 0.3:
        failed.append("C_exact")
    pf, pc = [100, 100, 100, 100, 80, 0, 0], [100, 100, 90.48, 68.57, 34.29, 0, 0]  # the six written figures are for one to six lost
    g = max(max(abs(table[(0, b, l, 0)] - pf[l]), abs(table[(1, b, l, 0)] - pc[l])) for b in range(4) for l in range(7))
    say("C1", g <= 0.3, f"largest distance {g:.3f} points")
    g = max(max(abs(table[(0, b, 0, 1)] - 100), abs(table[(0, b, 1, 1)] - 100), abs(table[(1, b, 0, 1)] - 42.86)) for b in range(4))
    say("C2", g <= 0.3, f"largest distance {g:.3f} points; Fano, one wrong and one lost: {[round(table[(0, b, 1, 1)], 2) for b in range(4)]}")
    got = [table[(0, b, 0, 2)] for b in range(4)]
    g = max(abs(x - 100 * (1 - 1 / (2 ** q - 1))) for x, q in zip(got, (1, 2, 4, 8)))
    say("C3", g <= 0.3, f"two wrong cells heal {[round(x, 2) for x in got]}, largest distance {g:.3f}")
    for law in range(2):
        for wrong in range(4):
            print("   C", ["fano  ", "copies"][law], "wrong", wrong, "lost 0..6 at 8 bits:", [round(table[(law, 3, l, wrong)], 1) for l in range(7)],
                  " at 1 bit:", [round(table[(law, 0, l, wrong)], 1) for l in range(7)])

    pl = [[share("LIAR", n, 0, k) for k in range(2)] for n in range(5)]
    rd = [[share("LIAR", n, 1, k) for k in range(2)] for n in range(5)]
    g = max(max(abs(a - 75), abs(b - 200 / 3)) for a, b in pl)
    say("D1", g <= 0.3, f"largest distance {g:.3f} points")
    print("   D placed", [[round(x, 2) for x in p] for p in pl])
    print("   D random", [[round(x, 4) for x in p] for p in rd])
    say("D2", max(rd[2]) < 5 and max(rd[3] + rd[4]) < 0.1, f"N = 32: {rd[2]}, N = 64: {rd[3]}, N = 128: {rd[4]}")

    # --- an own small run of the noisy wirings, with other random numbers -----------------------------------------------------
    far = 0
    for (s, w, m, fn, q, n), job in zip(SPOT, own):
        a, b = job.result(), share("WIRING", s, w, m - 2, fn, q, n)
        z = abs(a - b) / (100 * math.sqrt(max(b / 100 * (1 - b / 100), 1e-4) / TRIALS))
        far = max(far, z)
        print(f"   own run {(s, w, m, fn, q, n)}: {a:6.2f} against {b:6.2f}  ({z:.1f} standard errors)")
    out["own_run_sigmas"] = far
    if far > 4:
        failed.append("own_run")

    # --- the factorial part: how much of the differences each factor explains --------------------------------------------------
    NAMES = {"WIRING": ["size", "wiring", "lanes needed", "function", "noise", "samples"], "ECHO": ["cycle", "unit", "time", "noise", "samples"],
             "HEAL": ["law", "bits", "lost", "wrong"], "LIAR": ["signs", "placed", "sign known"]}
    for g, names in NAMES.items():
        cells = {k[1:1 + len(names)]: 100 * r[0] / r[4] for k, r in rows.items() if k[0] == g}
        mean = sum(cells.values()) / len(cells)
        total = sum((x - mean) ** 2 for x in cells.values())
        ss = {}
        for r in range(1, 3):
            for pick in itertools.combinations(range(len(names)), r):
                groups = defaultdict(list)
                for k, x in cells.items():
                    groups[tuple(k[i] for i in pick)].append(x)
                s = sum(len(v) * (sum(v) / len(v) - mean) ** 2 for v in groups.values())
                ss[pick] = s - sum(ss[(i,)] for i in pick if r == 2)
        top = sorted(ss.items(), key=lambda kv: -kv[1])[:7]
        out["share_" + g] = {" x ".join(names[i] for i in k): round(100 * s / total, 2) for k, s in ss.items()}
        print(f"   {g}: mean {mean:.1f};", ", ".join(f"{' x '.join(names[i] for i in k)} {100 * s / total:.1f} %" for k, s in top))
        for i, nme in enumerate(names):
            lev = defaultdict(list)
            for k, x in cells.items():
                lev[k[i]].append(x)
            print("      ", nme, [round(sum(v) / len(v), 1) for _, v in sorted(lev.items())])
    out["failed"] = failed
    json.dump(out, open(sys.argv[2], "w"), indent=1)
    print("VERDICT", "all held" if not failed else "not held: " + ", ".join(failed))


if __name__ == "__main__":
    main()
