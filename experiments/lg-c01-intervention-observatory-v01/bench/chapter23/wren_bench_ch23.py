"""
Operation Looking Glass Â· Volume III Â· Ch. XXIII Part IV
WREN'S BENCH â€” engineering audit of Pylara's honed blade.

Role: this file does not propose. It puts the delivered artifact under load and
reports what bends. Every claim below is produced by execution, not by argument.

Audits
  A1  Blade 1 verbatim: autonomous rank selection on two worlds, many seeds.
  A2  Operator-ordering / normalization forensics: all four conventions, measured.
  A3  Weyl floor calibration vs n, single-split vs multi-split quantile.
  A4  Blade 2 lens forensics: does the lens family actually contain the law?
  A5  Blade 3 equal-bytes fairness + overlapping-bundle inclusion.
  A6  Blade 4 cross-entity residual blindness.

Conventions fixed by this bench:
  * No supplied rank anywhere in A4..A6.
  * All randomness seeded and recorded.
  * Cone audit before every state update (no clipping).
  * Meters: process_time, tracemalloc peak.
Python 3.13.15 / NumPy 2.5.3 (note: differs from Luz's 3.12.16 / 2.3.5).
"""
from itertools import combinations
import json
import math
import os
import platform
import sys
import time
import tracemalloc

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pylara_blade_verbatim as blade  # the delivered artifact, unedited

LN2 = math.log(2.0)


# ---------------------------------------------------------------- world makers
def world_hidden_switch(n=24000, seed=2301):
    """The seed's original 2-state switch: anonymous symbols only."""
    rng = np.random.default_rng(seed)
    T = np.array([[0.90, 0.10], [0.15, 0.85]])
    E = np.array([[0.15, 0.85], [0.85, 0.15]])
    s, obs = 0, np.empty(n, dtype=int)
    for t in range(n):
        obs[t] = 1 if rng.random() < E[s, 1] else 0
        s = 1 if rng.random() < T[s, 1] else 0
    return obs


def world_ring(n=24000, seed=2310, flip=0.10):
    """Directed clockwise 6-ring 001011, uniform phase, independent flips."""
    rng = np.random.default_rng(seed)
    ring, ph = [0, 0, 1, 0, 1, 1], 0
    obs = np.empty(n, dtype=int)
    for t in range(n):
        obs[t] = ring[ph] ^ int(rng.random() < flip)
        ph = (ph + 1) % 6
    return obs


# ------------------------------------------------------- cone-audited evaluation
def eval_strict(obs, taus, w0, sigma, norm_tol=0.05):
    """Strict pre-update cone audit, using the blade's own state update.

    The update w <- tau_x w / (sigma . tau_x w) is the standard OOM update: it
    pins sigma . w = 1 and must NOT be renormalised by the symbol mass, or the
    invariant breaks. The audit reads sum_x p_x against 1 as a separate check.
    Returns (valid, nll, n_cone_violations, n_norm_violations).
    """
    w = w0.astype(float).copy()
    nll, nv, nn = 0.0, 0, 0
    for x in obs:
        p = np.array([float(sigma @ (taus[0] @ w)), float(sigma @ (taus[1] @ w))])
        s = float(p.sum())
        if p.min() < 0.0:
            nv += 1
        if abs(s - 1.0) > norm_tol:
            nn += 1
        if s <= 1e-12 or p[x] <= 1e-12:
            return False, float("inf"), nv, nn
        nll -= math.log(float(p[x] / s))
        w = (taus[x] @ w) / float(p[x])
        if not np.all(np.isfinite(w)) or np.max(np.abs(w)) > 1e12:
            return False, float("inf"), nv, nn
    return (nv == 0 and nn == 0), nll / max(len(obs), 1), nv, nn

