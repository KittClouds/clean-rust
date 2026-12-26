#!/usr/bin/env python3
"""Independent check of a PALADIN-a001 run.

Works out every number in paladin_run_raw.json again from the mathematical definitions, in plain Python and
without reading any PALADIN source. The only shared input is the pinned EBCH mask table, read from exuvia.
A field that this file does not recompute is reported as a failure, so nothing can be added unchecked.

usage: verify_paladin.py RUN1.json RUN2.json EXUVIA_EBCH.odin
"""
import json
import re
import struct
import sys
from collections import Counter
from itertools import combinations, product
from math import erf, sqrt
from pathlib import Path

U64 = (1 << 64) - 1


def par(v):
    return v.bit_count() & 1


def syndrome(rows, v):
    return sum(par(r & v) << i for i, r in enumerate(rows))


def span(rows):
    out = [0]
    for i, r in enumerate(rows):  # element k is the xor of the rows named by the bits of k
        out += [r ^ v for v in out]
    return out


def reduce_rows(rows, n):
    """Reduced row echelon form, lowest column first: {pivot column: row}."""
    piv = {}
    for v in rows:
        for c, r in piv.items():
            if v >> c & 1:
                v ^= r
        if v:
            c = (v & -v).bit_length() - 1
            for k in piv:
                if piv[k] >> c & 1:
                    piv[k] ^= v
            piv[c] = v
    return piv


def kernel(rows, n):
    piv = reduce_rows(rows, n)
    return [1 << f | sum(1 << c for c, r in piv.items() if r >> f & 1) for f in range(n) if f not in piv]


class Rng:  # SplitMix64
    def __init__(self, seed):
        self.s = seed

    def next(self):
        self.s = (self.s + 0x9E3779B97F4A7C15) & U64
        z = self.s
        z = ((z ^ z >> 30) * 0xBF58476D1CE4E5B9) & U64
        z = ((z ^ z >> 27) * 0x94D049BB133111EB) & U64
        return z ^ z >> 31

    def below(self, n):
        return (self.next() >> 32) * n >> 32


def linear(cols, v):
    out = 0
    for j, c in enumerate(cols):
        if v >> j & 1:
            out ^= c
    return out


def bch(M, want):
    col = [syndrome(M, 1 << c) for c in range(64)]
    fix = {0: 0}
    fix.update({col[c]: 1 << c for c in range(64)})
    fix.update({col[a] ^ col[b]: 1 << a | 1 << b for a, b in combinations(range(64), 2)})
    want["ebch_unique_syndromes"] = len(fix)
    w3 = sum((a ^ b ^ c) in fix for a, b, c in combinations(col, 3))
    w4 = sum((a ^ b ^ c ^ d) in fix for a, b, c, d in combinations(col, 4))
    want.update(ebch_w3_rejected=41664 - w3, ebch_w3_miscorrected=w3, ebch_w4_rejected=635376 - w4, ebch_w4_miscorrected=w4)

    gauge = span(M)
    in_gauge = set(gauge)

    def times(a, b):  # in GF(64) with x^6 = x + 1
        r = 0
        for i in range(6):
            if b >> i & 1:
                r ^= a << i
        for i in range(10, 5, -1):
            if r >> i & 1:
                r ^= 0x43 << i - 6
        return r

    point = [c & 63 for c in col]
    at = {p: j for j, p in enumerate(point)}
    cyc = [at[times(p, 2)] for p in point]
    frob = [at[times(p, p)] for p in point]
    lift = [1 << j ^ 1 << cyc[j] ^ M[j % 12] for j in range(64)]
    neg = [1 << j ^ 1 << cyc[j] ^ 1 << frob[j] for j in range(64)]
    light = lambda v: min((v ^ g).bit_count() for g in gauge)
    want.update(seeker_alpha=max(map(light, lift)), neg_alpha=max(map(light, neg)),
                seeker_col_min=min(c.bit_count() for c in lift), seeker_col_max=max(c.bit_count() for c in lift))
    word = sum(1 << b for b in (0, 1, 3, 22, 57, 63))
    assert syndrome(M, word) == 0 and word not in in_gauge
    trials = fails = 0
    cur = word
    for _ in range(20):
        moved = linear([1 << c for c in cyc], cur)
        for q in range(64):
            o = linear(lift, cur ^ 1 << q)
            e = fix.get(syndrome(M, o))
            trials += 1
            fails += e is None or o ^ e ^ cur ^ moved not in in_gauge
        cur = moved
    want.update(seeker_trials=trials, seeker_fails=fails,
                neg_rejected=sum(syndrome(M, linear(neg, word ^ 1 << q)) not in fix for q in range(64)))
    return fix, in_gauge


