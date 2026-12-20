"""Separately written reference for the Rust results (same author: a consistency check, not independent review).

usage: python -I -B ref_independent.py <data-dir> <out.json>
"""
import heapq
import json
import math
import random
import sys
from fractions import Fraction

import mpmath as mp

mp.mp.dps = 80


def log_sinh(x):
    return mp.log(mp.sinh(x))


def numeric(cases):
    worst = {"transport_rel": 0.0, "cosh_abs": 0.0, "angle_rel": 0.0}
    word_fail, words = 0, 0
    for c in cases:
        if c["kind"] == "transport":
            truth = 2 * log_sinh(mp.mpf(c["a"]) * mp.mpf(c["d"]) / 2)
            worst["transport_rel"] = max(worst["transport_rel"], float(abs(c["value"] - truth) / max(1, abs(truth))))
        elif c["kind"] == "cosh":
            db = mp.mpf(0) if c["ln_db"] is None else mp.exp(c["ln_db"])
            th = mp.mpf(0) if c["ln_theta"] is None else mp.exp(c["ln_theta"])
            h = mp.mpf(c["h"])
            s = mp.sinh(db / 2) ** 2 + mp.cosh(h) ** 2 * mp.sinh(th / 2) ** 2
            d = 2 * mp.asinh(mp.sqrt(s))
            worst["cosh_abs"] = max(worst["cosh_abs"], float(abs(mp.log(d) - c["ln_D"])))
        elif c["kind"] == "angle":
            e = mp.mpf(c["eps"])
            truth = 2 * mp.atan2(mp.sqrt((1 - mp.sqrt(1 - e * e)) ** 2 + e * e), mp.sqrt((1 + mp.sqrt(1 - e * e)) ** 2 + e * e)) \
                if e > mp.mpf("1e-30") else e
            worst["angle_rel"] = max(worst["angle_rel"], float(abs(c["value"] - truth) / truth))
        elif c["kind"] == "word":
            words += 1
            d = word_distance(c["m"], c["word1"], c["word2"])
            if not (mp.mpf(c["lo"]) <= d <= mp.mpf(c["hi"])):
                word_fail += 1
    return {"worst_errors": worst, "certified_word_intervals_checked": words, "outside_interval": word_fail}


def gen_matrix(m, g):
    n = m + 1
    out = [[Fraction(int(i == j)) for j in range(n)] for i in range(n)]
    if "boost" in g:
        p = [Fraction(x, g["den"]) for x in g["boost"]]
        s2 = sum(x * x for x in p)
        out[0][0] = (1 + s2) / (1 - s2)
        for i in range(m):
            out[0][i + 1] = out[i + 1][0] = 2 * p[i] / (1 - s2)
            for j in range(m):
                out[i + 1][j + 1] = int(i == j) + 2 * p[i] * p[j] / (1 - s2)
    else:
        i, j, a, b = g["rot"]
        h = a * a + b * b
        c, s = Fraction(a * a - b * b, h), Fraction(2 * a * b, h)
        out[i + 1][i + 1] = out[j + 1][j + 1] = c
        out[i + 1][j + 1], out[j + 1][i + 1] = -s, s
    return out


def inverse(g):
    if "boost" in g:
        return {"boost": [-x for x in g["boost"]], "den": g["den"]}
    i, j, a, b = g["rot"]
    return {"rot": [i, j, a, -b]}


def word_distance(m, w1, w2):
    """Exact rational composition of W1^-1 W2 applied to the origin, then asinh at 80 digits (no cancellation
    of the shared prefix is performed here)."""
    w = [inverse(g) for g in reversed(w1)] + list(w2)
    v = [Fraction(1)] + [Fraction(0)] * m
    for g in reversed(w):
        mat = gen_matrix(m, g)
        v = [sum(mat[i][j] * v[j] for j in range(m + 1) if mat[i][j]) for i in range(m + 1)]
    s = sum(x * x for x in v[1:])
    return mp.asinh(mp.sqrt(mp.mpf(s.numerator) / mp.mpf(s.denominator)))