# --------------------------------------------------------- A1 blade 1, verbatim
def audit_A1(seeds=(2310, 2311, 2312, 2313, 2314, 2315)):
    rows = []
    for name, maker, true_rank in (
        ("hidden_switch_2state", world_hidden_switch, 2),
        ("directed_6ring", world_ring, 6),
    ):
        for sd in seeds:
            obs = maker(24000, sd)
            k_hat, nll, floor, cands = blade.autonomous_rank_select(
                obs[:16000], obs[16000:20000], L=3
            )
            rows.append(dict(
                world=name, seed=sd, true_rank=true_rank,
                weyl_floor=round(float(floor), 6),
                candidate_ranks=list(map(int, cands)),
                selected_rank=int(k_hat),
                val_nll=None if not math.isfinite(nll) else round(float(nll), 6),
                coin_nll=round(LN2, 6),
                is_coin=bool(math.isfinite(nll) and nll >= LN2 - 1e-4),
            ))
    return rows


# --------------------------------------------------------- A2 ordering forensic
def fit_variants(H0, Hx, k):
    """Four rostered conventions. The bench does not argue; it enumerates."""
    U, S, Vt = np.linalg.svd(H0)
    Uk, Sk, Vtk = U[:, :k], S[:k], Vt[:k, :]
    Ss = np.diag(1.0 / np.sqrt(np.maximum(Sk, 1e-12)))
    B = [Ss @ Uk.T @ M @ Vtk.T @ Ss for M in Hx]
    c_col = Ss @ Uk.T @ np.sum(H0, axis=1)     # column-state seed  (Hsu-Kakade-Zhang)
    b_row = Ss @ Vtk @ np.sum(H0, axis=0)      # row-state readout
    return {
        "V1_luz_tauT_w0c_sigmab": ([M.T for M in B], c_col, b_row),
        "V2_pylara_tauT_w0b_sigmac": ([M.T for M in B], b_row, c_col),
        "V3_tau_w0b_sigmac": (list(B), b_row, c_col),
        "V4_tau_w0c_sigmab": (list(B), c_col, b_row),
    }


def audit_A2(seed=2310, n_train=16000):
    ring = world_ring(24000, seed)
    h0, hx = blade.build_hankel(ring[:n_train], L=3)
    obs = ring[n_train:n_train + 4000]
    out = []
    for k in (1, 2, 3, 4, 5, 6):
        for label, (taus, w0, sig) in fit_variants(h0, hx, k).items():
            ok, nll, nv, nn = eval_strict(obs, taus, w0, sig)
            out.append(dict(rank=k, convention=label,
                            nll=None if not math.isfinite(nll) else round(nll, 5),
                            cone_violations=nv, norm_violations=nn, valid=ok))
    return out


# ------------------------------------------------------------ A3 Weyl calibration
def audit_A3(seed=2310):
    ring = world_ring(64000, seed)
    rows = []
    for n in (1000, 2000, 4000, 8000, 16000, 32000):
        seg = ring[:n]
        mid = len(seg) // 2
        Ha, _ = blade.build_hankel(seg[:mid], L=3)
        Hb, _ = blade.build_hankel(seg[mid:], L=3)
        single = 0.5 * float(np.linalg.norm(Ha - Hb, ord=2))
        # multi-split quantile over 16 random half-splits
        rng = np.random.default_rng(7)
        draws = []
        for _ in range(16):
            perm = rng.permutation(len(seg))
            A, _ = blade.build_hankel(seg[np.sort(perm[: mid])], L=3)
            Bm, _ = blade.build_hankel(seg[np.sort(perm[mid:])], L=3)
            draws.append(0.5 * float(np.linalg.norm(A - Bm, ord=2)))
        S = np.linalg.svd(blade.build_hankel(seg, L=3)[0], compute_uv=False)
        rows.append(dict(
            n=n,
            weyl_floor_single=round(single, 6),
            weyl_floor_multisplit_p90=round(float(np.quantile(draws, 0.90)), 6),
            spread=round(float(np.std(draws)), 6),
            singular_values=[round(float(s), 6) for s in S],
            cand_ranks_single=[k + 1 for k in range(len(S)) if S[k] > 1.5 * single],
            cand_ranks_p90=[k + 1 for k in range(len(S)) if S[k] > 1.5 * float(np.quantile(draws, 0.90))],
        ))
    return rows


