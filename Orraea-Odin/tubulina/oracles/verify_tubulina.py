"""Recomputes the results of a gate run without the library. Python standard library only.

usage: verify_tubulina.py tubulina_run_raw.json tubulina_snapshot.bin out.json
The lattice is simulated cell by cell, the walk without ever cancelling a factor, determinants by elimination with
fractions, motors with a dictionary of cells.
"""
import hashlib
import json
import struct
import sys
from fractions import Fraction

M64 = (1 << 64) - 1
G = 0x9E3779B97F4A7C15
total = 0
bad = []


def same(got, want, what):
    global total
    total += 1
    if got != want:
        bad.append(f"{what}: got {str(got)[:120]}, want {str(want)[:120]}")


def mix(root, word):
    z = ((root ^ word) + G) & M64
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9 & M64
    z = (z ^ (z >> 27)) * 0x94D049BB133111EB & M64
    return z ^ (z >> 31)


def fingerprint(words):
    h = SEED
    for w in words:
        h = mix(h, w & M64)
    return h


def percent(num, den):
    """Hundredths of a percent, rounded."""
    return (20000 * num + den) // (2 * den)


# ---- lattice, one cell at a time ----

def neighbours(p, z):
    left = (p - 1, z) if p else (12, (z - 3) % 64)
    right = (p + 1, z) if p < 12 else (0, (z + 3) % 64)
    return (p, (z + 1) % 64), (p, (z - 1) % 64), left, right


NEAR = {(p, z): neighbours(p, z) for p in range(13) for z in range(64)}
GROUP = [[c for c in NEAR if (c[0] + c[1]) % 2 == g] for g in (0, 1)]


def cells(words):
    return {(p, z): words[p] >> z & 1 for p in range(13) for z in range(64)}


def words_of(c):
    return [sum(c[p, z] << z for z in range(64)) for p in range(13)]


def run_cells(c, ticks, order=(0, 1)):
    for _ in range(ticks):
        for g in order:
            for cell in GROUP[g]:
                up, dn, lt, rt = (c[n] for n in NEAR[cell])
                c[cell] ^= (up & lt) ^ (dn | rt) ^ (up ^ rt)
    return c


def rotl(x, n):
    n %= 64
    return ((x << n) | (x >> (64 - n))) & M64


def run_words(w, ticks):
    """Faster, for the thousand random states; checked against the cells first."""
    w = list(w)
    for _ in range(ticks):
        for g in (0, 1):
            for p in range(13):
                mask = 0x5555555555555555 << ((p + g) % 2)
                lt = w[p - 1] if p else rotl(w[12], 3)
                rt = w[p + 1] if p < 12 else rotl(w[0], 61)
                up, dn = rotl(w[p], 63), rotl(w[p], 1)
                w[p] ^= ((up & lt) ^ (dn | rt) ^ up ^ rt) & mask
    return w


def lattice(d):
    c = run_cells(cells(d["state"]), 64)
    same(words_of(c), d["state_after_64"], "64 ticks")
    same(words_of(run_cells(c, 64, (1, 0))), d["state"], "64 ticks back")
    same(run_words(d["state"], 64), d["state_after_64"], "both ways of running agree")
    base = {t: run_cells(cells(d["state"]), t) for t in (1, 8, 16)}

    def spread(p, z, t):
        c = cells(d["state"])
        c[p, z] ^= 1
        run_cells(c, t)
        return sum(c[k] != base[t][k] for k in c)

    same(spread(6, 32, 16), 315, "315 of 832")
    for p in range(13):
        z = 32 if p % 2 else 33
        same(spread(p, z, 1), d["fresh_cones"][p], f"fresh cone {p}")
        same(spread(p, z, 8), d["old_cones"][p], f"old cone {p}")
    ranges = [[], []]
    for p, z in NEAR:
        ranges[(p + z) % 2 ^ 1].append(spread(p, z, 1))
    same([min(ranges[0]), max(ranges[0]), min(ranges[1]), max(ranges[1])], d["fresh_ranges_read_first_and_other"], "ranges of fresh cones")
    s = 0x7B0001
    got = [[], []]
    for _ in range(1000):
        w = []
        for _ in range(13):
            s = (s + G) & M64
            w.append(mix(s, 0))
        eight = run_words(w, 8)
        a, b = list(w), list(w)
        a[6] ^= 1 << 33
        b[6] ^= 1 << 32
        got[0].append(sum((x ^ y).bit_count() for x, y in zip(run_words(a, 8), eight)))
        got[1].append(sum((x ^ y).bit_count() for x, y in zip(run_words(b, 16), run_words(eight, 8))))
    r = d["random_states"]
    for g, key, limit in ((got[0], "sum_min_max_reaching_123_after_8", 123), (got[1], "sum_min_max_reaching_315_after_16", 315)):
        same([sum(g), min(g), max(g), sum(x >= limit for x in g)], r[key], key)
    return got


