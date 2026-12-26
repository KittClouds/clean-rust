"""Independent check of an xbar-law-a002 run. Python 3 standard library only.

Usage: python -I -B verify_xbar_law.py RUN_DIR

Works out every number of xbar_law_run_raw.json and every field of every sealed receipt again, from the observations
alone, and compares. The ranges of the static checks come from trying every input, not from interval rules.
Exit 0: no mismatch.
"""
import hashlib, json, random, struct, sys
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from itertools import permutations
from pathlib import Path

M64 = (1 << 64) - 1
CEIL = 1 << 20
N = 128
_draw = random.Random(20261224)
X0 = [_draw.randint(-8, 8) for _ in range(N)]
X1 = [_draw.randint(-8, 8) for _ in range(N)]
CTX = [_draw.randrange(16) for _ in range(N)]
A, B = range(0, N, 2), range(1, N, 2)


# Laws are plain functions of (x0, x1, ctx). All of them read x0, so a pipeline puts its wire there.
def half(lo, m, b): return lambda x0, x1, c: m * x0 + b if x0 >= lo else 0
def band(lo, hi, b): return lambda x0, x1, c: b if lo <= x0 < hi else 0


F3, G3, H3 = half(-2, 2, 4), half(4, 2, -8), band(4, 29, 17)
PAR = lambda x0, x1, c: 11 if bin(c & 0b1101).count("1") % 2 else 0
BIL = lambda x0, x1, c: (x0 * x1) // 2 if x0 >= -8 else 0
POS, NEG, NEAR = half(-9, 3, 2), half(-9, -3, -2), half(-9, -3, -1)
BANK = [F3, G3, H3, PAR, BIL, POS]
TUG = [F3, G3, H3, PAR, POS, NEG]
SIDES = [  # (packed form, test)
    ((0, 0, 0, 0), lambda a, b: a >= 0), ((0, 1, 0, 0), lambda a, b: b >= 0),
    ((1, 1, 1, 0), lambda a, b: a + b >= 0), ((1, 1, -1, 0), lambda a, b: a - b >= 0),
    ((0, 0, 0, -4), lambda a, b: a >= -4), ((0, 0, 0, 4), lambda a, b: a >= 4),
    ((0, 1, 0, -4), lambda a, b: b >= -4), ((0, 1, 0, 4), lambda a, b: b >= 4),
]
ABSTAIN, SINGLE, LOCAL, ADD, CHAIN2, MODULATE, SWITCH, CHAIN3 = range(8)
OK, CYCLE, OVERFLOW, DEAD, DOWN = range(5)
COST = {ABSTAIN: 0, SINGLE: 1, LOCAL: 2, ADD: 3, CHAIN2: 4, MODULATE: 4, SWITCH: 5, CHAIN3: 6}


def pipe(laws, x0, x1, c):
    for law in laws:
        x0 = law(x0, x1, c)
    return x0


def on_all(fn): return [fn(*t) for t in zip(X0, X1, CTX)]


def static_check(laws, path, lo, hi):
    """Status and stage ranges, trying every value the wire can take."""
    if len(set(path)) < len(path): return CYCLE, []
    wire, ranges = range(lo, hi + 1), []
    for k in path:
        out = [laws[k](v, x1, c) for v in wire for x1 in ((-8, 0, 8) if laws[k] is BIL else (0,)) for c in ((0, 1) if laws[k] is PAR else (0,))]
        a, b = min(out), max(out)
        ranges.append((a, b))
        if max(-a, b) > CEIL: return OVERFLOW, ranges
        if a == b == 0: return DEAD, ranges
        wire = range(a, b + 1)
    return OK, ranges