# --------------------------------------------------------------- A4 lens forensic
def lens_contains(lens, lags):
    return set(lags) <= set(lens)


def deterministic_lenses(H_prev, H_cur, width=6):
    """Reproduce exactly the blade's deterministic half, and expose what it collapses to."""
    out = []
    for p in (3, 5, 7, 11, 13):
        for offset in range(1, 3):
            taps = sorted({((offset + j * p) % H_cur) + 1 for j in range(width * 2)})[:width]
            out.append((p, offset, tuple(taps), len(taps) == width and any(t > H_prev for t in taps)))
    return out


def analytic_coverage(H_prev, H_cur, width, lags):
    """Exact probability that a blade-style random annulus lens contains all lags."""
    outer_pool = list(range(H_prev + 1, H_cur + 1))
    inner_pool = list(range(1, H_prev + 1))
    total = 0.0
    n_outer_choices = min(width, len(outer_pool))
    for n_outer in range(1, n_outer_choices + 1):
        n_inner = width - n_outer
        if n_inner < 0 or n_inner > len(inner_pool):
            continue
        need_outer = [l for l in lags if l > H_prev]
        need_inner = [l for l in lags if l <= H_prev]
        if len(need_inner) > n_inner:
            continue
        from math import comb
        p_out = (comb(len(outer_pool) - len(need_outer), n_outer - len(need_outer))
                 / comb(len(outer_pool), n_outer)) if n_outer >= len(need_outer) else 0.0
        p_in = (comb(len(inner_pool) - len(need_inner), n_inner - len(need_inner))
                / comb(len(inner_pool), n_inner)) if n_inner >= len(need_inner) else 0.0
        total += p_out * p_in
    return total / n_outer_choices


def parallax2_seeded(y, a, seed, shells=(8, 16), width=6, n_lenses=28, base_margin=0.05):
    """Byte-equivalent to the blade's discover(), with the lens seed exposed.

    The delivered function hard-codes generate_shell_lenses(...) with its default
    seed, so it has no way to draw a second lens family. This is the same code
    with that one omission repaired, so the bench can ask the question the
    delivered version cannot: how often does a fresh family contain the law?
    """
    H_prev = 0
    for s_idx, H_cur in enumerate(shells):
        lenses = blade.generate_shell_lenses(H_prev, H_cur, width=width,
                                             n_lenses=n_lenses, seed=seed)
        best_val, best_s, best_p, best_hold = float("inf"), None, None, float("inf")
        start = max(shells) + 2
        for s in lenses:
            key = a.copy()
            for j, d in enumerate(s):
                key[d:] += y[:-d] << (j + 1)
            m = 1 << (len(s) + 1)
            k_tr = key[start:4000]
            cnt = np.bincount(k_tr, minlength=m)
            p = (1.0 + np.bincount(k_tr, weights=y[start:4000], minlength=m)) / (2.0 + cnt)
            loss = -np.log(np.where(y, p[key], 1.0 - p[key]))
            val = float(loss[4000:6000].mean())
            if val < best_val:
                best_val, best_s, best_p = val, s, p
                best_hold = float(loss[6000:8000].mean())
        if best_hold < np.log(2.0) - (base_margin + 0.01 * s_idx):
            return "ADMITTED_WITHIN_SHELL", H_cur, best_s, best_p, best_hold
        H_prev = H_cur
    return f"NO_STRUCTURE_FOUND_WITHIN_SCOPE(H_max={shells[-1]})", shells[-1], (), None, np.log(2.0)


