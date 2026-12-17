"""High-precision reference for the distance-first (P2) arm in dimensions 2 and 8.

FP64 cannot observe cones on deep distance-first coordinates, so the same construction (GF02 edge = boost of
rapidity tau along dir, composed with the Householder block taking e1 to dir) is rebuilt here from the exported
f64 directions at 400 digits, and the three-score predicate is evaluated on it. Directions are renormalised at
high precision. Root apexes are excluded (root policy).
usage: python -I -B ref_distance_first.py <edges.json> <out.json> [digits, default 400]
A record with `pairs` is evaluated on those pairs only and compared with the recorded FP64 verdicts.
"""
import json
import sys

import mpmath as mp

mp.mp.dps = 400


def edge(d, tau):
    m = len(d)
    u = [mp.mpf(v) for v in d]
    n = mp.sqrt(mp.fsum(v * v for v in u))
    u = [v / n for v in u]
    ch, sh = mp.cosh(tau), mp.sinh(tau)
    boost = mp.eye(m + 1)
    boost[0, 0] = ch
    for i in range(m):
        boost[0, i + 1] = boost[i + 1, 0] = sh * u[i]
        for j in range(m):
            boost[i + 1, j + 1] += (ch - 1) * u[i] * u[j]
    w = [(1 - u[0]) if i == 0 else -u[i] for i in range(m)]
    ww = mp.fsum(v * v for v in w)
    h = mp.eye(m + 1)
    if ww > mp.mpf("1e-30"):
        for i in range(m):
            for j in range(m):
                h[i + 1, j + 1] -= 2 * w[i] * w[j] / ww
    return boost * h


def run(rec):
    parent, dirs, tau, k = rec["parent"], rec["dir"], mp.mpf(rec["tau"]), rec["k"]
    n = len(parent)
    kids = [[] for _ in range(n)]
    root = parent.index(-1)
    for i, p in enumerate(parent):
        if p >= 0:
            kids[p].append(i)
    size = len(dirs[0]) + 1
    world, order = {root: mp.eye(size)}, [root]
    for v in order:
        for c in kids[v]:
            world[c] = world[v] * edge(dirs[c], tau)
            order.append(c)
    pos = [tuple(world[i][r, 0] for r in range(size)) for i in range(n)]
    anc = [set() for _ in range(n)]
    for v in order[1:]:
        anc[v] = anc[parent[v]] | {parent[v]}
    four_k2 = 4 * (mp.mpf(k[0]) / k[1]) ** 2
    # A boundary tolerance far below any geometric margin here and far above the working round-off.
    tol = mp.mpf(10) ** (-(mp.mp.dps // 2))

    def inside(x, y):
        xs, ys = pos[x], pos[y]
        a, c = xs[0], ys[0]
        a2 = a * a - 1
        b = xs[0] * ys[0] - mp.fsum(p * q for p, q in zip(xs[1:], ys[1:]))
        if a2 < four_k2 or c * c - 1 < four_k2 or b <= 1 + tol:
            return False
        m = c - a * b
        if m < 0:
            return False
        return m * m - (a2 - four_k2) * (b * b - 1) >= -tol * m * m

    if "pairs" in rec:
        pos_pairs = pos_hit = neg = neg_hit = disagree = 0
        for (x, y), fp64 in zip(rec["pairs"], rec["fp64"]):
            truth, got = x in anc[y], inside(x, y)
            disagree += got != bool(fp64)
            if truth:
                pos_pairs += 1
                pos_hit += got
            else:
                neg += 1
                neg_hit += got
        return {"nodes": n, "sampled_pairs": len(rec["pairs"]), "true_pairs": pos_pairs, "tp": pos_hit,
                "non_ancestor_pairs": neg, "fp": neg_hit, "fp64_verdict_disagreements": disagree}

    tp = fp = true = 0
    for x in range(n):
        if x == root:
            continue
        for y in range(n):
            if x != y:
                truth, got = x in anc[y], inside(x, y)
                true += truth
                tp += truth and got
                fp += got and not truth
    return {"nodes": n, "true_nonroot_ancestor_pairs": true, "tp": tp, "fp": fp,
            "recall_nonroot": (tp / true) if true else None}


def main(src, dst, dps=0):
    data = json.load(open(src, encoding="utf-8"))
    if dps:
        mp.mp.dps = dps
    out = {"precision_digits": mp.mp.dps, "populations": {}}
    for name, rec in data.items():
        out["populations"][name] = run(rec)
        print(name, out["populations"][name], flush=True)
    json.dump(out, open(dst, "w", encoding="utf-8"), indent=1)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 0)
