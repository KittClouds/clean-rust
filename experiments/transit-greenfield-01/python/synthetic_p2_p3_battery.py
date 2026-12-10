"""Independent Phase VIII reproduction & extension of Pass II (P2-01..P2-05) and Pass III (P3-01..P3-04) in Python + verification."""
import json
import math
import time
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def ortho(cols: int, rows: int, rng: np.random.Generator) -> np.ndarray:
    a = rng.standard_normal((cols, rows))
    q, _ = np.linalg.qr(a)
    return q  # cols x rows orthonormal cols


def p2_01_heterogeneous_4hop(rng: np.random.Generator) -> dict:
    # 4-hop dims 48 -> 64 -> 40 -> 56 -> 48, ranks 8, 12, 6, 10 with station-notch orthogonality
    dims = [48, 64, 40, 56, 48]
    ranks = [8, 12, 6, 10]
    hops = []
    # Keep last output orthogonal basis & align next input strictly orthogonal for 0 notch!
    prev_u = None
    notches = []
    for h in range(4):
        d_in, d_out, r = dims[h], dims[h + 1], ranks[h]
        if prev_u is None:
            V = ortho(d_in, r, rng)
        else:
            # Make V completely orthogonal to prev_u -> station notch vanishes
            Q_all = ortho(d_in, prev_u.shape[1] + r, rng)
            # Explicitly project out prev_u
            M_rand = rng.standard_normal((d_in, r))
            M_rand = M_rand - prev_u @ (prev_u.T @ M_rand)
            V, _ = np.linalg.qr(M_rand)
        U = ortho(d_out, r, rng)
        sig = np.linspace(0.95, 0.45, r)
        if prev_u is not None:
            notches.append(float(np.linalg.norm(V.T @ prev_u)))
        prev_u = U
        hops.append((U, sig, V))
    # Compiled M_pi when all notches vanish == 0 vs non-orthogonal aligned compiled path
    M_zero = np.eye(dims[0])
    for U, sig, V in hops:
        M_zero = (U * sig) @ V.T @ M_zero
    max_notch_zero = max(notches)
    compiled_zero_norm = float(np.linalg.norm(M_zero))

    # Non-zero aligned path: B_{i} and A_{i+1} share subspace, check endpoint Gramian & compiled path match!
    G_in = np.diag(np.linspace(1.5, 0.5, dims[0]))
    G_out = np.diag(np.linspace(1.2, 0.6, dims[-1]))
    Ms = [ortho(dims[h + 1], ranks[h], rng) @ np.diag(np.linspace(0.9, 0.4, ranks[h])) @ ortho(dims[h], ranks[h], rng).T for h in range(4)]
    M_comp = Ms[3] @ Ms[2] @ Ms[1] @ Ms[0]
    # Endpoint spec G_out^{1/2} M_comp G_in^{1/2} vs Gramian propagation X_next = M X M^T
    G_in_sqrt = np.diag(np.sqrt(np.diag(G_in)))
    G_out_sqrt = np.diag(np.sqrt(np.diag(G_out)))
    _, s_left, _ = np.linalg.svd(G_out_sqrt @ M_comp @ G_in_sqrt)
    Cov_out = G_out_sqrt @ (M_comp @ G_in @ M_comp.T) @ G_out_sqrt
    ev_cov = np.sqrt(np.sort(np.maximum(np.linalg.eigvalsh(Cov_out), 0.0))[::-1])
    spec_err = float(np.max(np.abs(s_left[:len(ev_cov)] - ev_cov[:len(s_left)])))

    return {
        "station_notch_max": max_notch_zero,
        "compiled_orthogonal_norm": compiled_zero_norm,
        "endpoint_spectrum_parity_err": spec_err,
    }