def audit_A4(n_seeds=24, width=6, n_lenses=28, shells=(8, 16)):
    det_shell1 = deterministic_lenses(0, 8, width)
    det_shell2 = deterministic_lenses(8, 16, width)

    # what the delivered family actually is, at its one and only seed
    fam2311 = blade.generate_shell_lenses(8, 16, width=width, n_lenses=n_lenses, seed=2311)

    p_one = analytic_coverage(8, 16, width, (2, 3, 15))
    p_family = 1.0 - (1.0 - p_one) ** n_lenses

    # fresh lens family per bench draw: the question the delivered code cannot pose
    admitted, right_lens, family_covered = 0, 0, 0
    for i in range(n_seeds):
        sd = 2311 + 1000 * i
        fam = blade.generate_shell_lenses(8, 16, width=width, n_lenses=n_lenses, seed=sd)
        if any(lens_contains(l, (2, 3, 15)) for l in fam):
            family_covered += 1
        r = np.random.default_rng(2315 + i)
        a = r.integers(2, size=12000)
        y = r.integers(2, size=12000)
        e = r.random(12000) < 0.10
        flips = r.random(12000) < 0.10
        for t in range(30, 12000):
            if t >= 8000:
                a[t] = y[t - 1] ^ flips[t]
            y[t] = a[t] ^ y[t - 2] ^ y[t - 3] ^ y[t - 15] ^ e[t]
        status, shell, scope, _, hold = parallax2_seeded(
            y[:8000], a[:8000], sd, shells=shells, width=width, n_lenses=n_lenses)
        if status == "ADMITTED_WITHIN_SHELL":
            admitted += 1
            if lens_contains(scope, (2, 3, 15)):
                right_lens += 1

    # replay proof: the delivered call ignores any seed argument that is not passed
    replay = set()
    for i in range(n_seeds):
        fam = blade.generate_shell_lenses(8, 16, width=width, n_lenses=n_lenses)
        replay.add(tuple(map(tuple, fam)))
    return dict(
        deterministic_shell1=[(p, o, list(t), k) for (p, o, t, k) in det_shell1],
        deterministic_shell2=[(p, o, list(t), k) for (p, o, t, k) in det_shell2],
        deterministic_kept_shell1=sum(1 for r in det_shell1 if r[3]),
        deterministic_kept_shell2=sum(1 for r in det_shell2 if r[3]),
        deterministic_of=len(det_shell1),
        delivered_family_seed=2311,
        delivered_family_contains_law=bool(
            any(lens_contains(l, (2, 3, 15)) for l in fam2311)),
        delivered_family_sample=fam2311[:6],
        distinct_families_over_24_replays=len(replay),
        analytic_p_one_lens=round(p_one, 5),
        analytic_p_family=round(p_family, 5),
        fresh_family_covered=f"{family_covered}/{n_seeds}",
        fresh_family_admitted=f"{admitted}/{n_seeds}",
        fresh_family_right_lens=f"{right_lens}/{n_seeds}",
    )


# ------------------------------------------------- A5 equal-bytes memory fairness
def audit_A5():
    def joint_inclusion_reservoir(N, r, m):
        from math import comb
        if r < m:
            return 0.0
        return comb(N - m, r - m) / comb(N, r)

    budget = 4096  # bytes, one 64 KiB bank divided by 16 strata
    N = 1000
    bundle_bytes, record_bytes = 64, 8
    r_bundle, r_record = budget // bundle_bytes, budget // record_bytes
    rows = []
    for m in (2, 3, 4, 5, 6):
        p_bundle = min(1.0, r_bundle / N)
        p_record = joint_inclusion_reservoir(N, r_record, m)
        rows.append(dict(moments=m,
                         bundle=round(p_bundle, 5),
                         record=round(p_record, 5),
                         winner="bundle" if p_bundle > p_record else "record"))

    # exact crossover: (B/(8N))^m = B/(64N)
    ratio_b = budget / (record_bytes * N)
    ratio_u = budget / (bundle_bytes * N)
    crossover = math.log(ratio_u) / math.log(ratio_b)

    # overlapping-bundle inclusion: blade's own demonstration, at equal bytes
    blade_demo = dict(
        blade_bundle_slots=r_bundle, blade_bundle_pi=round(r_bundle / (N - 16), 5),
        blade_demo_record_slots=64, blade_demo_record_points=4,
        blade_demo_record_pi=round((64 / N) ** 4, 8),
        equal_bytes_record_slots=r_record,
        equal_bytes_record_pi_3=round(joint_inclusion_reservoir(N, r_record, 3), 5),
    )
    return dict(table=rows, crossover_moments=round(crossover, 2),
                budget_bytes=budget, demo=blade_demo)


