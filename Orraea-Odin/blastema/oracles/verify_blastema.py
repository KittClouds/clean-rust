"""Plays the grown genomes again from the written rules alone, in plain Python, and checks the sealed tables.
usage: python verify_blastema.py PACKAGE_DIR EVIDENCE_DIR"""
import csv, math, sys
from pathlib import Path

M = 2**64 - 1
LIFE, LANES = 1536, 16
CONSTANTS = [0, 1, 2, 4, 8, 16, 32, 64]


def mix(h, w):
    z = (h ^ w) * 0x9E3779B97F4A7C15 & M
    z = (z ^ z >> 32) * 0xD6E8FEB86659FD93 & M
    z ^= z >> 29
    return ((z << 23 | z >> 41) & M) + 0x632BE59BD9B4E019 & M


class Luck:
    def __init__(self, seed): self.s = seed
    def next(self):
        self.s = self.s + 0x9E3779B97F4A7C15 & M
        z = self.s
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M
        return z ^ z >> 31
    def below(self, n): return self.next() * n >> 64
    def chance(self, p): return self.below(100) < p


def walsh(k): return [bin(k & i).count("1") & 1 for i in range(LANES)]


def life(seed, homes):
    """yields the inputs of the lanes and the right lane"""
    luck = Luck(seed)
    at = luck.below(len(homes))
    key = luck.below(15) + 1
    stay = luck.below(homes[at][2]) + 1
    left = 256 + luck.below(513)
    for _ in range(LIFE):
        if left == 0:
            if len(homes) > 1: at = (at + 1 + luck.below(len(homes) - 1)) % len(homes)
            left = 256 + luck.below(513)
            stay = min(stay, homes[at][2])
        prey, noise, dwell = homes[at]
        if stay == 0:
            k = luck.below(14) + 1
            key, stay = k + (k >= key), dwell
        left -= 1; stay -= 1
        if prey == "TARGETS":
            lane = key
            if luck.chance(noise): lane = (key + 1 + luck.below(15)) % 16
            x = [8 * (i == lane) for i in range(LANES)]
        else:
            seen = [b ^ luck.chance(noise) for b in walsh(key)]
            x = [abs(8 - sum(a != b for a, b in zip(seen, walsh(i)))) for i in range(LANES)]
        yield x, key


def clip(v): return max(-128, min(127, v))


OPS = [lambda a, b: clip(a + b), lambda a, b: clip(a - b), lambda a, b: a ^ b, min, max] + [lambda a, b, s=s: a >> s for s in (1, 2, 3, 4)]


class Genome:
    def __init__(self, text):
        w = list(map(int, text.split()))
        self.n, self.slow, self.blank = w[:3]
        self.taste, self.trust = w[3:10], w[10:17]
        self.fate = [w[17 + 8 * i:25 + 8 * i] for i in range(8)]
        w = w[81:]
        self.jobs = []
        for _ in range(self.n):
            n = w[0]
            self.jobs.append([tuple(w[1 + 3 * i:4 + 3 * i]) for i in range(n)])
            w = w[1 + 3 * n:]
        assert not w

    def play(self, stream):
        r, taste, trust, was, answer, right = [0] * LANES, 12 * 256, 5 * 256, None, 0, 0
        memo = {}
        for x, key in stream:
            taste += (sum(x) * 256 - taste) >> self.slow
            trust += (x[answer] * 256 - trust) >> self.slow
            job = self.fate[sum(taste >= c for c in self.taste)][sum(trust >= c for c in self.trust)]
            if self.blank and job != was: r = [0] * LANES
            was = job
            moods = max(0, min(127, (taste - 2048) >> 6)), max(0, min(127, trust >> 4))
            for i in range(LANES):
                at = (job, r[i], x[i], moods)
                if at not in memo:
                    v = [r[i], x[i], *CONSTANTS, *moods]
                    for op, a, b in self.jobs[job]: v.append(OPS[op](v[a], v[b]))
                    memo[at] = v[-1]
                r[i] = memo[at]
            top = max(r)
            answer = r.index(top) if top > -128 else 0
            right += top > -128 and r.count(top) == 1 and answer == key
        return right


def main():
    package, evidence = Path(sys.argv[1]), Path(sys.argv[2])
    homes = [(p, n, d) for p in ("SIGNS", "TARGETS") for n in (7, 12, 17, 22, 27, 32, 37, 42) for d in (15, 35, 75, 150)]
    checks = bad = 0
    def check(ok, what):
        nonlocal checks, bad
        checks += 1
        if not ok:
            bad += 1
            print("MISMATCH", what)

    genomes = {f.stem: Genome(f.read_text()) for f in sorted((package / "genomes").glob("*.txt"))}
    each = {}
    for row in csv.DictReader((evidence / "lives.csv").open()): each[int(row["life"])] = row
    for i, row in each.items(): check(all(int(v) > 0 for v in row.values() if v is not row["life"]), ("a life without a single right answer", i))
    for i in range(0, len(each), 129):  # 32 of the final lives from as many herds, tick by tick
        stream = list(life(mix(24 << 32, i), homes))
        for name, g in genomes.items():
            check(g.play(stream) == int(each[i][name]), (name, i))
    totals = {r["player"]: r for r in csv.DictReader((evidence / "final.csv").open())}
    for name, r in totals.items():
        check(int(r["ticks"]) == len(each) * LIFE and abs(100 * int(r["right"]) / int(r["ticks"]) - float(r["percent"])) < 0.0051, name)
        check(sum(int(v[name]) for v in each.values()) == int(r["right"]), ("sum", name))
    for r in csv.DictReader((evidence / "versus.csv").open()):
        d = [int(v[r["ours"]]) - int(v[r["theirs"]]) for v in each.values()]
        mean = sum(d) / len(d)
        se = math.sqrt((sum(v * v for v in d) / len(d) - mean * mean) / (len(d) - 1))
        check(abs(100 * mean / LIFE - float(r["mean_difference_points"])) < 0.00051 and abs(100 * se / LIFE - float(r["standard_error"])) < 0.00051, r)
        check((r["more_than_three_errors"] == "yes") == (sum(d) > 0 and sum(d) ** 2 > 9 * sum(v * v for v in d)), r)
    # the look inside: three worlds, all 64 lives, the stem cell and each of its jobs alone
    rows = {(r["prey"], int(r["noise"]), int(r["stay"])): r for r in csv.DictReader((evidence / "senses.csv").open())}
    for home in (("SIGNS", 0, 10), ("SIGNS", 25, 10), ("SIGNS", 25, 200)):
        seed = (26 << 16 | (home[0] == "TARGETS") << 24 | home[1] << 8 | home[2]) << 32 & M
        streams = [list(life(mix(seed, i), [home])) for i in range(64)]
        solo = [Genome((package / "genomes/plain.txt").read_text()) for _ in range(2)]
        for k in range(2): solo[k].jobs = [genomes["stem"].jobs[k]]
        for g, column in ((genomes["stem"], "right_percent"), (solo[0], "job0_alone"), (solo[1], "job1_alone")):
            check(abs(100 * sum(g.play(s) for s in streams) / 64 / LIFE - float(rows[home][column])) < 0.0051, (home, column))
    print(f"checks {checks} mismatches {bad}")
    return bad != 0


sys.exit(main())