def p2_02_cone_axis_notch(rng: np.random.Generator) -> dict:
    # 1024 vectors x 768D inside tight cone around axis mu
    n, d = 1024, 768
    mu = np.zeros(d)
    mu[0] = 1.0
    Z = rng.standard_normal((n, d)) * 0.15
    Z[:, 0] = 0.0
    Y = mu + Z
    Y = Y / np.linalg.norm(Y, axis=1, keepdims=True)
    # 1) Cone-inclusive 16D channel containing mu
    Q = ortho(d, 32, rng)
    # Replace col 0 with mu, orthonormalize
    B_inc = np.column_stack([mu, Q[:, :15]])
    B_inc, _ = np.linalg.qr(B_inc)
    # Remove mu explicitly for cone-orthogonal channel B_orth
    B_orth_raw = Q[:, 16:32] - np.outer(mu, mu @ Q[:, 16:32])
    B_orth, _ = np.linalg.qr(B_orth_raw)

    e_inc_loss = float(np.mean(np.sum((Y @ B_inc) ** 2, axis=1)))
    e_orth_loss = float(np.mean(np.sum((Y @ B_orth) ** 2, axis=1)))
    # Energy preserved after projecting out B (and keeping centered covariance fraction):
    # More specifically, fraction of centered variance surviving station notch I - B B^T:
    Yc = Y - Y.mean(0, keepdims=True)
    tot_c = float(np.sum(Yc ** 2))
    surv_inc = float(np.sum((Yc - (Yc @ B_inc) @ B_inc.T) ** 2)) / tot_c
    surv_orth = float(np.sum((Yc - (Yc @ B_orth) @ B_orth.T) ** 2)) / tot_c
    # Global uncentered residual after notch vs orthogonal
    unc_surv_inc = float(np.mean(np.sum((Y - (Y @ B_inc) @ B_inc.T) ** 2, axis=1)))
    unc_surv_orth = float(np.mean(np.sum((Y - (Y @ B_orth) @ B_orth.T) ** 2, axis=1)))
    return {
        "uncentered_energy_surviving_cone_inclusive_notch": unc_surv_inc,
        "uncentered_energy_surviving_cone_orthogonal_notch": unc_surv_orth,
        "centered_energy_surviving_cone_inclusive": surv_inc,
        "centered_energy_surviving_cone_orthogonal": surv_orth,
    }


def p2_03_cca_vs_svd(rng: np.random.Generator) -> dict:
    # Topic subspace (large variance 8.0, low cross-corr) + relational signal (small var 0.25, corr 0.90) + noise
    n, d = 1500, 32
    Q = ortho(d, d, rng)
    U_top, U_rel = Q[:, :4], Q[:, 4:8]
    z_top_x = rng.standard_normal((n, 4)) * 3.0
    z_top_y = rng.standard_normal((n, 4)) * 3.0
    z_rel = rng.standard_normal((n, 4)) * 0.5
    rho = 0.90
    X = z_top_x @ U_top.T + z_rel @ U_rel.T + rng.standard_normal((n, d)) * 0.15
    Y = z_top_y @ U_top.T + (rho * z_rel + math.sqrt(1 - rho * rho) * rng.standard_normal((n, 4))) @ U_rel.T + rng.standard_normal((n, d)) * 0.15

    # SVD of X captures topic first; relational energy fraction in top-4 SVD of X:
    _, _, Vt = np.linalg.svd(X - X.mean(0), full_matrices=False)
    svd_rel_capture = float(np.linalg.norm(Vt[:4] @ U_rel, "fro") ** 2 / 4.0)

    # Regularized CCA
    Xc = X - X.mean(0)
    Yc = Y - Y.mean(0)
    Cxx = (Xc.T @ Xc) / n + 1e-3 * np.eye(d)
    Cyy = (Yc.T @ Yc) / n + 1e-3 * np.eye(d)
    Cxy = (Xc.T @ Yc) / n
    ex, Vx = np.linalg.eigh(Cxx)
    ey, Vy = np.linalg.eigh(Cyy)
    ix = Vx @ np.diag(1.0 / np.sqrt(ex)) @ Vx.T
    iy = Vy @ np.diag(1.0 / np.sqrt(ey)) @ Vy.T
    U_c, s_c, _ = np.linalg.svd(ix @ Cxy @ iy)
    # Canonical input weights in original coords: Wx = ix @ U_c[:, :4] (orthonormalized)
    Wx, _ = np.linalg.qr(ix @ U_c[:, :4])
    cca_rel_capture = float(np.linalg.norm(Wx.T @ U_rel, "fro") ** 2 / 4.0)
    return {
        "cca_top4_corrs": [float(v) for v in s_c[:4]],
        "svd_top4_relational_subspace_capture": svd_rel_capture,
        "cca_top4_relational_subspace_capture": cca_rel_capture,
    }


