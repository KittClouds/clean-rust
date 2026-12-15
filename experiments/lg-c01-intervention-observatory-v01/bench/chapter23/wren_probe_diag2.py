"""Wren's bench · diagnostic 2.

(i)   Does the w0/sigma swap in the blade's own code change anything on the 2-state switch?
(ii)  If the rank-6 operators are cone-invalid at n=16k, at what n do they become valid?
(iii) Does a longer history (L=4) buy cone validity at fixed n?
(iv)  Quantify the selector pathology: what does "lowest cone-valid rank" certify?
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


def sim_ring(n, seed=99):
    rng = np.random.default_rng(seed)
    ph, out = 0, np.empty(n, dtype=int)
    for t in range(n):
        out[t] = RING[ph] ^ int(rng.random() < FLIP)
        ph = (ph + 1) % 6
    return out


def sim_switch(n, seed=2301):
    rng = np.random.default_rng(seed)
    T = np.array([[0.90, 0.10], [0.15, 0.85]])
    E = np.array([[0.15, 0.85], [0.85, 0.15]])
    s, obs = 0, np.empty(n, dtype=int)
    for t in range(n):
        obs[t] = 1 if rng.random() < E[s, 1] else 0
        s = 1 if rng.random() < T[s, 1] else 0
    return obs


def variants(H0, Hx, k):
    U, S, Vt = np.linalg.svd(H0)
    Uk, Sk, Vtk = U[:, :k], S[:k], Vt[:k, :]
    Ss = np.diag(1.0 / np.sqrt(np.maximum(Sk, 1e-12)))
    B = [Ss @ Uk.T @ M @ Vtk.T @ Ss for M in Hx]
    c_col = Ss @ Uk.T @ np.sum(H0, axis=1)
    b_row = Ss @ Vtk @ np.sum(H0, axis=0)
    return {
        "V1_luz_tauT_w0c_sigmab": ([M.T for M in B], c_col, b_row),
        "V2_blade_tauT_w0b_sigmac": ([M.T for M in B], b_row, c_col),
    }


def strict(obs, taus, w0, sig, norm_tol=0.05, hard=True):
    """Blade-identical state update; audit reads the cone and the mass drift."""
    w = w0.astype(float).copy()
    nll, neg, nn, first = 0.0, 0, 0, None
    for j, x in enumerate(obs):
        p = np.array([float(sig @ (taus[0] @ w)), float(sig @ (taus[1] @ w))])
        s = float(p.sum())
        if not np.isfinite(s):
            return dict(valid=False, nll=None, neg=neg, norm=nn, first=first)
        if p.min() < 0:
            neg += 1
            if first is None:
                first = j
        if abs(s - 1.0) > norm_tol:
            nn += 1
        if hard and (p.min() < 0 or abs(s - 1.0) > norm_tol):
            return dict(valid=False, nll=None, neg=neg, norm=nn, first=first)
        if s <= 1e-12 or p[x] <= 1e-12:
            return dict(valid=False, nll=None, neg=neg, norm=nn, first=first)
        nll -= math.log(float(p[x] / s))
        w = (taus[x] @ w) / float(p[x])
        if not np.all(np.isfinite(w)) or np.max(np.abs(w)) > 1e12:
            return dict(valid=False, nll=None, neg=neg, norm=nn, first=first)
    return dict(valid=(neg == 0 and nn == 0), nll=round(nll / len(obs), 6),
                neg=neg, norm=nn, first=first)


def main():
    out = {}

    # (i) switch, k=2, both conventions
    sw = sim_switch(26000, 2301)
    H0, Hx = blade.build_hankel(sw[:16000], L=2)
    rows = []
    for name, (t, w0, sg) in variants(H0, Hx, 2).items():
        r = strict(sw[16000:], t, w0, sg, hard=False)
        rows.append(dict(convention=name, **r))
    out["i_switch_k2"] = rows

    # (ii) ring k=6: cone validity vs n
    rows = []
    big = sim_ring(300000, 99)
    for n in (16000, 32000, 64000, 128000, 256000):
        H0, Hx = blade.build_hankel(big[:n], L=3)
        for name, (t, w0, sg) in variants(H0, Hx, 6).items():
            r = strict(big[n:n + 8000], t, w0, sg, hard=False)
            rows.append(dict(n=n, convention=name, **r))
    out["ii_ring_k6_vs_n"] = rows

    # (iii) ring L=4 at fixed n
    rows = []
    for L in (3, 4, 5):
        H0, Hx = blade.build_hankel(sim_ring(40000, 11)[:32000], L=L)
        for name, (t, w0, sg) in variants(H0, Hx, 6).items():
            r = strict(sim_ring(8000, 4242), t, w0, sg, hard=False)
            rows.append(dict(L=L, convention=name, **r))
    out["iii_ring_L_sweep"] = rows

    # (iv) selector pathology: full census of ranks on the ring
    ring = sim_ring(26000, 2310)
    H0, Hx = blade.build_hankel(ring[:16000], L=3)
    obs = ring[16000:]
    census = []
    for k in range(1, 9):
        for name, (t, w0, sg) in variants(H0, Hx, k).items():
            r = strict(obs, t, w0, sg, hard=False)
            census.append(dict(rank=k, convention=name, **r))
    out["iv_rank_census"] = census
    valid_ranks = sorted({c["rank"] for c in census
                          if c["convention"].startswith("V1") and c["valid"]})
    out["iv_valid_ranks_V1"] = valid_ranks
    out["iv_note"] = ("Blade selects the lowest cone-valid rank that beats the previous "
                      "by >0.003 nats. On the ring that is rank 1 -> NLL exactly ln2.")

    # (v) is the w0/sigma swap visible at all? reversibility decides.
    def cos(a, b):
        return float(abs(a @ b) / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-18))

    def sim_chain(n, seed=555):
        """Cyclically drifting 3-state chain, emissions overlap: non-reversible."""
        rng = np.random.default_rng(seed)
        T = np.array([[0.80, 0.20, 0.00], [0.00, 0.80, 0.20], [0.20, 0.00, 0.80]])
        E = np.array([[0.10, 0.90], [0.90, 0.10], [0.50, 0.50]])
        s, out = 0, np.empty(n, dtype=int)
        for t in range(n):
            out[t] = 1 if rng.random() < E[s, 1] else 0
            s = int(rng.choice(3, p=T[s]))
        return out

    rows = []
    for tag, obs, L, k in (("switch_reversible", sim_switch(40000, 2301), 2, 2),
                           ("ring_nonreversible", sim_ring(40000, 2310), 3, 6),
                           ("chain_nonreversible", sim_chain(40000), 2, 3)):
        H0, Hx = blade.build_hankel(obs[:32000], L=L)
        U, S, Vt = np.linalg.svd(H0)
        Uk, Sk, Vtk = U[:, :k], S[:k], Vt[:k, :]
        Ss = np.diag(1.0 / np.sqrt(np.maximum(Sk, 1e-12)))
        c_col = Ss @ Uk.T @ np.sum(H0, axis=1)
        b_row = Ss @ Vtk @ np.sum(H0, axis=0)
        for name, (t, w0, sg) in variants(H0, Hx, k).items():
            r = strict(obs[32000:], t, w0, sg, hard=False)
            rows.append(dict(world=tag, k=k, convention=name,
                             cos_c_b=round(cos(c_col, b_row), 6), **r))
    out["v_swap_visibility"] = rows

    # (vi) how negative, and does it shrink? magnitude matters, existence does not.
    rows = []
    big2 = sim_ring(300000, 99)
    for n in (32000, 128000):
        H0, Hx = blade.build_hankel(big2[:n], L=3)
        for name, (t, w0, sg) in variants(H0, Hx, 6).items():
            if not name.startswith("V1"):
                continue
            w = w0.astype(float).copy()
            negs = []
            for j, x in enumerate(big2[n:n + 8000]):
                p = np.array([float(sg @ (t[0] @ w)), float(sg @ (t[1] @ w))])
                s = float(p.sum())
                if p.min() < 0:
                    negs.append((j, round(float(p.min()), 8)))
                p = np.clip(p, 1e-6, None)
                p = p / p.sum()
                w = (t[x] @ w) / max(float(p[x]), 1e-12)
                if not np.all(np.isfinite(w)) or np.max(np.abs(w)) > 1e12:
                    break
            mags = [abs(v) for _, v in negs]
            rows.append(dict(n=n, convention=name, n_neg=len(negs),
                             first=negs[0] if negs else None,
                             worst=max(mags) if mags else 0.0,
                             median=round(float(np.median(mags)), 8) if mags else 0.0,
                             all_magnitudes=[v for _, v in negs][:12]))
    out["vi_negative_magnitudes"] = rows

    print("\n== (vi) negative-mass magnitudes at k=6 (state projected, not abandoned) ==")
    for r in out["vi_negative_magnitudes"]:
        print(f"  n={r['n']:6d} n_neg={r['n_neg']:3d} worst={r['worst']:.2e} "
              f"median={r['median']:.2e} first={r['first']}")
        print(f"        magnitudes: {r['all_magnitudes']}")

    with open("wren_probe_diag2_results.json", "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)

    print("== (i) 2-state switch, k=2 ==")
    for r in out["i_switch_k2"]:
        print("  ", r)
    print("\n== (ii) ring k=6: cone validity vs n (tolerant run, 8000 held-out) ==")
    for r in out["ii_ring_k6_vs_n"]:
        print(f"  n={r['n']:7d} {r['convention']:26s} valid={str(r['valid']):5s} "
              f"nll={r['nll']} neg={r['neg']:5d} norm={r['norm']:5d} first_neg={r['first']}")
    print("\n== (iii) ring, L sweep at n=32000, k=6 ==")
    for r in out["iii_ring_L_sweep"]:
        print(f"  L={r['L']} {r['convention']:26s} valid={str(r['valid']):5s} "
              f"nll={r['nll']} neg={r['neg']:5d} norm={r['norm']:5d}")
    print("\n== (iv) rank census on the ring (V1) ==")
    for r in out["iv_rank_census"]:
        if r["convention"].startswith("V1"):
            print(f"  k={r['rank']} valid={str(r['valid']):5s} nll={r['nll']} "
                  f"neg={r['neg']:4d} norm={r['norm']:4d}")
    print("  cone-valid ranks (V1):", out["iv_valid_ranks_V1"])
    print("  coin NLL:", round(LN2, 5), "| ring entropy:", round(
        -(0.9 * math.log(0.9) + 0.1 * math.log(0.1)), 5))
    print("\n== (v) is the w0/sigma swap visible? ==")
    for r in out["v_swap_visibility"]:
        print(f"  {r['world']:20s} k={r['k']} {r['convention']:26s} "
              f"cos(c,b)={r['cos_c_b']:.5f} nll={r['nll']} neg={r['neg']:4d} "
              f"norm={r['norm']:4d} valid={r['valid']}")


if __name__ == "__main__":
    main()
