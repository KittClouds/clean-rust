"""Checks a qst-v3 run without its code.

The library weighs whole vectors and skips transforms. This file draws the streams again from the seeds and plays the rules
one guess at a time in Python, never skipping; how often a transform is needed is counted from the rule's own evidence.
All streams of 16 signs and of single targets are repeated, and with 64 and 256 signs the noisy ones (quick: a few).
Usage: python -I -B verify_qst_v3.py RUN_DIR [quick]"""
import concurrent.futures, hashlib, json, math, pathlib, struct, sys

M64 = 2 ** 64 - 1
TICKS, EPISODES = 200, 100
SEED = 0xF3B20000
NOISES = range(0, 50, 5)
DRIFTS = [(5, 35), (35, 5), (10, 45), (45, 10)]
MAGIC, FILE_MAGIC = 0x51335351, int.from_bytes(b"!QSTV301"[::-1], "big")


def share(i, n, low, high): return min(max((i + .5) / n, low), high)
NEED = [min(64, int(14 / math.log((1 - p) / p))) for p in (share(i, 128, .004, .497) for i in range(65))]
GAIN = [max(1, int(64 * math.log((1 - p) * 15 / p) / 5.5)) for p in (share(i, 64, .004, .93) for i in range(65))]
V2_NEED = [12] * 7 + [14, 16, 18, 22, 26, 34, 48, 64, 80, 80]


def toward_zero(a, b): return a // b if a >= 0 else -(-a // b)


def mix(h, w):
    t = (h ^ w) * 0x9E3779B97F4A7C15 & M64
    t = (t ^ t >> 32) * 0xD6E8FEB86659FD93 & M64
    t ^= t >> 29
    return ((t << 23 | t >> 41) + 0x632BE59BD9B4E019) & M64


class Rng:
    def __init__(self, seed): self.s = seed
    def next(self):
        self.s = self.s + 0x9E3779B97F4A7C15 & M64
        z = self.s
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
        return z ^ z >> 31
    def below(self, n): return self.next() * n >> 64


ROWS = {}
def rows(k):
    if k not in ROWS: ROWS[k] = [sum((bin(g & i).count("1") & 1) << i for i in range(k)) for g in range(k)]
    return ROWS[k]
SCORES = {}
def scores(k, mask):
    """agreements minus disagreements with every key"""
    if k > 16: return [k - 2 * (mask ^ w).bit_count() for w in rows(k)]
    if mask not in SCORES: SCORES[mask] = [k - 2 * (mask ^ w).bit_count() for w in rows(k)]
    return SCORES[mask]


