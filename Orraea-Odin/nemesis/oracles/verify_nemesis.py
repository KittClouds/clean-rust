"""Checks a nemesis run without its code.

The library walks programs in a canonical order on vectors of bytes and drops hopeless ones early. This file does it the
slow way: programs are Python functions turned into look-up tables, streams are drawn again from the seeds, and every
champion and target plays every tick one lane at a time. The census is counted again, for one and two steps, from all
programs there are, waste included. The full search over four steps is not repeated; random programs are tried against its
best score instead.
Usage: python -I -B verify_nemesis.py RUN_DIR [quick]"""
import concurrent.futures, hashlib, json, pathlib, struct, sys

M64 = 2 ** 64 - 1
LANES, TICKS, SIDE = 16, 200, 32
LEVELS = range(0, 50, 5)
GAMES = ["PARITY", "SIGNED", "ONE_HOT"]
TARGETS = ["QST_V2", "QST_V2_SIGNED", "FADING_SUM", "TWO_STRIKES", "RESERVOIR", "LAST_SEEN"]
VERDICTS = ["DEFEATED", "UNDEFEATED", "NOT_CONFIRMED", "REFUSED"]
INPUTS = {"PARITY": list(range(9)), "SIGNED": list(range(-8, 9)), "ONE_HOT": [0, 8]}
CONSTANTS = [0, 1, 2, 4, 8, 16, 32, 64]


def mix(h, w):
    t = (h ^ w) * 0x9E3779B97F4A7C15 & M64
    t = (t ^ t >> 32) * 0xD6E8FEB86659FD93 & M64
    t ^= t >> 29
    return ((t << 23 | t >> 41) + 0x632BE59BD9B4E019) & M64