# ---- growth ----

def grow(phases, islands):
    tip, cap, falling, marks, out, rescues = 2, 6, False, set(), [], 0
    for credit, ticks, plant in phases:
        for _ in range(ticks):
            if not falling:
                if credit > 0:
                    tip, cap = min(63, tip + 2), min(15, cap + 3)
                    if islands and plant and tip % 8 == 0 and tip != 63:
                        marks.add(tip)
                else:
                    cap = max(0, cap - (3 if credit < 0 else 1))
                    falling = cap == 0
            elif credit > 0:
                falling, cap = False, 6
            else:
                low = max(2, tip - 6)
                hit = [z for z in marks if low <= z <= tip]
                if hit:
                    tip, cap, falling = max(hit), 6, False
                    marks.remove(tip)
                    rescues += 1
                else:
                    tip = low
            out.append(tip)
    return out, rescues, marks


def growth(d):
    short = [(1, 20, True), (-1, 20, False), (1, 20, False)]
    for key, islands in (("trace_60_plain", False), ("trace_60_islands", True)):
        same(grow(short, islands)[0], d[key], key)
        i = int(islands)
        full = grow(short[:2] + [(1, 40, False)], islands)[0][39:]
        same(full[0], d["growth"]["after_storm"][i], "tip after the storm")
        same(full.index(50), d["growth"]["growth_ticks_to_50"][i] + d["growth"]["recap_ticks"][i], "ticks until 50")
    phases = [(1, 20, True), (-1, 20, False), (1, 40, True), (-1, 50, False), (1, 70, False)]
    same([r[6] for r in d["receipts"] if r[9] == 1][120:122], [40, 38], "credit in flight, two islands in reach")
    trace, rescues, _ = grow(phases, True)
    same(trace, d["trace_200"], "trace_200")
    same(rescues, d["growth"]["island_rescues_in_200"], "rescues")
    same(grow(phases[:4], True)[2], set(), "islands left after hunger")
    want = []
    for op in range(6):
        for e in range(4):
            if op == 2:
                want.append([op, e, 0, 0, 1, 0])
            elif op in (3, 5):
                want.append([op, e, 0, 0, 0, 1])
            else:
                want.append([op, e, {1: 1, 3: -1}.get(e, 0), int(op == 1 and e == 1), 0, 0])
    same(d["bridge"], want, "bridge")


# ---- motors ----

def motors(d, key):
    t = d[key]
    tau = {(p, z) for p in range(13) for z in range(64) if t["tau"][p] >> z & 1}
    at = {i: (p, z) for i, (_, p, z) in enumerate(t["start"])}
    kind = [k for k, _, _ in t["start"]]
    end, tip, side, tick = {}, t["tip"], 0, 0
    while at:
        if tick == t["cut_at"]:
            tip = t["cut_to"]
            for i in [i for i in at if at[i][1] >= tip]:
                end[i] = [*at.pop(i), 2]
        for i in sorted(at):
            p, z = at[i]
            taken = set(at.values())
            if kind[i]:
                if z == 0:
                    end[i] = [*at.pop(i), 1]
                elif (p, z - 1) not in taken:
                    at[i] = (p, z - 1)
                continue
            lanes = [p, (p + 1) % 13, (p - 1) % 13]
            if z + 1 >= tip or all((q, z + 1) in tau for q in lanes):
                end[i] = [*at.pop(i), 1]
                continue
            for q in lanes:
                if (q, z + 1) not in taken and (q, z + 1) not in tau:
                    at[i] = (q, z + 1)
                    side += q != p
                    break
        tick += 1
    same([end[i] for i in range(len(kind))], t["end"], key + " end")
    same([sum(e[2] == 1 for e in end.values()), sum(e[2] == 2 for e in end.values()), 0, side, tick, 0],
         [t["delivered"], t["detached"], t["stranded"], t["sidesteps"], t["ticks"], t["collisions"]], key + " totals")


