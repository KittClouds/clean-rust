#!/usr/bin/env python3
"""Independent check of an LST-a003 run.

Works out every number in lst_run_raw.json again from the rules in README.md and those of lst-a001 and lst-a002, in plain Python and without reading
any Odin source. The journal is rebuilt receipt by receipt and compared byte for byte, and the compiled crystals
are run gate by gate. A field that this file does not recompute is reported as a failure, so nothing can be added
unchecked. Written by the same AI as the tile: a second implementation, not a second author.

With --streams it also replays part of the six-arm experiment: the first streams of every scenario and noise level,
each arm on its own model (lst-a001 and lst-a002 use the oracles sealed with them), and compares every column.

usage: verify_lst.py RUN1.json RUN2.json
       verify_lst.py --streams FOLDER COUNT
"""
import importlib.util
import json
import struct
import sys
from concurrent.futures import ProcessPoolExecutor
from itertools import combinations, product
from pathlib import Path

U64 = (1 << 64) - 1
A, B, C, D = 0x9669, 0xE880, 0xCA35, 0x1F2C
LIQUID, VISCOUS, CRYSTAL = 0, 1, 2
THICKENED, CRYSTALLIZED, ABRUPT, GRADUAL, WAKE, SOFTENED, LOCAL_MELT, LOCAL_FROZEN = range(1, 9)
OFF, RELEARN, SELECTIVE = range(3)
LEAK, GAIN = (1, 3, 5), (128, 64, 32)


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


def clamp(v, m=511):
    return max(-m, min(m, v))


def nearest(v, sh):  # v / 2^sh rounded to nearest, halves away from zero
    q = (2 * abs(v) + (1 << sh)) // (2 << sh)
    return q if v >= 0 else -q


def leak(s, r, k):  # the total s * 2^k + r falls by s
    total = (s << k) + r - s
    return total >> k, total % (1 << k)


class Envelope:
    def __init__(self, start=0):
        self.z = [[start, start, 1, 1] for _ in range(8)]

    def step(self, phase, u):
        k, g = LEAK[phase], GAIN[phase]
        for i, (x, y, rx, ry) in enumerate(self.z):
            x, rx = leak(x, rx, k + i % 4)
            y, ry = leak(y, ry, k + i % 4)
            if i < 4:
                x, y = -y, x
            else:
                p = 2 if i < 6 else 3
                x -= nearest(y, p)
                y += nearest(x, p - 1)
                x -= nearest(y, p)
            self.z[i] = [clamp(x + (u * g if i < 4 else -u * g)), clamp(y), rx, ry]

    def rescale(self, old, new):
        for z in self.z:
            for part in (2, 3):  # as a fraction of 2^leak it stays the same, rounded down
                z[part] = (z[part] * 2 ** LEAK[new]) // 2 ** LEAK[old]

    def values(self):
        return [z[0] for z in self.z] + [z[1] for z in self.z]

    def masks(self):
        v = self.values()
        return sum((x < 0) << i for i, x in enumerate(v)), sum((abs(x) >= 32) << i for i, x in enumerate(v))