def p2_04_gramian_and_complementarity(rng: np.random.Generator) -> dict:
    # Two complementary, cancelling, identical, weak-complement paths under noise trials
    d = 8
    Q = ortho(d, d, rng)
    H1 = Q[:, :3].T
    H2_comp = Q[:, 3:6].T
    H2_same = H1.copy()
    H2_cancel = -H1.copy()
    H2_weak = 0.9 * H1 + 0.2 * H2_comp

    # Task L = sum_i e_{3+i} in H2_comp subspace
    L = Q[:, 3:5].T
    res = {}
    for name, H2 in (("complementary", H2_comp), ("same_output", H2_same), ("cancelling", H2_cancel), ("weak_comp", H2_weak)):
        H_stack = np.vstack([H1, H2])
        G = H_stack.T @ H_stack + 1e-9 * np.eye(d)
        mse = float(np.trace(L @ np.linalg.inv(G) @ L.T))
        # Direct projection task residual ||L (I - H^+ H)||_F
        P_obs = np.linalg.pinv(H_stack) @ H_stack
        null_res = float(np.linalg.norm(L @ (np.eye(d) - P_obs)))
        # Disagreement vs sum sensitivity under 4096 additive noise trials
        # For (H1+H2)/2 cancellation test when computing average vs difference:
        errs = []
        for _ in range(512):
            x = rng.standard_normal(d)
            y1 = H1 @ x + rng.standard_normal(3) * 0.1
            y2 = H2 @ x + rng.standard_normal(3) * 0.1
            H_st = np.vstack([H1, H2])
            x_hat = np.linalg.lstsq(H_st, np.concatenate([y1, y2]), rcond=1e-6)[0]
            errs.append(float(np.linalg.norm(L @ (x_hat - x)) ** 2))
        res[name] = {"task_null_residual": null_res, "empirical_mse_L": float(np.mean(errs)), "gramian_mse_proxy": mse}
    return res


def p2_05_region_split_vs_sphere(rng: np.random.Generator) -> dict:
    n, d, r = 4096, 768, 8
    anchor = np.zeros(d)
    anchor[0] = 1.0
    Vk = ortho(d, r, rng)
    # 1) Low-rank cluster
    Z = rng.standard_normal((n, r)) @ Vk.T * 0.18 + rng.standard_normal((n, d)) * 0.008
    X_lr = anchor + Z
    X_lr /= np.linalg.norm(X_lr, axis=1, keepdims=True)
    # 2) Diffuse cluster
    X_df = anchor + rng.standard_normal((n, d)) * 0.025
    X_df /= np.linalg.norm(X_df, axis=1, keepdims=True)

    out = {}
    for cname, X in (("low_rank", X_lr), ("diffuse", X_df)):
        mean_v = X.mean(0)
        mu = mean_v / np.linalg.norm(mean_v)
        r_cos = float(np.min(X @ mu))
        r_sin = math.sqrt(max(0.0, 1.0 - r_cos * r_cos))
        Xc = X - mean_v
        ev, eigvecs = np.linalg.eigh(Xc.T @ Xc)
        V = eigvecs[:, ::-1][:, :r]
        proj = Xc @ V
        ortho_v = Xc - proj @ V.T
        rho_in = float(np.max(np.linalg.norm(proj, axis=1)))
        rho_perp = float(np.max(np.linalg.norm(ortho_v, axis=1)))

        Qs = rng.standard_normal((512, d))
        Qs /= np.linalg.norm(Qs, axis=1, keepdims=True)
        q_mu = Qs @ mu
        u_sph = np.minimum(1.0, q_mu * r_cos + np.sqrt(np.maximum(0.0, 1.0 - q_mu ** 2)) * r_sin)
        q_in = np.linalg.norm(Qs @ V, axis=1)
        q_perp = np.sqrt(np.maximum(0.0, 1.0 - q_in ** 2))
        u_spl = np.minimum(1.0, Qs @ mean_v + rho_in * q_in + rho_perp * q_perp)
        true_max = np.max(Qs @ X.T, axis=1)
        viol = int(np.sum(true_max > np.minimum(u_sph, u_spl) + 1e-6))
        split_win = float(np.mean(u_spl < u_sph - 1e-4))
        out[cname] = {"violations": viol, "split_beats_sphere_rate": split_win, "mean_sph": float(u_sph.mean()), "mean_spl": float(u_spl.mean())}
    return out