class Pool:
    def __init__(self, bank):
        self.bank, k = bank, range(len(bank))
        self.base = [on_all(law) for law in bank]
        self.down = {}
        for f, g in permutations(k, 2):
            both = [(p, q) for p, q in zip(self.base[f], self.base[g]) if p and q]
            loud, net = sum(abs(p) + abs(q) for p, q in both), sum(abs(p + q) for p, q in both)
            self.down[f, g] = loud > 2 * net and loud > 0
        fine = {(f, g) for f, g in permutations(k, 2) if static_check(bank, (f, g), -8, 8)[0] == OK}
        # Same order as the library: ties go to the first.
        self.tiers = {1: [((SINGLE, f, -1, -1), self.base[f]) for f in k]}
        self.tiers[3] = [((ADD, f, g, -1), [p + q for p, q in zip(self.base[f], self.base[g])]) for f in k for g in k if f < g and not self.down[f, g]]
        self.tiers[4] = [((CHAIN2, f, g, -1), on_all(lambda *t: pipe((bank[f], bank[g]), *t))) for f, g in permutations(k, 2) if (f, g) in fine]
        self.tiers[4] += [((MODULATE, f, g, -1), [q if p else 0 for p, q in zip(self.base[f], self.base[g])]) for f, g in permutations(k, 2)]
        self.tiers[5] = [((SWITCH, f, g, s), [q if test(a, b) else p for p, q, a, b in zip(self.base[f], self.base[g], X0, X1)])
                         for f, g in permutations(k, 2) for s, (_, test) in enumerate(SIDES)]
        self.tiers[6] = [((CHAIN3, f, g, h), on_all(lambda *t: pipe((bank[f], bank[g], bank[h]), *t)))
                         for f, g, h in permutations(k, 3) if (f, g) in fine and static_check(bank, (f, g, h), -8, 8)[0] == OK]


def left(y, p, idx): return sum(abs(y[i] - p[i]) for i in idx)


def earns(y, p):
    active = [i for i in B if p[i]]
    size, gain = sum(abs(p[i]) for i in active), left(y, [0] * N, B) - left(y, p, B)
    harm = sum(max(0, abs(y[i] - p[i]) - abs(y[i])) for i in active)
    good, bad = sum(y[i] * p[i] > 0 for i in active), sum(y[i] * p[i] < 0 for i in active)
    signs = len(active) >= 8 and good > bad and (good - bad) ** 2 >= 16 * len(active)
    clean = len(active) >= 10 and not bad and not harm and gain == size
    return (signs or clean) and 4 * gain >= size and gain > 2 * harm


def clearly_better(y, new, old):
    d = [abs(y[i] - old[i]) - abs(y[i] - new[i]) for i in B if new[i] != old[i]]
    wins, losses, harm = sum(v > 0 for v in d), sum(v < 0 for v in d), -sum(v for v in d if v < 0)
    return wins + losses >= 6 and wins > losses and sum(d) > 2 * harm and (losses == 0 or (wins - losses) ** 2 >= 16 * (wins + losses))


def pays_for_itself(y, new, old):
    """What is saved over all observations is worth six average ones, and half B is no worse."""
    before, after = left(y, old, range(N)), left(y, new, range(N))
    return after < before and (before - after) * N >= 6 * before and left(y, new, B) <= left(y, old, B)


