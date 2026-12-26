"""Second implementation of theseus-a002, written from the rules in the README and not from the Odin source.

usage: check_theseus_a002.py folder [processes]
Replays the small machines event by event with the same random numbers and compares every cell; checks the answers of the
big ones with Python's own integers; checks that the limits follow from the trials they are said to rest on.
"""
import json
import pathlib
import sys
from multiprocessing import Pool

M64 = 2**64 - 1
KNOWN = 64  # a remembered value counts only with this mark
SHAPES = {
    "Alone": "#",
    "Block": "###/###/###",
    "Classic": "##/#.",
    "Tee": "###/.#./.#.",
    "Great": "###.....#/##.....##/###...###/..#######/....#..../...#...../..#.#..../...##..../#.###....",
}


class Rng:
    def __init__(self, seed):
        self.s = seed

    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M64
        z = self.s
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ (z >> 27)) * 0x94D049BB133111EB & M64
        return z ^ (z >> 31)

    def below(self, n):
        return (self.next() >> 32) * n >> 32

    def hit(self, p):
        return self.next() >> 48 < p


def multiply(m, digit_or_other, token):
    """The six-bit value that follows `symbol` when `token` comes in."""
    s = digit_or_other
    if s == 15:
        return s | token << 4
    if s <= 9 and token > 0:
        carry, digit = divmod(m * s + token - 1, 10)
        return digit | (carry + 1) << 4
    return s