def clip(v): return -128 if v < -128 else 127 if v > 127 else v
OPS = [lambda a, b: clip(a + b), lambda a, b: clip(a - b), lambda a, b: a ^ b, min, max] + [lambda a, b, k=k: a // 2 ** k for k in (1, 2, 3, 4)]


def steps_of(code):
    n = code >> 48
    return [(w >> 8, w >> 4 & 15, w & 15) for w in (code >> 12 * (3 - i) & 0xFFF for i in range(n))]


def table_of(steps, inputs):
    """{input: next r for each r from -128 to 127}"""
    out = {}
    for x in inputs:
        row = []
        for r in range(-128, 128):
            v = [r, x] + CONSTANTS
            for op, a, b in steps: v.append(OPS[op](v[a], v[b]))
            row.append(v[-1])
        out[x] = row
    return out


# ---- streams ----
class Rng:
    def __init__(self, seed): self.s = seed
    def next(self):
        self.s = self.s + 0x9E3779B97F4A7C15 & M64
        z = self.s
        z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M64
        z = (z ^ z >> 27) * 0x94D049BB133111EB & M64
        return z ^ z >> 31
    def below(self, n): return self.next() * n >> 64

WALSH = [sum((bin(k & i).count("1") & 1) << i for i in range(16)) for k in range(16)]
SEEN = {}
def correlations(mask):
    if mask not in SEEN: SEEN[mask] = tuple(16 - 2 * bin(mask ^ w).count("1") for w in WALSH)
    return SEEN[mask]


def episodes(game, dwell, noise, part, blocks):
    """part: 0 search, 2 final; yields lists of (key, mask)"""
    for i in range(blocks):
        rng = Rng(mix(part << 32 | GAMES.index(game) << 24 | dwell << 16 | noise << 8, i))
        for _ in range(SIDE):
            key, out = 0 if game != "ONE_HOT" else 255, []
            for t in range(TICKS):
                if t % dwell == 0:
                    old = key
                    while key == old or key > 15 or (game != "ONE_HOT" and key == 0): key = rng.below(16)
                if game == "ONE_HOT":
                    lane = key
                    if rng.below(100) < noise: lane = (key + 1 + rng.below(15)) % 16
                    mask = 1 << lane
                else:
                    mask = WALSH[key]
                    for b in range(16):
                        if rng.below(100) < noise: mask ^= 1 << b
                out.append((key, mask))
            yield out


def play(game, table, episode):
    r, hits = [0] * LANES, 0
    for key, mask in episode:
        if game == "ONE_HOT": x = [8 if mask >> l & 1 else 0 for l in range(LANES)]
        else:
            x = [c // 2 for c in correlations(mask)]
            if game == "PARITY": x = [abs(v) for v in x]
        r = [table[a][b + 128] for a, b in zip(x, r)]
        top = max(r)
        hits += r[key] == top and r.count(top) == 1
    return hits


NEED = [12] * 7 + [14, 16, 18, 22, 26, 34, 48, 64, 80, 80]
def play_target(kind, episode):
    hits = 0
    if kind in ("QST_V2", "QST_V2_SIGNED"):
        answer, level, evidence = None, 0, [0] * 16
        for key, mask in episode:
            c = correlations(mask)
            if kind == "QST_V2": c = [abs(v) for v in c]
            if answer is None: answer = c.index(max(c))
            else:
                own = c[answer]
                level += (16 - own) // 2 * 256 - (level + 8) // 16
                evidence = [max(0, e + v - own) for e, v in zip(evidence, c)]
                if max(evidence) >= NEED[min(level // 2048, 16)]: answer, evidence = evidence.index(max(evidence)), [0] * 16
            hits += answer == key
    elif kind == "TWO_STRIKES":
        answer, suspects = None, set()
        for key, mask in episode:
            lane = mask.bit_length() - 1
            if answer is None: answer = lane
            elif lane == answer: suspects &= {lane}
            elif lane in suspects: answer, suspects = lane, set()
            else: suspects.add(lane)
            hits += answer == key
    else: raise ValueError(kind)
    return hits


def fight(job):
    """hits of tables and targets per episode for one noise level of one part"""
    game, dwell, noise, part, blocks, codes, targets = job
    tables = [table_of(steps_of(c), INPUTS[game]) for c in codes]
    rows = []
    for e in episodes(game, dwell, noise, part, blocks): rows.append([play(game, t, e) for t in tables] + [play_target(k, e) for k in targets])
    return rows


def small_census(game):
    """All one- and two-step programs, unused results and repeats included: distinct functions and distinct machines."""
    inputs = INPUTS[game]
    size = 256 * len(inputs)
    leaves = [tuple(r for _ in inputs for r in range(-128, 128)), tuple(x for x in inputs for _ in range(256))] + [(c,) * size for c in CONSTANTS]
    def grow(values):
        out = set()
        for op, f in enumerate(OPS):
            for a in values:
                for b in values if op < 5 else values[:1]: out.add(tuple(map(f, a, b)))
        return out
    def machine(t):
        reach, queue = {0}, [0]
        for s in queue:
            for i in range(len(inputs)):
                to = t[i * 256 + s + 128]
                if to not in reach: reach.add(to); queue.append(to)
        rank = {s: n for n, s in enumerate(sorted(reach))}
        return (rank[0],) + tuple(rank[t[i * 256 + s + 128]] for s in sorted(reach) for i in range(len(inputs)))
    known = set(leaves)
    one = grow(leaves) - known
    two = set()
    for v in one:  # the second step may use anything at hand
        for op, f in enumerate(OPS):
            if op >= 5: two.add(tuple(map(f, v, v))); continue
            for a in leaves + [v]:
                two.add(tuple(map(f, a, v)))
                if op == 1: two.add(tuple(map(f, v, a)))
    two -= known | one
    m1 = {machine(t) for t in one}
    return [len(one), len(two)], [len(m1), len({machine(t) for t in two} - m1)]


def random_codes(seed, count, steps):
    rng, out = Rng(seed), []
    while len(out) < count:
        code = steps
        ends = 0
        for i in range(4):
            w = 0
            if i < steps:
                op = rng.below(9)
                a, b = rng.below(10 + i), rng.below(10 + i)
                if i == steps - 1: a = 9 + i  # the last step uses the one before it
                w = op << 8 | a << 4 | (b if op < 5 else 0)
            code = code << 12 | w
        out.append(code)
    return out


def main():
    run = json.loads((pathlib.Path(sys.argv[1]) / "nemesis_run_raw.json").read_text(encoding="utf8"))
    quick = "quick" in sys.argv[2:]
    checked = wrong = 0
    def expect(name, got, want):
        nonlocal checked, wrong
        checked += 1
        if got != want:
            wrong += 1
            if wrong <= 20: print("MISMATCH", name, "got", got, "want", want)
    facts = run["facts"]
    root, body = mix(int.from_bytes(b"!NEMIS01", "little"), 20261224), b""
    with concurrent.futures.ProcessPoolExecutor(10) as pool:
        census = {g: pool.submit(small_census, g) for g in (("ONE_HOT",) if quick else ("PARITY", "ONE_HOT"))}
        plans = []
        for n, h in enumerate(run["hunts"]):
            levels = LEVELS if h["noise"] == 255 else [h["noise"]]
            sizes = [s["code"] for s in h["by_size"]]
            strangers = [] if quick else random_codes(n, 12, h["steps"])
            plans.append((h, levels, sizes, strangers,
                          [pool.submit(fight, (h["game"], h["dwell"], l, 0, h["search_blocks"], sizes + strangers, [h["target"]])) for l in levels],
                          [pool.submit(fight, (h["game"], h["dwell"], l, 2, h["final_blocks"], [h["champion"]] + sizes, [h["target"]] + (["QST_V2"] if h["game"] == "SIGNED" else []))) for l in levels] if not quick else []))
        away = []
        for h in run["hunts"]:
            if h["noise"] != 255 or quick: continue
            for dwell in (20, 200): away.append((f"away.{h['game']}.dwell{dwell}", [pool.submit(fight, (h["game"], dwell, l, 2, h["final_blocks"], [h["champion"]], [h["target"]])) for l in LEVELS]))
        for n, (h, levels, sizes, strangers, search, final) in enumerate(plans, 1):
            name = f"{h['game']} {h['noise']} {h['steps']}"
            rows = [r for f in search for r in f.result()]
            sums = [sum(c) for c in zip(*rows)]
            expect(name + " target on the search streams", sums[-1], h["search"][1])
            for s, got in zip(h["by_size"], sums): expect(name + f" size {s['steps']} search", got, s["search"])
            expect(name + " best is the best size", max(s["search"] for s in h["by_size"]), h["search"][0])
            for code, got in zip(strangers, sums[len(sizes):]): expect(name + f" stranger {code} no better", got <= h["search"][0], True)
            for s in h["by_size"]: expect(name + " length", len(steps_of(s["code"])), s["steps"])
            if final:
                parts = [f.result() for f in final]
                rows = [r for p in parts for r in p]
                extra = h["game"] == "SIGNED"
                sums = [sum(c) for c in zip(*rows)]
                bar = len(sums) - 1 - extra
                expect(name + " final", [sums[0], sums[bar]], h["final"])
                expect(name + " per level", [[sum(r[0] for r in p), sum(r[bar] for r in p)] for p in parts], h["per_level"])
                expect(name + " ticks", len(parts[0]) * TICKS, h["ticks_per_level"])
                if extra: expect("plain v2", facts["signed.plain_v2_on_the_final_streams"], [sums[-1]])
                def clear(i):
                    d = [r[i] - r[bar] for r in rows]
                    return sum(d) > 0 and sum(d) ** 2 > 9 * sum(v * v for v in d)
                for i, s in enumerate(h["by_size"], 1): expect(name + f" size {i} final", [sums[i], clear(i)], [s["final"], s["clearly_better"]])
                expect(name + " verdict", h["verdict"], "UNDEFEATED" if h["search"][0] < h["search"][1] else "DEFEATED" if clear(0) else "NOT_CONFIRMED")
            q = bytes([GAMES.index(h["game"]), TARGETS.index(h["target"]), h["noise"], h["dwell"], h["steps"], h["search_blocks"], h["final_blocks"], 0])
            last = VERDICTS.index(h["verdict"]) | h["rivals"] << 8 | 0x4E4D5331 << 32
            for w in (h["champion"], int.from_bytes(q, "little"), h["machines"], h["search"][0] | h["search"][1] << 32, h["final"][0] | h["final"][1] << 32, n, last): root = mix(root, w)
            expect(name + " root", h["root"], root)
            body += struct.pack("<Q8sQIIIIQQQ", h["champion"], q, h["machines"], *h["search"], *h["final"], n, root, last)
            c = facts[f"census.{h['game']}.machines"]
            expect(name + " machines", h["machines"], sum(c[:h["steps"]]))
        for name, jobs in away: expect(name, facts[name], [sum(c) for c in zip(*(r for f in jobs for r in f.result()))])
        for g, f in census.items():
            functions, machines = f.result()
            expect(g + " functions", facts[f"census.{g}.functions"][:2], functions)
            expect(g + " machines", facts[f"census.{g}.machines"][:2], machines)
    image = struct.pack("<QIIQQ", int.from_bytes(b"!NEMIS01", "little"), 1, len(run["hunts"]), 20261224, root) + body
    image += hashlib.sha256(image).digest()
    s = 0
    for byte in image: s = mix(s, byte)
    expect("snapshot", facts["snapshot"], [len(image), s - 2 ** 64 if s >> 63 else s])
    for g in run["gates"]: expect(g["gate"], g["failures"], 0)
    print(f"CHECKED={checked} MISMATCHES={wrong} NOT_COVERED=the search over three and four steps (sampled only), the signed census, how many of the kept 64 reach the target, random_programs, hot_calls")
    sys.exit(0 if wrong == 0 and checked > (60 if quick else 250) else 1)


if __name__ == "__main__": main()