class Forest:
    def __init__(self, parent, length, w, wells):
        self.n = len(parent)
        self.adj = [[] for _ in range(self.n)]
        self.W = w
        self.well = dict(wells)
        for v, p in enumerate(parent):
            if p != 4294967295:
                self.adj[v].append((p, length[v]))
                self.adj[p].append((v, length[v]))
        self.cache = {}

    def dists(self, s):
        if s not in self.cache:
            d = [None] * self.n
            d[s] = 0.0
            stack = [s]
            while stack:
                v = stack.pop()
                for u, l in self.adj[v]:
                    if d[u] is None:
                        d[u] = d[v] + l
                        stack.append(u)
            self.cache[s] = d
        return self.cache[s]

    def cost(self, l, m, th):
        wt = self.W * th
        h = math.hypot(l, wt)
        if self.W * wt <= m * h:
            return h
        r = m / self.W
        return m * th + l * math.sqrt((1 - r) * (1 + r))

    def distance(self, p, q, th):
        dp, dq = self.dists(p), self.dists(q)
        best = math.hypot(dp[q], self.W * th)
        for z, m in self.well.items():
            best = min(best, self.cost(dp[z] + dq[z], m, th))
        return best

    def layered_dijkstra(self, p, q, th, levels):
        """Shortest path on vertex x fiber-level. Every such path is a genuine path, so this is an upper bound;
        it knows nothing about excursions, wells on the way, or dual multipliers."""
        step = th / levels
        best = {(p, 0): 0.0}
        heap = [(0.0, p, 0)]
        while heap:
            d, v, k = heapq.heappop(heap)
            if d > best[(v, k)]:
                continue
            if v == q and k == levels:
                return d
            moves = []
            if k < levels:
                moves.append((v, k + 1, self.well.get(v, self.W) * step))
            for u, l in self.adj[v]:
                for k2 in range(k, levels + 1):
                    moves.append((u, k2, math.hypot(l, self.W * (k2 - k) * step)))
            for u, k2, c in moves:
                nd = d + c
                if nd < best.get((u, k2), math.inf):
                    best[(u, k2)] = nd
                    heapq.heappush(heap, (nd, u, k2))
        return math.inf


def forest(cases):
    rows, max_rel = 0, 0.0
    gaps = {24: [], 96: []}
    below = 0
    rng = random.Random(3)
    for c in cases:
        f = Forest(c["parent"], c["len"], c["W"], c["wells"])
        for (q, th), value in zip(c["cands"], c["values"]):
            rows += 1
            max_rel = max(max_rel, abs(f.distance(c["p"], q, th) - value) / value)
        for q, th in rng.sample([tuple(x) for x in c["cands"]], 6):
            truth = f.distance(c["p"], q, th)
            for levels in gaps:
                d = f.layered_dijkstra(c["p"], q, th, levels)
                below += d < truth - 1e-9
                gaps[levels].append((d - truth) / truth)
    return {"values_checked": rows, "max_relative_difference": max_rel, "discretised_paths_below_formula": below,
            "dijkstra_mean_relative_gap": {str(k): sum(v) / len(v) for k, v in gaps.items() if v},
            "dijkstra_max_relative_gap": {str(k): max(v) for k, v in gaps.items() if v}}


def validity(traces):
    checked, differing = 0, 0
    for tr in traces:
        f = Forest(tr["parent"], tr["len"], tr["W"], tr["wells"])
        for e in tr["edits"]:
            if e["m"] is None:
                f.well.pop(e["z"], None)
            else:
                f.well[e["z"]] = e["m"]
            for q, got in zip(tr["queries"], e["rank"]):
                vals = sorted((f.distance(q["p"], v, th), i) for i, (v, th) in enumerate(q["cands"]))
                checked += 1
                want = vals[: q["k"]]
                d = dict((i, x) for x, i in vals)
                # same order up to floating-point ties
                if any(i != j and abs(x - d[j]) > 1e-12 * x for (x, i), j in zip(want, got)):
                    differing += 1
    return {"rankings_checked": checked, "differing": differing}


def main():
    data, out = sys.argv[1], sys.argv[2]
    load = lambda n: json.load(open(f"{data}/{n}", encoding="utf-8"))
    res = {"numeric": numeric(load("ref-numeric.json")), "forest": forest(load("ref-forest.json")),
           "validity": validity(load("ref-validity.json"))}
    json.dump(res, open(out, "w", encoding="utf-8"), indent=1)
    print(json.dumps(res, indent=1))


main()
