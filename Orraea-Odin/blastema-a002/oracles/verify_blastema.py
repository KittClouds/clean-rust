"""Plays the grown genomes again from the written rules alone, in plain Python, and checks the sealed tables.
usage: python verify_blastema.py ROUND GENOME_DIR EVIDENCE_DIR [PROCESSES]"""
import concurrent.futures, csv, math, sys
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
    """yields the inputs of the lanes, the right lane and the pace"""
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
        prey, noise, dwell, beat = homes[at]
        if stay == 0:
            k = luck.below(14) + 1
            key = k + (k >= key)
            stay = dwell if beat else 1 + luck.below(2 * dwell - 1)
        left -= 1; stay -= 1
        if prey == "TARGETS":
            lane = key
            if luck.chance(noise): lane = (key + 1 + luck.below(15)) % 16
            x = [8 * (i == lane) for i in range(LANES)]
        else:
            seen = [b ^ luck.chance(noise) for b in walsh(key)]
            x = [abs(8 - sum(a != b for a, b in zip(seen, walsh(i)))) for i in range(LANES)]
        yield x, key, dwell


def clip(v): return max(-128, min(127, v))


OPS = [lambda a, b: clip(a + b), lambda a, b: clip(a - b), lambda a, b: a ^ b, min, max] + [lambda a, b, s=s: a >> s for s in (1, 2, 3, 4)]


class Genome:
    def __init__(self, text):
        w = list(map(int, text.split()))
        self.n, self.slow, self.third, self.news_slow = w[:4]
        self.taste, self.trust, self.news = w[4:11], w[11:18], w[18:21]
        self.fate = {(i, j, k): w[21 + 32 * i + 4 * j + k] for i in range(8) for j in range(8) for k in range(4)}
        w = w[277:]
        self.jobs = []
        for _ in range(self.n):
            n = w[0]
            self.jobs.append([tuple(w[1 + 3 * i:4 + 3 * i]) for i in range(n)])
            w = w[1 + 3 * n:]
        assert not w

    def play(self, stream):
        """the number of right answers, and of ticks on each program"""
        r, taste, trust, news, answer, stranger, right = [0] * LANES, 12 * 256, 5 * 256, 0, 0, 0, 0
        home, guest, held = 0, 0, 0
        self.on = [0] * self.n
        memo = {}
        for x, key, pace in stream:
            taste += (sum(x) * 256 - taste) >> self.slow
            trust += (x[answer] * 256 - trust) >> self.slow
            if self.third in (1, 2): news += (max(0, x[stranger] - x[answer]) * 256 - news) >> self.news_slow
            if self.third == 3: news = 8 * pace
            job = self.fate[sum(taste >= c for c in self.taste), sum(trust >= c for c in self.trust), sum(news >= c for c in self.news)]
            self.on[job] += 1
            moods = max(0, min(127, (taste - 2048) >> 6)), max(0, min(127, trust >> 4)), max(0, min(127, news >> 4))
            for i in range(LANES):
                at = (job, r[i], x[i], moods)
                if at not in memo:
                    v = [r[i], x[i], *CONSTANTS, *moods]
                    for op, a, b in self.jobs[job]: v.append(OPS[op](v[a], v[b]))
                    memo[at] = v[-1]
                r[i] = memo[at]
            top = max(r)
            answer = r.index(top) if top > -128 else 0
            if self.third == 1: stranger = max((i for i in range(LANES) if i != answer), key=lambda i: (x[i], -i))
            if self.third == 2: stranger = (answer + 5) % LANES
            if self.third == 4:  # a new answer that comes four times running is a move
                if answer == home: held = 0
                elif answer == guest: held += 1
                else: guest, held = answer, 1
                moved = held == 4
                if moved: home, held = answer, 0
                news += (8192 * moved - news) >> self.news_slow
            right += top > -128 and r.count(top) == 1 and answer == key
        return right


def one_life(task):
    """one life with several cells: for each the right answers and the ticks on each program"""
    seed, homes, texts = task
    stream, said = list(life(seed, homes)), []
    for text in texts:
        g = Genome(text)
        said.append((g.play(stream), g.on))
    return said


def main():
    first_round, seeds = sys.argv[1] == "1", 40 if sys.argv[1] == "1" else 50
    evidence = Path(sys.argv[3])
    noises, stays = ((2, 8, 13, 18, 23, 28, 33, 38), (12, 30, 60, 120)) if first_round else ((1, 6, 11, 16, 22, 27, 32, 37), (9, 18, 45, 130))
    homes = [(p, n, d, first_round) for p in ("SIGNS", "TARGETS") for n in noises for d in stays]
    checks = bad = 0
    def check(ok, what):
        nonlocal checks, bad
        checks += 1
        if not ok:
            bad += 1
            print("MISMATCH", what)

    pool = concurrent.futures.ProcessPoolExecutor(int(sys.argv[4]) if len(sys.argv) > 4 else 4)
    genomes = {f.stem: f.read_text() for f in sorted(Path(sys.argv[2]).glob("*.txt"))}
    each = {}
    for row in csv.DictReader((evidence / "lives.csv").open()): each[int(row["life"])] = row
    for i, row in each.items(): check(all(int(v) > 0 for v in row.values() if v is not row["life"]), ("a life without a single right answer", i))
    some = range(0, len(each), 129)  # 32 of the final lives from as many herds, tick by tick
    for i, said in zip(some, pool.map(one_life, [(mix(seeds + 4 << 32, i), homes, list(genomes.values())) for i in some])):
        for name, (right, _) in zip(genomes, said): check(right == int(each[i][name]), (name, i))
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
    # the look inside: three worlds, all 64 lives, for the two cells that matter most
    rows = {(r["cell"], r["prey"], int(r["noise"]), int(r["stay"])): r for r in csv.DictReader((evidence / "senses.csv").open())}
    for home in (("SIGNS", 0, 10), ("SIGNS", 25, 10), ("SIGNS", 25, 200)):
        seed = (seeds + 6 << 16 | (home[0] == "TARGETS") << 24 | home[1] << 8 | home[2]) << 32 & M
        pair = ("stem", "stemmoved")
        said = list(pool.map(one_life, [(mix(seed, i), [(*home, first_round)], [genomes[n] for n in pair]) for i in range(64)]))
        for k, name in enumerate(pair):
            right, on = sum(s[k][0] for s in said), [sum(s[k][1][j] for s in said) for j in (0, 1)]
            row = rows[(name, *home)]
            check(abs(100 * right / 64 / LIFE - float(row["right_percent"])) < 0.0051, (name, home))
            check(min(abs(100 * n / 64 / LIFE - float(row["quick_on_percent"])) for n in on) < 0.051, (name, home, "quick"))
    if not first_round:  # who dances to the beat
        for r in csv.DictReader((evidence / "beat.csv").open()):
            if r["prey"] != "SIGNS" or r["noise"] != "0" or r["cell"] not in ("dancer", "stemmoved") or int(r["stay"]) not in (9, 10, 11): continue
            home, right = ("SIGNS", 0, int(r["stay"]), r["beat"] == "true"), 0
            for said in pool.map(one_life, [(mix((seeds + 9 << 16 | home[2]) << 32, i), [home], [genomes[r["cell"]]]) for i in range(32)]): right += said[0][0]
            check(abs(100 * right / 32 / LIFE - float(r["right_percent"])) < 0.0051, r)
    print(f"checks {checks} mismatches {bad}")
    return bad != 0


if __name__ == "__main__": sys.exit(main())