class V3:
    def __init__(self, k, either): self.k, self.either, self.answer = k, either, None
    def step(self, c):
        """c: scores; returns the key; self.skipped tells whether no transform was needed"""
        k = self.k
        if self.answer is None:
            size = [abs(v) for v in c] if self.either else c
            best = size.index(max(size))
            self.answer = best + k if self.either and c[best] < 0 else best
            self.evidence, self.level, self.seen, self.top, self.skipped = [0] * (2 * k if self.either else k), 9830, 1, 0, False
            return best
        all_ = c + [-v for v in c] if self.either else c
        own = all_[self.answer]
        d = (k - own) // 2
        window = w = 24 if k == 16 else 8
        if self.seen < window: self.seen += 1; w = min(self.seen + 3, window)
        self.level += toward_zero(d * (65536 // k) - self.level, w)
        self.skipped = self.top <= k - 4 * d
        e = [a + v - own if a + v > own else 0 for a, v in zip(self.evidence, all_)]
        top = max(e)
        need = min(NEED[min(self.level // 512, 64)], 40 if k == 16 else 64)
        if top > need:
            new, over = e.index(top), top - need
            e = [max(0, v - over) for v in e]
            e[self.answer], e[new], self.answer = max(0, need - over), 0, new
            top = max(e)
        self.evidence, self.top = e, top
        return self.answer % k


class V2:
    def __init__(self, k, signed): self.k, self.signed, self.answer = k, signed, None
    def step(self, c):
        if not self.signed: c = [abs(v) for v in c]
        k = self.k
        if self.answer is None:
            self.answer, self.level, self.evidence, self.top, self.skipped = c.index(max(c)), 0, [0] * k, 0, False
            return self.answer
        own = c[self.answer]
        d = (k - own) // 2
        self.level += d * {16: 256, 64: 64, 256: 16}[k] - (self.level + 8) // 16
        self.skipped = self.top <= k - 4 * d
        self.evidence = [a + v - own if a + v > own else 0 for a, v in zip(self.evidence, c)]
        self.top = max(self.evidence)
        if self.top >= V2_NEED[min(self.level // 2048, 16)]: self.answer, self.evidence, self.top = self.evidence.index(self.top), [0] * k, 0
        return self.answer


def alone(r):
    top = max(r)
    return r.index(top) if r.count(top) == 1 else None


class Clipped:
    def __init__(self): self.r = [0] * 16
    def signs(self, c):
        self.r = [v // 2 - min(8, 1 - min(r, 8)) for r, v in zip(self.r, c)]
        return alone(self.r)
    def lane(self, lane):
        self.r = [max(1, min(16, r + (8 if i == lane else 0))) - 2 for i, r in enumerate(self.r)]
        return alone(self.r)


class Hot:
    def __init__(self): self.answer = None
    def step(self, lane):
        if self.answer is None: self.answer, self.level, self.e = lane, 13107, [0] * 16; return lane
        gain = GAIN[min(self.level // 1024, 64)]
        if lane == self.answer: self.e = [max(0, v - gain) for v in self.e]
        else:
            self.e[lane] += gain
            over = self.e[lane] - 64
            if over > 0:
                self.e = [max(0, v - over) for v in self.e]
                self.e[self.answer], self.e[lane], self.answer = max(0, 64 - over), 0, lane
        self.level += ((0 if lane == self.answer else 65536) - self.level) // 128
        return self.answer


class Strikes:
    def __init__(self): self.answer, self.suspects = None, set()
    def step(self, lane):
        if self.answer is None: self.answer = lane
        elif lane == self.answer: self.suspects = set()
        elif lane in self.suspects: self.answer, self.suspects = lane, set()
        else: self.suspects.add(lane)
        return self.answer


def parity(k, seed, pct, late, dwell, turning, all_rules):
    """per rule: hits by episode, transforms"""
    rng, w, full = Rng(seed), rows(k), 2 ** k - 1
    out = [[[], 0] for _ in range(5)]
    for _ in range(EPISODES):
        rules = [V3(k, True), V3(k, False), V2(k, False), V2(k, True)][:4 if all_rules else 1]
        clipped, key, hits = Clipped(), 0, [0] * 5
        for t in range(TICKS):
            if t % dwell == 0:
                old = key
                while key == old or key == 0: key = rng.below(k)
                turned = turning and rng.below(2) == 1
            mask, p = w[key] ^ (full if turned else 0), pct if t < TICKS // 2 else late
            for i in range(k):
                if rng.below(100) < p: mask ^= 1 << i
            c = scores(k, mask)
            for n, r in enumerate(rules):
                hits[n] += r.step(c) == key
                out[n][1] += not r.skipped
            if k == 16: hits[4] += clipped.signs(c) == key
        for n in range(5): out[n][0].append(hits[n])
    return out


def one_hot(seed, pct, late, dwell):
    rng, out = Rng(seed), [[], [], [], []]
    for _ in range(EPISODES):
        rules, target, hits = [Hot().step, Strikes().step, Clipped().lane, lambda lane: lane], 255, [0] * 4
        for t in range(TICKS):
            if t % dwell == 0:
                old = target
                while target == old or target > 15: target = rng.below(16)
            lane = target
            if rng.below(100) < (pct if t < TICKS // 2 else late): lane = (target + 1 + rng.below(15)) % 16
            for n, r in enumerate(rules): hits[n] += r(lane) == target
        for n in range(4): out[n].append(hits[n])
    return out


def nemesis(game, part, pct, blocks):
    ours = 0
    for n in range(blocks):
        rng = Rng(mix(part << 32 | game << 24 | 50 << 16 | pct << 8, n))
        for _ in range(32):
            key, rule = 0 if game != 2 else 255, Hot() if game == 2 else V3(16, game == 0)
            for t in range(TICKS):
                if t % 50 == 0:
                    old = key
                    while key == old or key > 15 or (game != 2 and key == 0): key = rng.below(16)
                if game == 2:
                    seen = key
                    if rng.below(100) < pct: seen = (key + 1 + rng.below(15)) % 16
                else:
                    mask = rows(16)[key]
                    for i in range(16):
                        if rng.below(100) < pct: mask ^= 1 << i
                    seen = scores(16, mask)
                ours += rule.step(seen) == key
    return ours


def pair(cells):
    """sum, squares, cells clearly won, cells clearly lost"""
    out = [0, 0, 0, 0]
    for a, b in cells:
        d = [x - y for x, y in zip(a, b)]
        s, q = sum(d), sum(v * v for v in d)
        out[0] += s; out[1] += q
        out[2] += s > 0 and s * s > 9 * q; out[3] += s < 0 and s * s > 9 * q
    return out


def signed(v): return v - 2 ** 64 if v >> 63 else v


def snapshot(mode):
    """200 sealed ticks, a quarter of the inputs random"""
    rng, root, body, rule, skipped = Rng(mode + 70), mix(FILE_MAGIC, mode), b"", Hot() if mode == 2 else V3(16, mode == 0), 0
    for epoch in range(1, 201):
        # order of evaluation as in the library: the draw decides, then the value is drawn
        x = (rng.next() & (15 if mode == 2 else 65535)) if rng.below(4) == 0 else (3 if mode == 2 else 0xCCCC)
        before = rule.answer
        rule.step(x if mode == 2 else scores(16, x))
        if mode == 2: answer, evidence, need, status = rule.answer, max(rule.e), 64, 0
        else: answer, evidence, need, status = rule.answer % 16 | rule.answer // 16 << 8, rule.top, min(NEED[min(rule.level // 512, 64)], 40), int(rule.skipped)
        skipped += status
        last = mode | status << 8 | (before is not None and before != rule.answer) << 16 | MAGIC << 32
        for w in (x, answer, evidence, rule.level, need, epoch, last): root = mix(root, w)
        body += struct.pack("<8Q", x, answer, evidence, rule.level, need, epoch, root, last)
    image = struct.pack("<QIIQQ", FILE_MAGIC, 1, mode, 200, root) + body
    image += hashlib.sha256(image).digest()
    s = 0
    for byte in image: s = mix(s, byte)
    return [len(image), signed(root), signed(s), skipped]


def main():
    run = json.loads((pathlib.Path(sys.argv[1]) / "qst_v3_run_raw.json").read_text(encoding="utf8"))
    quick = "quick" in sys.argv[2:]
    checked = wrong = 0
    seen = set()
    def expect(name, got, want):
        nonlocal checked, wrong
        checked += 1
        if got != want:
            wrong += 1
            if wrong <= 20: print("MISMATCH", name, "got", got, "want", want)
    facts = run["facts"]
    def same(name, got): seen.add(name); expect(name, facts.get(name), got)
    with concurrent.futures.ProcessPoolExecutor(10) as pool:
        sweeps, single, drift, games = {}, {}, {}, {}
        for k in (16, 64, 256):
            for turning in (False, True):
                for dwell in (20, 50, 200):
                    use = [30, 40] if quick and k == 16 and dwell == 50 else [] if quick else NOISES if k == 16 else (NOISES if dwell == 50 else [30, 45]) if k == 64 else [40] if dwell == 50 else []
                    for p in use:
                        sweeps[k, turning, dwell, p] = pool.submit(parity, k, SEED + k * 1000 + dwell * 100000 + p + 500 * turning, p, p, dwell, turning, k < 256)
            for i, (a, b) in enumerate(DRIFTS):
                if k == 16 or k == 64 and not quick: drift[k, a, b] = pool.submit(parity, k, SEED + 0x40000000 + k * 1000 + i, a, b, 50, False, True)
        for dwell in (10, 20, 50, 200):
            for p in NOISES: single[dwell, p] = pool.submit(one_hot, SEED + 1 + dwell * 100000 + p, p, p, dwell)
        for i, (a, b) in enumerate(DRIFTS): drift[1, a, b] = pool.submit(one_hot, SEED + 0x40000000 + i, a, b, 50)
        for g, name in enumerate(("PARITY", "SIGNED", "ONE_HOT")):
            games[name] = [[pool.submit(nemesis, g, part, p, 1 if part == 0 else 4) for p in NOISES] for part in ((0,) if quick else (0, 2))]
        cells = {}
        for (k, turning, dwell, p), f in sweeps.items():
            r = f.result()
            name = f"parity.k{k}.dwell{dwell}{'.turning' if turning else ''}"
            total = [sum(x[0]) for x in r]
            if k < 256: same(f"{name}.{p}", [total[0], r[0][1], total[1], total[2], r[2][1], total[3], total[4]])
            else: seen.add(f"{name}.{p}"); expect(f"{name}.{p}", facts[f"{name}.{p}"][:2], [total[0], r[0][1]])
            cells.setdefault(name, []).append([x[0] for x in r])
        for name, rows_ in cells.items():
            if len(rows_) != 10: continue
            same(f"{name}.v3_against_v2", pair([(r[0], r[2]) for r in rows_]))
            if "turning" in name: continue
            same(f"{name}.known_against_signed_v2", pair([(r[1], r[3]) for r in rows_]))
            if name.startswith("parity.k16."): same(f"{name}.known_against_clipped", pair([(r[1], r[4]) for r in rows_]))
        for dwell in (10, 20, 50, 200):
            r = [single[dwell, p].result() for p in NOISES]
            for p, x in zip(NOISES, r): same(f"one_hot.dwell{dwell}.{p}", [sum(v) for v in x])
            same(f"one_hot.dwell{dwell}.v3_against_v2", pair([(x[0], x[1]) for x in r]))
            same(f"one_hot.dwell{dwell}.v3_against_clipped", pair([(x[0], x[2]) for x in r]))
        for (k, a, b), f in drift.items():
            r = f.result()
            mine, old = (r[0], r[1]) if k == 1 else (r[0][0], r[2][0])
            same(f"drift.{'one_hot' if k == 1 else f'k{k}'}.{a}_to_{b}", [sum(mine), sum(old)] + pair([(mine, old)])[2:])
        for name, parts in games.items():
            got = [sum(f.result() for f in part) for part in parts]
            seen.add(f"nemesis.{name}")
            expect(f"nemesis.{name}", facts[f"nemesis.{name}"][::3][:len(got)], got)
    sealed = json.loads((pathlib.Path(__file__).resolve().parents[2] / "nemesis/receipts/nemesis_run_raw.json").read_text(encoding="utf8"))
    for h in sealed["hunts"]:
        if h["noise"] == 255:
            f = facts[f"nemesis.{h['game']}"]
            expect("sealed " + h["game"], [f[1:3], f[4:6]], [h["search"], h["final"]])
    same("table.need", NEED)
    same("table.gain", GAIN)
    for mode, name in enumerate(("PARITY_EITHER", "PARITY_KNOWN", "ONE_HOT")): same(f"snapshot.{name}", snapshot(mode))
    for g in run["gates"]: expect(g["gate"], g["failures"], 0)
    for name, v in facts.items():  # the pooled verdicts, also of cells not replayed
        if "_against_" in name and "dwell10" not in name: expect(name + " is clear", v[0] > 0 and v[0] ** 2 > 9 * v[1], True)
    left = sorted(set(facts) - seen)
    print(f"CHECKED={checked} MISMATCHES={wrong} FACTS_REPEATED={len(seen)}/{len(facts)} NOT_COVERED={len(left)} facts: most of 64 and 256 signs, the stress runs, skip_exhaustive, hot_calls")
    sys.exit(0 if wrong == 0 and checked > (90 if quick else 190) else 1)


if __name__ == "__main__": main()
