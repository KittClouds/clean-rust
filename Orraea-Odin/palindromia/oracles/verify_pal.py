"""Clean-room check of PALINDROMIA-a001. Usage: python -I -B verify_pal.py <run_dir> [<second_run_dir>]

Works on 16x16 grids of cells and on the rules as described in words; it uses none of the bitplane
formulas. Every expected value is recomputed here. Written by the same AI as the Odin code, so this
is a second derivation, not an independent review.
"""
import hashlib, itertools, json, os, struct, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np

RUN = sys.argv[1]
summary = json.load(open(os.path.join(RUN, "PAL-A001-SUMMARY.json")))
witness = json.load(open(os.path.join(RUN, "PAL-A001-WITNESS.json")))
RULES = ["HPP", "BBM", "ROT90", "CRITTERS", "FEISTEL2X2"]
N = 12870
checks = failures = 0


def check(name, good, detail=""):
    global checks, failures
    checks += 1
    failures += not good
    print(("PASS " if good else "FAIL ") + name + (f" :: {detail}" if detail != "" else ""))


# ---- rules in words; a block is (top-left, top-right, bottom-left, bottom-right) ----
def rule(name, b):
    tl, tr, bl, br = b
    n = sum(b)
    turned, negative = (br, bl, tr, tl), tuple(1 - v for v in b)
    diagonal = b in ((1, 0, 0, 1), (0, 1, 1, 0))
    if name == "HPP":
        return negative if diagonal else turned
    if name == "BBM":
        return turned if n == 1 else negative if diagonal else b
    if name == "ROT90":
        return (bl, tl, br, tr) if n == 1 else b
    if name == "CRITTERS":
        return b if n == 2 else tuple(1 - v for v in turned) if n == 3 else negative
    a = (tl + tr * bl + br) % 2
    q = (tr + max(bl, a)) % 2
    c = (bl + a * q) % 2
    return ((br + q + c) % 2, a, q, c)


code = lambda b: b[0] + 2 * b[1] + 4 * b[2] + 8 * b[3]
STATES = [tuple(v >> i & 1 for i in range(4)) for v in range(16)]
FWD = {r: np.array([code(rule(r, s)) for s in STATES], dtype=np.uint8) for r in RULES}
INV = {r: np.argsort(FWD[r]).astype(np.uint8) for r in RULES}


def step(g, table, phase):
    """g is (n, H, W) of 0/1."""
    if phase:
        g = np.roll(g, (-1, -1), (1, 2))
    s = table[g[:, 0::2, 0::2] | g[:, 0::2, 1::2] << 1 | g[:, 1::2, 0::2] << 2 | g[:, 1::2, 1::2] << 3]
    out = np.empty_like(g)
    out[:, 0::2, 0::2], out[:, 0::2, 1::2], out[:, 1::2, 0::2], out[:, 1::2, 1::2] = s & 1, s >> 1 & 1, s >> 2 & 1, s >> 3
    return np.roll(out, (1, 1), (1, 2)) if phase else out


def forward(g, r, t0, steps):
    for t in range(t0, t0 + steps):
        g = step(g, FWD[r], t & 1)
    return g


def backward(g, r, t_end, steps):
    for t in range(t_end - 1, t_end - steps - 1, -1):
        g = step(g, INV[r], t & 1)
    return g


CELL = [(2 * (b >> 3) + (p >> 1), 2 * (b & 7) + (p & 1)) for p in range(4) for b in range(64)]  # plane*64+bit -> row, column
ROW, COL = np.array([c[0] for c in CELL]), np.array([c[1] for c in CELL])


def grids(words):
    """hex strings to grids"""
    raw = np.array([[int(w[16 * k:16 * k + 16], 16) for k in range(4)] for w in words], dtype="<u8")
    g = np.zeros((len(words), 16, 16), dtype=np.uint8)
    g[:, ROW, COL] = np.unpackbits(raw.view(np.uint8).reshape(len(words), 32), axis=1, bitorder="little")
    return g


