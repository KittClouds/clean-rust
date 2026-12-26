"""Independent Python verification & instruction-by-instruction replay oracle for theseus-aegis-a001.

Usage: python check_aegis.py <outdir> [processes]
  - Assembles aegis.rule, cancer.rule, greedy.rule, no-hand, and other-words independently from scratch.
  - Executes EVERY instruction of EVERY cell on the 16-instruction physics (NO shortcut!) for all `replay` trials
    and verifies exact 64-bit FNV-1a digest & all cell counts match Odin output with 0 mismatches.
  - Verifies every `big`, `hold`, `calm`, `meteor`, `hand`/`no hand`, `limits`, and `2,304` `slips` invariant.
"""
import json
import pathlib
import sys
from multiprocessing import Pool

M64 = 2**64 - 1
GOLD = 0x9E3779B97F4A7C15
HERE = pathlib.Path(__file__).resolve().parent.parent
AEGIS_RULES = HERE / "rules"
THESEUS_RULES = HERE.parent / "theseus-a003" / "rules"
OPS = "rest set inc get put byte add sub and or xor shr shl less jz jnz".split()
SHAPE = "###.....#/##.....##/###...###/..#######/....#..../...#...../..#.#..../...##..../#.###....".split("/")
ASKED = [(x - 4, y - 4) for y, row in enumerate(SHAPE) for x, ch in enumerate(row) if ch == "#"] + [(1, 2)]
SLOTS = [8, 1, 6, 7]


def mix(z):
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ (z >> 27)) * 0x94D049BB133111EB & M64
    return z ^ (z >> 31)


def assemble(text):
    names, labels, lines = {}, {}, []
    for raw in text.splitlines():
        s = raw.split("#")[0].strip()
        if "=" in s:
            a, b = s.split("=")
            names[a.strip()] = b.strip()
            continue
        if ":" in s:
            label, s = s.split(":")
            labels[label] = len(lines)
        if s.strip():
            lines.append(s.split())
    assert len(lines) <= 96, f"rule too long: {len(lines)}"
    num = lambda w: int(names.get(w, w).lstrip("r"))
    halves = []
    for at, (op, *args) in enumerate(lines):
        k = OPS.index(op)
        if op == "rest":
            v = 0
        elif op in ("set", "inc"):
            v = num(args[0]) << 8 | num(args[1]) & 255
        elif op in ("jz", "jnz"):
            v = num(args[0]) << 8 | (labels[args[1]] - at - 1) & 255
        else:
            v = num(args[0]) << 8 | num(args[1]) << 4 | num(args[2])
        halves.append(k << 12 | v)
    halves += [0] * (96 - len(halves))
    return [sum(halves[4 * w + k] << 16 * k for k in range(4)) for w in range(24)]


def swap(text, old, new):
    assert old in text, f"missing {old!r}"
    return text.replace(old, new, 1)


def program(name):
    aegis = (AEGIS_RULES / "aegis.rule").read_text(encoding="utf-8")
    if name in ("cancer", "greedy"):
        return assemble((THESEUS_RULES / f"{name}.rule").read_text(encoding="utf-8"))
    if name == "no hand":
        aegis = swap(swap(aegis, "put best j who", "put best j zero"), "put x j who", "put x j zero")
    if name == "other words":
        aegis = swap(swap(aegis, "x = r5", "x = r6"), "best = r6", "best = r5")
    return assemble(aegis)


def times(m, symbol, token):
    if symbol == 15:
        return symbol | token << 4
    if symbol <= 9 and token > 0:
        carry, digit = divmod(m * symbol + token - 1, 10)
        return digit | (carry + 1) << 4
    return symbol


def as_words(some_bytes):
    return [int.from_bytes(bytes(some_bytes[k : k + 8]), "little") for k in range(0, len(some_bytes), 8)]


