"""R02-C fixtures with a 200-digit mpmath reference.

Families (reconstructed by us; the scientist's exact fixtures were not recovered):
  SP  shared prefix: W1 = P·A, W2 = P·B, depth |P| in {0,4,8,16,32,64,128}; P is a product of small boosts.
  CL  collinear cancellation: W1 = B(q e1)^n, W2 = W1 · B(2^-20 e1); exact distance 2·atanh(2^-20).
  TC  transverse conjugation: C = B(q e1)·R(θ) with θ not a multiple of π; W1 = C^n, W2 = W1 · B(ε e2).
Truth: d(W1·o, W2·o) = acosh( [W1⁻¹ W2]_00 ), computed in mpmath at dps=200.
Output: results/fixtures.json (f64 inputs, truth as a 40-digit string).
Usage: python -I -B make_fixtures.py <out.json>
"""
import json
import random
import sys

import mpmath as mp

mp.mp.dps = 200
SEED = 20261213


def boost_gen(p):
    return {"k": "b", "p": list(p)}


def rot_gen(m, r):
    return {"k": "r", "m": m, "r": list(r)}


def mat_boost(p):
    m = len(p)
    n2 = sum(mp.mpf(x) ** 2 for x in p)
    G = mp.matrix(m + 1, m + 1)
    G[0, 0] = (1 + n2) / (1 - n2)
    for i in range(m):
        G[0, i + 1] = G[i + 1, 0] = 2 * mp.mpf(p[i]) / (1 - n2)
        for j in range(m):
            G[i + 1, j + 1] = (1 if i == j else 0) + 2 * mp.mpf(p[i]) * mp.mpf(p[j]) / (1 - n2)
    return G


def mat_rot(m, r):
    G = mp.matrix(m + 1, m + 1)
    G[0, 0] = 1
    for i in range(m):
        for j in range(m):
            G[i + 1, j + 1] = mp.mpf(r[i * m + j])
    return G


def mat_gen(g):
    if g["k"] == "b":
        return mat_boost(g["p"])
    return mat_rot(g["m"], g["r"])


def mat_word(word, m):
    M = mp.eye(m + 1)
    for g in word:
        M = M * mat_gen(g)
    return M


def lorentz_inverse(M, m):
    J = mp.diag([-1] + [1] * m)
    return J * M.T * J


def truth(w1, w2, m):
    M = lorentz_inverse(mat_word(w1, m), m) * mat_word(w2, m)
    return mp.acosh(M[0, 0])


def rand_small(rng, m, scale):
    v = [rng.uniform(-1, 1) for _ in range(m)]
    n = sum(x * x for x in v) ** 0.5
    return [x * scale / n * rng.uniform(0.5, 1.0) for x in v]


def rand_orth(rng, m):
    """Exactly orthogonal in binary64: a random signed permutation matrix (no rounding in the entries)."""
    perm = list(range(m))
    rng.shuffle(perm)
    R = [0.0] * (m * m)
    for i in range(m):
        R[i * m + perm[i]] = rng.choice([-1.0, 1.0])
    return R


def main(out_path):
    rng = random.Random(SEED)
    fixtures = []
    m = 2
    # SP
    for depth in [0, 4, 8, 16, 32, 64, 128]:
        for rep in range(3):
            P = [boost_gen(rand_small(rng, m, 0.05)) for _ in range(depth)]
            A = [boost_gen(rand_small(rng, m, 0.05)), rot_gen(m, rand_orth(rng, m)), boost_gen(rand_small(rng, m, 0.05))]
            B = [boost_gen(rand_small(rng, m, 0.05)), boost_gen(rand_small(rng, m, 0.05))]
            w1, w2 = P + A, P + B
            fixtures.append({"family": "SP", "param": depth, "rep": rep, "m": m, "w1": w1, "w2": w2})
    # CL: collinear cancellation at large displacement
    for n in [8, 16, 32, 40, 64]:
        q = 0.5
        base = [boost_gen([q, 0.0]) for _ in range(n)]
        w1 = base
        w2 = base + [boost_gen([2.0 ** -20, 0.0])]
        fixtures.append({"family": "CL", "param": n, "rep": 0, "m": m, "w1": w1, "w2": w2})
    # TC: transverse conjugation
    # 90-degree turn: exactly orthogonal in binary64 (entries 0, ±1). A generic angle would be rounded and not orthogonal.
    R = [0.0, -1.0, 1.0, 0.0]
    C = [boost_gen([0.2, 0.0]), rot_gen(m, R)]
    for n in [8, 32, 128]:
        w1 = C * n
        w2 = w1 + [boost_gen([0.0, 2.0 ** -20])]
        fixtures.append({"family": "TC", "param": n, "rep": 0, "m": m, "w1": w1, "w2": w2})
    # Reference truth
    for f in fixtures:
        t = truth(f["w1"], f["w2"], f["m"])
        f["truth"] = mp.nstr(t, 40)
        f["truth_f64"] = float(t)
    doc = {
        "seed": SEED,
        "reference": "mpmath dps=200, d = acosh([W1^-1 W2]_00)",
        "reconstruction_note": "Families SP/CL/TC are our reconstructions; the scientist's exact fixtures were not recovered.",
        "fixtures": fixtures,
    }
    with open(out_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(doc, fh, indent=1)
    print(f"wrote {len(fixtures)} fixtures to {out_path}")


if __name__ == "__main__":
    main(sys.argv[1])
