"""Independent mathematical reference for the planar parent-slot construction: Mobius addition in the
unit disk at 80 digits (no hyperboloid frames, no Rust). Compares with results/sweep.jsonl.

usage: python -I -B r01_math_reference.py <sweep.jsonl> <out.json>
"""
import json
import sys

from mpmath import mp, mpf, mpc, tanh, atanh, arg, expj, pi, conj

mp.dps = 80


def place(tau, branching=3, depth=4):
    step = tanh(mpf(tau) / 2)
    pos, parent, level = [mpc(0)], [None], [0]
    i = 0
    while i < len(pos):
        if level[i] < depth:
            m = branching
            if parent[i] is None:
                angles = [2 * pi * j / m for j in range(m)]
            else:
                p, g = pos[i], pos[parent[i]]
                incoming = arg((g - p) / (1 - conj(p) * g))
                angles = [incoming + 2 * pi * (j + 1) / (m + 1) for j in range(m)]
            for a in angles:
                y = step * expj(a)
                pos.append((pos[i] + y) / (1 + conj(pos[i]) * y))
                parent.append(i)
                level.append(level[i] + 1)
        i += 1
    return pos, parent


def tree_distance(parent, a, b):
    seen, x, k = {}, a, 0
    while x is not None:
        seen[x] = k
        x, k = parent[x], k + 1
    x, k = b, 0
    while x not in seen:
        x, k = parent[x], k + 1
    return seen[x] + k


def main():
    rust = {}
    for line in open(sys.argv[1]):
        r = json.loads(line)
        if r["stage"] == "reference":
            rust[r["tau"]] = r["diag"]
    out = []
    for tau in (0.5, 1.0, 2.0, 3.0, 4.0):
        pos, parent = place(tau)
        lo, hi = mpf("inf"), mpf(0)
        for i in range(len(pos)):
            for j in range(i + 1, len(pos)):
                d = 2 * atanh(abs((pos[j] - pos[i]) / (1 - conj(pos[i]) * pos[j])))
                rho = d / (mpf(tau) * tree_distance(parent, i, j))
                lo, hi = min(lo, rho), max(hi, rho)
        row = {"tau": tau, "nodes": len(pos), "rho_min": float(lo), "distortion": float(hi / lo),
               "rust_rho_min": rust[tau]["rho_min"], "rust_distortion": rust[tau]["distortion"]}
        row["relative_difference_rho_min"] = abs(row["rho_min"] - row["rust_rho_min"]) / row["rho_min"]
        out.append(row)
        print(row, flush=True)
    json.dump(out, open(sys.argv[2], "w"), indent=1)


if __name__ == "__main__":
    main()