def packed(g):
    """grids to (n, 4) words, cells in plain row order: only distances matter here"""
    return np.packbits(g.reshape(len(g), 256), axis=1).view(np.uint64)


# ---- local tables, contracts, engine ----
check("local tables, forward and inverse", all(witness["tables"][r] == [FWD[r].tolist(), INV[r].tolist()] for r in RULES))
check("all five rules are permutations", all(sorted(FWD[r].tolist()) == list(range(16)) for r in RULES))
weight = [sum(s) for s in STATES]
facts = {r: ([int(INV[r][v]) for v in range(16)] == FWD[r].tolist(), all(weight[FWD[r][v]] == weight[v] for v in range(16)),
             all(weight[FWD[r][v]] == 4 - weight[v] for v in range(16)),
             all((STATES[v][0] + STATES[v][3] + STATES[FWD[r][v]][0] + STATES[FWD[r][v]][3]) % 2 == 0 for v in range(16))) for r in RULES}
want = dict(HPP=(1, 1, 0, 1), BBM=(1, 1, 0, 1), ROT90=(0, 1, 0, 0), CRITTERS=(0, 0, 1, 1), FEISTEL2X2=(0, 0, 0, 0))
check("involution, mass, negated mass, parity", all(tuple(map(int, facts[r])) == want[r] for r in RULES))
v = summary["violations"]
check("measured violations agree with the local facts", all(
    (v[r]["mass_step"] == 0) == facts[r][1] and (v[r]["mass_two_steps"] == 0) == (facts[r][1] or facts[r][2]) and
    (v[r]["even_parity"] == 0) == facts[r][3] and (v[r]["momentum"] == 0) == (r == "HPP") for r in RULES))
bad = 0
for r, t0, steps, a, b in witness["runs"]:
    ga, gb = grids([a]), grids([b])
    bad += not (np.array_equal(forward(ga, r, t0, steps), gb) and np.array_equal(backward(gb, r, t0 + steps, steps), ga))
check("long packed runs, forward and back", bad == 0 and len(witness["runs"]) == 20, f"bad={bad}")

# ---- every state of the 4x4 torus ----
small = (np.arange(65536)[:, None] >> np.arange(16) & 1).astype(np.uint8).reshape(-1, 4, 4)
longest, cycles = {}, {}
for r in RULES:
    after = step(step(small, FWD[r], 0), FWD[r], 1).reshape(-1, 16)
    nxt = (after.astype(np.int64) << np.arange(16)).sum(1).tolist()
    seen, best, count = bytearray(65536), 0, 0
    for s in range(65536):
        n = 0
        while not seen[s]:
            seen[s] = 1
            s, n = nxt[s], n + 1
        best, count = max(best, n), count + (n > 0)
    longest[r], cycles[r] = best, count
check("4x4 torus longest periods", longest == summary["small_torus_longest_period_in_two_tick_units"], longest)
check("4x4 torus cycle counts", cycles == summary["small_torus_cycles"])

# ---- codebooks and exact distances ----
SLOTS = [(p >> 1 | b >> 3 << 1, p & 1 | (b & 1) << 1) for p in range(4) for b in (0, 1, 8, 9)]
origins = np.zeros((N, 16, 16), dtype=np.uint8)
for i, combo in enumerate(itertools.combinations(range(16), 8)):
    for s in combo:
        origins[i][SLOTS[s]] = 1


def census(words):
    best, pairs, first = 999, 0, None
    for i in range(0, N, 128):
        d = np.bitwise_count(words[i:i + 128, None] ^ words[None, i:]).sum(2, dtype=np.uint16)
        d[np.tril_indices(min(128, N - i))] = 999
        low = int(d.min())
        if low < best:
            at = np.argwhere(d == low)
            best, pairs, first = low, len(at), (i + int(at[0][0]), i + int(at[0][1]))
        elif low == best:
            pairs += int((d == low).sum())
    return [best, pairs, *first]


reported = {row[0]: row[1:] for row in summary["feistel_census"]}
top = max(reported, key=lambda t: (reported[t][0], -t))
books, g, t = {}, origins, 0
for T in sorted({4, 8, 14, 16, 32, 64, top}):
    g, t = forward(g, "FEISTEL2X2", t, T - t), T
    books[T] = packed(g)
