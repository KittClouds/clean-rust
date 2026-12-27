"""Independent checker for synodia. Usage: python -I -B verify_synodia.py RUN_DIR

Shares no code with the library. It has its own stabilizer engine (big whole numbers instead of words), its own geometry of
the sheet, the exact failure rate of both healers at d = 5 from all 2^25 error patterns, and its own search for lightest repairs.
"""
import json, struct, sys, hashlib
from collections import deque
from concurrent.futures import ProcessPoolExecutor
from fractions import Fraction
from functools import lru_cache
from pathlib import Path

M = (1 << 64) - 1
def mix(v):
    z = (v + 0x9e3779b97f4a7c15) & M
    z = ((z ^ z >> 30) * 0xbf58476d1ce4e5b9) & M
    z = ((z ^ z >> 27) * 0x94d049bb133111eb) & M
    return z ^ z >> 31
MIXED = [mix(i) for i in range(4000)]
def below(seed, i, n): return mix(seed ^ (MIXED[i] if i < 4000 else mix(i))) * n >> 64
def shot_seed(seed, shot): return mix(seed ^ mix(shot + (1 << 32)))
def fold(h, v): return mix(h ^ (v & M))


class Engine:
    """Columns are whole numbers: bits 0..n-1 the partners, n..2n-1 the stabilizers. Signs of partners are not kept."""
    def __init__(s, n, seed):
        s.n, s.seed, s.draws = n, seed, 0
        s.x = [1 << q for q in range(n)]
        s.z = [1 << n + q for q in range(n)]
        s.sign = 0
    def h(s, q):
        s.sign ^= s.x[q] & s.z[q]
        s.x[q], s.z[q] = s.z[q], s.x[q]
    def turn(s, q, back):
        s.sign ^= s.x[q] & (~s.z[q] if back else s.z[q])
        s.z[q] ^= s.x[q]
    def cx(s, c, t):
        s.sign ^= s.x[c] & s.z[t] & ~(s.x[t] ^ s.z[c])
        s.x[t] ^= s.x[c]
        s.z[c] ^= s.z[t]
    def cz(s, a, b):
        s.h(b); s.cx(a, b); s.h(b)
    def op(s, o, back=False):
        what, a, b = o
        if what == 0: s.h(a)
        elif what in (1, 2): s.turn(a, (what == 2) != back)
        elif what == 3: s.sign ^= s.z[a]
        elif what == 4: s.cx(a, b)
        else: s.cz(a, b)
    def row(s, k):
        """Row k as (sign, {qubit: letter})."""
        return s.sign >> k & 1, [(q, (s.x[q] >> k & 1) | (s.z[q] >> k & 1) << 1) for q in range(s.n) if (s.x[q] | s.z[q]) >> k & 1]
    @staticmethod
    def times(a, b):
        """Product of two rows, letters 1 = X, 2 = Z, 3 = Y; phase counted in quarter turns."""
        turns, out = 2 * (a[0] + b[0]), dict(a[1])
        for q, l in b[1]:
            m = out.get(q, 0)
            if m and l and m != l: turns += 1 if (m, l) in ((1, 3), (3, 2), (2, 1)) else 3
            out[q] = m ^ l
        return turns, {q: l for q, l in out.items() if l}
    def measure(s, letters, minus):
        """letters: [(qubit, letter)]. Returns (outcome is -1, tossed)."""
        rows = 0
        for q, l in letters:
            if l & 2: rows ^= s.x[q]
            if l & 1: rows ^= s.z[q]
        up = rows >> s.n
        if not up:
            total = (0, [])
            turns = 0
            for k in range(s.n):
                if rows >> k & 1:
                    t, out = s.times(total, s.row(s.n + k))
                    turns += t
                    total = (0, list(out.items()))
            assert dict(total[1]) == {q: l for q, l in letters if l} and turns % 2 == 0
            return (turns // 2 % 2 == 1) != minus, False
        k = (up & -up).bit_length() - 1
        pick, mate = 1 << s.n + k, 1 << k
        rows &= ~(pick | mate)
        sign, own = s.row(s.n + k)
        one = two = 0
        for q, l in own:
            x, z = s.x[q], s.z[q]
            plus, less = {1: (x & z, z & ~x), 2: (x & ~z, x & z), 3: (z & ~x, x & ~z)}[l]
            plus &= rows; less &= rows
            two ^= one & plus; one ^= plus
            two ^= ~one & less; one ^= less
            if l & 1: s.x[q] ^= rows
            if l & 2: s.z[q] ^= rows
        s.sign ^= two & rows ^ (rows if sign else 0)
        mine, wanted = dict(own), dict(letters)
        for q in range(s.n):
            a, b = mine.get(q, 0), wanted.get(q, 0)
            s.x[q] = s.x[q] & ~(pick | mate) | (mate if a & 1 else 0) | (pick if b & 1 else 0)
            s.z[q] = s.z[q] & ~(pick | mate) | (mate if a & 2 else 0) | (pick if b & 2 else 0)
        got = mix(s.seed ^ mix(s.draws)) >> 63 == 1
        s.draws += 1
        s.sign = s.sign & ~pick | (pick if got != minus else 0)
        return got, True
    def digest(s):
        h, words, low = 0, (s.n + 63) // 64, (1 << s.n) - 1
        parts = lambda c: [c & low, c >> s.n]
        for q in range(s.n):
            xs, zs = parts(s.x[q]), parts(s.z[q])
            for half in (0, 1):
                for w in range(words):
                    h = fold(h, xs[half] >> 64 * w)
                    h = fold(h, zs[half] >> 64 * w)
        for w in range(words): h = fold(h, (s.sign >> s.n & low) >> 64 * w)
        return h


def draw_op(seed, i, n):
    a, b = below(seed, 3 * i + 1, n), below(seed, 3 * i + 2, max(n - 1, 1))
    return below(seed, 3 * i, 6 if n > 1 else 4), a, b + (b >= a)
LETTER = {0: 0, 1: 1, 2: 3, 3: 2}


def engine_small(_):
    digest = certain = 0
    for circuit in range(300):
        seed = mix(0x51010000 + circuit)
        n = 1 + (circuit & 1) + below(seed, 0, 5)
        s = Engine(n, seed)
        for i in range(60):
            if i % 10 == 9:
                ps = mix(seed + i)
                got, tossed = s.measure([(q, LETTER[below(ps, q, 4)]) for q in range(n)], below(ps, n, 2) == 1)
                certain += not tossed
                digest = fold(digest, int(got))
            else: s.op(draw_op(seed, i + 1, n))
        digest = fold(digest, s.digest())
    return {"g1.digest": digest, "g1.certain": certain}


def engine_big(_):
    n, seed = 1024, 0x51020001
    s = Engine(n, seed)
    for i in range(30000): s.op(draw_op(seed, i, n))
    out = {"g2.scrambled": s.digest()}
    tossed_n = outcomes = 0
    # Back and forth leaves the state as it was, so the readings may start here.
    for q in range(n):
        got, tossed = s.measure([(q, 2)], False)
        tossed_n += tossed
        outcomes = fold(outcomes, int(got))
    return out | {"g2.tossed": tossed_n, "g2.outcomes": outcomes, "g2.after": s.digest()}


@lru_cache(None)
def sheet(kind, d, rounds):
    """Places and edges (a, b or None for the rim, cell or None), from the picture of the sheet alone."""
    checks = [(i, j) for i in range(d + 1) for j in range(d + 1) if (i + j) % 2 == kind
              and (0 < i < d and 0 < j < d or (0 < i < d if kind == 0 else 0 < j < d))]
    of = {ij: k for k, ij in enumerate(checks)}
    edges = []
    for t in range(max(rounds, 1)):
        for r in range(d):
            for c in range(d):
                seen = [of[ij] + t * len(checks) for ij in ((r, c), (r, c + 1), (r + 1, c), (r + 1, c + 1)) if ij in of]
                assert 1 <= len(seen) <= 2
                edges.append((seen[0], seen[1] if len(seen) == 2 else None, (r, c)))
        if rounds: edges += [(t * len(checks) + k, (t + 1) * len(checks) + k, None) for k in range(len(checks))]
    return checks, edges, len(checks) * (rounds + 1)


def seen(edges, places, hits):
    marks = 0
    for e, (a, b, _) in enumerate(edges):
        if hits >> e & 1: marks ^= 1 << a ^ (0 if b is None else 1 << b)
    return marks
def across(kind, edges, hits): return sum(1 for e, (_, _, c) in enumerate(edges) if hits >> e & 1 and c and c[kind] == 0) % 2


def lightest(edges, places, marks, lost):
    """Steps of the lightest repair, by trying every way to pair the particles; ways are searched edge by edge."""
    points = [v for v in range(places) if marks >> v & 1]
    near = [[] for _ in range(places)]
    out = [None] * places
    for e, (a, b, _) in enumerate(edges):
        cost = 0 if lost >> e & 1 else 1
        if b is None: out[a] = cost if out[a] is None else min(out[a], cost)
        else:
            near[a].append((b, cost)); near[b].append((a, cost))
    ways, rim = [], []
    for p in points:
        way, todo = {p: 0}, deque([p])
        while todo:
            v = todo.popleft()
            for w, cost in near[v]:
                if way[v] + cost < way.get(w, 1 << 30):
                    way[w] = way[v] + cost
                    todo.append(w) if cost else todo.appendleft(w)
        ways.append([way.get(q, 1 << 30) for q in points])
        rim.append(min(way[v] + out[v] for v in way if out[v] is not None))
    @lru_cache(None)
    def best(left):
        if not left: return 0
        i = left.bit_length() - 1
        rest = left ^ 1 << i
        return min([rim[i] + best(rest)] + [ways[i][j] + best(rest ^ 1 << j) for j in range(i) if rest >> j & 1])
    return best((1 << len(points)) - 1)


def plan():
    """The trials in the order of the shots file."""
    out = []
    for by in ("union", "match"):
        for d in (5, 9, 13):
            out += [(5, by, d, 0, p, 0, 20000, 0x51050000 + d * 10000 + p) for p in (400, 600, 800, 900, 1000, 1100, 1200)]
            out += [(7, by, d, 0, p, 0, 20000, 0x51070000 + d * 10000 + p) for p in (3000, 4000, 5000, 6000)]
        for d in (5, 7, 9): out += [(6, by, d, d, p, 0, 30000 if p == 200 else 6000, 0x51060000 + d * 10000 + p + (0x100000 if p == 200 else 0)) for p in (100, 200, 250, 300, 400)]
        for d in (9, 13): out += [(10, by, d, 0, p, w, 20000, 0x51100000 + d * 10000 + p) for p in (1200, 1500, 1800) for w in (0, 1, 3)]
    return out


def sampled(job):
    """The first 40 healings of a trial: does each repair remove every particle, and is a lightest one lightest?"""
    (gate, by, d, rounds, rate, whispers, _, base), data = job
    checks, edges, places = sheet(0, d, rounds)
    _, edges2, places2 = sheet(1, d, 0)
    size = len(data) // 40
    bad = proved = steps = 0
    for shot in range(40):
        seed, part = shot_seed(base, shot), int.from_bytes(data[shot * size:][:size], "little")
        lost = 0
        if gate == 10:
            v = [below(seed, c, 30000) for c in range(d * d)]
            hits = sum(1 << c for c, x in enumerate(v) if x < 2 * rate)
            other = sum(1 << c for c, x in enumerate(v) if rate <= x < 3 * rate)
            half = 8 * (size // 2)
            fix, fix2 = part & (1 << half) - 1, part >> half
            bad += seen(edges2, places2, other ^ fix2) != 0 or fix2 >> d * d
        elif gate == 7:
            v = [below(seed, e, 20000) for e in range(len(edges))]
            hits, lost, fix = sum(1 << e for e, x in enumerate(v) if x < rate), sum(1 << e for e, x in enumerate(v) if x < 2 * rate), part
            bad += fix & ~lost != 0 # only lost cells need repair
        else: hits, fix = sum(1 << e for e in range(len(edges)) if below(seed, e, 10000) < rate), part
        marks = seen(edges, places, hits)
        bad += seen(edges, places, fix) != marks or fix >> len(edges) != 0
        if gate != 10 and marks.bit_count() <= 12:
            least, used = lightest(edges, places, marks, lost), (fix & ~lost).bit_count()
            bad += used != least if by == "match" else used < least
            proved += by == "match"
    return bad, proved


def exact_d5(table, rates):
    """All 2^25 ways to flip cells of a 5 x 5 sheet, sorted by what the checks see, by crossing or not, and by their number."""
    _, edges, places = sheet(0, 5, 0)
    state = {(0, 0): [1] + [0] * 25}
    for e, (a, b, cell) in enumerate(edges):
        step, cross = 1 << a ^ (0 if b is None else 1 << b), int(cell[0] == 0)
        new = {}
        for (m, c), ways in state.items():
            for key, shift in (((m, c), 0), ((m ^ step, c ^ cross), 1)):
                old = new.setdefault(key, [0] * 26)
                for w in range(26 - shift): old[w + shift] += ways[w]
        state = new
    assert len(state) == 8192 and sum(map(sum, state.values())) == 1 << 25
    first = lambda ways: next(w for w, n in enumerate(ways) if n)
    bad, sides = 0, {}
    for k, by in enumerate(("union", "match")):
        side = []
        for m in range(4096):
            fix = int.from_bytes(table[(k * 4096 + m) * 4:][:4], "little")
            bad += seen(edges, places, fix) != m or fix >> 25 != 0
            if by == "match": bad += fix.bit_count() != min(first(state[m, 0]), first(state[m, 1]))
            side.append(across(0, edges, fix))
        sides[by] = side
    exact = {}
    for rate in rates:
        p = [rate ** w * (10000 - rate) ** (25 - w) for w in range(26)]
        weight = {key: sum(n * q for n, q in zip(ways, p)) for key, ways in state.items()}
        whole = 10000 ** 25
        for by, side in sides.items(): exact[by, rate] = Fraction(sum(weight[m, 1 - side[m]] for m in range(4096)), whole)
        exact["best", rate] = Fraction(sum(min(weight[m, 0], weight[m, 1]) for m in range(4096)), whole)
    return bad, sides, exact


def recount_d5(job):
    """Every one of the 20,000 shots of the 5 x 5 trials again, judged with the exported table of repairs."""
    rate, sides, lo, hi = job
    _, edges, places = sheet(0, 5, 0)
    step = [1 << a ^ (0 if b is None else 1 << b) for a, b, _ in edges]
    out = [0, 0]
    for shot in range(lo, hi):
        seed = shot_seed(0x51050000 + 50000 + rate, shot)
        m = c = 0
        for e in range(25):
            if below(seed, e, 10000) < rate:
                m ^= step[e]
                c ^= e < 5
        for k, side in enumerate(sides): out[k] += c != side[m]
    return out


def bare_hops(job):
    letter, minus = job
    seed = mix(0x51080000 + (letter << 1) + minus)
    came = 0
    for shot in range(4000):
        s = mix(shot_seed(seed, 1_000_000 + shot))
        v = [below(s, q, 30000) for q in range(3)]
        flip, phase = sum(x < 600 for x in v) % 2, sum(300 <= x < 900 for x in v) % 2
        came += not {1: phase, 2: phase ^ flip, 3: flip}[letter]
    return came


def loops(_):
    d = 13
    checks, edges, places = sheet(0, d, 0)
    digest = odd = 0
    for shot in range(60):
        seed = shot_seed(0x51880000, shot)
        marks = seen(edges, places, sum(1 << e for e in range(d * d) if below(seed, e, 10000) < 600))
        for i in range(5):
            top, left = below(seed, 500 + 4 * i, d - 2), below(seed, 501 + 4 * i, d - 2)
            bottom, right = top + 1 + below(seed, 502 + 4 * i, d - top), left + 1 + below(seed, 503 + 4 * i, d - left)
            cells, inside = set(), 0
            for k, (r, c) in enumerate(checks):
                if top <= r <= bottom and left <= c <= right:
                    cells ^= {(a, b) for a in (r - 1, r) for b in (c - 1, c) if 0 <= a < d and 0 <= b < d}
                    inside ^= marks >> k & 1
            digest = fold(digest, len(cells) << 1 | inside)
            odd += inside
    return {"g8.loops": 300, "g8.odd_loops": odd, "g8.loop_digest": digest}


def main(run):
    said = json.loads((run / "synodia_run_raw.json").read_text())
    shots = (run / "synodia_shots.bin").read_bytes()
    want, bad, values = {}, 0, 0
    table, rest = shots[:32768], shots[32768:]
    rates = (400, 600, 800, 900, 1000, 1100, 1200)
    trials, jobs, at = plan(), [], 0
    for t in trials:
        gate, _, d, rounds, *_ = t
        size = 2 * ((d * d + 7) // 8) if gate == 10 else (((d * d + (d * d - 1) // 2) * rounds if rounds else d * d) + 7) // 8
        jobs.append((t, rest[at:at + 40 * size]))
        at += 40 * size
    bad += at != len(rest)
    with ProcessPoolExecutor(8) as pool:
        big, small, ring = pool.submit(engine_big, 0), pool.submit(engine_small, 0), pool.submit(loops, 0)
        five = pool.submit(exact_d5, table, rates)
        healed = pool.map(sampled, jobs, chunksize=2)
        hops = {(l, m): pool.submit(bare_hops, (l, m)) for l in (1, 2, 3) for m in (0, 1)}
        wrong, sides, exact = five.result()
        again = {r: [pool.submit(recount_d5, (r, list(sides.values()), lo, lo + 5000)) for lo in range(0, 20000, 5000)] for r in rates}
        want |= big.result() | small.result() | ring.result()
        for (l, m), f in hops.items(): want[f"g8.{' XYZ'[l]}{'minus' if m else 'plus'}.bare"] = f.result()
        for r, parts in again.items():
            for k, by in enumerate(sides): want[f"g5.{by}.d5.p{r}.w0.failed"] = sum(f.result()[k] for f in parts)
        healed = list(healed)
    bad += wrong + sum(b for b, _ in healed)
    small_sets = sum(sum(__import__("math").comb(d * d, k) for k in range(d // 2 + 1)) for d in (3, 5, 7)) * 2
    want |= {"g4.tried": small_sets, "g2.arrived": 6, "g0.allocations": 0, "g7.squares": 14400}
    for key, v in want.items():
        values += 1
        if said.get(key) != v:
            bad += 1
            print("DIFFERS", key, said.get(key), v)
    print("EXACT failure rates at d = 5 in percent (union, match, best possible healer), simulated union, match")
    for r in rates:
        cells = [float(exact[by, r]) * 100 for by in ("union", "match", "best")]
        sim = [said[f"g5.{by}.d5.p{r}.w0.failed"] / 200 for by in ("union", "match")]
        far = [abs(sim[k] - cells[k]) / (cells[k] * (100 - cells[k]) / 20000) ** 0.5 for k in (0, 1)]
        bad += max(far) > 4.5
        print(f"  {r / 100:4.0f} %  {cells[0]:.4f} {cells[1]:.4f} {cells[2]:.4f}   {sim[0]:.3f} {sim[1]:.3f}")
    # The sealed file: digest, chain, and each receipt against the results.
    snap = (run / "synodia_snapshot.bin").read_bytes()
    n = struct.unpack_from("<H", snap, 6)[0]
    bad += hashlib.sha256(snap[:-32]).digest() != snap[-32:] or len(snap) != 48 + 64 * n or n != said["records"]
    root = 0x53594E4F44494131
    for i in range(n):
        words = struct.unpack_from("<8Q", snap, 16 + 64 * i)
        h = root
        for w in words[:7]: h = mix(h ^ w)
        magic, gate, by, d, extra, rate, count = struct.unpack_from("<IBBBBII", snap, 16 + 64 * i)
        bad += h != words[7] or words[6] != i + 1 or magic != 0x31595331
        root = words[7]
        if gate in (5, 6, 7, 10):
            key = f"g{gate}.{('union', 'match')[by]}.d{d}.p{rate}.w{extra if gate == 10 else 0}"
            bad += (said[key + ".failed"], said[key + ".shots"], said[key + ".steps"]) != (words[2], count, words[4]) or words[3] != 0
    bad += f"{root:016x}" != said["chain_head"]
    print(f"CHECKER VALUES={values} HEALINGS={40 * len(jobs)} PROVED_LIGHTEST={sum(p for _, p in healed)} RECEIPTS={n} MISMATCHES={bad}")
    return 0 if bad == 0 else 1


if __name__ == "__main__": sys.exit(main(Path(sys.argv[1])))