# ---- walk: amplitudes stay multiplied by sqrt(2)^(number of factors) ----

def times_zeta(x, k):
    for _ in range(k % 8):
        x = (-x[3], x[0], x[1], x[2])
    return x


def root2(x, n=1):
    for _ in range(n):
        x = (x[1] - x[3], x[0] + x[2], x[1] + x[3], x[2] - x[0])
    return x


def walk(p, steps, seam, walls=()):
    zero = (0, 0, 0, 0)
    w = {(q, s): zero for q in range(13) for s in (-1, 1)}
    w[p, -1] = w[p, 1] = (1, 0, 0, 0)
    for _ in range(steps):
        new = {}
        for q in range(13):
            a, b = w[q, -1], w[q, 1]
            if q in walls:
                a, b = root2(b), root2(a)
            else:
                a, b = tuple(x + y for x, y in zip(a, b)), tuple(x - y for x, y in zip(a, b))
            new[(q + 1) % 13, 1] = times_zeta(b, seam) if q == 12 else b
            new[(q - 1) % 13, -1] = times_zeta(a, -seam) if q == 0 else a
        w = new
    return w, steps + 1


def norm(x):
    """|x|^2 = u + v*sqrt(2), from the product with the conjugate."""
    conj = (x[0], -x[3], -x[2], -x[1])
    out = [0] * 4
    for i in range(4):
        for j in range(4):
            sign, k = (1, i + j) if i + j < 4 else (-1, i + j - 4)
            out[k] += sign * x[i] * conj[j]
    assert out[2] == 0 and out[3] == -out[1]
    return out[0], out[1]


