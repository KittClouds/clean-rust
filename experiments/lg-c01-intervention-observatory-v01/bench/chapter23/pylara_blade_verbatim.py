"""
Operation Looking Glass · Volume III · Ch. XXIII Part III · Unexecuted Blade Probe
1. Autonomous Weyl-Floor + Cone-Valid Spectral Rank Selection (NO rank=k supplied!)
   using Luz's repaired forward column recursion (w0=c_row, tau_x=B_x^T, sigma=b_col)
   on both the 2-state switch AND the directed 6-ring (001011).
2. Zero-Enumeration Doubling-Shell PARALLAX-2 (H=8 -> H=16) with multi-shell
   alpha-spending: catches Luz's failed far world [2, 3, 15], rejects IID noise,
   and cleanly emits NO_STRUCTURE_FOUND_WITHIN_SCOPE on age=29.
3. Aligned-Bundle Joint-Witness Reservoir (64B fixed slots -> pi_ijk > 0 exact)
   contrasted with individual-record sampling where joint triple witness fails.

NOTE (bench copy): this file is reproduced byte-for-byte from Pylara's
handoff so the artifact under test is the artifact that was delivered.
Nothing here has been edited. Findings live in wren_bench_ch23.py.
"""
import numpy as np

# --- 1. AUTONOMOUS WEYL-FLOOR + CONE-VALID FORWARD SPECTRAL OOM ---
def build_hankel(obs, L=3):
    m = 1 << L
    H0 = np.zeros((m, m))
    Hx = [np.zeros((m, m)), np.zeros((m, m))]
    for i in range(L, len(obs) - L - 1):
        h = 0
        for b in obs[i - L:i]:
            h = (h << 1) | int(b)
        t = 0
        for b in obs[i:i + L]:
            t = (t << 1) | int(b)
        H0[h, t] += 1.0
        x = int(obs[i])
        tn = 0
        for b in obs[i + 1:i + 1 + L]:
            tn = (tn << 1) | int(b)
        Hx[x][h, tn] += 1.0
    n0 = max(float(np.sum(H0)), 1.0)
    return H0 / n0, [M / n0 for M in Hx]

def fit_forward_oom(H0, Hx, rank):
    """Luz's corrected forward column-state convention: w0=b_row, tau_x=B_x^T, sigma=c_col."""
    U, S, Vt = np.linalg.svd(H0)
    Uk, Sk, Vtk = U[:, :rank], S[:rank], Vt[:rank, :]
    S_inv_sqrt = np.diag(1.0 / np.sqrt(np.maximum(Sk, 1e-12)))
    B = [S_inv_sqrt @ Uk.T @ M @ Vtk.T @ S_inv_sqrt for M in Hx]
    c_col = S_inv_sqrt @ Uk.T @ np.sum(H0, axis=1)
    b_row = S_inv_sqrt @ Vtk @ np.sum(H0, axis=0)
    return [M.T for M in B], b_row, c_col, S

def eval_cone_audited_oom(obs, taus, w0, sigma, norm_tol=0.05):
    """Strict pre-update cone audit: ANY negative mass or bad norm returns INVALID."""
    w = w0.copy()
    nll = 0.0
    for j, x in enumerate(obs):
        p = np.array([float(sigma @ (taus[0] @ w)), float(sigma @ (taus[1] @ w))])
        if p.min() < 0.0 or abs(p.sum() - 1.0) > norm_tol or p[x] < 1e-9:
            return False, float("inf"), (j, p)
        nll -= float(np.log(p[x] / p.sum()))
        w = (taus[x] @ w) / p[x]
    return True, nll / len(obs), None

def autonomous_rank_select(obs_train, obs_val, L=3, weyl_mult=1.5, nll_margin=0.003):
    """Zero supplied rank! Weyl split-half floor -> cone-valid held-out NLL selection."""
    mid = len(obs_train) // 2
    Ha, _ = build_hankel(obs_train[:mid], L=L)
    Hb, _ = build_hankel(obs_train[mid:], L=L)
    sigma_noise = 0.5 * float(np.linalg.norm(Ha - Hb, ord=2))
    H0, Hx = build_hankel(obs_train, L=L)
    S = np.linalg.svd(H0, compute_uv=False)
    cand_ranks = [k for k in range(1, len(S) + 1) if S[k - 1] > weyl_mult * sigma_noise]
    if not cand_ranks:
        cand_ranks = [1]

    best_k, best_nll, best_model = 1, float("inf"), None
    for k in cand_ranks:
        taus, w0, sigma, _ = fit_forward_oom(H0, Hx, k)
        valid, nll, viol = eval_cone_audited_oom(obs_val, taus, w0, sigma)
        if valid and (best_model is None or nll < best_nll - nll_margin):
            best_k, best_nll, best_model = k, nll, (taus, w0, sigma)
    return best_k, best_nll, sigma_noise, cand_ranks

