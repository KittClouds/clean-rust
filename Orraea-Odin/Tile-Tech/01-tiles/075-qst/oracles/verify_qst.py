"""Independent check of a run: draws every stream with CPython's own random module, works everything out again by other
means (sums instead of butterflies, Python integers instead of wide words, distances instead of transforms) and compares
each number. Usage: python -I -B verify_qst.py RUN_DIR [quick]"""
import concurrent.futures, hashlib, json, pathlib, random, struct, sys

M64 = (1 << 64) - 1
NOISES, NOISES2 = (0, 5, 10, 15), (0, 5, 10, 15, 20, 25, 30, 35, 40, 45)
FWD = [0, 14, 5, 2, 12, 7, 11, 9, 15, 1, 3, 4, 6, 13, 8, 10]
CODE = {n: [sum(((x & k).bit_count() & 1) << x for x in range(n)) for k in range(n)] for n in (16, 64, 256)}
GROVER, PARITY, FEISTEL, LST = 0, 1, 2, 4
ACTIVE, FROZEN, THAWED, AMBIGUOUS, OVERFLOW = range(5)


def mix(h, w):
    z = (h ^ w) * 0x9E3779B97F4A7C15 & M64
    z = (z ^ z >> 32) * 0xD6E8FEB86659FD93 & M64
    z ^= z >> 29
    return ((z << 23 | z >> 41) + 0x632BE59BD9B4E019) & M64


class Chain:
    def __init__(self, root=0):
        self.root, self.epoch, self.raw = root, 0, b""

    def add(self, result, aux, peak, norm, mode, status, whts=0, sym=0, susp=0, ticks=0, flags=0, keep=False):
        self.epoch += 1
        for w in (result, aux, peak, norm, self.epoch, whts | sym << 32 | susp << 40 | ticks << 48 | mode << 56, status | flags << 16 | 0x51535431 << 32):
            self.root = mix(self.root, w)
        if keep:
            self.raw += struct.pack("<6QI6BHI", result, aux, peak, norm, self.epoch, self.root, whts, sym, susp, ticks, mode, status, 0, flags, 0x51535431)[:64]


def lowest_two(v):
    fold = 0
    for x in v:
        fold |= x
    return (fold & -fold).bit_length() - 1 if fold else 0


class Cryo:
    """Grover or parity controller; frozen: symbol and suspicion, else amplitudes, streak and ticks."""
    def __init__(self, mode, streak, thaw, cap, chain, keep=False):
        self.mode, self.need, self.thaw, self.cap, self.chain, self.keep = mode, streak, thaw, cap, chain, keep
        self.sym, self.score = 0, [0, 0, 0, 0] # hits, false freezes, freezes, transforms
        self.restart()

    def restart(self):
        self.x, self.frozen, self.susp, self.wins, self.last, self.ticks = [1] * 16, False, 0, 0, -1, 0

    def tick(self, mask, want=-1):
        flags, whts = 0, 0
        if self.frozen:
            sym = self.sym
            if self.mode == GROVER:
                good, peak, norm = mask >> sym & 1, 1, 1
            else:
                wrong = (mask ^ CODE[16][sym]).bit_count()
                good, peak, norm = min(wrong, 16 - wrong) <= 3, (16 - 2 * wrong) ** 2, 256
            flags = 2 if good else 0
            susp = self.susp = max(self.susp - 1, 0) if good else min(self.susp + 1, 15)
            status, ticks = FROZEN, 0
            if susp >= self.thaw:
                status, self.sym = THAWED, 0
                self.restart()
        else:
            if self.mode == GROVER:
                if max(map(abs, self.x)) > 1 << 19:
                    self.chain.add(0, mask, 0, 0, GROVER, OVERFLOW, keep=self.keep)
                    return OVERFLOW
                kicked = [-v if mask >> i & 1 else v for i, v in enumerate(self.x)]
                total = sum(kicked)
                self.x = [2 * total - 16 * v for v in kicked]
                shift = lowest_two(self.x)
                self.x = [v >> shift for v in self.x]
                self.ticks += 1
                whts = 2
            else:
                self.x = [16 - 2 * (mask ^ c).bit_count() for c in CODE[16]]
                whts = 1
            power = [v * v for v in self.x]
            peak, norm = max(power), sum(power)
            sym, ticks, susp, status = power.index(peak), self.ticks, 0, ACTIVE
            if 4 * peak >= (3 * norm if self.mode == GROVER else norm) and self.wins * (sym - self.last) == 0:
                self.wins, self.last = self.wins + 1, sym
                if self.wins >= self.need:
                    self.restart()
                    self.frozen, self.sym, self.last, self.x = True, sym, sym, [int(i == sym) for i in range(16)]
                    flags, status = 1, FROZEN
                    self.score[2] += 1
                    self.score[1] += sym != want
            else:
                self.wins, self.last = 0, -1
                if self.mode == GROVER and self.cap and self.ticks >= self.cap:
                    self.restart()
                    flags, status = 4, AMBIGUOUS
        self.chain.add(sym, mask, peak, norm, self.mode, status, whts, sym, susp, ticks, flags, self.keep)
        self.score[0] += sym == want
        self.score[3] += whts
        self.shown = (sym, peak, norm)
        return status

    def line(self):
        return self.score + [0]