def ring(d):
    for key, args in (("ring_16", (6, 16, 1)), ("ring_last_safe", (6, 61, 1)), ("ring_cavity", (4, 16, 0, (2, 6))), ("ring_free", (4, 16, 0))):
        w, power = walk(*args)
        got = d[key]
        for i, x in enumerate(got["amps"]):
            same(root2(tuple(x), power - got["sde"]), w[i // 2, 1 if i % 2 else -1], f"{key} amplitude {i}")
        same(any((x[0] ^ x[2] | x[1] ^ x[3]) & 1 for x in got["amps"]), True, key + " is reduced")
    free, power = walk(4, 16, 0)
    out = [norm(free[q, s]) for q in range(13) if not 2 <= q <= 6 for s in (-1, 1)]
    u, v = sum(n[0] for n in out), sum(n[1] for n in out)
    same((v, percent(u, 1 << power)), (0, 7404), "74.04 percent outside")
    same(max(abs(c) for x in d["ring_last_safe"]["amps"] for c in x), 498744571, "largest safe coefficient")
    for seam, row in enumerate(d["seam_weights_15"]):
        w, power = walk(0, 15, seam)
        for q in range(13):
            n = [sum(x) for x in zip(norm(w[q, -1]), norm(w[q, 1]))]
            same([row[q][0] << (power - 14), row[q][1] << (power - 14)], n, f"weight on site {q}, seam {seam}")
    for seam, row in enumerate(d["switch"]):
        left, right = times_zeta((1, 0, 0, 0), -seam), times_zeta((1, 0, 0, 0), seam)
        ports = [norm(tuple(x + s * y for x, y in zip(left, right))) for s in (1, -1)]
        same([ports[0], ports[1]], [(row[0], 0), (row[1], 0)], f"switch {seam}")
        same(row[2:], [2, 2], "switch without coherence")


# ---- models ----

def models(d):
    c = d["camkii"]
    feet = [(0, 1), (1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1)]
    want = [[p + a, 32 + b] for p in (1, 4, 7, 10) for a, b in feet]
    same(c["sites"], want, "feet of the rings")
    same(len({tuple(x) for x in want}), 24, "24 separate dimers")
    spoiled = 0
    for value in range(64):
        true = {((12 + a) % 13, 32 + b + (3 if 12 + a > 12 else 0)) for k, (a, b) in enumerate(feet) if value >> k & 1}
        flat = sum((((12 + a) % 13, 32 + b) in true) << k for k, (a, b) in enumerate(feet))
        spoiled += flat != value
        if value == 0b101101:
            same(flat, c["flat_read_of_101101"], "flat read")
    same(spoiled, c["values_spoiled_by_flat_read"], "values spoiled")
    s, raw, voted = c["rng"], 0, 0
    for _ in range(c["trials"]):
        s = (s + G) & M64
        value = mix(s, 0) >> 58
        copies = []
        for _ in range(3):
            left = 0
            for k in range(6):
                s = (s + G) & M64
                if (mix(s, 0) >> 32) * 100 >> 32 >= 15:
                    left |= value & 1 << k
            copies.append(left)
        raw += copies[0] == value
        voted += sum((sum(x >> k & 1 for x in copies) >= 2) << k for k in range(6)) == value
    same([raw, voted], [c["raw"], c["voted"]], "recall")
    keep = Fraction(85, 100)
    vote = keep**3 + 3 * keep**2 * (1 - keep)
    same([round(1000 * ((1 + x) / 2) ** 6) for x in (keep, vote)], [626, 831], "expected recall")
    for row in d["frohlich"]:
        e = [16] * 8
        for _ in range(120):
            e = [x + row[0] for x in e]
            for k in range(1, 8):
                x = min(e[0] * e[k] // 1024, e[k])
                e[0], e[k] = e[0] + x, e[k] - x
            e = [x - x // (4 if k else 8) for k, x in enumerate(e)]
        same(row[1:], e, f"pump {row[0]}")
    same([percent(r[1], sum(r[1:])) for r in d["frohlich"]], [2105, 8053, 9868, 10000, 10000], "condensation")
    for h, row in enumerate(d["survival"]):
        rho = sum(Fraction(1, 256) for i in range(16) for j in range(16) if i == j or min(i, j) >= h)
        same(row, [rho * 256, int(h == 0), 2 if h == 0 else 1], f"{h} hits")


def det(m):
    """Elimination with exact fractions; entries are (re, im)."""
    n, m, out = len(m), [[(Fraction(a), Fraction(b)) for a, b in r] for r in m], (Fraction(1), Fraction(0))

    def mul(a, b):
        return a[0] * b[0] - a[1] * b[1], a[0] * b[1] + a[1] * b[0]

    for c in range(n):
        r = next((r for r in range(c, n) if m[r][c] != (0, 0)), None)
        if r is None:
            return 0, 0
        if r != c:
            m[r], m[c], out = m[c], m[r], (-out[0], -out[1])
        pivot = m[c][c]
        out = mul(out, pivot)
        size = pivot[0] ** 2 + pivot[1] ** 2
        inverse = (pivot[0] / size, -pivot[1] / size)
        for r in range(c + 1, n):
            f = mul(m[r][c], inverse)
            m[r] = [(x[0] - y[0], x[1] - y[1]) for x, y in zip(m[r], (mul(f, y) for y in m[c]))]
    return out


def hopping(n, seam):
    m = [[(0, 0)] * n for _ in range(n)]
    for j in range(n):
        t = seam if j == n - 1 else (2 - j % 2, 0)
        m[(j + 1) % n][j], m[j][(j + 1) % n] = t, (t[0], -t[1])
    return m


def seam_mode(d):
    psi = [tuple(x) for x in d["seam_state"]]
    same(psi, [(1, 0), (0, 32), (-2, 0), (0, -16), (4, 0), (0, 8), (-8, 0), (0, -4), (16, 0), (0, 2), (-32, 0), (0, -1), (64, 0)], "seam state")
    m = hopping(13, (0, -1))
    same((m[0][12], m[12][0]), ((0, -1), (0, 1)), "seam entries")
    for row in m:
        same((sum(a * c - b * e for (a, b), (c, e) in zip(row, psi)), sum(a * e + b * c for (a, b), (c, e) in zip(row, psi))), (0, 0), "zero mode")
    w = [a * a + b * b for a, b in psi]
    s = d["ssh"]
    same([sum(w), w[12], sum(w[10:]) + sum(w[:2])], [s["norm"], s["last_site"], s["corridor"]], "weights")
    same([percent(w[12], sum(w)), percent(s["corridor"], sum(w))], [6001, 9004], "shares")
    for n, a, b, re, im in s["dets"]:
        same(det(hopping(n, (a, b))), (re, im), f"determinant {n}")
    same(det([r[:12] for r in m[:12]]), tuple(s["minor"]), "minor")


def comparisons(d):
    for u1, v1, u2, v2, sign, ok in d["comparisons"]:
        u, v = u1 - u2, v1 - v2
        a, b = u * abs(u), -2 * v * abs(v)
        want = (a > b) - (a < b)
        if ok:
            same(sign, want, "comparison")
        else:
            same(u * v < 0 and (u * u >= 1 << 127 or 2 * v * v >= 1 << 127), True, "comparison refused without need")


def receipts(d, blob):
    rows = d["receipts"]
    root = SEED
    body = b""
    for i, r in enumerate(rows):
        res, aux, num, den, epoch, got, tip, cap, act, organ, status, version, flags, ops, magic = r
        h = mix(root, i + 1)
        for word in (tip | cap << 8 | act << 16 | organ << 24 | status << 32 | version << 40 | flags << 48, ops | magic << 32, res, aux, num & M64, den & M64):
            h = mix(h, word)
        same([epoch, got], [i + 1, h], f"receipt {i}")
        same([magic, version, flags], [0x54554231, 1, 0], f"fixed fields {i}")
        root = h
        body += struct.pack("<QQqqQQBBBBBBHII", res, aux, num, den, epoch, got, tip, cap, act, organ, status, version, flags, ops, magic)
    head = struct.pack("<IIQQQ", 0x54554331, 1, len(rows), SEED, root) + bytes(32)
    same(blob[:-32] == head + body, True, "snapshot body")
    same(blob[-32:], hashlib.sha256(head + body).digest(), "snapshot digest")
    of = {k: [r for r in rows if r[9] == k] for k in range(8)}
    same([len(of[k]) > 0 for k in range(8)], [True] * 8, "every organ has receipts")
    a, b = fingerprint(d["state"]), fingerprint(d["state_after_64"])
    same([of[0][0][:2], of[0][1][:2]], [[b, a], [a, b]], "lattice fingerprints")
    same([r[2] for r in of[0][3:29]], [x for y in zip(d["fresh_cones"], d["old_cones"]) for x in y], "defect receipts")
    same([r[6] for r in of[1][:120]], d["trace_60_plain"] + d["trace_60_islands"], "growth receipts")
    for i, key in ((1, "traffic_4"), (3, "traffic_26")):
        t = d[key]
        same(of[2][i][0], t["delivered"] | t["detached"] << 16 | t["sidesteps"] << 32, key + " receipt")
    same([fingerprint(c for x in d["ring_16"]["amps"] for c in x), 16, 100, 15], of[3][0][:4], "walk receipt")
    same([[r[0], r[1], r[2], r[10]] for r in of[3][3:7]], [[1, 15, 4, 3], [2, 31, 0, 3], [0, 48, 2, 5], [0, 48, 2, 5]], "routes")
    same(of[4][0][:4], [d["camkii"]["voted"], d["camkii"]["raw"], d["camkii"]["voted"], 1000], "recall receipt")
    same(of[5][0][:4], [(1 << 46) - 1, 1 << 45, 1, 1], "kink receipt")
    same(of[5][1][:4], [M64, 0, 0, 2], "annihilation receipt")
    for r, row in zip(of[5][2:7], d["frohlich"]):
        same(r[:4], [fingerprint(row[1:]), row[0], row[1], sum(row[1:])], "condensate receipt")
    for r, row in zip(of[6][:17], d["survival"]):
        same(r[:4], [row[1], row[2], row[0], 256], "light receipt")
    same(of[7][0][:4], [0, 0, 4096, 6826], "seam receipt")


raw, snap, out = sys.argv[1:4]
d = json.load(open(raw, encoding="utf-8"))
SEED = d["seed"]
same(SEED, 0x5455425541300001, "seed")
spreads = lattice(d)
growth(d)
motors(d, "traffic_4")
motors(d, "traffic_26")
ring(d)
models(d)
seam_mode(d)
comparisons(d)
receipts(d, open(snap, "rb").read())
json.dump({"total": total, "mismatches": len(bad), "first": bad[:5]}, open(out, "w", encoding="utf-8", newline="\n"), indent=1)
print("PASS" if not bad else "FAIL", total, "comparisons,", len(bad), "mismatches", bad[:5])
sys.exit(bool(bad))