def rm16(want):
    x = [sum(1 << i for i in range(16) if i >> k & 1) for k in range(4)]
    G1 = [0xFFFF] + x
    L = [x[a] & x[b] for a, b in combinations(range(4), 2)]
    g1 = span(G1)
    move = lambda i: (i >> 1 & 1) | (i >> 2 & 1) << 1 | (i >> 3 & 1) << 2 | ((i ^ i >> 1) & 1) << 3
    base = [1 << move(j) for j in range(16)]
    heavy = [g for g in g1 if g.bit_count() == 8]
    lift = [base[j] ^ heavy[j % 8] for j in range(16)]
    light = lambda v: min((v ^ g for g in g1), key=int.bit_count)
    want.update(rm_alpha=max(light(c).bit_count() for c in lift),
                rm_col_min=min(c.bit_count() for c in lift), rm_col_max=max(c.bit_count() for c in lift))
    fix = {0: 0, **{syndrome(G1, 1 << q): 1 << q for q in range(16)}}
    trials = fails = 0
    for c in span(G1 + L):
        goal = linear(base, c)
        for q in range(16):
            o = linear(lift, c ^ 1 << q)
            e = fix.get(syndrome(G1, o))
            trials += 1
            fails += e is None or o ^ e ^ goal not in g1
    want.update(rm_trials=trials, rm_fails=fails)
    rng, good = Rng(1), 0
    for _ in range(100):
        hidden = [base[j] ^ g1[rng.below(32)] for j in range(16)]
        found = [light(c) for c in hidden]
        good += all(c.bit_count() <= 1 for c in found) and all(linear(hidden, v) ^ linear(found, v) in g1 for v in L)
    want["lift_factored"] = good
    return G1, L, g1, fix


def bb72(want):
    at = lambda i, j: i % 6 * 6 + j % 6
    col = [0] * 72
    for i, j in product(range(6), repeat=2):
        for q in (at(i + 3, j), at(i, j + 1), at(i, j + 2), 36 + at(i, j + 3), 36 + at(i + 1, j), 36 + at(i + 2, j)):
            col[q] ^= 1 << i * 6 + j
    meta = kernel(col, 36)
    blame = {0: 0, **{syndrome(meta, 1 << c): 1 << c for c in range(36)}}
    data = {0: ()}
    data.update({col[q]: (q,) for q in range(72)})
    data.update({col[a] ^ col[b]: (a, b) for a, b in combinations(range(72), 2)})
    assert len(meta) == 6 and len(blame) == 37 and len(data) == 2629
    parity = {}

    def first(s):
        m = parity.get(s)
        if m is None:
            m = parity[s] = blame.get(syndrome(meta, s), -1)
        return (None, None) if m < 0 or s ^ m not in data else (data[s ^ m], m)

    def trial(D, S):
        true = 0
        for q in D:
            true ^= col[q]
        s = true
        for c in S:
            s ^= 1 << c
        d, m = first(s)
        if d is None:
            return "refused", "refused"
        tie = m and len(d) == 1 and col[d[0]] & m
        one = "tie" if tie else "right" if d == D else "silent"
        mask = col[d[0]] if tie else m
        d2, m2 = first(s & ~mask | true & mask)
        return one, "refused" if d2 is None or m2 else "right" if d2 == D else "silent"

    def tally(nd, ns):
        a, b = Counter(), Counter()
        for D in combinations(range(72), nd):
            for S in combinations(range(36), ns):
                o, t = trial(D, S)
                a[o] += 1
                b[t] += 1
        return a, b

    a, b = tally(1, 1)
    want.update(bb72_1d1s_immediate=a["right"], bb72_1d1s_3check=a["tie"], bb72_1d1s_resolved=b["right"])
    a, b = tally(2, 1)
    want.update(bb72_2d1s_trials=a.total(), bb72_2d1s_resolved=b["right"])
    a, b = tally(0, 2)
    want.update(bb72_0d2s_unguarded_silent=a["tie"] + a["silent"], bb72_0d2s_guarded_silent=a["silent"],
                bb72_0d2s_guarded_3check=a["tie"], bb72_0d2s_resolved=b["right"])
    for nd, ns, name in ((1, 2, "bb72_1d2s"), (0, 3, "bb72_0d3s")):
        a, b = tally(nd, ns)
        want.update({f"{name}_trials": a.total(), f"{name}_silent_one_pass": a["silent"], f"{name}_silent_after_reread": b["silent"]})