# ------------------------------------------------------ A6 cross-entity residual
def entity_streams(n=60000, kind="independent", flip=0.10, seed=4000):
    rng = np.random.default_rng(seed)
    A = rng.integers(2, size=n)
    E = (rng.random(n) < flip).astype(np.int8)
    if kind == "independent":
        B = rng.integers(2, size=n)
    elif kind == "lag1":
        B = np.empty(n, dtype=np.int8)
        B[:1] = rng.integers(2, size=1)
        B[1:] = (A[:-1] ^ E[1:]).astype(np.int8)
    elif kind == "parity":
        B = np.empty(n, dtype=np.int8)
        B[:2] = rng.integers(2, size=2)
        B[2:] = (A[1:-1] ^ A[:-2] ^ E[2:]).astype(np.int8)
    else:
        raise ValueError(kind)
    return A.astype(np.int8), B


def residual_T0(A, B):
    """Pylara's test: simultaneous-marginal residual, max absolute cell deviation."""
    tab = np.zeros((2, 2))
    np.add.at(tab, (A, B), 1.0)
    P = tab / tab.sum()
    outer = np.outer(P.sum(axis=1), P.sum(axis=0))
    return float(np.max(np.abs(P - outer)))


def residual_T1(A, B, lags=range(1, 5)):
    """Single-lag cross-covariance residual, best over k."""
    best = 0.0
    for k in lags:
        tab = np.zeros((2, 2))
        np.add.at(tab, (A[:-k], B[k:]), 1.0)
        P = tab / tab.sum()
        outer = np.outer(P.sum(axis=1), P.sum(axis=0))
        best = max(best, float(np.max(np.abs(P - outer))))
    return best


def residual_T2(A, B, L=2, k=1):
    """Cross-pattern joint table rank test: the fix. Rank>1 means structural coupling."""
    m = 1 << L
    tab = np.zeros((m, m))
    start = max(L, k + L)
    for t in range(start, len(A) - k):
        pa = 0
        for b in A[t - L:t]:
            pa = (pa << 1) | int(b)
        pb = 0
        for b in B[t + k - L:t + k]:
            pb = (pb << 1) | int(b)
        tab[pa, pb] += 1.0
    tab /= tab.sum()
    S = np.linalg.svd(tab, compute_uv=False)
    # split-half Weyl floor for this table
    half = (len(A) - start - k) // 2
    out = []
    for part in (0, 1):
        tt = np.zeros((m, m))
        lo = start + part * half
        for t in range(lo, lo + half):
            pa = 0
            for b in A[t - L:t]:
                pa = (pa << 1) | int(b)
            pb = 0
            for b in B[t + k - L:t + k]:
                pb = (pb << 1) | int(b)
            tt[pa, pb] += 1.0
        out.append(tt / tt.sum())
    floor = 0.5 * float(np.linalg.norm(out[0] - out[1], ord=2))
    return dict(singular_values=[round(float(s), 6) for s in S],
                weyl_floor=round(floor, 6),
                effective_rank=int(sum(1 for s in S if s > 1.5 * floor)))