with ThreadPoolExecutor(4) as pool:
    found = dict(zip(books, pool.map(census, books.values())))
for T, c in found.items():
    check(f"distance census at {T} ticks", c == reported[T], c)
check("distances named in the charter", [found[T][:2] for T in (4, 8, 16, 32, 64)] == [[1, 56], [12, 2], [82, 1], [81, 1], [84, 1]] and found[16][2:] == [6043, 7045])
check("mass-keeping rules stay at distance 2", all(summary["other_rules_at_16"][r][0] == 2 and
      census(packed(forward(origins, r, 0, 16))) [:2] == summary["other_rules_at_16"][r] for r in ("HPP", "BBM")))

# ---- linear codes ----
rows = [[int("".join(reversed([w[i:i + 16] for i in range(0, 64, 16)])), 16) for w in code_rows] for code_rows in witness["linear_rows"]]
for code_rows, key in zip(rows, ("linear_random", "linear_bch")):
    words = np.zeros((1 << 14, 4), dtype=np.uint64)
    for b, value in enumerate(code_rows):
        words[1 << b:2 << b] = words[:1 << b] ^ np.array([value >> 64 * k & (1 << 64) - 1 for k in range(4)], dtype=np.uint64)
    w = np.bitwise_count(words).sum(1, dtype=np.uint16)[1:]
    check(f"{key} exact minimum weight", [int(w.min()), int((w == w.min()).sum())] == summary[key], summary[key])
power = [1]
for _ in range(254):
    x = power[-1] << 1
    power.append(x ^ 0x11D if x & 256 else x)


def syndrome(word, i):
    s = 0
    for j in range(255):
        if word >> j & 1:
            s ^= power[i * j % 255]
    return s


check("second linear code really is inside the extended BCH code", all(bin(w).count("1") % 2 == 0 and all(syndrome(w, i) == 0 for i in range(1, 111)) for w in rows[1]))

# ---- decoder verdicts ----
bad = right = 0
for y, status, index, dist, ties in witness["decode"]:
    d = np.bitwise_count(books[16] ^ packed(grids([y]))).sum(1, dtype=np.uint16)
    low, n = int(d.min()), int((d == d.min()).sum())
    one = n == 1 and low <= 40
    expect = ("OK_ORIGIN_VALID" if low == 0 else "REPAIRED_WITHIN_RADIUS") if one else "REFUSED_AMBIGUOUS_TIE" if n > 1 else "REFUSED_OUTSIDE_RADIUS"
    bad += [status, index, dist, ties] != [expect, int(d.argmin()) if one else -1, low, n]
check("decoder verdicts", bad == 0 and len(witness["decode"]) == 1005, f"cases={len(witness['decode'])} bad={bad}")
check("closest-pair boundary", [b[:3] for b in summary["boundary"]] == [[0, "OK_ORIGIN_VALID", 6043], [40, "REPAIRED_WITHIN_RADIUS", 6043],
      [41, "REFUSED_AMBIGUOUS_TIE", -1], [42, "REPAIRED_WITHIN_RADIUS", 7045], [82, "OK_ORIGIN_VALID", 7045]] and summary["origin_check_fooled_at_82"])

# ---- partial observation: rebuild each fiber, then follow the recorded questions ----