def p3_01_shared_trunk_fisher(rng: np.random.Generator) -> dict:
    # Shared upstream trunk noise cov sigma_t^2 = 0.5, leaf noise = 0.25 for K=1..32
    s_t2, s_l2 = 0.5, 0.25
    saturation = {}
    for K in (1, 2, 4, 8, 16, 32):
        Sigma = np.full((K, K), s_t2) + s_l2 * np.eye(K)
        ones = np.ones((K, 1))
        J_true = float((ones.T @ np.linalg.inv(Sigma) @ ones)[0, 0])
        J_naive = float(K / (s_t2 + s_l2))
        saturation[str(K)] = {"J_true_gls": J_true, "J_naive_indep": J_naive}
    # 20,000 Monte Carlo coverage calibration at K=16, dim=2
    K, d = 16, 2
    cov_t = s_t2 * np.eye(d)
    cov_l = s_l2 * np.eye(d)
    # Prior N(0, I_2), joint blocks of 2x2:
    Sigma_big = np.kron(np.full((K, K), s_t2), np.eye(d)) + np.kron(np.eye(K), cov_l)
    H_big = np.vstack([np.eye(d) for _ in range(K)])
    J_post = np.eye(d) + H_big.T @ np.linalg.inv(Sigma_big) @ H_big
    J_naive_post = np.eye(d) + K * np.linalg.inv(cov_t + cov_l)

    n_mc = 20000
    x_true = rng.standard_normal((n_mc, d))
    e_trunk = rng.standard_normal((n_mc, d)) * math.sqrt(s_t2)
    e_leaf = rng.standard_normal((n_mc, K, d)) * math.sqrt(s_l2)
    y = x_true[:, None, :] + e_trunk[:, None, :] + e_leaf
    y_flat = y.reshape(n_mc, K * d)

    # GLS posterior mean & naive mean:
    W_gls = np.linalg.solve(J_post, H_big.T @ np.linalg.inv(Sigma_big))  # d x Kd
    W_naive = np.linalg.solve(J_naive_post, np.hstack([np.linalg.inv(cov_t + cov_l) for _ in range(K)]))
    x_hat_gls = y_flat @ W_gls.T
    x_hat_naive = y_flat @ W_naive.T

    # 95% chi2_2 threshold = 5.9914645
    chi2_thr = 5.9914645
    err_gls = x_hat_gls - x_true
    q_gls = np.sum((err_gls @ J_post) * err_gls, axis=1)
    err_naive = x_hat_naive - x_true
    q_naive = np.sum((err_naive @ J_naive_post) * err_naive, axis=1)
    return {
        "saturation": saturation,
        "mc_20k_true_gls_coverage_95": float(np.mean(q_gls <= chi2_thr)),
        "mc_20k_naive_coverage_95": float(np.mean(q_naive <= chi2_thr)),
    }


