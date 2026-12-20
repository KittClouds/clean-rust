"""Wren's bench · focused diagnostic on Blade 1's ring failure.

Question: is the rank-1 result on the directed 6-ring caused by
  (a) the strict cone audit rejecting the only ranks that can predict, or
  (b) the operators themselves being wrong?
Method: exact population Hankels, all four conventions, tolerant + strict audits.
"""
import json
import math
import os
import sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pylara_blade_verbatim as blade

RING = [0, 0, 1, 0, 1, 1]
FLIP = 0.10
LN2 = math.log(2.0)


def exact_population_ring(L=3):
    """Exact H0[h,t] = P(h,t), Hx[x][h,tn] = P(h,x,tn) under uniform phase, 10% flip."""
    m = 1 << L

    def emit(ph, s):
        return (1 - FLIP) if RING[ph] == s else FLIP

    def word_prob(ph, w):  # P(observed sequence w starting at phase ph)
        p = 1.0
        for j, s in enumerate(w):
            p *= emit((ph + j) % 6, s)
        return p

    def bits(v, n):
        return [(v >> (n - 1 - j)) & 1 for j in range(n)]

    def enc(b):
        v = 0
        for q in b:
            v = (v << 1) | q
        return v

    # phase at time 0 is uniform; h occupies times -L..-1, t occupies 0..L-1,
    # the shifted column tn occupies 1..L (exactly the blade's index convention).
    H0 = np.zeros((m, m))
    Hx = [np.zeros((m, m)), np.zeros((m, m))]
    for hb in range(m):
        h = bits(hb, L)
        for ph in range(6):
            ph_h = (ph - L) % 6
            w_h = word_prob(ph_h, h)
            if w_h == 0.0:
                continue
            for tb in range(m):
                t = bits(tb, L)
                H0[hb, tb] += (1 / 6) * w_h * word_prob(ph, t)
                x = t[0]
                tn = t[1:] + [0]
                for last in (0, 1):
                    tnn = tn[:-1] + [last]
                    Hx[x][hb, enc(tnn)] += (1 / 6) * w_h * emit(ph, x) * word_prob(
                        (ph + 1) % 6, tnn)
    s = H0.sum()
    return H0 / s, [M / s for M in Hx]


def simulate_ring(n=200000, seed=99):
    rng = np.random.default_rng(seed)
    ph, out = 0, np.empty(n, dtype=int)
    for t in range(n):
        out[t] = RING[ph] ^ int(rng.random() < FLIP)
        ph = (ph + 1) % 6
    return out


def fit(H0, Hx, k):
    U, S, Vt = np.linalg.svd(H0)
    Uk, Sk, Vtk = U[:, :k], S[:k], Vt[:k, :]
    Ss = np.diag(1.0 / np.sqrt(np.maximum(Sk, 1e-12)))
    B = [Ss @ Uk.T @ M @ Vtk.T @ Ss for M in Hx]
    c_col = Ss @ Uk.T @ np.sum(H0, axis=1)
    b_row = Ss @ Vtk @ np.sum(H0, axis=0)
    return {
        "tauT_w0c_sigmab": ([M.T for M in B], c_col, b_row),
        "tauT_w0b_sigmac": ([M.T for M in B], b_row, c_col),
        "tau_w0b_sigmac": (list(B), b_row, c_col),
        "tau_w0c_sigmab": (list(B), c_col, b_row),
    }


def run(obs, taus, w0, sig, tolerant=True):
    w = w0.astype(float).copy()
    nll, neg, worst = 0.0, 0, 0.0
    for x in obs:
        p = np.array([float(sig @ (taus[0] @ w)), float(sig @ (taus[1] @ w))])
        s = float(p.sum())
        if p.min() < 0:
            neg += 1
            worst = min(worst, float(p.min()))
        if not tolerant and (p.min() < 0 or abs(s - 1) > 0.05):
            return dict(nll=float("inf"), neg=neg, worst=round(worst, 6), aborted=True)
        s = max(s, 1e-12)
        pn = np.clip(p / s, 1e-12, 1.0)
        pn /= pn.sum()
        nll -= math.log(float(pn[x]))
        w = (taus[x] @ w) / float(pn[x])
    return dict(nll=round(nll / len(obs), 6), neg=neg, worst=round(worst, 6), aborted=False)


def main():
    tr = blade.build_hankel(simulate_ring(40000, 11), L=3)
    H0, Hx = tr
    print("empirical H0 singular values :", np.round(np.linalg.svd(H0, compute_uv=False), 6))
    pe, pxe = exact_population_ring(3)
    print("exact     H0 singular values :", np.round(np.linalg.svd(pe, compute_uv=False), 6))
    print("exact  Hx sums               :", [round(float(M.sum()), 6) for M in pxe])
    print("empir  Hx sums               :", [round(float(M.sum()), 6) for M in Hx])

    obs = simulate_ring(20000, 4242)
    rows = []
    for tag, (A, B) in (("empirical", (H0, Hx)), ("exact", (pe, pxe))):
        for k in range(1, 9):
            variants = fit(A, B, k)
            for name, (taus, w0, sig) in variants.items():
                tol = run(obs, taus, w0, sig, tolerant=True)
                rows.append(dict(basis=tag, k=k, conv=name,
                                 nll_tolerant=tol["nll"], neg=tol["neg"],
                                 worst_neg=tol["worst"]))
    print()
    print(f"{'basis':10s} {'k':>2s} {'convention':18s} {'nll':>9s} {'neg%':>7s} {'worst':>9s}")
    for r in rows:
        negpct = 100.0 * r["neg"] / len(obs)
        print(f"{r['basis']:10s} {r['k']:>2d} {r['conv']:18s} "
              f"{r['nll_tolerant']:>9.5f} {negpct:>6.2f}% {r['worst_neg']:>9.5f}")
    print()
    print("reference: coin NLL =", round(LN2, 5),
          "| true ring entropy =", round(-(0.9 * math.log(0.9) + 0.1 * math.log(0.1)), 5))
    with open("wren_probe_diag_results.json", "w", encoding="utf-8") as f:
        json.dump(rows, f, indent=2)


if __name__ == "__main__":
    main()