def check_fiber(case):
    seen, erased, mass, truth, members, path = case
    gs, ge, gt = grids([seen])[0], grids([erased])[0], grids([truth])[0]
    holes = [CELL[i] for i in range(256) if ge[CELL[i]]]
    live = mass - int(gs.sum())
    fills = list(itertools.combinations(range(len(holes)), live)) if live >= 0 else []
    if len(holes) != 14 or not fills or (gs & ge).any():
        return False
    worlds = np.repeat(gs[None], len(fills), 0)
    for i, f in enumerate(fills):
        for j in f:
            worlds[i][holes[j]] = 1
    past = backward(worlds, "BBM", 12, 12)
    outside = past.copy()
    outside[:, :8, :8] = 0
    keep = ~outside.any((1, 2))
    past, worlds = past[keep], worlds[keep]
    if sorted(p.tobytes() for p in past) != sorted(p.tobytes() for p in grids(members)):
        return False
    final = forward(gt[None], "BBM", 0, 12)[0]
    for q in path:
        ones = [int(worlds[(slice(None), *h)].sum()) for h in holes]
        worst = [max(o, len(worlds) - o) for o in ones]
        if len(worlds) < 2 or worst[holes.index(CELL[q])] != min(worst):
            return False
        worlds = worlds[worlds[(slice(None), *CELL[q])] == final[CELL[q]]]
    return len(worlds) == 1 and np.array_equal(worlds[0], final)


with ThreadPoolExecutor(4) as pool:
    good = list(pool.map(check_fiber, witness["retrodiction"]))
q = summary["retrodiction"]
check("fibers, greedy questions and true origins", all(good) and len(good) == 200, f"fibers={len(good)} bad={good.count(False)}")
check("fiber totals", sum(len(c[4]) for c in witness["retrodiction"]) == q["members"] and sum(len(c[5]) for c in witness["retrodiction"]) == q["greedy_queries"])

# ---- store file ----
M = (1 << 64) - 1


def absorb(h, w):
    z = ((h ^ w) + 0x9E3779B97F4A7C15) & M
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9 & M
    z = (z ^ z >> 27) * 0x94D049BB133111EB & M
    return z ^ z >> 31


def digest(words, h=0x50414C494E44524F):
    for w in words:
        h = absorb(h, w)
    return h


data = open(os.path.join(RUN, "pal_store.bin"), "rb").read()
magic, version, count = struct.unpack_from("<QII", data)
planes, vault = struct.unpack_from("<4Q", data, 16), struct.unpack_from("<4Q", data, 48)
ok = magic == 0x31304C41504C4150 and version == 1 and len(data) == 112 + 64 * count and hashlib.sha256(data[:-32]).digest() == data[-32:]
words = lambda grid: tuple(int(sum(int(grid[CELL[64 * k + b]]) << b for b in range(64))) for k in range(4))
g = grids(["".join("%016x" % p for p in planes)])[0]
root, roots = digest(vault), []
for i in range(count):
    raw = data[80 + 64 * i:144 + 64 * i]
    w = struct.unpack("<8Q", raw)
    root = digest([root] + [w[k] for k in range(8) if k != 2], 0x524F4F5450414C31)
    ok &= root == w[2]
for i in reversed(range(count)):  # run the history backwards, checking each receipt against the grid
    f = struct.unpack("<QQQBBBBHHhhHHIHBBIIQ", data[80 + 64 * i:144 + 64 * i])
    tick, state, _, mode, phase, status, _, _, mass, px, py, leak, _, _, _, parity, _, _, cost, given = f
    r, live = RULES[mode], np.argwhere(g)
    sign = -1 if tick & 1 else 1
    ok &= state == digest(words(g)) and phase == tick & 1 and mass == len(live) and parity == sum((a + b) % 2 == 0 for a, b in live) % 2
    ok &= px == sign * sum(1 - 2 * (b % 2) for a, b in live) and py == sign * sum(1 - 2 * (a % 2) for a, b in live)
    ok &= leak == sum(not (a < 4 and b < 4) for a, b in live)
    g = (backward if status == 1 else forward)(g[None], r, tick, cost)[0]
    ok &= given == digest(words(g))
check("store file: checksum, receipt chain and full replay", bool(ok) and np.array_equal(g, origins[6043]), f"receipts={count}")

if len(sys.argv) > 2:
    names = sorted(os.listdir(RUN))
    same = names == sorted(os.listdir(sys.argv[2])) and all(open(os.path.join(RUN, n), "rb").read() == open(os.path.join(sys.argv[2], n), "rb").read() for n in names)
    check("two runs are byte-identical", same, " ".join(names))
print(f"ORACLE_VERIFY checks={checks} mismatches={failures}")
sys.exit(failures != 0)