def p3_02_to_p3_04(rng: np.random.Generator) -> dict:
    # P3-03: non-submodular correlated prior / target MSE gain
    alpha = 1.0
    Sigma0 = np.array([[1.0, 0.85], [0.85, 1.0]])
    Prec0 = np.linalg.inv(Sigma0)
    # Task L = [1, -1] (difference estimation!): observing only x0 reduces MSE(x0-x1) modestly,
    # then adding x1 reduces MSE(x0-x1) SUPERADDITIVELY? Let's test exact non-submodular pair!
    L = np.array([[1.0, -1.0]])
    Z1 = np.array([[1.0, 0.0]]) / 0.2
    Z2 = np.array([[0.0, 1.0]]) / 0.2
    mse0 = float((L @ Sigma0 @ L.T)[0, 0])
    # Wait: for correlated prior with positive off-diag +0.85 or negative -0.85 and task L=[1, 1]:
    Sigma_ns = np.array([[1.0, -0.9], [-0.9, 1.0]])
    P_ns = np.linalg.inv(Sigma_ns)
    L_sum = np.array([[1.0, 1.0]])  # weakly uncertain at prior because negatively correlated, wait:
    # Even cleaner: x_2 noise + sum: Z1 observes x1 + x2 + n, Z2 observes x1 - x2 + n -> L=[1,0] sees large boost on 2nd!
    Sigma_ns = np.eye(2)
    Z_a = np.array([[1.0, 10.0]])
    Z_b = np.array([[1.0, -10.0]])
    L_targ = np.array([[1.0, 0.0]])
    m0 = float((L_targ @ Sigma_ns @ L_targ.T)[0, 0])
    m1 = float((L_targ @ np.linalg.inv(Sigma_ns + Z_a.T @ Z_a) @ L_targ.T)[0, 0])
    m12 = float((L_targ @ np.linalg.inv(Sigma_ns + Z_a.T @ Z_a + Z_b.T @ Z_b) @ L_targ.T)[0, 0])
    gain_only_a = m0 - m1
    gain_marginal_b = m1 - m12

    # P3-04: 80 random 6D, 8-candidate, budget-5 subset selection benchmark vs exhaustive
    ratios = []
    exact_matches = 0
    for _ in range(80):
        d, n_c, B = 6, 8, 5.0
        P0 = np.eye(d)
        _, ld0 = np.linalg.slogdet(P0)
        cands = []
        for _ in range(n_c):
            c = 0.8 + 1.4 * float(rng.random())
            Z = ortho(d, 2, rng).T * (0.6 + 1.5 * float(rng.random()))
            cands.append((c, Z.T @ Z))
        # Greedy by Delta I / cost
        J = P0.copy()
        used, cost = set(), 0.0
        _, cur_ld = np.linalg.slogdet(J)
        while True:
            best_i, best_r = None, 0.0
            for idx, (c, G) in enumerate(cands):
                if idx in used or cost + c > B + 1e-12:
                    continue
                _, nld = np.linalg.slogdet(J + G)
                r = max(0.0, 0.5 * (nld - cur_ld)) / c
                if r > best_r:
                    best_r, best_i = r, idx
            if best_i is None:
                break
            used.add(best_i)
            cost += cands[best_i][0]
            J = J + cands[best_i][1]
            _, cur_ld = np.linalg.slogdet(J)
        mi_greedy = 0.5 * (cur_ld - ld0)
        mi_opt = 0.0
        for mask in range(1 << n_c):
            cc = sum(cands[i][0] for i in range(n_c) if (mask >> i) & 1)
            if cc <= B + 1e-12:
                JJ = P0 + sum((cands[i][1] for i in range(n_c) if (mask >> i) & 1), np.zeros((d, d)))
                _, ld = np.linalg.slogdet(JJ)
                mi_opt = max(mi_opt, 0.5 * (ld - ld0))
        ratios.append(mi_greedy / max(mi_opt, 1e-12))
        if abs(mi_greedy - mi_opt) < 1e-9:
            exact_matches += 1

    return {
        "p3_03_non_submodular_target_mse_gains": {
            "m0": m0,
            "first_probe_gain": gain_only_a,
            "second_partner_marginal_gain": gain_marginal_b,
            "is_supermodular": gain_marginal_b > gain_only_a * 5.0,
        },
        "p3_04_budgeted_80_trials": {
            "mean_greedy_to_opt_ratio": float(np.mean(ratios)),
            "min_greedy_to_opt_ratio": float(np.min(ratios)),
            "exact_opt_matches": f"{exact_matches}/80",
        },
    }


def main():
    t0 = time.perf_counter()
    rng = np.random.default_rng(20261210)
    out = {
        "p2_01": p2_01_heterogeneous_4hop(rng),
        "p2_02": p2_02_cone_axis_notch(rng),
        "p2_03": p2_03_cca_vs_svd(rng),
        "p2_04": p2_04_gramian_and_complementarity(rng),
        "p2_05": p2_05_region_split_vs_sphere(rng),
        "p3_01": p3_01_shared_trunk_fisher(rng),
        "p3_03_p3_04": p3_02_to_p3_04(rng),
        "elapsed_s": round(time.perf_counter() - t0, 3),
    }
    p = ARTIFACTS / "synthetic_p2_p3_battery.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Wrote {p} in {out['elapsed_s']}s")
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