class Reservoir:
    def __init__(self, chain):
        self.chain, self.sym, self.score = chain, 0, [0, 0, 0]
        self.restart()

    def restart(self):
        self.pool, self.frozen, self.susp, self.wins, self.last = [4] * 16, False, 0, 0, -1

    def tick(self, seen, want):
        flags, peak, norm, susp, status = 0, 0, 0, 0, ACTIVE
        if self.frozen:
            sym, status = self.sym, FROZEN
            flags = 2 if seen == sym else 0
            susp = self.susp = max(self.susp - 1, 0) if flags else min(self.susp + 1, 15)
            if susp >= 3:
                status = THAWED
                self.restart()
        else:
            self.pool = [p - p // 4 + 32 * (i == seen) for i, p in enumerate(self.pool)]
            peak, norm = max(self.pool), sum(self.pool)
            sym = self.pool.index(peak)
            if 4 * peak >= 3 * norm and self.last in (-1, sym):
                self.wins, self.last = self.wins + 1, sym
                if self.wins >= 2:
                    self.frozen, self.sym, self.susp, self.wins, flags, status = True, sym, 0, 0, 1, FROZEN
                    self.score[2] += 1
                    self.score[1] += sym != want
            else:
                self.wins, self.last = 0, -1
        self.chain.add(sym, seen, peak, norm, LST, status, 0, sym, susp, 0, flags)
        self.score[0] += sym == want


class Unitary:
    def __init__(self):
        self.x = [1] * 16

    def tick(self, mask):
        x = [-v if mask >> i & 1 else v for i, v in enumerate(self.x)]
        total = sum(x)
        x = [total - 8 * v for v in x]
        s = lowest_two(x)
        self.x = [v >> s for v in x]
        size = [abs(v) for v in self.x]
        self.best = size.index(max(size))
        return self.best


def targets(rng, low, high):
    t = [rng.randint(low, high)]
    while len(t) < 4:
        c = rng.randint(low, high)
        if c != t[-1]:
            t.append(c)
    return t


def one_hot(label, seed, pct):
    rng, chain, total = random.Random(seed), Chain(), {k: [0] * 5 for k in ("f1", "f2", "unitary", "lst")}
    for _ in range(100):
        t4 = targets(rng, 0, 15)
        f1, f2, u, lst = Cryo(GROVER, 1, 3, 4, chain), Cryo(GROVER, 2, 3, 4, chain), Unitary(), Reservoir(chain)
        for t in range(200):
            want = t4[t // 50]
            seen = (want + 1 + rng.randrange(15)) % 16 if rng.randrange(100) < pct else want
            f1.tick(1 << seen, want)
            f2.tick(1 << seen, want)
            lst.tick(seen, want)
            total["unitary"][0] += u.tick(1 << seen) == want
            total["unitary"][3] += 2
        for k, s in (("f1", f1.line()), ("f2", f2.line()), ("lst", lst.score + [0, 0])):
            total[k] = [a + b for a, b in zip(total[k], s)]
    out = {f"one_hot.{label}.{pct}.{k}": v for k, v in total.items()}
    return out | {f"one_hot.{label}.{pct}.root": [chain.root]}


def parity(label, seed, pct):
    rng, chain, q, always, lst = random.Random(seed), Chain(), [0] * 5, [0] * 5, 0
    for _ in range(100):
        keys, c = targets(rng, 1, 15), Cryo(PARITY, 2, 3, 0, chain)
        for t in range(200):
            want = keys[t // 50]
            mask = CODE[16][want]
            for x in range(16):
                if rng.randrange(100) < pct:
                    mask ^= 1 << x
            c.tick(mask, want)
            one = Cryo(PARITY, 2, 3, 0, chain)
            one.tick(mask, want)
            always = [a + b for a, b in zip(always, one.line())]
            lst += want == 0 # equal magnitudes everywhere leave the first lane in front
        q = [a + b for a, b in zip(q, c.line())]
    n = f"parity.{label}.{pct}."
    return {n + "qst": q, n + "always": always, n + "lst": [lst, 0, 0, 0, 0], n + "root": [chain.root]}


def rabi_and_ambiguity(run):
    out, chain, u = {}, Chain(), Unitary()
    cryo, bare = Cryo(GROVER, 1, 2, 4, chain), Cryo(GROVER, 255, 3, 0, chain)
    shares, hits, stop = [], 0, -1
    for t in range(40):
        want = 5 if t < 20 else 13
        hits += u.tick(1 << want) == want
        p = [v * v for v in u.x]
        shares.append((20000 * p[want] + sum(p)) // (2 * sum(p)))
        cryo.tick(1 << want, want)
        if bare.tick(1 << want, want) == OVERFLOW and stop < 0:
            stop = t
    out["rabi_share"], out["rabi"] = shares, [hits, 80, cryo.score[0], cryo.score[3], stop]

    def follow(c, tied, after):
        early = flags = top = 0
        at = sym = -1
        for t in range(32):
            status = c.tick(tied if t < 16 else after)
            if t < 16:
                early += c.frozen
                flags += status == AMBIGUOUS
                top = max(top, -(-10000 * c.shown[1] // c.shown[2]))
            elif c.frozen and at < 0:
                at, sym = t, c.sym
        return [early, flags, top, at + 1, sym + 1]

    u, streak, last, top, frozen = Unitary(), 0, -1, 0, -1
    for t in range(32):
        best = u.tick(0x820 if t < 16 else 0x20)
        p = [v * v for v in u.x]
        if t < 16:
            top = max(top, (20000 * p[best] + sum(p)) // (2 * sum(p)))
        streak = streak + 1 if 4 * p[best] >= 3 * sum(p) and (streak == 0 or best == last) else 0
        last = best
        if streak == 2 and frozen < 0:
            frozen = t
    out["ambiguity.pair.without_reset"] = [int(0 <= frozen < 16), 0, top, frozen + 1, best + 1 if frozen >= 0 else 0]
    chain = Chain()
    new = lambda: Cryo(GROVER, 2, 3, 4, chain)
    out["ambiguity.pair.with_reset"] = follow(new(), 0x820, 0x20)
    out["ambiguity.triple.with_reset"] = follow(new(), 0x2084, 0x2084)
    early = wrong = late = 0
    for a in range(16):
        for b in range(16):
            if a != b:
                r = follow(new(), 1 << a | 1 << b, 1 << a)
                early, wrong, late = early + r[0], wrong + (r[4] != a + 1), max(late, r[3] - 1)
    out["ambiguity.all_pairs"], out["ambiguity.root"] = [early, wrong, late], [chain.root]
    return out


SIGN = [[1 - 2 * ((i & k).bit_count() & 1) for i in range(16)] for k in range(16)]
TURN = [1, 1j, -1, -1j]


def gauss_kick(x, mask, turns): # pairs (re, im)
    for _ in range(turns % 4):
        x = [(-b, a) if mask >> i & 1 else (a, b) for i, (a, b) in enumerate(x)]
    return x


def gauss_transform(x):
    return [(sum(s * a for s, (a, _) in zip(row, x)), sum(s * b for s, (_, b) in zip(row, x))) for row in SIGN]


def feistel(x, mask, turns, chain, back=False):
    top = max(abs(v) for p in x for v in p)
    whts = drop = status = 0
    if top > 1 << 20:
        status = OVERFLOW
    else:
        whts = 1
        if back:
            x = gauss_kick(gauss_transform([x[FWD[i]] for i in range(16)]), mask, -turns)
        else:
            y = gauss_transform(gauss_kick(x, mask, turns))
            x = [y[FWD.index(i)] for i in range(16)]
        drop = lowest_two([v for p in x for v in p])
        x = [(a >> drop, b >> drop) for a, b in x]
    power = [a * a + b * b for a, b in x]
    chain.add(drop, mask | (turns % 4) << 16, max(power), sum(power), FEISTEL, status, whts, power.index(max(power)), flags=8 if back else 0)
    return x, status, drop


def feistel_suite(run):
    chain, one = Chain(), [(1, 0)] * 16
    ab = feistel(feistel(one, 0x16, 1, chain)[0], 0x5800, 2, chain)[0]
    ba = feistel(feistel(one, 0x5800, 2, chain)[0], 0x16, 1, chain)[0]
    rng = random.Random(999)
    steps = [(rng.randrange(1 << 16), rng.choice((1, 2, 3))) for _ in range(12)]
    first = x = [(int(i == 0), 0) for i in range(16)]
    growth = []
    for m, q in steps:
        x = feistel(x, m, q, chain)[0]
        growth.append(max(abs(v) for p in x for v in p))
    for m, q in reversed(steps):
        x = feistel(x, m, q, chain, True)[0]
    wrong = sum(a != b for p, q in zip(x, first) for a, b in zip(p, q))
    horizon = 0
    while True:
        x, status, _ = feistel(x, rng.randrange(1 << 16), rng.choice((1, 2, 3)), chain)
        if status:
            break
        horizon += 1
    odd, z = [], first
    for _ in range(12):
        z = [p if i < 3 else (0, 0) for i, p in enumerate(gauss_transform(z))]
        s = lowest_two([v for p in z for v in p])
        z = [(a >> s, b >> s) for a, b in z]
        odd.append(max(abs(v) for p in z for v in p))
    return {"feistel.growth": growth, "feistel.odd_growth": odd, "feistel.suite": [len(set(FWD)), int(ab != ba), wrong, horizon], "feistel.root": [chain.root]}


class Sm:
    def __init__(self, s):
        self.s = s

    def __call__(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & M64
        z = (self.s ^ self.s >> 30) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
        return z ^ z >> 31

    def below(self, n):
        return self() * n >> 64


def born(run):
    def count(weights, want, seed): # draws by comparing with exact fractions of 2^64
        total, low = sum(weights), sum(weights[:want])
        lo, hi = -(-(low << 64) // total), -(-((low + weights[want]) << 64) // total)
        rng = Sm(seed)
        return sum(lo <= rng() < hi for _ in range(65536))
    return {"born_4_of_7": [count([1, 1, 1, 4], 3, 0x20261224), count([1, 1, 4, 1], 2, 0x20261225)], "born_9_of_11": [count([1, 1, 9], 2, 0x20261224)],
            "born_2_of_7": [count([2, 5], 0, 0x20261224)], "one_shot_parity": [16, 1], "quad_phase": [16]}


def snapshots(run):
    """Builds both snapshots from the written format and compares a fold over every byte."""
    out = {}
    for name, mode, cap in (("grover", GROVER, 4), ("parity", PARITY, 0)):
        root = mix(mix(0x31304E5354535131, 77), mode | 2 << 8 | 3 << 16 | cap << 24)
        rng, chain = random.Random(77), Chain(root)
        c = Cryo(mode, 2, 3, cap, chain, keep=True)
        for t in range(20):
            want = 5 if t < 10 else 13
            mask = 1 << want | (t < 5) << 11
            if mode == PARITY:
                mask = CODE[16][want]
                for x in range(16):
                    mask ^= (rng.randrange(100) < 8) << x
            c.tick(mask)
        head = struct.pack("<QI5B3xIQQQ", 0x31304E5354535131, 1, mode, 2, 3, cap, 0, 20, 77, chain.root, 20)
        state = struct.pack("<16q16q4BbB18x", *c.x, *[0] * 16, c.frozen, c.sym, c.susp, c.wins, c.last, c.ticks)
        image = head + state + chain.raw
        image += hashlib.sha256(image).digest()
        fold = 0
        for b in image:
            fold = mix(fold, b)
        out[f"snapshot.{name}"] = [len(image), chain.root, fold]
    return out


NEED = [12] * 7 + [14, 16, 18, 22, 26, 34, 48, 64, 80, 80]


class Evidence:
    """Works with distances only and always updates; says separately whether the rule would have skipped the transform."""
    def __init__(self, n, fixed):
        self.n, self.fixed, self.key, self.level = n, fixed, None, 0
        self.evidence, self.whts, self.moves = [0] * n, 0, 0

    def tick(self, far):
        n = self.n
        if self.key is None:
            self.key = far.index(min(far))
            self.whts += 1
            self.moves += self.key != 0
            return self.key
        d = far[self.key]
        self.level += d * (4096 // n) - (self.level + 8) // 16
        self.whts += max(self.evidence) > n - 4 * d
        gain = 2 * d
        self.evidence = [e + gain - 2 * f if e + gain > 2 * f else 0 for e, f in zip(self.evidence, far)]
        top = max(self.evidence)
        if top >= (self.fixed or NEED[min(self.level // 2048, 16)]):
            self.key, self.evidence = self.evidence.index(top), [0] * n
            self.moves += 1
        return self.key


def wide_parity(n, dwell, pct):
    rng, chain = Sm(0xF1A10000 + n * 1000 + dwell * 100_000 + pct), Chain()
    r = dict(v2=[0, 0, 0], fixed=[0, 0], always=0, leaky=0, v1=[0, 0])
    for _ in range(100):
        a, b, pool, key = Evidence(n, 0), Evidence(n, 12), [0] * n, 0
        v1 = Cryo(PARITY, 2, 3, 0, chain) if n == 16 else None
        for t in range(200):
            if t % dwell == 0:
                old = key
                while key in (old, 0):
                    key = rng.below(n)
            mask = CODE[n][key]
            for i in range(n):
                if rng.below(100) < pct:
                    mask ^= 1 << i
            far = [min(d := (mask ^ c).bit_count(), n - d) for c in CODE[n]]
            r["v2"][0] += a.tick(far) == key
            r["fixed"][0] += b.tick(far) == key
            r["always"] += far.index(min(far)) == key
            pool = [p + 16 * (n - 2 * f) - p // 4 for p, f in zip(pool, far)]
            r["leaky"] += pool.index(max(pool)) == key
            if v1:
                v1.tick(mask, key)
        r["v2"][1:] = r["v2"][1] + a.whts, r["v2"][2] + a.moves
        r["fixed"][1] += b.whts
        if v1:
            r["v1"] = [r["v1"][0] + v1.score[0], r["v1"][1] + v1.score[3]]
    return {f"v2_parity.k{n}.dwell{dwell}.{pct}": r["v2"] + r["fixed"] + [r["always"], r["leaky"]] + r["v1"]}


def two_strikes(dwell, pct):
    rng, chain, v2, moves, last, v1_hits, lst_hits = Sm(0xF1A10001 + dwell * 100_000 + pct), Chain(), 0, 0, 0, 0, 0
    for _ in range(100):
        answer, count, target, v1, lst = None, [0] * 16, 255, Cryo(GROVER, 2, 3, 4, chain), Reservoir(chain)
        for t in range(200):
            if t % dwell == 0:
                old = target
                while target in (old, 255):
                    target = rng.below(16)
            seen = (target + 1 + rng.below(15)) % 16 if rng.below(100) < pct else target
            if answer is None:
                answer = seen
                moves += seen != 0
            elif seen == answer:
                count = [max(c - 1, 0) for c in count]
            else:
                count[seen] += 1
                if count[seen] == 2:
                    answer, count = seen, [0] * 16
                    moves += 1
            v2 += answer == target
            last += seen == target
            v1.tick(1 << seen, target)
            lst.tick(seen, target)
        v1_hits += v1.score[0]
        lst_hits += lst.score[0]
    return {f"v2_one_hot.dwell{dwell}.{pct}": [v2, moves, last, v1_hits, lst_hits]}


def ring(run):
    """How long the integer form lasts, and the norm of the end state."""
    p, rng, chain = (1 << 61) - 1, Sm(4), Chain()
    x, status, followed = [(int(i == 0), 0) for i in range(16)], 0, 0
    while True:
        w = rng()
        x, status, _ = feistel(x, w & 0xFFFF, w >> 16 & 3, chain)
        if status:
            break
        followed += 1
    end = list(zip(run["ring.re"], run["ring.im"]))
    ok = all(0 <= v < p for q in end for v in q)
    return {"ring": [followed, STEPS, sum(a * a + b * b for a, b in end) % p if ok else -1]}


STEPS = 1_000_000
PAIRS = [(i, i + h) for h in (8, 4, 2, 1) for i in range(16) if not i & h]


def ring_half(run, back):
    """Half of the million steps from the start, or the other half undone from the recorded end; both must meet."""
    p, quarter, half = (1 << 61) - 1, 1 << 59, STEPS // 2
    gamma = 0x9E3779B97F4A7C15
    x = list(zip(run["ring.re"], run["ring.im"])) if back else [(int(i == 0), 0) for i in range(16)]
    for t in range(half):
        w = Sm(4 + (STEPS - 1 - t if back else t) * gamma & M64)()
        if back:
            x = [x[FWD[i]] for i in range(16)]
        else:
            x = gauss_kick(x, w & 0xFFFF, w >> 16 & 3)
        re, im = [a for a, _ in x], [b for _, b in x]
        for v in re, im:
            for i, j in PAIRS:
                v[i], v[j] = v[i] + v[j], v[i] - v[j]
        x = [(a * quarter % p, b * quarter % p) for a, b in zip(re, im)]
        if back:
            x = gauss_kick(x, w & 0xFFFF, -(w >> 16 & 3))
        else:
            z = [None] * 16
            for i, q in enumerate(x):
                z[FWD[i]] = q
            x = z
    return [(a % p, b % p) for a, b in x]


def exhaustive(run): # the bound over all observations and keys, from distances: how far another key's gain exceeds 4d - 16
    worst = -99
    for m in range(65536):
        far = [min(d := (m ^ c).bit_count(), 16 - d) for c in CODE[16]]
        first, second = sorted(far)[:2]
        for k in far:
            other = second if k == first else first
            worst = max(worst, 2 * (k - other) - (4 * k - 16))
    return {"v2_exhaustive": [worst + 16, 0]}


def main():
    run = json.loads((pathlib.Path(sys.argv[1]) / "qst_run_raw.json").read_text(encoding="utf8"))["facts"]
    quick = len(sys.argv) > 2 # for the deliberate faults: every kind of check, fewer streams
    jobs = [(wide_parity, 256, 50, p) for p in (15, 25, 35)] + [(wide_parity, 64, 50, p) for p in NOISES2]
    jobs += [(wide_parity, 16, d, p) for d in (20, 50, 200) for p in NOISES2]
    for p in NOISES:
        jobs += [(one_hot, "inherited", 20261224 + 997 * p, p), (parity, "inherited", 20269999 + 313 * p, p)]
        for s in range(1, 9):
            jobs += [(one_hot, f"fresh_{s}", 700_000 + s * 1000 + p, p), (parity, f"fresh_{s}", 800_000 + s * 1000 + p, p)]
    jobs += [(two_strikes, d, p) for d in (10, 50, 200) for p in NOISES2]
    jobs += [(f, run) for f in (rabi_and_ambiguity, feistel_suite, born, snapshots, ring, exhaustive)]
    if quick:
        jobs = [j for j in jobs if not (str(j[1]).startswith("fresh") or j[0] is wide_parity and j[1:3] != (16, 50) or j[0] is two_strikes and j[1] != 50)]
    want = {}
    with concurrent.futures.ProcessPoolExecutor(2 if quick else 10) as pool:
        halves = [] if quick else [pool.submit(ring_half, run, back) for back in (False, True)]
        for f in [pool.submit(*j) for j in jobs]:
            want |= f.result()
        if halves:
            meet = halves[0].result() == halves[1].result() # every step can be undone, so meeting proves the end state
            want |= {k: run[k] if meet else None for k in ("ring.re", "ring.im")}
    wrong = [k for k, v in want.items() if run.get(k) != v]
    for k in wrong[:20]:
        print(f"MISMATCH {k}: run {run.get(k)}, checker {want[k]}")
    left = sorted(set(run) - set(want))
    print(f"CHECKED={len(want)} NUMBERS={sum(len(v or []) for v in want.values())} MISMATCHES={len(wrong)} NOT_COVERED={len(left)}: {' '.join(left)}")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