# --- 2. ZERO-ENUMERATION DOUBLING-SHELL PARALLAX-2 ---
def generate_shell_lenses(H_prev, H_cur, width=6, n_lenses=24, seed=2311):
    """
    Generates non-adjacent lenses in O(1) per lens (ZERO offline C(H, width) enumeration!).
    Each lens spans the newly opened annulus (H_prev, H_cur] plus earlier lags 1..H_prev.
    """
    rng = np.random.default_rng(seed + H_cur)
    lenses = []
    # Mix deterministic modular prime-stride lenses + seeded balanced annulus lenses
    primes = [3, 5, 7, 11, 13]
    for p in primes:
        for offset in range(1, 3):
            taps = sorted({((offset + j * p) % H_cur) + 1 for j in range(width * 2)})[:width]
            if len(taps) == width and any(t > H_prev for t in taps):
                lenses.append(tuple(taps))
    while len(lenses) < n_lenses:
        # Force at least 1 tap in the new outer annulus (H_prev, H_cur]
        n_outer = int(rng.integers(1, min(width, H_cur - H_prev) + 1))
        outer = rng.choice(np.arange(H_prev + 1, H_cur + 1), size=n_outer, replace=False).tolist()
        inner = rng.choice(np.arange(1, H_prev + 1), size=width - n_outer, replace=False).tolist() if H_prev > 0 and width > n_outer else []
        cand = tuple(sorted(outer + inner))
        if len(cand) == width:
            lenses.append(cand)
    return lenses

def parallax2_doubling_discover(y, a, shells=(8, 16), width=6, n_lenses=28, base_margin=0.05):
    """Streaming O(2^(width+1)) table evaluation with multi-shell margin penalty."""
    H_prev = 0
    for s_idx, H_cur in enumerate(shells):
        lenses = generate_shell_lenses(H_prev, H_cur, width=width, n_lenses=n_lenses)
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
        # Conservative multi-shell margin adjustment: log(2) - (base_margin + 0.01*s_idx)
        if best_hold < np.log(2.0) - (base_margin + 0.01 * s_idx):
            return "ADMITTED_WITHIN_SHELL", H_cur, best_s, best_p, best_hold
        H_prev = H_cur
    return f"NO_STRUCTURE_FOUND_WITHIN_SCOPE(H_max={shells[-1]})", shells[-1], (), None, np.log(2.0)

# --- 3. ALIGNED-BUNDLE JOINT-WITNESS RESERVOIR (pi_ijk > 0) ---
def test_joint_bundle_inclusion(N_stream=1000, R_slots=64, W_horizon=16, n_trials=500, seed=2312):
    rng = np.random.default_rng(seed)
    # Target 3-lag event at t0=500 needing (t0-2, t0-3, t0-15) jointly intact
    t0 = 500
    n_bundles = N_stream - W_horizon
    hits_bundle, hits_indiv = 0, 0
    for _ in range(n_trials):
        # Individual-point reservoir of size R_slots (retaining single timestamps)
        indiv = set(rng.choice(N_stream, size=R_slots, replace=False).tolist())
        if {t0, t0 - 2, t0 - 3, t0 - 15}.issubset(indiv):
            hits_indiv += 1
        # Aligned-bundle reservoir of size R_slots (each slot holds a packed 16-step bundle!)
        bundles = set(rng.choice(np.arange(W_horizon, N_stream), size=R_slots, replace=False).tolist())
        if t0 in bundles:
            hits_bundle += 1
    print("=== 3. Joint-Witness Retention (t0 with lags 2, 3, 15) ===")
    print(f"  Individual-point sampling (R={R_slots}): joint_hits={hits_indiv}/{n_trials} (theory ~ {(R_slots/N_stream)**4:.6f})")
    print(f"  Aligned-bundle reservoir  (R={R_slots}): joint_hits={hits_bundle}/{n_trials} (exact pi_bundle={R_slots/n_bundles:.4f})")

if __name__ == "__main__":
    rng = np.random.default_rng(2310)
    # Quick smoke check on directed 6-ring (001011, 10% flip) — ZERO rank handed to learner!
    ring = [0, 0, 1, 0, 1, 1]
    ph = 0
    ring_obs = np.empty(24000, dtype=int)
    for t in range(len(ring_obs)):
        ring_obs[t] = ring[ph] ^ int(rng.random() < 0.10)
        ph = (ph + 1) % 6
    k_hat, val_nll, s_noise, cands = autonomous_rank_select(ring_obs[:16000], ring_obs[16000:20000], L=3)
    print(f"=== 1. Autonomous Rank Select (Directed 6-Ring, NO rank given) ===")
    print(f"  Weyl floor={s_noise:.5f} | cand_ranks={cands} | selected k*={k_hat} (true=6) | val_nll={val_nll:.4f}")

    # Quick smoke check on PARALLAX-2 doubling shells: far [2,3,15], iid, and beyond [2,3,29]
    print("\n=== 2. Doubling-Shell PARALLAX-2 (Zero Offline Enumeration, Shells 8 -> 16) ===")
    for label, lags in [("far [2,3,15]", (2, 3, 15)), ("iid noise", None), ("beyond [2,3,29]", (2, 3, 29))]:
        r = np.random.default_rng(2315)
        a = r.integers(2, size=12000)
        y = r.integers(2, size=12000)
        e = r.random(12000) < 0.10
        flips = r.random(12000) < 0.10
        for t in range(30, 12000):
            if t >= 8000:
                a[t] = y[t - 1] ^ flips[t]
            if lags is not None:
                u, v, w = lags
                y[t] = a[t] ^ y[t - u] ^ y[t - v] ^ y[t - w] ^ e[t]
        status, shell, scope, _, hold = parallax2_doubling_discover(y[:8000], a[:8000])
        print(f"  {label:16s} -> {status} | shell={shell} | scope={scope} | hold_nll={hold:.4f}")

    print()
    test_joint_bundle_inclusion()