class Machine:
    """A cell is (program as a list of 64 values, eight remembered values each marked if it is known, step)."""

    def __init__(self, c):
        self.c, self.r = c, Rng(c["seed"])
        n, d = c["n"], c["digits"]
        line = [15] + [15 | 1 << 4] * n + [1] + [0] * (d - 1) + [14]
        self.places, self.side = len(line), c["side"]
        self.area = self.side**2
        self.table = [multiply(c["m"], at & 15, at >> 4) for at in range(64)]
        self.history = [line]
        for _ in range(2 * n + d + 1):
            now = self.history[-1]
            self.history.append([self.table[now[x] & 15 | (now[max(x - 1, 0)] >> 4) << 4] for x in range(len(now))])
        rows = SHAPES[c["healer"]].split("/")
        w = len(rows[0])
        self.vote = [(x - (w - 1) // 2, y - (w - 1) // 2) for y, row in enumerate(rows) for x, ch in enumerate(row) if ch == "#"]
        self.need = len(self.vote) // 2 + 1
        self.reached = [0] * self.places
        self.lost_wires, self.left = 0, 0
        self.lies = self.strikes = self.updates = self.forgotten = self.moments = 0
        self.cells, self.speed = [], []
        for x in range(self.places):
            for _ in range(self.area):
                speed = 16 + self.r.below(33)
                if self.r.hit(c["dead"]):
                    speed = 0
                cell = (self.table, [KNOWN + line[x]] + [0] * 7, 0)
                if speed == 0 or self.r.hit(c["spoiled"]):
                    cell = self.lie(x, 0)
                self.cells.append(cell)
                self.speed.append(speed)

    def truth(self, x, step):
        return self.history[min(max(step, 0), len(self.history) - 1)][x]

    def nearest(self, x, step):
        """The step close to what the sheet has reached (47 before to 16 after) that shows `step` on a counter of 64."""
        r = self.reached[x]
        d = (step - r) % 64
        return max(0, r + (d - 64 if d > 16 else d))

    def lie(self, x, step):
        kind = self.c["harm"]
        if kind == "Dark":
            return [0] * 64, [0] * 8, 0
        if kind == "Noise":
            bits = [self.r.next() for _ in range(6)]
            table = [sum((bits[j] >> at & 1) << j for j in range(6)) for at in range(64)]
            w = self.r.next()
            return table, [w >> 8 * i & 127 for i in range(8)], self.r.next() >> 58
        step = (step + {"Liar": 0, "Hasty": 1, "Late": -1}[kind]) % 64
        s = self.nearest(x, step)
        return [63 - v for v in self.table], [KNOWN + 63 - self.truth(x, s - i) for i in range(8)], step

    def ask(self, x, cell):
        if self.left == 0:
            p, word = self.c["wire"], 0
            for i in range(16):
                if word or p >> i & 1:
                    word = word | self.r.next() if p >> i & 1 else word & self.r.next()
            self.lost_wires, self.left = word, 64
        bad = self.lost_wires & 1
        self.lost_wires >>= 1
        self.left -= 1
        told = self.cells[x * self.area + cell]
        if bad:
            self.lies += 1
            return self.lie(x, told[2])
        return told

    def middle(self, group, around):
        """The furthest step, as a distance from `around`, that enough of the group have reached."""
        return sorted(((g[2] - around + 32) % 64 - 32 for g in group), reverse=True)[self.need - 1]

    def poll(self, group, step):
        """What the group remembers of one step: the value by majority of those who know (0 if nobody does) and whether each
        bit has more than half of everyone behind it."""
        votes = []
        for _, held, at in group:
            ago = (at - step + 32) % 64 - 32
            if 0 <= ago < 8 and held[ago] & KNOWN:
                votes.append(held[ago])
        value, solid = KNOWN if votes else 0, True
        for b in range(6):
            lit = sum(v >> b & 1 for v in votes)
            value |= (2 * lit > len(votes)) << b
            solid &= lit >= self.need or len(votes) - lit >= self.need
        return value, solid

    def update(self, x, cell):
        self.updates += 1
        cx, cy = cell % self.side, cell // self.side
        own, before, after = [], [], []
        for dx, dy in self.vote:
            j = (cy + dy) % self.side * self.side + (cx + dx) % self.side
            own.append(self.ask(x, j))
            before.append(self.ask(max(x - 1, 0), j))
            after.append(self.ask(min(x + 1, self.places - 1), j))
        program = []
        columns = [[g[0][at] for g in own] for at in range(64)]
        for col in columns:
            program.append(sum((2 * sum(v >> b & 1 for v in col) > len(own)) << b for b in range(6)))
        count = [sum(g[2] == k for g in own) for k in range(64)]
        crowd = [sum(count[(k + i) % 64] for i in range(8)) for k in range(64)]
        around = crowd.index(max(crowd)) + 4
        step = around + self.middle(own, around)
        near = [d for d in (self.middle(before, step), self.middle(after, step)) if d >= -7]
        step += min([0] + near)
        mine = [self.poll(own, step - i) for i in range(8)]
        theirs = [self.poll(before, step - i) for i in range(8)]
        good = [i for i in range(8) if mine[i][1] and theirs[i][1]]
        back = good[0] if good else 0
        if not good:
            self.forgotten += 1
            if not (mine[0][0] and theirs[0][0]):
                return
        value = program[mine[back][0] & 15 | (theirs[back][0] >> 4 & 3) << 4]
        held = [KNOWN + value] + [v for v, _ in mine[back:]] + [0] * back
        out = (program, held[:8], (step - back + 1) % 64)
        if self.r.hit(self.c["p"]):
            out = self.lie(x, out[2])
            self.strikes += 1
        self.cells[x * self.area + cell] = out

    def moment(self):
        for _ in range(len(self.cells)):
            i = self.r.below(len(self.cells))
            if self.speed[i] == 0:
                continue
            if self.r.hit(self.c["p"]):
                self.cells[i] = self.lie(i // self.area, self.cells[i][2])
                self.strikes += 1
            elif self.r.next() >> 58 < self.speed[i]:
                self.update(i // self.area, i % self.area)
        self.moments += 1
        if self.c["meteor_every"] and self.moments % self.c["meteor_every"] == 0:
            x0, y0 = self.r.below(self.side), self.r.below(self.side)
            for x in range(self.places):
                for dy in range(self.c["meteor"]):
                    for dx in range(self.c["meteor"]):
                        i = x * self.area + (y0 + dy) % self.side * self.side + (x0 + dx) % self.side
                        self.cells[i] = self.lie(x, self.cells[i][2])
                        self.strikes += 1
        for x in range(self.places):
            r = self.reached[x]
            seen = [0] * 64
            for cell in self.cells[x * self.area : (x + 1) * self.area]:
                seen[cell[2]] += 1
            best = max((0, 1, 2, -1, 3), key=lambda d: seen[(r + d) % 64])
            self.reached[x] = max(0, r + best)

    def wrong(self, x):
        return sum(cell[1][0] != KNOWN + self.truth(x, self.nearest(x, cell[2])) for cell in self.cells[x * self.area : (x + 1) * self.area])

    def digest(self):
        h = 0xCBF29CE484222325
        for table, held, step in self.cells:
            words = [sum((table[at] >> j & 1) << at for at in range(64)) for j in range(6)]
            for w in [*words, sum(v << 8 * i for i, v in enumerate(held)), step]:
                h = (h ^ w) * 0x100000001B3 & M64
        return f"{h:016x}"


def replay(c):
    m = Machine(c)
    last, done = len(m.history) - 1, 0
    while m.moments < c["limit"]:
        m.moment()
        if not done and min(m.reached) >= last:
            done = m.moments
        if done and m.moments >= done + c["hold"]:
            break
    wrong = [m.wrong(x) for x in range(m.places)]
    got = {
        "digest": m.digest(), "finished": done, "moments": m.moments, "updates": m.updates, "strikes": m.strikes, "lies": m.lies,
        "forgotten": m.forgotten, "wrong": sum(wrong), "broken": sum(cell[0] != m.table for cell in m.cells),
        "right": done > 0 and all(2 * w < m.area for w in wrong),
    }
    return [(f"replay {c['healer']} {c['harm']} {k}", got[k] == c[k]) for k in got]


def main():
    folder = pathlib.Path(sys.argv[1])
    trials = json.loads((folder / "trials.json").read_text())
    limits = json.loads((folder / "limits.json").read_text())
    checks = []
    for t in trials:
        name = f"{t['name']} {t['healer']} {t['harm']} {t['m']}^{t['n']}"
        checks.append((name + " places", t["places"] == t["n"] + t["digits"] + 2 and t["cells"] == t["places"] * t["side"] ** 2))
        if t["name"] != "replay":
            checks.append((name + " answer", (int(t["answer"]) if t["answer"].isdigit() else -1) == t["m"] ** t["n"] or not t["right"]))
        if t["name"] in ("big", "hold"):
            checks.append((name + " came through", t["right"] and t["first_wrong"] == 0 and t["moments"] == t["finished"] + t["hold"] and int(t["answer"]) == t["m"] ** t["n"]))
            checks.append((name + " was hit by everything", min(t["p"], t["wire"], t["dead"], t["spoiled"], t["meteor_every"], t["lies"], t["strikes"]) > 0))
        if t["name"] == "calm":
            checks.append((name + " never wrong", t["wrong"] == t["broken"] == t["strikes"] == t["lies"] == 0 and t["finished"] > 0))
    for l in limits:
        name = f"limit {l['healer']} {l['harm']} {l['step']}"
        passed = [p for p, tried, won in l["probes"] if tried == won]
        failed = [p for p, tried, won in l["probes"] if tried != won]
        checks.append((name + " is the highest that passed", max(passed, default=-1) == l["holds"]))
        checks.append((name + " fails one step above", l["holds"] + 25 in failed if l["holds"] >= 0 else failed == [0]))
    with Pool(int(sys.argv[2]) if len(sys.argv) > 2 else 4) as pool:
        for some in pool.imap_unordered(replay, [t for t in trials if t["name"] == "replay"]):
            checks += some
    bad = [name for name, ok in checks if not ok]
    for name in bad[:40]:
        print("MISMATCH", name)
    print(f"PYTHON_CHECKS={len(checks)} MISMATCHES={len(bad)}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