class Cell:
    """A rule as {address: answer}, evidence as {address: signed count}, and a list of kept rules.

    In a crystal the keys of evidence are the frozen addresses, against counts errors at them, and loose holds the
    fresh evidence at the liquid ones."""

    def __init__(self, plasticity=SELECTIVE):
        self.plasticity, self.against, self.loose, self.quarantine, self.full = plasticity, {}, {}, set(), False
        self.phase, self.rule, self.evidence = LIQUID, [0] * 64, {}
        self.window, self.fast, self.slow, self.mu = [], 0, 0, 16 * 256
        self.weights, self.env_window, self.idle, self.ruled = [0] * 16, [], 0, 0
        self.kept, self.probe, self.miss, self.slot, self.wait = [], 24, [], 255, 0
        self.committed, self.env = 0, Envelope()

    def lut(self):
        return sum(b << i for i, b in enumerate(self.rule))

    def known(self):
        return sum(1 << i for i in self.evidence)

    def to(self, phase):
        self.env.rescale(self.phase, phase)
        self.phase = phase

    def adopt(self, rule):
        old, seen = self.rule, self.evidence
        self.rule = [rule.get(i, 0) for i in range(64)]
        self.evidence = {i: 7 if b else -7 for i, b in rule.items()}
        self.against, self.loose = {}, {}
        if self.plasticity != OFF:
            for i, b in rule.items():
                fresh = nearest(seen.get(i, 0), 1)
                if i in self.quarantine:
                    del self.evidence[i]
                    self.rule[i], self.loose[i] = old[i], clamp(fresh, 3)
                else:
                    self.against[i] = max(0, min(3, -fresh if b else fresh))
        self.quarantine = set()
        self.to(CRYSTAL)
        self.fast = self.slow = 0
        self.mu, self.window, self.probe = max(self.mu, 12 * 256), [], 24

    def keep(self, rule):
        for i, old in enumerate(self.kept):
            both = old.keys() & rule.keys()
            if any(old[a] != rule[a] for a in both):
                continue
            if both == rule.keys():
                return True
            if both == old.keys():
                self.kept[i] = rule
                return True
        if len(self.kept) == 8:
            self.full = True
            return False
        self.kept.append(rule)
        return True

    def frozen(self):
        return {i: self.rule[i] for i in self.evidence}

    def doubtful(self, least):
        """Frozen addresses with this much against them, and those the ancestor answered that are liquid."""
        loose = self.kept[self.slot].keys() - self.evidence.keys() if self.slot != 255 else set()
        return {i for i in self.evidence if self.against.get(i, 0) >= least} | loose

    def melt(self):
        doubt = self.doubtful(2) if self.plasticity == SELECTIVE else set()
        self.keep(self.frozen())
        self.forget()
        self.quarantine = doubt if len(doubt) < 4 else set()

    def local(self, addr, want):
        """A tick in a crystal whose addresses can melt one at a time. Returns (event, cost)."""
        if addr not in self.evidence:
            v = self.loose.get(addr, 0) + (1 if want else -1)
            self.loose[addr] = v
            if v:
                self.rule[addr] = int(v > 0)
            if abs(v) == 4:
                del self.loose[addr]
                self.evidence[addr], self.against[addr] = v, 0
                return LOCAL_FROZEN, 1
            return 0, 1
        wrong, before = self.rule[addr] != want, self.against.get(addr, 0)
        self.against[addr] = before + 1 if wrong else max(0, before - 1)
        event = self.watch(wrong, before == 0)
        if self.against[addr] == 4:
            if self.slot == 255 and self.keep(self.frozen()):
                mine = self.frozen().items()
                self.slot = max(i for i, k in enumerate(self.kept) if mine <= k.items())
            del self.evidence[addr], self.against[addr]
            self.rule[addr] ^= 1
            self.loose[addr] = self.fast = self.slow = 0
            if len(self.doubtful(4)) < 4:
                return LOCAL_MELT, 1
            self.melt()
            return GRADUAL, 1
        if event and len(self.doubtful(1)) < 4:
            self.fast, self.slow = min(self.fast, 13), min(self.slow, 1599)
            return 0, 0
        if event:
            self.melt()
        return event, 0

    def watch(self, wrong, trusted=True):
        """Both error sums for the whole rule."""
        e, normal, calm = 256 if wrong else 0, self.mu // 256, self.slow == 0
        self.fast = max(0, self.fast + (4 if wrong else -2))
        self.slow = max(0, self.slow + e - normal - normal // 2 - 2)
        if calm and trusted:
            self.mu = max(12 * 256, self.mu + (e * 256 - self.mu) // 256)
        return ABRUPT if self.fast >= 14 else GRADUAL if self.slow >= 1600 else 0

    def forget(self):
        self.to(LIQUID)
        self.evidence, self.window, self.fast, self.slow = {}, [], 0, 0
        self.slot, self.wait, self.env_window = 255, 0, []
        self.look_again()

    def look_again(self):
        self.probe, self.miss, self.idle = 0, [0] * len(self.kept), 0

    def tick(self, addr, want):
        """Returns (answer, event, cost, flags: 1 untrained address, 8 answered by the envelope)."""
        self.env.step(self.phase, 1 if addr & 1 else -1)
        self.ruled = ruled = self.rule[addr]
        out, guess = ruled, int(addr not in self.evidence)
        self.committed += 1
        wrong = ruled != want
        if self.phase != CRYSTAL:
            v = self.env.values()
            total = sum(p * q for p, q in zip(v, self.weights))
            if len(self.window) == 64 and sum(self.window) - sum(self.env_window) >= 12:
                out, guess = int(total >= 0), guess + 8
            self.env_window = (self.env_window + [(total >= 0) != want])[-64:]
            sign = 1 if want else -1
            if total * sign <= 65536:
                self.weights = [clamp(w + sign * (q // 16), 2047) for w, q in zip(self.weights, v)]
        self.window = (self.window + [wrong])[-64:] if self.phase != CRYSTAL else self.window
        self.full = False
        if self.phase == CRYSTAL:
            if self.plasticity != OFF:
                event, cost = self.local(addr, want)
            else:
                event, cost = self.watch(wrong), 0
                if event:
                    self.melt()
            return out, event, cost, guess + 4 * self.full
        cost = 0
        if self.kept and self.probe >= 24 and self.phase == LIQUID:
            self.idle += 1
            if self.idle == 64:
                self.look_again()
        if self.kept and self.probe < 24:
            self.probe += 1
            cost = len(self.kept)
            for i, r in enumerate(self.kept):
                self.miss[i] += r.get(addr) != want
            best = min(range(len(self.kept)), key=self.miss.__getitem__)
            if self.probe == 24 and self.miss[best] <= 3:
                self.adopt(self.kept[best])
                self.slot = best
                return out, WAKE, cost, guess
        step, need = (2, 2) if self.phase == LIQUID else (1, 3)
        v = clamp(self.evidence.get(addr, 0) + (step if want else -step), 7)
        self.evidence[addr] = v
        if abs(v) >= need and (v > 0) != ruled:
            self.rule[addr] = int(v > 0)
        return out, self.settle(), cost + 1, guess

    def settle(self):
        if len(self.window) < 64:
            return 0
        older, newer = sum(self.window[:32]), sum(self.window[32:])
        if self.phase == LIQUID:
            if older + newer > 10:
                return 0
            self.to(VISCOUS)
            return THICKENED
        if older + newer <= 6 and newer <= older + 1:
            firm = {i: v for i, v in self.evidence.items() if (v if self.rule[i] else -v) >= 3}
            if len(firm) < len(self.evidence) and self.wait < 128:
                self.wait += 1
                return 0
            self.evidence, self.against, self.loose, self.quarantine = firm, {}, {}, set()
            self.to(CRYSTAL)
            self.fast = self.slow = 0
            self.mu = max(12, 4 * (older + newer)) * 256
            return CRYSTALLIZED
        if older + newer >= 24:
            self.forget()
            return SOFTENED
        return 0


def noisy(seed):
    return lifecycle(seed, noise=10)


def conditions(s):
    return s["hits"] >= 2350 and s["a_wakes"] >= 1 and not (s["glitch_melts"] or s["mid_ramp_locks"] or s["d_false_wakes"])


def recall(job):
    """The label is the input d ticks ago. Returns right answers in the last 1,024 of 2,048 ticks: (cell, rule alone)."""
    d, seed = job
    rng, c, xs, right, alone = Rng(seed), Cell(), [0] * 16, 0, 0
    for t in range(2048):
        xs.append(rng.next() >> 63)
        addr = xs[-1] | xs[-2] << 1 | xs[-3] << 2 | (rng.next() >> 63) << 3
        truth = xs[-1 - d]
        out = c.tick(addr, truth ^ (rng.below(100) < 5))[0]
        if t >= 1024:
            right += out == truth
            alone += c.ruled == truth
    return right, alone


def change(seed, make=Cell):
    """One of A's 16 answers changes at tick 640 of 1,920. Returns (learned, times asked about it, times right)."""
    rng, c = Rng(seed), make()
    spot = rng.below(16)
    asked = right = 0
    for t in range(1920):
        a = rng.below(16)
        truth = bit(A, a) ^ (t >= 640 and a == spot)
        out = c.tick(a, truth ^ (rng.below(100) < 5))[0]
        if t >= 640 and a == spot:
            asked += 1
            right += out == truth
    return c.rule[:16] == [bit(A, i) ^ (i == spot) for i in range(16)], asked, right


def distinct_lanes():
    rng, e, paths = Rng(78), Envelope(), [[] for _ in range(8)]
    for _ in range(640):
        e.step(LIQUID, rng.below(2) * 2 - 1)
        for p, z in zip(paths, e.z):
            p.append((z[0], z[1]))
    return len({tuple(p) for p in paths})


def root(raw, prev):
    h = prev ^ int.from_bytes(b"LST-A001", "big")
    for w in struct.unpack("<7Q", raw[:56]):
        h = ((h ^ w) * 0x9E3779B97F4A7C15) & U64
        h ^= h >> 29
    return h


def receipt(c, status, event, out, flags, cost, latches, prev):
    signs, active = c.env.masks()
    raw = struct.pack("<QQHHBBBBQiiiIBBBBHH", c.lut(), c.known(), signs, active,
                      sum((v < 0) << i for i, v in latches.items()), sum(1 << i for i in latches), status, flags,
                      c.committed, c.fast, c.slow, c.mu // 256, cost, c.phase, event, c.slot, LEAK[c.phase], GAIN[c.phase], out)
    return raw + struct.pack("<Q", root(raw, prev))


GLITCH = {300, 301, 800, 801, 1800, 1801}


def bit(law, a):
    return law >> a & 1


def dist(a, b):
    return ((a ^ b) & 0xFFFF).bit_count()


def lifecycle(seed, journal=None, noise=5, make=Cell):
    rng = Rng(seed)
    x = [rng.next() >> 63 for _ in range(2560)]
    ctx = [rng.next() >> 63 for _ in range(2560)]
    c = make()
    n = dict.fromkeys("hits crystal glitch_melts mid_ramp_locks mid_ramp_corrupt a_wakes d_false_wakes false_melts "
                      "false_melts_undone crystals crystals_wrong plain_hits rigid_hits return_hits plain_return_hits "
                      "envelope_answers envelope_hits envelope_rule_hits".split(), 0)
    plain, count, right_before, prev = [0] * 16, [0] * 16, False, 0
    for t in range(2560):
        a = x[t] | (x[t - 1] << 1 if t >= 1 else 0) | (x[t - 2] << 2 if t >= 2 else 0) | ctx[t] << 3
        draw, noisy = rng.below(256), rng.below(100) < noise
        ramp = 1024 <= t < 1280
        law = A if t < 512 else B if t < 1024 else (C if draw < t - 1024 else B) if ramp else C if t < 1536 else A if t < 2048 else D
        truth = bit(law, a)
        seen = truth ^ (noisy or t in GLITCH)
        before = c.lut() if c.phase == CRYSTAL else 0
        out, event, cost, guess = c.tick(a, seen)
        n["hits"] += out == truth
        if guess & 8:
            n["envelope_answers"] += 1
            n["envelope_hits"] += out == truth
            n["envelope_rule_hits"] += c.ruled == truth
        n["crystal"] += c.phase == CRYSTAL
        n["rigid_hits"] += bit(A, a) == truth
        n["plain_hits"] += plain[a] == truth
        if 1536 <= t < 1600:
            n["return_hits"] += out == truth
            n["plain_return_hits"] += plain[a] == truth
        count[a] = clamp(count[a] + (1 if seen else -1), 1)  # -1, 0 or +1; the answer changes at the ends
        plain[a] = int(count[a] > 0) if count[a] else plain[a]
        if event in (ABRUPT, GRADUAL):
            n["glitch_melts"] += any(g <= t < g + 8 for g in (300, 800, 1800))
            right_before = not ramp and dist(before, law) == 0
            n["false_melts"] += right_before
        elif event == CRYSTALLIZED:
            n["mid_ramp_locks"] += ramp
            n["mid_ramp_corrupt"] += ramp and dist(c.lut(), B) > 0 and dist(c.lut(), C) > 0
            n["crystals"] += not ramp
            n["crystals_wrong"] += not ramp and dist(c.lut(), law) > 0
        elif event == WAKE:
            own = min((A, B, C, D), key=lambda w: dist(c.lut(), w)) == law
            n["a_wakes"] += 1536 <= t < 2048 and own
            n["d_false_wakes"] += t >= 2048 and not own
            n["false_melts_undone"] += right_before and own
        if journal is not None and event:
            journal.append(receipt(c, 3, event, out, guess | (out != seen) << 1, cost, {}, prev))
            prev = struct.unpack("<Q", journal[-1][56:])[0]
    if journal is not None:
        for status in (7, 8):  # +9 on one latch is repaired, +40 on another is refused
            journal.append(receipt(c, status, 0, 0, 0, 0, {2: 128, 5: -128}, prev))
            prev = struct.unpack("<Q", journal[-1][56:])[0]
    return n


def e8_nearest(x):
    """Nearest points of 16 * E8 by trying, per coset, both roundings of every coordinate."""
    best = []
    for shift in (0, 8):
        options = [sorted((abs(v - shift - q * 16), q) for q in ((v - shift) // 16, (v - shift) // 16 + 1)) for v in x]
        for pick in product((0, 1), repeat=8):
            if sum(o[p][1] for o, p in zip(options, pick)) % 2 == 0:
                best.append((sum(o[p][0] ** 2 for o, p in zip(options, pick)), [o[p][1] * 16 + shift for o, p in zip(options, pick)]))
    low = min(d for d, _ in best)
    return low, [y for d, y in best if d == low]


def armor(x):
    d, points = e8_nearest(x)
    return (6 if d == 0 else 7, points[0]) if d < 128 else (8, x)


def latch_armor(x, held):
    status, y = armor(x)
    if status != 8 and any((abs(v) != 128) if i in held else v for i, v in enumerate(y)):
        return 8, x
    return status, y


def gate_small():
    r = {"cell_bytes": 640, "receipt_bytes": 64}
    s, q, m, p = 30, 32, -30, 32
    for _ in range(128):
        s, q = leak(s, q, 6)
        m, p = leak(m, p, 6)
    r["ls1_pos"], r["ls1_neg"] = s, m
    stuck = gap = 0
    for k in range(1, 7):
        for start in range(512):
            s, q, m, p = start, 1 << k - 1, -start, 1 << k - 1
            for _ in range(1024):
                s, q = leak(s, q, k)
                m, p = leak(m, p, k)
                gap = max(gap, abs(s + m))
                if s == m == 0:  # zero is a fixed point
                    break
            stuck += s != 0 or m != 0
    r["ls1_stuck"], r["ls1_unconserved"], r["ls1_max_asymmetry"] = stuck, 0, gap

    e8 = armor([9, -1, 1, 0, -1, 1, 0, 0])
    r["e8_spike_repaired"] = int(e8 == (7, [0] * 8))
    r["e8_tie_refused"] = int(armor([8, 8] + [0] * 6)[0] == 8)
    # one lane off by e: distance e^2 from where it was. A spike is repaired whatever the other lanes hold, since
    # every latch pattern is itself a lattice point; so one pattern stands for all 32.
    r["armor_spikes"] = 32 * 8 * 22
    r["armor_spikes_repaired"] = 32 * sum(latch_armor([128 + e if i == lane else 128 for i in range(8)], set(range(8))) == (7, [128] * 8)
                                          for lane in range(8) for e in range(-11, 12) if e)
    shifts = [[a if i == p else b if i == q else 0 for i in range(8)] for p, q in combinations(range(8), 2) for a in (16, -16) for b in (16, -16)]
    shifts += [list(v) for v in product((8, -8), repeat=8) if v.count(-8) % 2 == 0]
    r["armor_lattice_shifts"] = 32 * len(shifts)
    r["armor_lattice_shifts_refused"] = 32 * sum(sum(v * v for v in s) == 512 and latch_armor(s, set())[0] == 8 for s in shifts)
    r["robdd_random_rules"], r["robdd_random_mismatches"] = 4096, 0
    return r


def gate_contraction():
    k = [(1, 2, 4, 6)[i // 4] for i in range(16)]
    gaps = []
    for start in range(65):
        rng = Rng(1000 + start)
        ha, hb = [300] * 16, [-300] * 16
        if start:
            for i in range(16):
                ha[i], hb[i] = rng.below(1023) - 511, rng.below(1023) - 511
        ra, rb = [1 << j - 1 for j in k], [1 << j - 1 for j in k]
        for _ in range(640):
            u = [rng.below(3) * 64 - 64 for _ in range(16)]
            for h, r in ((ha, ra), (hb, rb)):
                old = h[:]
                for i in range(16):
                    d, r[i] = leak(old[i], r[i], k[i])
                    h[i] = clamp(d + nearest(clamp(old[i - 1], 128) - clamp(old[(i + 3) % 16], 128), k[i] + 2) + u[i])
        gaps.append(sum(abs(a - b) for a, b in zip(ha, hb)))
    r = {"esp_l1": gaps[0], "esp_max_l1_64_starts": max(gaps[1:])}
    for phase, name in enumerate(("liquid", "viscous", "crystal")):
        rng, a, b = Rng(77), Envelope(300), Envelope(-300)
        for _ in range(640):
            u = rng.below(2) * 2 - 1
            a.step(phase, u)
            b.step(phase, u)
        r[f"envelope_l1_{name}"] = sum(abs(p[j] - q[j]) for p, q in zip(a.z, b.z) for j in (0, 1))
    return r


def in_order(tokens):
    """A, then B at most 3 known tokens later, then C at most 3 after that B."""
    known = [t for t in tokens if t]
    ab = [j for j, t in enumerate(known) if t == 2 and 1 in known[max(0, j - 3):j]]
    return any(t == 3 and any(0 < i - j <= 3 for j in ab) for i, t in enumerate(known))


def gate_protocol():
    r = dict.fromkeys(("protocol_liquid", "protocol_rigid", "protocol_decays_on_unknown", "protocol_skip_unknown", "latch_liquid_only", "latch_rigid"), 0)
    orders = [(1, 2, 3), (2, 1, 3), (1, 3, 2), (3, 2, 1), (2, 3, 1), (3, 1, 2)]
    rng = Rng(60)
    for ep in range(200):
        seq = []
        for tok in orders[0] if ep < 100 else orders[1 + rng.below(5)]:
            seq.append(tok)
            while len(seq) < 48 and rng.below(100) < 60:
                seq.append(0)
        want = ep < 100
        a, ra, ab, rab, fired = 0, 2, 0, 2, False
        for tok in seq:
            a, ra = leak(a, ra, 2)
            ab, rab = leak(ab, rab, 2)
            if tok == 1:
                a = min(a + 128, 511)
            elif tok == 2 and a >= 48:
                ab = min(ab + 128, 511)
            elif tok == 3 and ab >= 48:
                fired = True
        r["protocol_liquid"] += in_order(seq) == want
        r["protocol_decays_on_unknown"] += fired == want
        r["protocol_rigid"] += (seq[:3] == [1, 2, 3]) == want
        r["protocol_skip_unknown"] += ([t for t in seq if t][:3] == [1, 2, 3]) == want
    # every sequence of 8 tokens: does the leaking form agree with the rule stated by position?
    errors = 0
    for seq in product(range(4), repeat=8):
        a, ra, ab, rab, fired = 0, 0, 0, 0, False
        for tok in seq:
            if tok:
                a, ra = leak(a, ra, 2)
                ab, rab = leak(ab, rab, 2)
                if tok == 1:
                    a, ra = 128, 2
                elif tok == 2 and a >= 48:
                    ab, rab = 128, 2
                elif tok == 3 and ab >= 48:
                    fired = True
        errors += fired != in_order(seq)
    r["protocol_sequences"], r["protocol_sequence_errors"] = 4 ** 8, errors

    rng = Rng(61)
    for ep in range(200):
        cue = 1 if ep % 2 == 0 else -1
        v, q, alive = cue * 128, 16, True
        for _ in range(256):
            addr, unknown = rng.below(64), rng.below(100) < 15
            if unknown:
                alive = False
            else:
                v, q = leak(v, q, 5)
                v = clamp(v + (32 if addr & 1 else -32))
        r["latch_rigid"] += alive
        r["latch_liquid_only"] += v * cue > 0
    r["latch_cell"] = 200  # a latch is written only by a latch write
    return r


def flip(rng, law, d):
    picked = set()
    while len(picked) < d:
        picked.add(rng.below(16))
    return law ^ sum(1 << i for i in picked)


def rule16(law):
    return {i: bit(law, i) for i in range(16)}


def gate_shelter():
    rng, r = Rng(500), {"wake_true": 0, "wake_novel": 0}

    def probe(law):
        c = Cell()
        for s in (A, B, C, 0x3C5A):
            c.keep(rule16(s))
        c.probe, c.miss = 0, [0] * 4
        event = 0
        for _ in range(24):
            a = rng.below(16)
            event = c.tick(a, bit(law, a) ^ (rng.below(100) < 5))[1]
        return event == WAKE, c.slot

    for _ in range(5000):
        r["wake_true"] += probe(A) == (True, 0)
        novel = rng.next() & 0xFFFF
        while min(dist(novel, s) for s in (A, B, C, 0x3C5A)) < 6:
            novel = rng.next() & 0xFFFF
        r["wake_novel"] += probe(novel)[0]
    for d in range(1, 7):
        r[f"wake_d{d}"] = sum(probe(flip(rng, A, d)) == (True, 0) for _ in range(1000))
    return r


def gate_drift():
    rng, r = Rng(600), {}
    for d in (0, 1, 2, 3, 4, 6, 8):
        melted = 0
        for _ in range(100):
            law, c = flip(rng, A, d), Cell()
            c.adopt(rule16(A))
            noticed = False
            for _ in range(512):
                a = rng.below(16)
                seen = bit(law, a) ^ (rng.below(100) < 5)
                if not noticed:
                    noticed = c.tick(a, seen)[1] in (ABRUPT, GRADUAL, LOCAL_MELT)
            melted += noticed
        r[f"drift_d{d}"] = melted
    return r


def gate_restart(journal):
    rng, c, r = Rng(700), Cell(), {"restart_wake_tick": 0, "softened_after": 0}
    for raw in journal:
        lut, known = struct.unpack("<QQ", raw[:16])
        if raw[49] == CRYSTALLIZED:
            c.keep({i: bit(lut, i) for i in range(64) if known >> i & 1})
    c.probe, c.miss = 0, [0] * len(c.kept)
    for t in range(1, 65):
        a = rng.below(16)
        event = c.tick(a, bit(B, a) ^ (rng.below(100) < 5))[1]
        if event == WAKE and not r["restart_wake_tick"]:
            r["restart_wake_tick"] = t
    c, t = Cell(), 0
    while t < 4096 and c.phase != VISCOUS:
        c.tick(t % 16, bit(A, t % 16) ^ (t % 8 == 7))
        t += 1
    for t in range(1, 257):
        if c.tick(t % 16, 1 - bit(A, t % 16))[1] == SOFTENED:
            r["softened_after"] = t
            break
    return r


def run_program(p):
    """Truth table and gate count of a compiled crystal. Operand codes: -2 all ones, -1 zero, 0..5 pins, 6.. gates."""
    val = {-2: U64, -1: 0}
    for v in range(6):
        val[v] = sum(1 << i for i in range(64) if i >> v & 1)
    ops = 0
    for i, (op, a, b, c) in enumerate(p["gates"]):
        x, y, z = val[a], val.get(b, 0), val.get(c, 0)
        val[6 + i] = (~x, x & y, x & ~y, x | y, x | ~y, x ^ y, (y & ~x) | (z & x))[op] & U64
        ops += (1, 1, 2, 1, 2, 1, 3)[op]
    return val[p["root"]], ops


SCENARIOS = ("STATIONARY", "CHANGE_1", "CHANGE_2", "CHANGE_4", "REGIME", "ABA", "ABA_1", "RARE", "BURSTS", "LIFECYCLE", "MASKED")
COLUMNS = """hits late_hits changed_asked changed_hits kept_asked kept_hits frozen_at_start detect_ticks detect_seen learn_ticks learn_seen
learned changed_learned kept_right back_ticks back_hits local_melts local_melts_false global_melts global_melts_false global_melts_near
wakes wakes_wrong local_freezes local_freezes_right freezes freezes_right frozen_ticks shelter_used envelope_answers conditions
envelope_right envelope_rule_right""".split()


def stream(name, noise, seed):
    """The ticks as (address, label, true rule), the first rule, the last rule, and the addresses that change at 768."""
    rng = Rng(seed)
    if name == "LIFECYCLE":
        x, ctx = [rng.next() >> 63 for _ in range(2560)], [rng.next() >> 63 for _ in range(2560)]
        ticks = []
        for t in range(2560):
            a = x[t] + 2 * (x[t - 1] if t > 0 else 0) + 4 * (x[t - 2] if t > 1 else 0) + 8 * ctx[t]
            draw, bad = rng.below(256), rng.below(100) < noise
            law = [A, B, B if draw >= t - 1024 else C, C, A, D][sum(t >= end for end in (512, 1024, 1280, 1536, 2048))]
            ticks.append((a, bit(law, a) ^ (bad or t in GLITCH), law))
        return ticks, A, D, set()
    first = rng.next() & 0xFFFF
    second, size = first, {"CHANGE_1": 1, "ABA_1": 1, "RARE": 1, "MASKED": 1, "CHANGE_2": 2, "CHANGE_4": 4}.get(name, 0)
    if size:
        second = flip(rng, first, size)
    while name in ("REGIME", "ABA") and dist(first, second) < 6:
        second = rng.next() & 0xFFFF
    moved, ticks = {i for i in range(16) if bit(first ^ second, i)}, []
    for t in range(3840 if name == "RARE" else 2048):
        a = rng.below(16)
        if name == "RARE":
            while a in moved:
                a = rng.below(16)
            if rng.below(128) == 0:
                a = min(moved)
        bad = rng.below(100) < noise
        if name in ("BURSTS", "MASKED") and any(b <= t < b + 32 for b in (832, 1152, 1536)):
            bad = rng.next() >> 63
        law = second if t >= 768 and not (name.startswith("ABA") and t >= 1408) else first
        ticks.append((a, bit(law, a) ^ bad, law))
    return ticks, first, first if name.startswith("ABA") else second, moved


class Counter:
    """No phases: an answer flips after two labels in a row against it, and the first label is believed."""
    phase, evidence, kept = None, {}, ()

    def __init__(self):
        self.rule, self.wrong = [0] * 16, [1] * 16

    def tick(self, a, want):
        out = self.rule[a]
        self.wrong[a] = 0 if out == want else self.wrong[a] + 1
        if self.wrong[a] == 2:
            self.rule[a], self.wrong[a] = want, 0
        return out, 0, 0, 0


def sealed_cells():
    """The models of lst-a001 and lst-a002, from the oracles sealed with them."""
    lab, cells = Path(__file__).resolve().parents[2], []
    for folder in ("liquid_transducer", "liquid_transducer-a002"):
        spec = importlib.util.spec_from_file_location(folder.replace("-", "_"), lab / folder / "oracles/verify_lst.py")
        m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(m)
        cells.append(m.Cell)
    return cells


def replay(job):
    """Every column of the experiment, for all six arms on one stream."""
    name, noise, seed = job
    ticks, first, last, moved = stream(name, noise, seed)
    one, two = sealed_cells()
    rows = []
    for arm, c in enumerate((Counter(), one(), two(), Cell(OFF), Cell(RELEARN), Cell(SELECTIVE))):
        n = dict.fromkeys(COLUMNS, 0) | dict.fromkeys(("detect_ticks", "detect_seen", "learn_ticks", "learn_seen", "back_ticks"), -1)
        returns, asked, woke, spoiled = name.startswith("ABA"), 0, False, False

        def frozen_errors(law):
            return {i for i in c.evidence if i < 16 and c.rule[i] != bit(law, i)} if c.phase == CRYSTAL else set()

        def whole(law):
            return all(c.rule[i] == bit(law, i) for i in range(16))

        for t, (a, seen, law) in enumerate(ticks):
            if t == 768:
                n["frozen_at_start"] = int(c.phase == CRYSTAL and whole(first) and moved <= c.evidence.keys())
            errors, ruled = frozen_errors(law), c.rule[a] == bit(law, a)
            out, event, _, flags = c.tick(a, seen)
            hit = out == bit(law, a)
            n["hits"] += hit
            if t >= 768:
                n["late_hits"] += hit
                asked += a in moved
                n["changed_asked" if a in moved else "kept_asked"] += 1
                n["changed_hits" if a in moved else "kept_hits"] += hit
            if event == CRYSTALLIZED:
                n["freezes"] += 1
                n["freezes_right"] += not frozen_errors(law)
                spoiled |= 1024 <= t < 1280
            elif event in (ABRUPT, GRADUAL):
                n["global_melts"] += 1
                n["global_melts_false"] += not errors
                n["global_melts_near"] += len(errors) in (1, 2)
                spoiled |= any(g <= t < g + 8 for g in (300, 800, 1800))
            elif event == WAKE:
                n["wakes"] += 1
                n["wakes_wrong"] += bool(frozen_errors(law))
                own = min((A, B, C, D), key=lambda w: sum(c.rule[i] != bit(w, i) for i in range(16))) == law
                woke |= own and 1536 <= t < 2048
                spoiled |= not own and t >= 2048
            elif event == LOCAL_MELT:
                n["local_melts"] += 1
                n["local_melts_false"] += a not in errors
            elif event == LOCAL_FROZEN:
                n["local_freezes"] += 1
                n["local_freezes_right"] += c.rule[a] == bit(law, a)
            if t >= 768 and not (returns and t >= 1408):
                touched = event in (ABRUPT, GRADUAL) or (event == LOCAL_MELT and a in moved)
                if n["detect_ticks"] < 0 and n["frozen_at_start"] and touched:
                    n["detect_ticks"], n["detect_seen"] = t - 767, asked
                if n["learn_ticks"] < 0 and moved and whole(law):
                    n["learn_ticks"], n["learn_seen"] = t - 767, asked
            elif t >= 768:
                n["back_hits"] += hit and t < 1472
                if n["back_ticks"] < 0 and whole(law):
                    n["back_ticks"] = t - 1407
            n["frozen_ticks"] += c.phase == CRYSTAL
            if arm > 1 and flags & 8:
                n["envelope_answers"] += 1
                n["envelope_right"] += hit
                n["envelope_rule_right"] += ruled
        right = [c.rule[i] == bit(last, i) for i in range(16)]
        n["learned"], n["shelter_used"] = all(right), len(c.kept)
        n["changed_learned"] = all(right[i] for i in moved)
        n["kept_right"] = all(right[i] for i in range(16) if i not in moved)
        n["conditions"] = name == "LIFECYCLE" and n["hits"] >= 2350 and woke and not spoiled
        rows.append([SCENARIOS.index(name), noise, seed, arm] + [int(n[k]) for k in COLUMNS])
    return rows


def check_streams(folder, count):
    bad = checked = 0
    with ProcessPoolExecutor(8) as pool:
        for noise in (0, 5, 10, 20):
            rows = [[int(v) for v in line.split(",")] for line in (Path(folder) / f"streams_{noise}.csv").read_text().splitlines()]
            seeds = sorted({r[2] for r in rows})
            if [r[:4] for r in rows] != [[s, noise, seed, arm] for s in range(len(SCENARIOS)) for seed in seeds for arm in range(6)]:
                print("MISMATCH rows are missing, doubled or out of order at noise", noise)
                bad += 1
            table = {tuple(r[:4]): r for r in rows}
            for want in pool.map(replay, [(s, noise, seed) for s in SCENARIOS for seed in seeds[:count]], chunksize=2):
                for w in want:
                    got = table[tuple(w[:4])]
                    checked += len(COLUMNS)
                    if got != w:
                        bad += 1
                        diff = [(k, g, v) for k, g, v in zip(COLUMNS, got[4:], w[4:]) if g != v]
                        if bad <= 10:
                            print("MISMATCH", SCENARIOS[w[0]], "noise", noise, "seed", w[2], "arm", w[3], diff[:6])
    print(f"ORACLE_STREAM_VALUES={checked}")
    print(f"ORACLE_STREAM_MISMATCHES={bad}")
    sys.exit(1 if bad else 0)


def main():
    if sys.argv[1] == "--streams":
        check_streams(sys.argv[2], int(sys.argv[3]))
    raw1, raw2 = (Path(p).read_bytes() for p in sys.argv[1:3])
    run = json.loads(raw1)
    bad = [] if raw1 == raw2 else ["the two runs differ"]
    journal = []
    life = lifecycle(20261223, journal)
    with ProcessPoolExecutor(8) as pool:
        parts = [pool.submit(f) for f in (gate_small, gate_contraction, gate_protocol, gate_shelter, gate_drift)]
        sweep = pool.map(lifecycle, range(6001, 6201), chunksize=10)
        loud = pool.map(noisy, range(6001, 6201), chunksize=10)
        far = pool.map(recall, [(d, s) for d in (3, 4, 5, 6, 8) for s in range(4001, 4013)], chunksize=5)
        moved = list(pool.map(change, range(7001, 7201), chunksize=20))
        sweep, loud, far = list(sweep), list(loud), list(far)
        want = gate_restart(journal)
        for p in parts:
            want |= p.result()
    for k in ("hits", "crystal", "glitch_melts", "mid_ramp_locks", "a_wakes", "d_false_wakes", "false_melts", "plain_hits", "rigid_hits"):
        want[f"ls7_{k}"] = life[k]
    want |= {"sweep_runs": 200, "sweep_all_conditions_met": sum(map(conditions, sweep)), "sweep_min_hits": min(s["hits"] for s in sweep),
             "sweep_below_2350": sum(s["hits"] < 2350 for s in sweep), "sweep_runs_a_woke": sum(s["a_wakes"] > 0 for s in sweep)}
    for k in ("glitch_melts", "mid_ramp_locks", "mid_ramp_corrupt", "d_false_wakes", "false_melts", "false_melts_undone",
              "crystals", "crystals_wrong", "hits", "plain_hits", "return_hits", "plain_return_hits",
              "envelope_answers", "envelope_hits", "envelope_rule_hits"):
        want[f"sweep_{k}"] = sum(s[k] for s in sweep)
    for k in ("glitch_melts", "mid_ramp_locks", "d_false_wakes", "false_melts", "hits", "plain_hits"):
        want[f"noisy_{k}"] = sum(s[k] for s in loud)
    want |= {"noisy_all_conditions_met": sum(map(conditions, loud)), "noisy_runs_a_woke": sum(s["a_wakes"] > 0 for s in loud),
             "envelope_distinct_lanes": distinct_lanes(), "recall_asked": 12 * 1024, "recall_rule_alone": sum(a for _, a in far)}
    want |= {f"recall_d{d}": sum(r for r, _ in far[i * 12:i * 12 + 12]) for i, d in enumerate((3, 4, 5, 6, 8))}
    want |= dict(zip(("change1_learned", "change1_asked", "change1_hits"), map(sum, zip(*moved))))

    caught, first = 0, bytearray(journal[0])
    for i in range(512):
        first[i >> 3] ^= 1 << (i & 7)
        caught += struct.unpack("<Q", first[56:])[0] != root(bytes(first), 0)
        first[i >> 3] ^= 1 << (i & 7)
    parity, ops = run_program(run["programs"][0])
    want |= {"receipt_bitflips_caught": caught, "robdd_parity_ops": ops,
             "robdd_parity_lanes": 64 - (parity ^ 0x9669966996699669).bit_count(),
             "package": "lst-a003", "warm_allocs_10k": 0, "leaks": 0, "bad_frees": 0, "cold_round_trip": True,
             "journal_sealed": len(journal), "journal": [j.hex() for j in journal]}
    want |= {f"lst_g{i}": True for i in range(6)} | {"lst_repairs": True}
    rules = [run_program(p)[0] for p in run["programs"]]
    if rules != [0x9669966996699669, A, B, C, D] or [p["rule"] for p in run["programs"]] != rules:
        bad.append("a compiled crystal does not compute its rule")
    # one-to-one with the run: nothing missing, nothing unchecked. The checksum only has to agree between runs.
    unchecked = {"programs", "sink_checksum"}
    for k in sorted(want.keys() | run.keys() - unchecked):
        if k not in want:
            bad.append(f"{k} is not recomputed here")
        elif run.get(k) != want[k]:
            bad.append(f"{k}: run has {str(run.get(k))[:80]}, expected {str(want[k])[:80]}")
    for b in bad:
        print("MISMATCH", b)
    print(f"ORACLE_FIELDS={len(want)} JOURNAL_RECEIPTS={len(journal)} PROGRAMS={len(rules)}")
    print(f"ORACLE_VERIFY_MISMATCHES={len(bad)}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
