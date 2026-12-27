"""Independent checker for LABYRINTHIA-A002. Python's standard library only; shares no code with the library. Dice and digging come from the
checker of the first tile, since the mazes must be the same.

Small mazes: the four numbers at the door are followed backwards through time as whole numbers over a common denominator, nothing rounded, and
only then held against the mouth. Bigger ones: forwards in floating point. The currents are worked out from the maze alone, with fractions.

Usage: python -I -B verify_labyrinthia2.py RUN_DIR
"""
import collections, concurrent.futures, importlib.util, json, math, pathlib, random, sys, time
from fractions import Fraction as F

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("first", HERE.parent.parent / "labyrinthia/oracles/verify_labyrinthia.py")
first = importlib.util.module_from_spec(spec)
spec.loader.exec_module(first)
ONE, LOOPS, SIDES, Q = 1 << 60, (0, 20, 35, 60, 100), (8, 16, 32, 64, 128, 256), 3

def maze(raw, side, loops, group, i):
    """For each door the door behind it, or -1; and the hidden door."""
    dice = first.Dice(raw["seed"], group, i)
    open_ = first.dig(side, loops, dice)
    to = [q if q // 4 != i // 4 else -1 for i, (q, _) in enumerate(first.maze_wires(side, open_, 1))]
    return to, 1 + dice.below(side * side - 1)
def group(raw, side, loops):
    s = SIDES.index(side)
    return 100 + 20 * s + 2 * ((35, 60) if side == 256 else LOOPS if side <= 32 else LOOPS[1:]).index(loops) + 1

def exactly(to, door, narrow, ticks):
    """The chance at the door after 1..ticks as fractions."""
    n = len(to) // 4
    k = [sum(t >= 0 for t in to[4 * c:4 * c + 4]) for c in range(n)]
    own = k[0] * narrow ** 2 + 1 # the middle at the mouth has this below the line
    scale, chances = 6 * own, [0] * (ticks + 1)
    for d in range(4):
        x, m = [0] * (4 * n), 0
        x[4 * door + d] = 1
        for t in range(1, ticks + 1):
            z, m = [x[q] if q >= 0 else 0 for q in to], -m # through the doors first, then the cells: time runs the other way
            x = []
            for c in range(n):
                a = z[4 * c:4 * c + 4]
                if c == door: x += [-scale * v for v in a]; continue
                if c == 0:
                    s = 12 * (narrow ** 2 * sum(a) + narrow * m) # twice the middle, times scale
                    x += [s - scale * v if to[4 * c + e] >= 0 else 0 for e, v in enumerate(a)]
                    m = 12 * (narrow * sum(a) + m) - scale * m
                else:
                    s = 2 * scale // k[c] * sum(a) if k[c] else 0
                    x += [s - scale * v if to[4 * c + e] >= 0 else 0 for e, v in enumerate(a)]
            chances[t] += m * m
    return [F(c, scale ** (2 * t)) for t, c in enumerate(chances)]

def floating(to, door, narrow, ticks):
    n = len(to) // 4
    k = [sum(t >= 0 for t in to[4 * c:4 * c + 4]) for c in range(n)]
    to = [q if q >= 0 else 4 * n for q in to] # shut doors all lead into one bin, which stays empty
    x, m, w, out = [0.] * (4 * n + 1), 1., 1 / narrow, [0.]
    give = [2 / v if v else 0. for v in k]
    for _ in range(ticks):
        y = [0.] * (4 * n + 1)
        for c in range(n):
            b = 4 * c
            p, q, r, s = x[b], x[b + 1], x[b + 2], x[b + 3]
            if c == door: y[to[b]], y[to[b + 1]], y[to[b + 2]], y[to[b + 3]] = -p, -q, -r, -s; continue
            if c == 0:
                g = 2 * (p + q + r + s + w * m) / (k[0] + w * w)
                m = -(w * g - m)
            else: g = give[c] * (p + q + r + s)
            y[to[b]], y[to[b + 1]], y[to[b + 2]], y[to[b + 3]] = g - p, g - q, g - r, g - s
        y[4 * n] = 0.
        x = y
        out.append(sum(v * v for v in x[4 * door:4 * door + 4]))
    return out
def lifted(p, echoes): return math.sin((2 * echoes + 1) * math.asin(math.sqrt(min(1., float(p))))) ** 2
def expected(plan, chances):
    left, paid = 1., 0.
    for t, e in plan:
        paid += left * ((2 * e + 1) * t + 2 * e + 1)
        left *= 1 - lifted(chances[t], e)
    return paid / (1 - left) if left < 1 else 1e9

def on_foot(to, door, rnd, chalk):
    """Moves of one walker. With a map: grows rings around itself through known cells until one is new."""
    near = lambda c: [q // 4 for q in to[4 * c:4 * c + 4] if q >= 0]
    seen, back, cell, moves = {0}, [0], 0, 0
    while cell != door:
        if chalk:
            new = [u for u in near(cell) if u not in seen]
            moves += 1
            if new: cell = rnd.choice(new); back.append(cell)
            else: back.pop(); cell = back[-1]
        else:
            ring, known = {cell}, {cell}
            while True:
                moves += 1
                ring = {u for c in ring for u in near(c)} - known
                new = sorted(ring - seen)
                if new: cell = rnd.choice(new); break
                known |= ring
        seen.add(cell)
    return moves

def current(to, door, narrow):
    """The current from the mouth to the door, one unit of it: how much flows out of each cell through each door."""
    n = len(to) // 4
    rows = []
    for c in range(n):
        row = [F(0)] * (n + 1)
        if c == door: row[c] = F(1)
        else:
            for q in to[4 * c:4 * c + 4]:
                if q >= 0: row[c] += 1; row[q // 4] -= 1
            row[n] = F(int(c == 0))
        rows.append(row)
    for c in range(n): # Gauss
        p = next(r for r in range(c, n) if rows[r][c])
        rows[c], rows[p] = rows[p], rows[c]
        d = rows[c][c]
        rows[c] = [v / d for v in rows[c]]
        for r in range(n):
            if r != c and rows[r][c]: f = rows[r][c]; rows[r] = [v - f * u for v, u in zip(rows[r], rows[c])]
    level = [r[n] for r in rows]
    flow = [level[i // 4] - level[q // 4] if q >= 0 else F(0) for i, q in enumerate(to)]
    # At the mouth, 1 / narrow as wide as a door, the same unit comes in: its number is -narrow. This is the only part a wave at the mouth has.
    long = narrow ** 2 + sum(f * f for f in flow)
    return [f * -narrow / long for f in flow]

def job(args):
    kind, raw, *rest = args
    bad, done = [], collections.Counter()
    def hold(ok, what):
        done[kind] += 1
        if not ok: bad.append(what)
    plan_of = lambda side, loops: [raw[f"g4.{side}.{loops}.plan{q}"] for q in range(3)]
    if kind == "exact":
        side, loops, some = rest
        plan = plan_of(side, loops)
        for i in some:
            to, door = maze(raw, side, loops, group(raw, side, loops), i)
            c = exactly(to, door, Q, max(t for t, _ in plan))
            for q, (t, e) in enumerate(plan):
                allowed = 3 * t * (6 * side + 18)
                hold(abs(c[t] * ONE - raw[f"g4.{side}.{loops}.{i}.try{q}"]) <= allowed, f"exact {side} {loops} {i} {q}")
            want = expected(plan, c)
            hold(want >= .999e9 or abs(raw[f"g4.{side}.{loops}.{i}.price"] / 1000 / want - 1) < 1e-4 + .001 / want, f"price {side} {loops} {i}")
    if kind == "floating":
        side, loops, some = rest
        plan = plan_of(side, loops)
        if side == 256: plan = [min(plan)]
        for i in some:
            to, door = maze(raw, side, loops, group(raw, side, loops), i)
            c = floating(to, door, Q, max(t for t, _ in plan))
            for q, (t, _) in enumerate(plan_of(side, loops)):
                if t < len(c): hold(abs(c[t] - raw[f"g4.{side}.{loops}.{i}.try{q}"] / ONE) < 1e-9, f"floating {side} {loops} {i} {q}")
    if kind == "means":
        side, loops = rest
        plan, rnd, g = plan_of(side, loops), random.Random(side + loops), group(raw, side, loops)
        waves, maps, chalks = [], [], []
        for i in range(200):
            to, door = maze(raw, side, loops, g, i)
            waves.append(expected(plan, floating(to, door, Q, max(t for t, _ in plan))))
            for _ in range(6): maps.append(on_foot(to, door, rnd, False)); chalks.append(on_foot(to, door, rnd, True))
        key = f"g4.{side}.{loops}."
        close = lambda a, b, by: abs(a / b - 1) < by
        if loops: hold(close(raw[key + "mean"] / 1000, sum(waves) / 200, 1e-3), f"mean {side} {loops} {sum(waves) / 200}")
        if loops: hold(close(raw[key + "median"] / 1000, sorted(waves)[100], 1e-3), f"median {side} {loops}")
        hold(close(raw[key + "map"] / 1000, sum(maps) / len(maps), .08), f"map {side} {loops} {sum(maps) / len(maps)}")
        hold(close(raw[key + "chalk"] / 1000, sum(chalks) / len(chalks), .08), f"chalk {side} {loops} {sum(chalks) / len(chalks)}")
        hold(raw[key + "best_on_foot"] == 1000 * sum(range(1, side * side)) // (side * side - 1), f"best on foot {side}")
        if loops: # the plan comes from the mazes for practice
            waves, courses = [], []
            for i in range(100):
                to, door = maze(raw, side, loops, g - 1, i)
                courses.append(floating(to, door, Q, max(t for t, _ in plan)))
                waves.append(expected(plan, courses[-1]))
            hold(all(sum(expected(plan[:q] + [[plan[q][0], e]] + plan[q + 1:], c) for c in courses) > .99 * sum(waves) for q in range(3) for e in range(9)), f"no other number of echoes is better {side} {loops}")
            hold(close(raw[key + "practice"] / 1000, sum(waves) / 100, 1e-3), f"practice {side} {loops}")
    if kind == "echoes":
        for s, side in enumerate((8, 16, 32)):
            for i in range(5): hold(abs(lifted(raw[f"g2.{side}.{i}"] / ONE, 3) - raw[f"g2.{side}.{i}.three"] / ONE) < 1e-9, f"echo {side} {i}")
    if kind == "currents":
        for i in range(6):
            to, door = maze(raw, 6, LOOPS[1 + i % 4], 7, i)
            want, got = current(to, door, 2), raw[f"g3.current.{i}"]
            hold(max(abs(float(a) - b * 65536 / ONE / 65536) for a, b in zip(want, got)) < 2e-3, f"current {i}")
            hold(max(abs(float(a)) for a in want) > .02, f"current {i} is there")
    return bad, done

def main():
    began, where = time.time(), pathlib.Path(sys.argv[1])
    raw = json.loads((where / "labyrinthia2_run_raw.json").read_text())
    jobs = [("floating", raw, 256, 60, [0]), ("floating", raw, 128, 60, [0]), ("floating", raw, 128, 35, [1])]
    jobs += [("means", raw, 16, l) for l in LOOPS] + [("floating", raw, 64, l, [0, 1]) for l in LOOPS[1:]] + [("floating", raw, 32, l, range(4)) for l in LOOPS]
    jobs += [("means", raw, 8, l) for l in LOOPS] + [("exact", raw, 16, l, [0]) for l in LOOPS] + [("exact", raw, 8, l, range(8)) for l in LOOPS] + [("echoes", raw), ("currents", raw)]
    jobs = [j for j in jobs if len(j) < 4 or f"g4.{j[2]}.{j[3]}.plan0" in raw] # runs for planted faults stop at 32x32
    bad, done = [], collections.Counter()
    with concurrent.futures.ProcessPoolExecutor(6) as pool:
        for b, d in pool.map(job, jobs): bad += b; done += d
    for b in bad[:20]: print("DIFFERENT", b)
    (where / "independent_checks.json").write_text(json.dumps({"held": dict(sorted(done.items())), "different": bad}, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(" ".join(f"{k.upper()}={v}" for k, v in sorted(done.items())) + f" MISMATCHES={len(bad)}")
    print(f"CHECKER_SECONDS={time.time() - began:.0f}", file=sys.stderr)
    return 0 if not bad else 1

if __name__ == "__main__": sys.exit(main())