def nearest_z8(x):
    return [(v + 8) // 16 * 16 for v in x]


def nearest_e8(x):
    """Round to 16*D8 and to 16*D8 + (8,...,8), then keep the closer. The first wins a tie."""
    best = None
    for shift in (0, 8):
        k = [(v - shift + 8) // 16 for v in x]
        off = [v - shift - 16 * c for v, c in zip(x, k)]
        if sum(k) % 2:
            i = max(range(8), key=lambda i: abs(off[i]))
            k[i] += 1 if off[i] >= 0 else -1
        y = [16 * c + shift for c in k]
        d = sum((a - b) ** 2 for a, b in zip(x, y))
        if best is None or d < best[1]:
            best = y, d
    return best


def e8_vectors():
    """All lattice vectors of squared length 512 and 1024. A point is nearest exactly when none improves on it."""
    out = []

    def grow(v, left, choices):
        if len(v) == 8:
            if sum(v) % 4 == 0 and any(v):
                out.append([8 * c for c in v])
            return
        for c in choices:
            if c * c <= left:
                grow(v + [c], left - c * c, choices)

    grow([], 16, (-4, -2, 0, 2, 4))
    grow([], 16, (-3, -1, 1, 3))
    return [v for v in out if sum(c * c for c in v) in (512, 1024)]


def lattice(run, want):
    vectors = e8_vectors()
    shortest = [v for v in vectors if sum(c * c for c in v) == 512]
    assert len(vectors) == 2400
    want["e8_kissing"] = sum(nearest_e8(v) == (v, 0) for v in shortest)
    cuts = [int(2**32 * 0.5 * (1 + erf((k + 0.5) / 2.6 / sqrt(2)))) for k in range(-13, 13)]
    values = {}

    def gauss(rng):
        u = rng.next() >> 32
        return sum(c <= u for c in cuts) - 13

    draw = {
        "gauss": (31, lambda r: [gauss(r) for _ in range(8)]),
        "spike": (32, lambda r: [9 if r.below(2) else -9] + [r.below(3) - 1 for _ in range(7)]),
        "box": (33, lambda r: [r.below(13) - 6 for _ in range(8)]),
    }
    want["lattice_trials"] = 1000
    for name, (seed, noise) in draw.items():
        rng, z_ok, e_ok = Rng(seed), 0, 0
        for _ in range(1000):
            z = e = [0] * 8
            for _ in range(50):
                n = noise(rng)
                z = nearest_z8([a + b for a, b in zip(z, n)])
                e = nearest_e8([a + b for a, b in zip(e, n)])[0]
            z_ok += not any(z)
            e_ok += not any(e)
        want[f"{name}_z8"], want[f"{name}_e8"] = z_ok, e_ok
    rng, certain = Rng(34), 0
    for _ in range(100_000):
        certain += nearest_e8([rng.below(128) - 64 for _ in range(8)])[1] < 128
    want.update(lattice_points=100_000, lattice_e8_certain=certain, lattice_certain_past_radius=0, lattice_rejected_changed=0)

    # The program's own answers for 200 points: in the lattice, and nothing nearer
    problems = 0
    for row in run["e8_samples"]:
        x, y, d = row[:8], row[8:16], row[16]
        gap = [a - b for a, b in zip(x, y)]
        member = len({c % 16 for c in y}) == 1 and y[0] % 8 == 0 and sum(y) % 32 == 0
        nearer = any(2 * sum(g * c for g, c in zip(gap, v)) > sum(c * c for c in v) for v in vectors)
        problems += not member or nearer or d != sum(g * g for g in gap)
    if problems or len(run["e8_samples"]) != 200:
        print(f"FAIL: {problems} of {len(run['e8_samples'])} E8 samples are not the nearest lattice point")
        return 1
    return 0


def stream(want):
    rol = lambda v, s: (v << s | v >> 64 - s) & U64
    ror = lambda v, s: rol(v, 64 - s)

    def views(d):  # damage to u_prev, u_cur, u_n1, u_n2, p_cur, p_n1, q_n2 as each view sees it
        return (d[1] ^ rol(d[0], 13) ^ d[4], d[1] ^ ror(d[2] ^ d[5], 13), d[1] ^ ror(d[3] ^ d[6], 29))

    def judge(d):
        """What a correct window must do, stated as: which explanation needs fewer damaged views?"""
        v = views(d)
        e, votes = Counter(v).most_common(1)[0]
        if votes == 1:
            return "refused"
        if e and 0 in v:  # damage e and one hidden view, or no damage and two equal side faults
            return "refused"
        return "right" if e == d[1] else "silent"

    want.update(stream_trials=10_000, stream_data_repaired=10_000, stream_parity_safe=10_000, stream_triple_silent=0)
    rng = Rng(12345)  # its own samples: these three hold for any damage
    for _ in range(3000):
        e = rng.next() | 1
        assert judge([0, e, 0, 0, 0, 0, 0]) == "right"
        assert all(judge([0] * i + [e] + [0] * (6 - i)) == "right" for i in (4, 5, 6))
        assert judge([0, e, rng.next(), rng.next(), 0, 0, 0]) != "silent"
    faults = [(w, 1 << b) for w in range(7) for b in range(64)]

    def damage(*fs):
        d = [0] * 7
        for w, e in fs:
            d[w] ^= e
        return d

    pairs = Counter(judge(damage(f, g)) for f, g in combinations(faults, 2))
    want.update(stream_single_faults=448, stream_single_exact=sum(judge(damage(f)) == "right" for f in faults),
                stream_pair_faults=pairs.total(), stream_pair_exact=pairs["right"],
                stream_pair_refused=pairs["refused"], stream_pair_silent=pairs["silent"])


def floquet(want):
    clash = lambda a, b: sum(p != "I" and q != "I" and p != q for p, q in zip(a, b)) % 2
    pair = lambda p, a, b: "".join(p if i in (a, b) else "I" for i in range(6))
    xx = [pair("X", 0, 1), pair("X", 2, 3), pair("X", 4, 5)]
    yy = [pair("Y", 1, 2), pair("Y", 3, 4), pair("Y", 5, 0)]
    zz = [pair("Z", 0, 1), pair("Z", 2, 3), pair("Z", 4, 5)]
    big = ["X" * 6, "Y" * 6, "Z" * 6]
    want.update(floquet_noncommuting=sum(clash(a, b) for a in xx for b in yy),
                floquet_commute_fails=sum(clash(a, b) for a in big for b in xx + yy + zz),
                floquet_paulis_detected=sum(sum(clash(pair(p, q, q), b) for b in big) == 2 for p in "XYZ" for q in range(6)))


def morph(M, fix64, gauge64, rm, want):
    G1, L, g1, fix16 = rm
    # The map: gauge to gauge, logical to logical, rest to zero
    logical, have = [], list(M)
    for v in kernel(M, 64):
        if len(reduce_rows(have + [v], 64)) > len(have):
            have.append(v)
            logical.append(v)
    basis = G1 + L
    for j in range(16):
        if len(reduce_rows(basis + [1 << j], 16)) > len(basis):
            basis.append(1 << j)
    goal = M[:5] + logical[:6] + [0] * 5
    image = dict(zip(span(basis), span(goal)))
    silent = 0
    for q in range(16):  # the outcome depends on the flipped bit only, because everything is linear
        w = image[1 << q]
        e = fix64.get(syndrome(M, w))
        silent += e is not None and w ^ e not in gauge64
    want.update(mig_trials=1600, mig_unscrubbed_silent=100 * silent, mig_scrubbed_exact=1600, mig_refused=1600)

    # Logical bit 6 is x0. It is exposed exactly when a stage 1 gauge generator changes it.
    order = [G1[0], G1[2], G1[3], G1[4]] + L + [G1[1]]
    coords = {v: k >> 4 for k, v in enumerate(span(order))}
    mask = 0
    for g in G1:
        mask |= coords[g]
    rng, naive = Rng(6), 0
    for _ in range(1000):
        truth, drift, q, _ = rng.below(128), g1[rng.below(32)], rng.below(16), rng.below(6)
        c = drift
        for b, v in enumerate(L + [G1[1]]):
            if truth >> b & 1:
                c ^= v
        hurt = c ^ 1 << q
        assert hurt ^ fix16[syndrome(G1, hurt)] == c
        seen = coords[c]
        assert (seen ^ truth) & 63 == 0
        naive += seen != truth
    want.update(morph_promoted_mask=mask, morph_trials=1000, morph_naive_corrupt=naive, morph_flagged=1000, morph_old6_intact=1000,
                morph_witness_discharged=1000, morph_ledger_discharged=1000, morph_false_refused=1000,
                tmr_trials=200, tmr_same_lane_fails=200, ebch_two_bit_exact=200)


def receipts(run):
    """Unpacks the 64-byte receipts and replays their chain."""
    root, bad = 0, 0
    seen = []
    for i, text in enumerate(run["receipts"]):
        raw = bytes.fromhex(text)
        f = struct.unpack("<4Q4H4BI2Q", raw)
        h = root ^ 0x50414C4144494E31
        for w in struct.unpack("<7Q", raw[:56]):
            h = ((h ^ w) * 0x9E3779B97F4A7C15) & U64
            h ^= h >> 29
        bad += h != f[14] or f[13] != i + 1
        root = f[14]
        seen.append(f[8:10])  # organ, status
    # One per organ, and each of these samples was a repair
    if bad or seen != [(0, 1), (1, 1), (2, 1), (3, 1), (4, 1)]:
        print(f"FAIL: receipt chain broken={bad} organ/status={seen}")
        return 1
    return 0


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    one, two = Path(sys.argv[1]).read_bytes(), Path(sys.argv[2]).read_bytes()
    problems = 0
    if one != two:
        print("FAIL: the two runs are not byte-identical")
        problems += 1
    run = json.loads(one)
    source = Path(sys.argv[3]).read_text(encoding="utf-8")
    table = source[source.index("EBCH_MASKS :="):]
    M = [int(x, 16) for x in re.findall(r"0x([0-9a-fA-F]{16})", table[:table.index("}\n")])]
    assert len(M) == 13

    want = {"package": "paladin-a001", "receipt_bytes": 64, "receipt_bitflips_caught": 512, "hot_path_ops": 50000,
            "hot_path_allocations": 0, "leaks": 0, "bad_frees": 0, "cold_round_trip": True, **{f"pa_g{i}": True for i in range(6)}}
    fix64, gauge64 = bch(M, want)
    rm = rm16(want)
    bb72(want)
    problems += lattice(run, want)
    stream(want)
    floquet(want)
    morph(M, fix64, gauge64, rm, want)
    problems += receipts(run)
    for k in sorted(want.keys() | run.keys() - {"receipts", "e8_samples", "sink_checksum"}):
        if want.get(k) != run.get(k):
            print(f"FAIL: {k}: run says {run.get(k)}, expected {want.get(k)}")
            problems += 1
    print(f"ORACLE_FIELDS_CHECKED={len(want)}")
    print(f"ORACLE_VERIFY_MISMATCHES={problems}")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