def shape(e):
    for axis in (X0, X1, CTX):
        groups = defaultdict(list)
        for k, v in zip(axis, e): groups[k].append(v)
        saved = []
        for g in groups.values():
            m = sorted(g)[len(g) // 2]
            saved.append(sum(map(abs, g)) - sum(abs(v - m) for v in g))
        s = sum(saved)
        if s > 0 and 4 * s >= sum(map(abs, e)) and s * s >= 8 * sum(v * v for v in saved): return True
    return False


def compile_(pool, y, budget):
    kept, single, ops = None, None, 0
    for price in (1, 3, 4, 5, 6):
        if price > budget: break
        tier = pool.tiers[price]
        ops += len(tier)
        w, p = min(tier, key=lambda c: (left(y, c[1], A), left(y, c[1], B)))
        if price == 1: single = left(y, p, B)
        if not earns(y, p): continue
        if kept is None:
            if price > 1 and left(y, p, B) >= single: continue
        elif not clearly_better(y, p, kept[1]) and not pays_for_itself(y, p, kept[1]): continue
        kept = (w, p)
        if y == p: break
    w, p = kept or ((ABSTAIN, -1, -1, -1), [0] * N)
    rest = [v - q for v, q in zip(y, p)]
    return {"w": w, "cost": COST[w[0]], "l1": sum(map(abs, y)), "rest": sum(map(abs, rest)), "err_b": left(y, p, B),
            "shape": shape(rest), "ops": ops, "down": w[0] == SWITCH and pool.down[w[1], w[2]]}


def mix(z):
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
    return z ^ (z >> 31)


FAMILIES = ("TINY", "RARE", "BURST", "OFTEN", "GROWS", "BELL", "WIDE", "ONE_SIDE")


def noise(kind, seed):
    s = seed

    def below(n):
        nonlocal s
        s = (s + 0x9E3779B97F4A7C15) & M64
        return ((mix(s) >> 32) * n) >> 32

    def between(lo, hi): return lo + below(hi - lo + 1)
    def spike(): return 50 if below(2) == 1 else -50
    out = []
    for x, c in zip(X0, CTX):
        if kind == "TINY": e = between(-1, 1)
        elif kind == "RARE": e = spike() if below(10) == 0 else 0
        elif kind == "BURST": e = between(-25, 25) if c % 4 == 1 else between(-1, 1)
        elif kind == "OFTEN": e = spike() if below(10) < 3 else 0
        elif kind == "GROWS": e = between(-abs(x), abs(x))
        elif kind == "BELL": e = sum(between(-2, 2) for _ in range(6))
        elif kind == "WIDE": e = between(-8, 8)
        else:
            e = between(-2, 2)
            e += 50 if below(10) < 2 else 0
        out.append(e)
    return out


def trials(job):
    kind, seed0, count = job
    pool, t = Pool(BANK), [0] * 5
    chain, gated = on_all(lambda *a: pipe((F3, G3), *a)), [q if p else 0 for p, q in zip(pool.base[3], pool.base[4])]
    for s in range(count):
        e = noise(kind, seed0 + s)
        t[0] += compile_(pool, e, 5)["w"][0] != ABSTAIN
        w = compile_(pool, [a + b for a, b in zip(chain, e)], 5)["w"]
        t[1] += w == (CHAIN2, 0, 1, -1)
        t[2] += w == (ADD, 0, 1, -1)
        t[3] += compile_(pool, [a + b for a, b in zip(gated, e)], 5)["w"] == (MODULATE, 3, 4, -1)
        t[4] += shape(e)
    return t


def best_band(bad, axis):
    """Tries every band whose ends are observed values."""
    best = (0, 0, -1)
    seen = sorted(set(axis))
    for lo in seen:
        for hi in seen:
            inside = [i for i in range(N) if lo <= axis[i] <= hi]
            if hi < lo or any(bad[i] for i in inside): continue
            if len(inside) > best[0]: best = (len(inside), lo, hi)
    n, lo, hi = best
    if not n: return best
    below_, above = [v for v in seen if v < lo], [v for v in seen if v > hi]
    # Widen into the unobserved gap up to the neighbouring violation.
    if below_: lo = below_[-1] + 1
    if above: hi = above[0] - 1
    return n, lo, hi


def main(run):
    want, records = {}, []
    names = ("result", "aux", "delta", "resid", "kind", "drc", "cost", "organ", "status", "flags", "ops")

    def receipt(**k): records.append(tuple(k.get(n, 0) & M64 for n in names))

    def composition(pool, c):
        w, abstain = c["w"], c["w"][0] == ABSTAIN
        status = 3 if abstain else 2 if c["down"] else 0 if c["rest"] == 0 else 6
        aux = c["err_b"]
        if w[0] == SWITCH: aux = struct.unpack("<Q", struct.pack("<Bbhi", *SIDES[w[3]][0]))[0]
        receipt(result=w[0] | (w[1] & 255) << 8 | (w[2] & 255) << 16 | (w[3] & 255) << 24, aux=aux, delta=c["l1"] - c["rest"], resid=c["rest"],
                kind=w[0], drc=DOWN if c["down"] else OK, cost=c["cost"], organ=6 if abstain else 4, status=status, flags=c["shape"] | c["down"] << 2, ops=c["ops"])

    def put(name, c):
        for key, v in zip(("kind", "f", "g", "h"), c["w"]): want[f"{name}.{key}"] = v
        want.update({f"{name}.cost": c["cost"], f"{name}.resid_l1": c["rest"], f"{name}.drift": 0, f"{name}.shape": int(c["shape"])})

    want.update({"g0.warm_allocs": 0, "g0.receipt_bytes": 64, "g0.interval_bytes": 16})

    laws = [F3, G3, H3, band(4, 21, 14), half(0, 2, 0), half(20, 1, 0), half(40, 1, 0), half(-128, 127, 127)]
    for name, path, lo, hi in (("live2", (0, 3), -8, 8), ("live3", (0, 1, 2), -8, 8), ("cycle2", (0, 0), -8, 8), ("cycle3", (0, 1, 0), -8, 8),
                               ("live_wide", (7, 0), 0, 100), ("overflow2", (0, 7), 0, 8192), ("overflow3_middle", (4, 7, 2), 0, 8192),
                               ("overflow3_end", (4, 0, 7), 0, 8192), ("dead_early", (4, 5), -8, 8), ("dead_early3", (4, 5, 2), -8, 8), ("dead_late", (0, 1, 6), -8, 8)):
        status, ranges = static_check(laws, path, lo, hi)
        want.update({f"g1.{name}.status": status, f"g1.{name}.stages": len(ranges)})
        for s, (a, b) in enumerate(ranges): want.update({f"g1.{name}.lo{s}": a, f"g1.{name}.hi{s}": b})
        a, b = ranges[-1] if ranges else (0, 0)
        kind = CHAIN2 if len(path) == 2 else CHAIN3
        receipt(result=b, aux=a, kind=kind, drc=status, cost=COST[kind], organ=0, status=0 if status == OK else 4, ops=len(ranges))

    pool = Pool(BANK)
    apart = lambda p, q: sum(abs(a - b) for a, b in zip(on_all(lambda *t: pipe(p, *t)), on_all(lambda *t: pipe(q, *t))))
    shifts = [half(-128, 1, b) for b in (3, 5, -7)]
    want["g2.commuting2"] = apart(shifts[:2], shifts[1::-1])
    want["g2.commuting3"] = max(apart(shifts, p) for p in permutations(shifts))
    want["g2.directed2"] = apart((F3, G3), (G3, F3))
    orders = [apart((F3, G3, H3), p) for p in permutations((F3, G3, H3))]
    want["g2.directed3"] = max(orders)
    for k, d in enumerate(orders): want.update({f"g2.order{k}.defect": d, f"g2.order{k}.tag": 2 if d else 1})
    for key, n in (("commuting2", 2), ("commuting3", 6), ("directed2", 2), ("directed3", 6)):
        d = want[f"g2.{key}"]
        receipt(result=n, aux=d, organ=1, flags=0 if d else 2, ops=n * N)

    def run_one(pool, y, budget=6):
        c = compile_(pool, y, budget)
        composition(pool, c)
        return c

    chain2, chain3 = on_all(lambda *t: pipe((F3, G3), *t)), on_all(lambda *t: pipe((F3, G3, H3), *t))
    add, gated = [a + b for a, b in zip(pool.base[0], pool.base[3])], [q if p else 0 for p, q in zip(pool.base[3], pool.base[4])]
    put("g2.chain2", run_one(pool, chain2))
    put("g2.chain3", run_one(pool, chain3))

    put("g3.add", run_one(pool, add))
    put("g3.modulate", run_one(pool, gated))
    pos, neg = on_all(POS), on_all(NEG)
    put("g3.switch", run_one(Pool(TUG), [p if x >= 0 else q for p, q, x in zip(pos, neg, X0)]))
    put("g3.true_cancelling_sum", run_one(Pool(TUG[:5] + [NEAR]), [a + b for a, b in zip(pos, on_all(NEAR))]))
    both = [(p, q) for p, q in zip(pos, neg) if p and q]
    loud, net = sum(abs(p) + abs(q) for p, q in both), sum(abs(p + q) for p, q in both)
    want.update({"g3.tug.abs": loud, "g3.tug.net": net, "g3.tug.overlap": len(both), "g3.tug.downgrade": int(loud > 2 * net)})
    receipt(result=loud, aux=net, delta=loud - net, organ=2, status=2, drc=DOWN, flags=4, ops=N)

    far = lambda a, b: (a - 1) ** 2 + (b + 1) ** 2
    cases = {"half": lambda a, b: a >= 4, "band": lambda a, b: a >= 4 or a == -5, "pocket": lambda a, b: far(a, b) > 20,
             "dented": lambda a, b: far(a, b) > 20 or 9 <= far(a, b) <= 13}
    for name, bad_at in cases.items():
        bad = [bad_at(a, b) for a, b in zip(X0, X1)]
        n, lo, hi = best_band(bad, X0)
        got = (n, (2, 0, hi - lo + 1, lo), lambda a, b, lo=lo, hi=hi: lo <= a <= hi)
        if name in ("pocket", "dented"):
            n, lo, hi = best_band(bad, X1)
            if n > got[0]: got = (n, (2, 1, hi - lo + 1, lo), lambda a, b, lo=lo, hi=hi: lo <= b <= hi)
            for c0 in range(-2, 3):
                for c1 in range(-2, 3):
                    d = [(a - c0) ** 2 + (b - c1) ** 2 for a, b in zip(X0, X1)]
                    r = min([v for v, w in zip(d, bad) if w]) - 1
                    n = sum(v <= r for v in d)
                    if n > got[0]: got = (n, (5, c0, c1, r), lambda a, b, c0=c0, c1=c1, r=r: (a - c0) ** 2 + (b - c1) ** 2 <= r)
        n, form, inside = got
        for key, v in zip(("grammar", "p0", "p1", "theta"), form): want[f"g4.{name}.{key}"] = v
        want.update({f"g4.{name}.covered": n, f"g4.{name}.silent_errors": sum(inside(a, b) and w for a, b, w in zip(X0, X1, bad)),
                     f"g4.{name}.off_sample_errors": sum(inside(a, b) and bad_at(a, b) for a in range(-8, 9) for b in range(-8, 9))})
        receipt(result=n, aux=struct.unpack("<Q", struct.pack("<Bbhi", *form))[0], kind=LOCAL, cost=2, organ=3, status=1, ops=N)

    switched = [q if x >= 0 else p for p, q, x in zip(pool.base[3], pos, X0)]
    for k, (y, budget) in enumerate(((pool.base[0], 6), (add, 6), (chain2, 6), (gated, 6), (switched, 6), (chain3, 6), (chain3, 4), (noise("WIDE", 5005), 6))):
        put(f"g5.consumer{k}", run_one(pool, y, budget))
    want.update({"g5.mismatches": 0, "g5.base_shared": 6 * N, "g5.base_alone": 48 * N, "g5.drc_shared": 30, "g5.drc_alone": 240})
    live = sum(static_check(BANK, p, -8, 8)[0] == OK for p in permutations(range(6), 2))
    want.update({"g5.chain_shared": live * N, "g5.chain_alone": live * N * 8})
    receipt(result=6 * N, aux=8, delta=42 * N, organ=4, ops=30)

    jobs = [(kind, base + k * step, count) for k, kind in enumerate(FAMILIES) for base, step, count in ((31000, 100, 10), (500000, 1000, 100))]
    with ProcessPoolExecutor(8) as ex: tallies = list(ex.map(trials, jobs))
    for (kind, _, count), t in zip(jobs, tallies):
        at = "g6" if count == 10 else "g6.wider"
        for key, v in zip(("false_comps", "chain2", "chain2_as_sum", "modulate", "noise_shape"), t): want[f"{at}.{kind}.{key}"] = v
        receipt(result=FAMILIES.index(kind), aux=t[1] + t[3], delta=t[0], organ=5, status=6 if t[0] else 3, ops=count)
    for k, y in enumerate((pos, pool.base[3], chain2, gated)): want[f"g6.shape{k}"] = int(shape(y))
    put("g6.bits", run_one(pool, [((a * a ^ 3 * b * b ^ 37 * c) & 31) - 16 for a, b, c in zip(X0, X1, CTX)]))
    put("g6.hash", run_one(pool, [(mix((a & 255) | (b & 255) << 8 | c << 16) & 31) - 16 for a, b, c in zip(X0, X1, CTX)]))
    want["g6.drift"] = 0

    said = json.loads((run / "xbar_law_run_raw.json").read_text())
    head = {k: said.pop(k) for k in ("package", "authority", "qualification", "gates_failed", "checks", "records", "chain_head")}
    bad = [f"{k}: run {said.get(k)}, checker {want.get(k)}" for k in sorted(said.keys() | want.keys()) if said.get(k) != want.get(k)]

    data = (run / "xbar_law_snapshot.bin").read_bytes()
    magic, version, n, root = struct.unpack_from("<IHHQ", data)
    body = 16 + 64 * n
    file_ok = magic == 0x53424C58 and version == 1 and len(data) == body + 32 and hashlib.sha256(data[:body]).digest() == data[body:]
    h, fields = 0xB4A2_A002_0000_0001, 0
    for i in range(n):
        words = struct.unpack_from("<8Q", data, 16 + 64 * i)
        for k, w in enumerate(words):
            if k != 5: h = mix(h ^ w)
        file_ok &= words[5] == h and words[4] == i + 1
        result, aux, delta, resid, _, _, kind, drc, cost, organ, status, spare, flags, ops, tag = struct.unpack_from("<6QBBBBBBHII", data, 16 + 64 * i)
        got = (result, aux, delta, resid, kind, drc, cost, organ, status, flags, ops)
        file_ok &= tag == 0x58424C31 and spare == 0
        for name, g, w in zip(names, got, records[i] if i < len(records) else (None,) * 11):
            fields += 1
            if g != w: bad.append(f"receipt {i} {name}: run {g}, checker {w}")
    file_ok &= n == len(records) == head["records"] and root == h and head["chain_head"] == f"{h:016x}"
    if not file_ok: bad.append("the snapshot file or its chain")
    if head["gates_failed"]: bad.append("the run says a gate failed")
    for line in bad[:40]: print("MISMATCH", line)
    print(f"CHECKER VALUES={len(want)} RECEIPTS={n} RECEIPT_FIELDS={fields} MISMATCHES={len(bad)}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(Path(sys.argv[1])))