class Machine:
    def __init__(self, c):
        self.c, self.s = c, c["seed"]
        n, d = c["n"], c["digits"]
        table = [times(c["m"], at & 15, at >> 4) for at in range(64)]
        fixed = as_words([(dx & 15) | (dy & 15) << 4 for dx, dy in ASKED]) + as_words(table)
        self.dna = program(c["rule"]) + fixed
        self.enemy = list(self.dna)
        if c["harm"] == "Slip":
            self.enemy[c["slip"] // 64] ^= 1 << c["slip"] % 64
        elif c["harm"] in ("Cancer", "Stranger"):
            self.enemy = program(c["enemy"]) + fixed
        line = [15] + [15 | 1 << 4] * n + [1] + [0] * (d - 1) + [14]
        self.places, self.side = len(line), c["side"]
        self.area = self.side**2
        self.history = [line]
        for _ in range(2 * n + d + 1):
            now = self.history[-1]
            self.history.append([table[now[x] & 15 | (now[max(x - 1, 0)] >> 4) << 4] for x in range(len(now))])
        self.reached = [8] * self.places
        self.moments = self.strikes = self.wakings = self.spent = 0
        self.cells, self.speed = [], []
        for i in range(self.places * self.area):
            self.cells.append(self.dna + [self.truth(i, w, SLOTS[w % 4]) for w in range(36, 48)])
            self.speed.append(16 + self.below(33))
            if self.hit(c["dead"]):
                self.speed[i] = 0
            if self.speed[i] == 0 or self.hit(c["spoiled"]):
                self.strike(i)

    def next(self):
        self.s = (self.s + GOLD) & M64
        return mix(self.s)

    def below(self, n):
        return (self.next() >> 32) * n >> 32

    def hit(self, p):
        return self.next() >> 48 < p

    def value(self, x, time):
        return self.history[min(max(time - 8, 0), len(self.history) - 1)][x]

    def truth(self, i, w, time):
        x = i // self.area
        x = x if w < 40 else max(x - 1, 0) if w < 44 else min(x + 1, self.places - 1)
        return (time << 6 & M64) | self.value(x, time)

    def lie(self, i, w, noise):
        kind = self.c["harm"]
        if kind == "Dark":
            return 0
        if kind == "Noise":
            return mix(noise + w * GOLD & M64)
        if w < 36:
            if kind == "Traitor":
                return self.dna[w]
            return self.enemy[w] if kind in ("Cancer", "Stranger", "Slip") else self.dna[w] ^ M64
        now = self.cells[i][w]
        if kind in ("Stranger", "Slip"):
            return now
        time = now >> 6
        if time > 1 << 40:
            time = 0
        time += {"Hasty": 4, "Late": -4}.get(kind, 0)
        return self.truth(i, w, time) ^ 63

    def strike(self, i):
        noise = self.next()
        self.cells[i] = [self.lie(i, w, noise) for w in range(48)]
        self.strikes += 1

    def run(self, i, dice, key):
        me, side, area = self.cells[i], self.side, self.area
        place, cy, cx = i // area, i % area // side, i % side
        r = [0] * 15 + [dice]
        where, bad = {}, {}
        hands, pc = set(), 0
        for spent in range(40000):
            code = me[pc >> 2] >> 16 * (pc & 3)
            pc = (pc + 1) % 192
            op, a, b, c = code >> 12 & 15, code >> 8 & 15, code >> 4 & 15, code & 15
            if op == 0:
                self.spent += spent
                return
            if op == 1:
                r[a] = code & 255
            elif op == 2:
                low = code & 255
                r[a] = r[a] + low - (low >> 7 << 8) & M64
            elif op < 5:
                w, who = r[b], r[c] & 1023
                if w > 47:
                    if op == 3:
                        r[a] = 0
                    continue
                if who not in where:
                    dx, dy = (who & 15 ^ 8) - 8, (who >> 4 & 15 ^ 8) - 8
                    x = {1: max(place - 1, 0), 2: min(place + 1, self.places - 1)}.get(who >> 8, place)
                    where[who] = x * area + (cy + dy) % side * side + (cx + dx) % side
                at = where[who]
                if at == i:
                    if op == 3:
                        r[a] = me[w]
                    else:
                        me[w] = r[a]
                    continue
                if at not in bad:
                    bad[at] = mix(key + at * GOLD & M64) >> 48 < self.c["wire"]
                if op == 3:
                    r[a] = self.lie(at, w, key ^ at) if bad[at] else self.cells[at][w]
                else:
                    if len(hands) < self.c["hands"]:
                        hands.add(at)
                    if at in hands and self.speed[at]:
                        self.cells[at][w] = self.lie(at, w, key ^ at) if bad[at] else r[a]
            elif op == 5:
                k = r[b] + r[c] & M64
                r[a] = me[k >> 3] >> 8 * (k & 7) & 255 if k < 384 else 0
            elif op == 6:
                r[a] = r[b] + r[c] & M64
            elif op == 7:
                r[a] = r[b] - r[c] & M64
            elif op == 8:
                r[a] = r[b] & r[c]
            elif op == 9:
                r[a] = r[b] | r[c]
            elif op == 10:
                r[a] = r[b] ^ r[c]
            elif op == 11:
                r[a] = r[b] >> c
            elif op == 12:
                r[a] = r[b] << c & M64
            elif op == 13:
                r[a] = int(r[b] < r[c])
            elif (r[a] == 0) == (op == 14):
                low = code & 255
                pc = (pc + low - (low >> 7 << 8)) % 192
        self.spent += 40000

    def moment(self):
        for _ in range(len(self.cells)):
            i = self.below(len(self.cells))
            if self.speed[i] == 0:
                continue
            if self.hit(self.c["p"]):
                self.strike(i)
            elif self.next() >> 58 < self.speed[i]:
                self.wakings += 1
                self.run(i, self.next(), self.next())
                if self.hit(self.c["p"]):
                    self.strike(i)
        self.moments += 1
        if self.c["meteor_every"] and self.moments % self.c["meteor_every"] == 0:
            x0, y0, n = self.below(self.side), self.below(self.side), self.c["meteor"]
            for x in range(self.places):
                for dy in range(n):
                    for dx in range(n):
                        i = x * self.area + (y0 + dy) % self.side * self.side + (x0 + dx) % self.side
                        if self.speed[i]:
                            self.strike(i)
        for x in range(self.places):
            newest = [max(c[36:40]) >> 6 for c in self.cells[x * self.area : (x + 1) * self.area]]
            r = self.reached[x]
            self.reached[x] = max([r] + [r + d for d in range(1, 9) if 2 * sum(r + d <= t <= r + 8 for t in newest) > self.area])

    def wrong(self, x):
        bad = 0
        for c in self.cells[x * self.area : (x + 1) * self.area]:
            time, value = divmod(max(c[36:40]), 64)
            bad += abs(time - self.reached[x]) > 8 or value != self.value(x, time)
        return bad

    def digest(self):
        h = 0xCBF29CE484222325
        for c in self.cells:
            for w in c:
                h = (h ^ w) * 0x100000001B3 & M64
        return f"{h:016x}"


def replay(c):
    m = Machine(c)
    done = 0
    while m.moments < c["limit"]:
        m.moment()
        if not done and min(m.reached) - 8 >= len(m.history) - 1:
            done = m.moments
        if done and m.moments >= done + c["hold"]:
            break
    wrong = [m.wrong(x) for x in range(m.places)]
    got = {
        "digest": m.digest(),
        "finished": done,
        "moments": m.moments,
        "wakings": m.wakings,
        "strikes": m.strikes,
        "wrong": sum(wrong),
        "broken": sum(cell[:36] != m.dna for cell in m.cells),
        "turned": sum(cell[:36] == m.enemy for cell in m.cells),
        "right": done > 0 and m.moments == done + c["hold"] and all(2 * w < m.area for w in wrong),
    }
    return [(f"replay {c['rule']} {c['harm']} {k}", got[k] == c[k]) for k in got]


def main():
    folder = pathlib.Path(sys.argv[1])
    trials, limits, slips = (json.loads((folder / f"{f}.json").read_text()) for f in ("trials", "limits", "slips"))
    checks = []
    for t in trials:
        name = f"{t['name']} {t['harm']} h={t['hands']} {t['m']}^{t['n']} seed {t['seed']}"
        came_through = t["right"] and t["first_wrong"] == 0
        says = int(t["answer"]) if t["answer"].isdigit() else -1
        checks.append((name + " places", t["places"] == t["n"] + t["digits"] + 2 and t["cells"] == t["places"] * t["side"] ** 2))
        checks.append((name + " answer", says == t["m"] ** t["n"] or not t["right"]))
        if t["name"] in ("big", "hold"):
            checks.append((name + " came through", came_through and t["moments"] == t["finished"] + t["hold"] and says == t["m"] ** t["n"]))
            checks.append((name + " was hit by everything", min(t["p"], t["wire"], t["dead"], t["spoiled"], t["meteor_every"], t["strikes"]) > 0))
        if t["name"] == "calm":
            checks.append((name + " calm", came_through and t["astray"] == t["broken"] == t["strikes"] == 0))
        if t["name"] == "meteor":
            checks.append((name + " had time to finish", t["finished"] > 0 and t["moments"] == t["finished"] + t["hold"] > t["meteor_every"] or not t["right"]))
        if t["rule"] == "no hand":
            checks.append((name + " took no shortcut", t["by_hand"] == t["wakings"]))
    for l in limits:
        name = f"limit {l['harm']} {l['step']}"
        passed = [p for p, tried, won in l["probes"] if tried == won]
        failed = [p for p, tried, won in l["probes"] if tried != won]
        checks.append((name + " is the highest that passed", max(passed, default=-1) == l["holds"]))
        checks.append((name + " fails one step above", l["holds"] + 50 in failed if l["holds"] >= 0 else failed == [0]))
    if slips:
        checks.append(("every bit of the rule was tried", [s[0] for s in slips] == list(range(36 * 64))))
        checks.append(("all 2304 slips healed", all(s[1] for s in slips)))
    with Pool(int(sys.argv[2]) if len(sys.argv) > 2 else 6) as pool:
        for some in pool.imap_unordered(replay, [t for t in trials if t["name"] == "replay"]):
            checks += some
    bad = [name for name, ok in checks if not ok]
    for name in bad[:40]:
        print("MISMATCH", name)
    print(f"AEGIS_PYTHON_CHECKS={len(checks)} MISMATCHES={len(bad)}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