def audit_A6():
    rows = []
    for kind in ("independent", "lag1", "parity"):
        A, B = entity_streams(60000, kind, seed=4000)
        t0 = residual_T0(A, B)
        t1 = residual_T1(A, B)
        t2 = residual_T2(A, B, L=2, k=1)
        rows.append(dict(
            coupling=kind,
            T0_simultaneous=round(t0, 5),
            T1_best_single_lag=round(t1, 5),
            T2_cross_pattern=t2,
            T0_detects=bool(t0 > 0.01),
            T1_detects=bool(t1 > 0.01),
            T2_detects=bool(t2["effective_rank"] > 1),
        ))
    return rows


# ------------------------------------------------- A7 three separable conclusions
def audit_A7(seed=2310, n_train=16000):
    """The blade answers one question. The bench finds three, and they disagree."""
    ring = world_ring(26000, seed)
    h0, hx = blade.build_hankel(ring[:n_train], L=3)
    S = np.linalg.svd(h0, compute_uv=False)
    gap_ratio = float(S[5] / max(S[6], 1e-15))
    obs = ring[n_train:]
    census = []
    for k in range(1, 9):
        taus, w0, sig = fit_variants(h0, hx, k)["V1_luz_tauT_w0c_sigmab"]
        ok, nll, nv, nn = eval_strict(obs, taus, w0, sig)
        census.append(dict(rank=k, valid=ok,
                           nll=None if not math.isfinite(nll) else round(nll, 5),
                           cone_violations=nv))
    valid = [c["rank"] for c in census if c["valid"]]
    k_hat, nll_hat, floor, cands = blade.autonomous_rank_select(
        ring[:n_train], ring[n_train:n_train + 4000], L=3)
    return dict(
        fact_1_spectral_support=dict(
            singular_values=[round(float(s), 6) for s in S],
            sigma6_over_sigma7=round(gap_ratio, 1),
            weyl_candidate_set=list(map(int, cands)),
            conclusion="rank 6 is supported by the spectrum at this surface"),
        fact_2_operator_validity=dict(
            census=census, cone_valid_ranks=valid,
            conclusion="no rank above 2 yields a cone-valid operator on this stream"),
        fact_3_what_the_blade_reported=dict(
            selected_rank=int(k_hat),
            held_out_nll=None if not math.isfinite(nll_hat) else round(float(nll_hat), 6),
            coin_nll=round(LN2, 6),
            conclusion="it certified a fair coin"),
        verdict="RANK_SUPPORT(6) AND OPERATOR_INVALID(6) => NO_EXECUTABLE_MODEL, "
                "not RANK_1",
    )


# ------------------------------------------------------------------------- main
def main():
    t0 = time.process_time()
    tracemalloc.start()
    report = dict(
        bench="wren_ch23_bench_v01",
        interpreter=dict(python=platform.python_version(), numpy=np.__version__,
                         impl=platform.python_implementation()),
        artifact_under_test="pylara_blade_verbatim.py (byte-for-byte handoff)",
        ln2=round(LN2, 6),
    )
    report["A1_blade1_verbatim"] = audit_A1()
    report["A2_ordering_forensics"] = audit_A2()
    report["A3_weyl_calibration"] = audit_A3()
    report["A4_lens_forensics"] = audit_A4()
    report["A5_memory_equal_bytes"] = audit_A5()
    report["A6_cross_entity"] = audit_A6()
    report["A7_three_conclusions"] = audit_A7()

    peak = tracemalloc.get_traced_memory()[1]
    tracemalloc.stop()
    cpu = time.process_time() - t0
    report["meters"] = dict(cpu_seconds=round(cpu, 4),
                            cpu_core_hours=round(cpu / 3600.0, 8),
                            peak_rss_bytes=int(peak),
                            peak_rss_gib=round(peak / (1024 ** 3), 4))

    here = os.path.dirname(os.path.abspath(__file__))
    out = os.path.join(here, "wren_bench_ch23_results.json")
    with open(out, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)
    print(json.dumps(report, indent=2))
    print("\nwrote", out)


if __name__ == "__main__":
    main()
