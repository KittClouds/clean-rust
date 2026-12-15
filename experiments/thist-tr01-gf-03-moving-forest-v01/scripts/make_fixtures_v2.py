"""R02-C v2 fixtures with exact rational references.

Input contract (declared before the run): every generator parameter is an IEEE binary64 value. The exact
reference uses the exact binary value of each parameter (a dyadic rational), so the reference is exact for
the stated inputs, not for the decimal numbers a human would write. Rotations are signed permutations (exact).

For a pair (W1, W2) the observable is d = acosh(Z), Z = [W1⁻¹W2]_00 (cosh of the distance from the origin).
The exact rational Z is computed with Python Fractions, and d is recovered as 2·asinh(sqrt((Z−1)/2)) in mpmath
at 300 digits from the exact (Z−1)/2. This form avoids the cancellation of acosh near 1.

Cross-check: the 200-digit acosh truth from results/fixtures.json (v1) is compared with the exact reference
where both exist; the disagreement is reported.

Families:
  SP  shared prefix (taken from v1, identical generators)
  TC  transverse conjugation (taken from v1 generators, n in {8,32,128})
  CL  collinear cancellation: W1 = B^n, W2 = B^n·B(2^-20). q=0.5, n in {8,16,32,40,64,128,256,512}; q=0.9, n in {8,32,128,256}
  NC  non-cancelling collinear: W1 empty, W2 = B^n. Rapidities add, so the total can cross the frame overflow
      boundary (cosh tau is not finite near tau ~ 710); the rapidity observer must refuse there.

Usage: python -I -B make_fixtures_v2.py <v1.json> <out.json>
"""
import json
import sys
from fractions import Fraction as F

import mpmath as mp

sys.set_int_max_str_digits(0)

mp.mp.dps = 300


def boost_exact(p):
    m = len(p)
    P = [F(x) for x in p]
    n2 = sum(x * x for x in P)
    den = 1 - n2
    G = [[F(0)] * (m + 1) for _ in range(m + 1)]
    G[0][0] = (1 + n2) / den
    for i in range(m):
        G[0][i + 1] = 2 * P[i] / den
        G[i + 1][0] = 2 * P[i] / den
        for j in range(m):
            G[i + 1][j + 1] = (F(1) if i == j else F(0)) + 2 * P[i] * P[j] / den
    return G


def rot_exact(m, r):
    G = [[F(0)] * (m + 1) for _ in range(m + 1)]
    G[0][0] = F(1)
    for i in range(m):
        for j in range(m):
            G[i + 1][j + 1] = F(r[i * m + j])
    return G


def gen_exact(g):
    if g["k"] == "b":
        return boost_exact(g["p"])
    return rot_exact(g["m"], g["r"])


def mat_mul(A, B):
    n = len(A)
    return [[sum((A[i][k] * B[k][j] for k in range(n)), F(0)) for j in range(n)] for i in range(n)]


def word_exact(word, m):
    M = [[F(1) if i == j else F(0) for j in range(m + 1)] for i in range(m + 1)]
    for g in word:
        M = mat_mul(M, gen_exact(g))
    return M


def invert_word_json(word):
    out = []
    for g in reversed(word):
        if g["k"] == "b":
            out.append({"k": "b", "p": [-x for x in g["p"]]})
        else:
            m = g["m"]
            r = g["r"]
            out.append({"k": "r", "m": m, "r": [r[(k % m) * m + k // m] for k in range(m * m)]})
    return out


def exact_Z(w1, w2, m):
    rel = invert_word_json(w1) + list(w2)
    return word_exact(rel, m)[0][0]


def distance_from_Z(Z):
    x = (mp.mpf(Z.numerator) / mp.mpf(Z.denominator) - 1) / 2
    return 2 * mp.asinh(mp.sqrt(x))


def boost_gen(p):
    return {"k": "b", "p": list(p)}


def main(v1_path, out_path):
    v1 = json.load(open(v1_path, encoding="utf-8"))
    fixtures = []
    for f in v1["fixtures"]:
        if f["family"] in ("SP", "TC"):
            fixtures.append({"family": f["family"], "param": f["param"], "rep": f["rep"], "m": f["m"],
                             "w1": f["w1"], "w2": f["w2"], "truth_v1": f["truth"]})
    m = 2
    for n in [8, 16, 32, 40, 64, 128, 256, 512]:
        base = [boost_gen([0.5, 0.0]) for _ in range(n)]
        fixtures.append({"family": "CL", "param": f"q0.5-n{n}", "rep": 0, "m": m, "w1": base,
                         "w2": base + [boost_gen([2.0 ** -20, 0.0])], "truth_v1": None})
    for n in [8, 32, 128, 256]:
        base = [boost_gen([0.9, 0.0]) for _ in range(n)]
        fixtures.append({"family": "CL", "param": f"q0.9-n{n}", "rep": 0, "m": m, "w1": base,
                         "w2": base + [boost_gen([2.0 ** -20, 0.0])], "truth_v1": None})
    for q, ns in [(0.9, [64, 128, 240, 256, 300]), (0.5, [1000])]:
        for n in ns:
            fixtures.append({"family": "NC", "param": f"q{q}-n{n}", "rep": 0, "m": m, "w1": [],
                             "w2": [boost_gen([q, 0.0]) for _ in range(n)], "truth_v1": None})
    for f in fixtures:
        Z = exact_Z(f["w1"], f["w2"], f["m"])
        d = distance_from_Z(Z)
        f["exact_distance"] = mp.nstr(d, 40)
        f["exact_Z_num"] = str(Z.numerator)
        f["exact_Z_den"] = str(Z.denominator)
        f["exact_Z_decimal"] = mp.nstr(mp.mpf(Z.numerator) / Z.denominator, 60)
        f["exact_distance_f64"] = float(d)
        f["truth_v1_check"] = None
        if f["truth_v1"] is not None:
            f["truth_v1_check"] = abs(float(d) - float(f["truth_v1"])) / max(float(d), 1e-300)
    doc = {
        "reference": "exact rational Z = [W1^-1 W2]_00 (Fractions); d = 2 asinh(sqrt((Z-1)/2)) at 300 digits",
        "input_contract": "every parameter is the exact binary64 value; rotations are signed permutations (exact)",
        "reconstruction_note": "SP/TC generators are the v1 reconstructions (not the scientist's fixtures); CL and NC are new in v2.",
        "fixtures": fixtures,
    }
    with open(out_path, "w", encoding="utf-8", newline="\n") as fh:
        json.dump(doc, fh, indent=1)
    worst = max((f["truth_v1_check"] for f in fixtures if f["truth_v1_check"] is not None), default=0.0)
    print(f"wrote {len(fixtures)} fixtures; max relative disagreement exact vs v1 mp truth = {worst:.3e}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
