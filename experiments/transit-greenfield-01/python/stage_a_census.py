"""Stage A: First Reality Contact - Dispersion, Channel Spectroscopy, Differential Log-Map, Station Notch & Compiled Spectra."""
import json
import math
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)
GF1_DATA = ROOT.parent / "orbital-greenfield-01" / "data"
GF2_DATA = ROOT.parent / "orbital-greenfield-02" / "data"


def l2_norm(x: np.ndarray, axis: int = -1, eps: float = 1e-12) -> np.ndarray:
    n = np.linalg.norm(x, axis=axis, keepdims=True)
    return x / np.maximum(n, eps)


def load_f32_matrix(path: Path, n: int, d: int) -> np.ndarray:
    arr = np.fromfile(path, dtype=np.float32).reshape(n, d).astype(np.float64)
    return l2_norm(arr)


def effective_rank(evals: np.ndarray) -> float:
    ev = np.maximum(evals, 0.0)
    s1 = float(ev.sum())
    s2 = float((ev ** 2).sum())
    if s2 <= 1e-18:
        return 0.0
    return (s1 * s1) / s2


def dispersion_stats(X: np.ndarray, name: str, rng: np.random.Generator) -> dict:
    n, d = X.shape
    mean_v = X.mean(axis=0)
    R = float(np.linalg.norm(mean_v))
    mu = mean_v / max(R, 1e-12)
    dots = np.clip(X @ mu, -1.0, 1.0)
    angs = np.arccos(dots)
    sigma_chord = float(math.sqrt(max(0.0, 2.0 * (1.0 - R))))

    # Uncentered and centered covariance spectra (exact via Gram/Cov eigh — avoids slow N x d SVD)
    Xc = X - mean_v
    if n <= d:
        gram_u = (X @ X.T) / max(n, 1)
        gram_c = (Xc @ Xc.T) / max(n, 1)
        ev_u = np.sort(np.maximum(np.linalg.eigvalsh(gram_u), 0.0))[::-1]
        vals_c, vecs_c = np.linalg.eigh(gram_c)
        order = np.argsort(vals_c)[::-1]
        ev_c = np.maximum(vals_c[order], 0.0)
        # Convert left eigenvectors to right singular vectors V_k (d x k)
        pos = ev_c > 1e-12
        vt_c = np.zeros((min(64, n), d))
        kk_max = min(64, int(pos.sum()))
        if kk_max > 0:
            U_k = vecs_c[:, order[:kk_max]]
            vt_c[:kk_max] = l2_norm((Xc.T @ U_k).T)
        s_c = np.sqrt(ev_c * max(n, 1))
    else:
        cov_u = (X.T @ X) / max(n, 1)
        cov_c = (Xc.T @ Xc) / max(n, 1)
        ev_u = np.sort(np.maximum(np.linalg.eigvalsh(cov_u), 0.0))[::-1]
        vals_c, vecs_c = np.linalg.eigh(cov_c)
        order = np.argsort(vals_c)[::-1]
        ev_c = np.maximum(vals_c[order], 0.0)
        vt_c = vecs_c[:, order[:64]].T
        s_c = np.sqrt(ev_c * max(n, 1))

    tot_c = float((s_c ** 2).sum()) + 1e-12
    sub_e = {}
    for k in (1, 4, 8, 16, 32, 64):
        kk = min(k, len(s_c))
        sub_e[f"k{k}"] = float((s_c[:kk] ** 2).sum() / tot_c)

    # Local subspace residual radius vs sphere cap radius for k=4, 8
    split_Radii = {}
    for k in (4, 8, 16):
        kk = min(k, vt_c.shape[0])
        Vk = vt_c[:kk].T  # d x k
        proj_c = Xc @ Vk  # n x k
        ortho = Xc - proj_c @ Vk.T
        ortho_norms = np.linalg.norm(ortho, axis=1)
        in_norms = np.linalg.norm(proj_c, axis=1)
        split_Radii[f"k{k}"] = {
            "in_subspace_rms": float(np.sqrt((in_norms ** 2).mean())),
            "ortho_rms": float(np.sqrt((ortho_norms ** 2).mean())),
            "ortho_p95": float(np.quantile(ortho_norms, 0.95)),
            "ortho_max": float(ortho_norms.max()),
        }

    # Global empirical geodesic radius and cap radius
    return {
        "name": name,
        "n": int(n),
        "d": int(d),
        "resultant_R": R,
        "sigma_chord": sigma_chord,
        "angle_mean_rad": float(angs.mean()),
        "angle_p50_rad": float(np.quantile(angs, 0.50)),
        "angle_p95_rad": float(np.quantile(angs, 0.95)),
        "angle_max_rad": float(angs.max()),
        "min_dot_mu": float(dots.min()),
        "uncentered_eff_rank": effective_rank(ev_u),
        "centered_eff_rank": effective_rank(ev_c),
        "centered_energy_captured": sub_e,
        "local_pca_radii": split_Radii,
    }


def ridge_linear(X: np.ndarray, Y: np.ndarray, lam: float) -> np.ndarray:
    """Returns M of shape (dy, dx) predicting Y ~ X @ M.T."""
    n, dx = X.shape
    cov = X.T @ X + lam * np.eye(dx)
    cross = X.T @ Y
    W = np.linalg.solve(cov, cross)  # dx x dy
    return W.T


def cca_map(X: np.ndarray, Y: np.ndarray, k: int, reg: float = 1e-2) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Regularized CCA on already-centered X, Y. Returns (mx, my, M_cca (dy, dx), corrs[:k])."""
    n, dx = X.shape
    dy = Y.shape[1]
    Cxx = (X.T @ X) / max(n, 1) + reg * np.eye(dx)
    Cyy = (Y.T @ Y) / max(n, 1) + reg * np.eye(dy)
    Cxy = (X.T @ Y) / max(n, 1)

    ex, Vx = np.linalg.eigh(Cxx)
    ey, Vy = np.linalg.eigh(Cyy)
    inv_sqrt_x = Vx @ np.diag(1.0 / np.sqrt(np.maximum(ex, 1e-9))) @ Vx.T
    inv_sqrt_y = Vy @ np.diag(1.0 / np.sqrt(np.maximum(ey, 1e-9))) @ Vy.T
    sqrt_y = Vy @ np.diag(np.sqrt(np.maximum(ey, 1e-9))) @ Vy.T

    K = inv_sqrt_x @ Cxy @ inv_sqrt_y
    U, s, Vt = np.linalg.svd(K, full_matrices=False)
    kk = min(k, len(s))
    # Predict Y_centered from X_centered via CCA low-rank projection: Y_hat = X @ inv_sqrt_x @ U_k @ diag(s_k) @ Vt_k @ sqrt_y
    W = inv_sqrt_x @ U[:, :kk] @ np.diag(s[:kk]) @ Vt[:kk, :] @ sqrt_y
    return W.T, s[:min(16, len(s))]


def rrr_map(Xc: np.ndarray, Yc: np.ndarray, k: int, lam: float = 1.0) -> tuple[np.ndarray, np.ndarray]:
    """Reduced-Rank Regression on centered Xc, Yc. Returns (M_rrr (dy, dx), top_sv)."""
    M_ridge = ridge_linear(Xc, Yc, lam)  # dy x dx
    Y_hat = Xc @ M_ridge.T  # n x dy
    _, s, Vt = np.linalg.svd(Y_hat, full_matrices=False)
    kk = min(k, Vt.shape[0])
    P = Vt[:kk].T @ Vt[:kk]  # dy x dy
    return P @ M_ridge, s[:min(16, len(s))]


def eval_predictions(Y_hat: np.ndarray, Y_true: np.ndarray, Y_pool: np.ndarray, true_idx_in_pool: np.ndarray | None) -> dict:
    Y_hat_n = l2_norm(Y_hat)
    pair_cos = np.sum(Y_hat_n * Y_true, axis=1)
    y_mean = Y_true.mean(axis=0, keepdims=True)
    ss_res = float(np.sum((Y_true - Y_hat) ** 2))
    ss_tot = float(np.sum((Y_true - y_mean) ** 2)) + 1e-12
    r2_euclid = 1.0 - ss_res / ss_tot
    out = {
        "cos_mean": float(pair_cos.mean()),
        "cos_p50": float(np.quantile(pair_cos, 0.50)),
        "cos_p90": float(np.quantile(pair_cos, 0.90)),
        "r2_euclid": float(r2_euclid),
    }
    if true_idx_in_pool is not None and len(Y_pool) > 0:
        # Cosine retrieval over target pool (exclude self if passed? For cross-node we compare directly)
        # Compute in chunks if needed
        sims = Y_hat_n @ Y_pool.T
        n_q = sims.shape[0]
        true_sims = sims[np.arange(n_q), true_idx_in_pool]
        ranks = (sims > true_sims[:, None]).sum(axis=1) + 1
        out["r1"] = float((ranks <= 1).mean())
        out["r5"] = float((ranks <= 5).mean())
        out["r10"] = float((ranks <= 10).mean())
        out["mrr"] = float((1.0 / ranks).mean())
    return out


def analyze_channel(
    name: str,
    X: np.ndarray,
    Y: np.ndarray,
    u_ids: np.ndarray,
    v_ids: np.ndarray,
    group_ids: list[str],
    Y_pool: np.ndarray,
    n_nulls: int = 5,
    seed: int = 42,
) -> dict:
    """Strict group-disjoint (doc_id / entity / campaign) split + 8 spectral methods + group-matched permutation nulls."""
    rng = np.random.default_rng(seed)
    n_pairs = len(u_ids)
    uniq_groups = sorted(set(group_ids))
    perm_groups = rng.permutation(len(uniq_groups))
    n_tr_g = max(1, int(0.6 * len(uniq_groups)))
    tr_g_set = {uniq_groups[i] for i in perm_groups[:n_tr_g]}

    tr_mask = np.array([group_ids[i] in tr_g_set for i in range(n_pairs)])
    te_mask = ~tr_mask
    if tr_mask.sum() < 12 or te_mask.sum() < 8:
        # Fallback to index split if too few groups, and record it honestly!
        idx = rng.permutation(n_pairs)
        cut = int(0.6 * n_pairs)
        tr_mask = np.zeros(n_pairs, dtype=bool)
        tr_mask[idx[:cut]] = True
        te_mask = ~tr_mask
        split_mode = "pair_random_fallback"
    else:
        split_mode = "group_disjoint_60_40"

    X_tr, Y_tr = X[u_ids[tr_mask]], Y[v_ids[tr_mask]]
    X_te, Y_te = X[u_ids[te_mask]], Y[v_ids[te_mask]]
    v_te = v_ids[te_mask]

    mx = X_tr.mean(axis=0, keepdims=True)
    my = Y_tr.mean(axis=0, keepdims=True)
    Xc_tr, Yc_tr = X_tr - mx, Y_tr - my
    Xc_te = X_te - mx
    dx, dy = X.shape[1], Y.shape[1]

    # Best ridge lambda on train 5-fold (fast SVD or split)
    lam_grid = (0.1, 1.0, 5.0, 20.0, 100.0)
    best_lam = 5.0
    sub_cut = int(0.8 * len(X_tr))
    if sub_cut >= 8 and len(X_tr) - sub_cut >= 4:
        best_val = -1e9
        for lam in lam_grid:
            M_tmp = ridge_linear(Xc_tr[:sub_cut], Yc_tr[:sub_cut], lam)
            pred_v = my + Xc_tr[sub_cut:] @ M_tmp.T
            c_v = float(np.sum(l2_norm(pred_v) * Y_tr[sub_cut:], axis=1).mean())
            if c_v > best_val:
                best_val = c_v
                best_lam = lam

    methods = {}

    # 1. Identity (if same dim) or Target Centroid baseline
    if dx == dy:
        methods["identity_x"] = eval_predictions(X_te, Y_te, Y_pool, v_te)
        diff_mean = (Y_tr - X_tr).mean(axis=0, keepdims=True)
        methods["mean_offset"] = eval_predictions(X_te + diff_mean, Y_te, Y_pool, v_te)
    methods["target_centroid"] = eval_predictions(np.repeat(my, len(X_te), axis=0), Y_te, Y_pool, v_te)

    # 2. Raw SVD / Ridge without centering + Cone-Orthogonal SVD (deflate cone centroids)
    mu_x = l2_norm(mx.ravel())
    mu_y = l2_norm(my.ravel())
    M_raw_full = ridge_linear(X_tr, Y_tr, best_lam)
    U_r, s_r, Vt_r = np.linalg.svd(M_raw_full, full_matrices=False)
    for k in (8, 16, 32):
        kk = min(k, len(s_r))
        M_rk = (U_r[:, :kk] * s_r[:kk]) @ Vt_r[:kk, :]
        methods[f"raw_ridge_k{k}"] = eval_predictions(X_te @ M_rk.T, Y_te, Y_pool, v_te)

    # Deflate cone axes
    X_orth_tr = X_tr - (X_tr @ mu_x[:, None]) * mu_x[None, :]
    Y_orth_tr = Y_tr - (Y_tr @ mu_y[:, None]) * mu_y[None, :]
    X_orth_te = X_te - (X_te @ mu_x[:, None]) * mu_x[None, :]
    M_orth = ridge_linear(X_orth_tr, Y_orth_tr, best_lam)
    U_o, s_o, Vt_o = np.linalg.svd(M_orth, full_matrices=False)
    methods["cone_orth_ridge_full"] = eval_predictions(my + X_orth_te @ M_orth.T, Y_te, Y_pool, v_te)
    for k in (8, 16, 32):
        kk = min(k, len(s_o))
        M_ok = (U_o[:, :kk] * s_o[:kk]) @ Vt_o[:kk, :]
        methods[f"cone_orth_k{k}"] = eval_predictions(my + X_orth_te @ M_ok.T, Y_te, Y_pool, v_te)

    # 3. Centered Affine Ridge + RRR (compute SVD of Y_hat ONCE!)
    M_aff = ridge_linear(Xc_tr, Yc_tr, best_lam)
    methods["affine_centered_full"] = eval_predictions(my + Xc_te @ M_aff.T, Y_te, Y_pool, v_te)
    Y_hat_aff_tr = Xc_tr @ M_aff.T
    _, s_rrr_all, vt_rrr_all = np.linalg.svd(Y_hat_aff_tr, full_matrices=False)
    M_rrr16 = M_aff
    for k in (4, 8, 16, 32):
        kk = min(k, vt_rrr_all.shape[0])
        P_r = vt_rrr_all[:kk].T @ vt_rrr_all[:kk]
        M_rrr = P_r @ M_aff
        if k == 16:
            M_rrr16 = M_rrr
        methods[f"centered_rrr_k{k}"] = eval_predictions(my + Xc_te @ M_rrr.T, Y_te, Y_pool, v_te)

    # 4. Regularized CCA (compute eigendecomposition & SVD ONCE!)
    n_ctr = len(Xc_tr)
    Cxx_c = (Xc_tr.T @ Xc_tr) / max(n_ctr, 1) + 0.05 * np.eye(dx)
    Cyy_c = (Yc_tr.T @ Yc_tr) / max(n_ctr, 1) + 0.05 * np.eye(dy)
    Cxy_c = (Xc_tr.T @ Yc_tr) / max(n_ctr, 1)
    ex_c, Vx_c = np.linalg.eigh(Cxx_c)
    ey_c, Vy_c = np.linalg.eigh(Cyy_c)
    ix_c = Vx_c @ np.diag(1.0 / np.sqrt(np.maximum(ex_c, 1e-9))) @ Vx_c.T
    iy_c = Vy_c @ np.diag(1.0 / np.sqrt(np.maximum(ey_c, 1e-9))) @ Vy_c.T
    sy_c = Vy_c @ np.diag(np.sqrt(np.maximum(ey_c, 1e-9))) @ Vy_c.T
    Uc_a, sc_a, Vtc_a = np.linalg.svd(ix_c @ Cxy_c @ iy_c, full_matrices=False)
    best_cca_corrs = sc_a[:16].tolist()
    M_cca16 = None
    for k in (8, 16, 32):
        kk = min(k, len(sc_a))
        M_cca = (ix_c @ Uc_a[:, :kk] @ np.diag(sc_a[:kk]) @ Vtc_a[:kk, :] @ sy_c).T
        if k == 16:
            M_cca16 = M_cca
        methods[f"cca_k{k}"] = eval_predictions(my + Xc_te @ M_cca.T, Y_te, Y_pool, v_te)

    # 5. Procrustes / Orthogonal polar on centered cross-cov (works for same & cross-dim!)
    C_xy = Xc_tr.T @ Yc_tr  # dx x dy
    Up, _, Vtp = np.linalg.svd(C_xy, full_matrices=False)
    W_proc = (Up @ Vtp).T  # dy x dx
    # Learn scalar gain alpha on centered norm match
    num = float(np.sum((Xc_tr @ W_proc.T) * Yc_tr))
    den = float(np.sum((Xc_tr @ W_proc.T) ** 2)) + 1e-12
    alpha_p = num / den
    methods["procrustes_orth"] = eval_predictions(my + alpha_p * (Xc_te @ W_proc.T), Y_te, Y_pool, v_te)

    # 6. Matched within-group shuffled-edge null for key methods (affine_centered_full, centered_rrr_k16, cca_k16)
    te_groups = [group_ids[i] for i in np.where(te_mask)[0]]
    tr_groups = [group_ids[i] for i in np.where(tr_mask)[0]]
    null_metrics = {m: [] for m in ("target_centroid", "affine_centered_full", "centered_rrr_k16", "cca_k16", "cone_orth_k16")}
    group_to_pool_te = defaultdict(list)
    for idx_i, g in enumerate(te_groups):
        group_to_pool_te[g].append(v_te[idx_i])
    group_to_pool_tr = defaultdict(list)
    v_tr = v_ids[tr_mask]
    for idx_i, g in enumerate(tr_groups):
        group_to_pool_tr[g].append(v_tr[idx_i])

    # Reuse already-computed M_rrr16 and M_cca16!
    kk16 = min(16, len(s_o))
    M_o16 = (U_o[:, :kk16] * s_o[:kk16]) @ Vt_o[:kk16, :]
    print(f"  [channel] {name}: done split={split_mode} n_tr={int(tr_mask.sum())} n_te={int(te_mask.sum())}", flush=True)
    preds_cache = {
        "target_centroid": np.repeat(my, len(X_te), axis=0),
        "affine_centered_full": my + Xc_te @ M_aff.T,
        "centered_rrr_k16": my + Xc_te @ M_rrr16.T,
        "cca_k16": my + Xc_te @ M_cca16.T,
        "cone_orth_k16": my + X_orth_te @ M_o16.T,
    }
    for _ in range(n_nulls):
        # Within-group target permutation (preserves exact document/entity/campaign topic!)
        shuf_v = np.empty_like(v_te)
        for i_g, g in enumerate(te_groups):
            cand = group_to_pool_te[g]
            if len(cand) > 1:
                pick = cand[int(rng.integers(0, len(cand)))]
                shuf_v[i_g] = pick
            else:
                shuf_v[i_g] = v_te[int(rng.integers(0, len(v_te)))]
        Y_shuf = Y[shuf_v]
        for m, pred_m in preds_cache.items():
            null_metrics[m].append(eval_predictions(pred_m, Y_shuf, Y_pool, shuf_v))

    # Also global cross-group shuffled null
    global_null_aff = []
    for _ in range(n_nulls):
        g_v = rng.permutation(v_te)
        global_null_aff.append(eval_predictions(preds_cache["affine_centered_full"], Y[g_v], Y_pool, g_v)["cos_mean"])

    null_summary = {}
    for m, lst in null_metrics.items():
        cos_l = [x["cos_mean"] for x in lst]
        r10_l = [x.get("r10", 0.0) for x in lst]
        null_summary[m] = {
            "within_group_null_cos_mean": float(np.mean(cos_l)),
            "within_group_null_cos_std": float(np.std(cos_l)),
            "within_group_null_r10_mean": float(np.mean(r10_l)),
            "delta_cos_over_within_group_null": float(methods[m]["cos_mean"] - np.mean(cos_l)),
            "delta_r10_over_within_group_null": float(methods[m].get("r10", 0.0) - np.mean(r10_l)),
        }

    # Spectral summary of affine centered M_aff
    _, s_aff, _ = np.linalg.svd(M_aff, full_matrices=False)
    ev_aff = s_aff ** 2

    return {
        "name": name,
        "n_pairs": int(n_pairs),
        "n_train": int(tr_mask.sum()),
        "n_test": int(te_mask.sum()),
        "n_groups": len(uniq_groups),
        "split_mode": split_mode,
        "dx": int(dx),
        "dy": int(dy),
        "best_lambda": float(best_lam),
        "cone_centroid_dot": float(mu_x @ mu_y) if dx == dy else None,
        "affine_sv_top12": [float(v) for v in s_aff[:12]],
        "affine_eff_rank": effective_rank(ev_aff),
        "cone_orth_sv_top12": [float(v) for v in s_o[:12]],
        "cca_top12_corrs": [float(v) for v in best_cca_corrs[:12]],
        "methods": methods,
        "within_group_nulls": null_summary,
        "global_null_affine_cos_mean": float(np.mean(global_null_aff)),
    }


def differential_logmap_and_notch(
    name: str,
    X: np.ndarray,
    Y: np.ndarray,
    pairs: list[tuple[int, int, str]],
    triples_2hop: list[tuple[int, int, int, str]],
) -> dict:
    """T04: Paired tangent covariance M_r^{tan}, Station Notch C_21(y), and 2-hop compiled spectra."""
    rng = np.random.default_rng(123)
    by_grp = defaultdict(list)
    for u, v, g in pairs:
        by_grp[g].append((u, v))

    dx_vecs, dy_vecs, grp_labels = [], [], []
    for g, p_list in by_grp.items():
        if len(p_list) < 2:
            continue
        u0, v0 = p_list[0]
        x0, y0 = X[u0], Y[v0]
        for u, v in p_list[1:]:
            # Tangent log_x0(x) projection onto T_{x0}S: (x - (x.x0)x0) * (theta / sin theta)
            xi, yi = X[u], Y[v]
            cx = float(np.clip(xi @ x0, -1.0, 1.0))
            tx = math.acos(cx)
            sx = math.sin(tx)
            lx = (xi - cx * x0) * (tx / sx if sx > 1e-6 else 1.0)

            cy = float(np.clip(yi @ y0, -1.0, 1.0))
            ty = math.acos(cy)
            sy = math.sin(ty)
            ly = (yi - cy * y0) * (ty / sy if sy > 1e-6 else 1.0)
            if np.linalg.norm(lx) > 1e-6 and np.linalg.norm(ly) > 1e-6:
                dx_vecs.append(lx)
                dy_vecs.append(ly)
                grp_labels.append(g)

    diff_res = {"name": name, "n_tangent_pairs": len(dx_vecs)}
    if len(dx_vecs) >= 20:
        dX = np.array(dx_vecs)
        dY = np.array(dy_vecs)
        # Split by group
        ugs = sorted(set(grp_labels))
        perm = rng.permutation(len(ugs))
        tr_s = {ugs[i] for i in perm[:max(1, int(0.6 * len(ugs)))]}
        m_tr = np.array([g in tr_s for g in grp_labels])
        m_te = ~m_tr
        if m_tr.sum() >= 10 and m_te.sum() >= 5:
            M_tan = ridge_linear(dX[m_tr], dY[m_tr], lam=5.0)
            pred_te = dX[m_te] @ M_tan.T
            pn = np.linalg.norm(pred_te, axis=1)
            yn = np.linalg.norm(dY[m_te], axis=1)
            tan_cos = np.sum(pred_te * dY[m_te], axis=1) / np.maximum(pn * yn, 1e-12)
            # Permutation null inside test
            shuf = rng.permutation(m_te.sum())
            dY_s = dY[m_te][shuf]
            yns = np.linalg.norm(dY_s, axis=1)
            null_cos = np.sum(pred_te * dY_s, axis=1) / np.maximum(pn * yns, 1e-12)
            _, s_tan, _ = np.linalg.svd(M_tan, full_matrices=False)
            diff_res.update({
                "tangent_cos_mean": float(tan_cos.mean()),
                "tangent_null_cos_mean": float(null_cos.mean()),
                "tangent_sv_top8": [float(v) for v in s_tan[:8]],
                "tangent_eff_rank": effective_rank(s_tan ** 2),
            })

    # Station Notch C_21(y) = A_2 y y^T B_1 and 2-hop compiled spectrum on triples (u, y, w)
    notch_res = {"n_triples": len(triples_2hop)}
    if len(triples_2hop) >= 40:
        # Group-disjoint split
        t_grps = sorted(set(g for _, _, _, g in triples_2hop))
        perm = rng.permutation(len(t_grps))
        tr_s = {t_grps[i] for i in perm[:max(1, int(0.6 * len(t_grps)))]}
        tr_tr = [(u, y, w) for u, y, w, g in triples_2hop if g in tr_s]
        te_tr = [(u, y, w) for u, y, w, g in triples_2hop if g not in tr_s]
        if len(tr_tr) >= 20 and len(te_tr) >= 10:
            u_tr = np.array([t[0] for t in tr_tr])
            y_tr = np.array([t[1] for t in tr_tr])
            w_tr = np.array([t[2] for t in tr_tr])
            u_te = np.array([t[0] for t in te_tr])
            y_te = np.array([t[1] for t in te_tr])
            w_te = np.array([t[2] for t in te_tr])

            X_u_tr, Y_y_tr, W_w_tr = X[u_tr], X[y_tr], Y[w_tr]
            X_u_te, Y_y_te, W_w_te = X[u_te], X[y_te], Y[w_te]
            mu1, my1, mw1 = X_u_tr.mean(0, keepdims=True), Y_y_tr.mean(0, keepdims=True), W_w_tr.mean(0, keepdims=True)
            M1 = ridge_linear(X_u_tr - mu1, Y_y_tr - my1, 5.0)  # d x d
            M2 = ridge_linear(Y_y_tr - my1, W_w_tr - mw1, 5.0)
            M_direct = ridge_linear(X_u_tr - mu1, W_w_tr - mw1, 5.0)

            # Low-rank SVD of M1 (hop1 out B1) and M2 (hop2 in A2)
            r = 16
            U1, s1, Vt1 = np.linalg.svd(M1, full_matrices=False)
            U2, s2, Vt2 = np.linalg.svd(M2, full_matrices=False)
            B1_t = U1[:, :min(r, len(s1))].T  # r x d (output basis of hop1)
            A2 = Vt2[:min(r, len(s2)), :]      # r x d (input basis of hop2)

            # Station Notch energy at actual held-out midpoints Y_y_te: ||A2 yc|| * ||B1 yc|| vs ||yc||^2
            Yc_te = Y_y_te - my1
            ynorm = np.linalg.norm(Yc_te, axis=1) + 1e-12
            b_norm = np.linalg.norm(Yc_te @ B1_t.T, axis=1) / ynorm
            a_norm = np.linalg.norm(Yc_te @ A2.T, axis=1) / ynorm
            # Contrast with global cone centroid my1 unit direction and random centered vectors
            mu_y_dir = l2_norm(my1.ravel())
            cone_b = float(np.linalg.norm(B1_t @ mu_y_dir))
            cone_a = float(np.linalg.norm(A2 @ mu_y_dir))

            # Composed vs Direct 2-hop test cosine & subspace overlap
            W_comp = mw1 + ((X_u_te - mu1) @ M1.T) @ M2.T
            W_dir = mw1 + (X_u_te - mu1) @ M_direct.T
            M_comp = M2 @ M1
            _, s_comp, _ = np.linalg.svd(M_comp, full_matrices=False)
            _, s_dir, _ = np.linalg.svd(M_direct, full_matrices=False)
            # Spectral alignment cos between top-8 subspaces of M_comp and M_direct
            U_c, _, _ = np.linalg.svd(M_comp, full_matrices=False)
            U_d, _, _ = np.linalg.svd(M_direct, full_matrices=False)
            k8 = min(8, U_c.shape[1], U_d.shape[1])
            _, s_sub, _ = np.linalg.svd(U_c[:, :k8].T @ U_d[:, :k8])

            notch_res.update({
                "rank_r": r,
                "hop1_sv1": float(s1[0]),
                "hop2_sv1": float(s2[0]),
                "composed_sv1": float(s_comp[0]),
                "composed_to_product_ratio": float(s_comp[0] / max(s1[0] * s2[0], 1e-12)),
                "direct_sv1": float(s_dir[0]),
                "direct_2hop_eff_rank": effective_rank(s_dir ** 2),
                "composed_2hop_eff_rank": effective_rank(s_comp ** 2),
                "top8_subspace_mean_cos": float(s_sub.mean()),
                "midpoint_B1_frac_mean": float(b_norm.mean()),
                "midpoint_A2_frac_mean": float(a_norm.mean()),
                "notch_product_mean": float((a_norm * b_norm).mean()),
                "cone_centroid_B1_frac": cone_b,
                "cone_centroid_A2_frac": cone_a,
                "composed_2hop_cos": float(np.sum(l2_norm(W_comp) * W_w_te, axis=1).mean()),
                "direct_2hop_cos": float(np.sum(l2_norm(W_dir) * W_w_te, axis=1).mean()),
                "midpoint_cosine_comp_vs_dir": float(np.sum(l2_norm(W_comp) * l2_norm(W_dir), axis=1).mean()),
            })
    return {"differential": diff_res, "station_notch_and_2hop": notch_res}


def fit_warped_heading_depth(meta_spans: list[dict], X: np.ndarray) -> dict:
    """Test whether within-doc similarity/dispersion follows warped f(h) = e^{-bh} vs 1+bh vs flat across heading levels."""
    by_doc_lvl = defaultdict(list)
    for sp in meta_spans:
        by_doc_lvl[(sp["doc_id"], sp["heading_level"])].append(sp["idx"])
    # For each heading level h in 1..4, compute within-(doc, level) dispersion R and across-level mean dist from h=1
    lvl_vecs = defaultdict(list)
    for sp in meta_spans:
        lvl_vecs[sp["heading_level"]].append(sp["idx"])
    out = {}
    for h, idxs in sorted(lvl_vecs.items()):
        if len(idxs) >= 10:
            Xh = X[idxs]
            R = float(np.linalg.norm(Xh.mean(axis=0)))
            out[str(h)] = {"n": len(idxs), "R": R, "sigma": float(math.sqrt(max(0.0, 2.0 * (1.0 - R))))}
    # Pairwise within-doc dispersion by (h_min, h_max)
    pair_sims = defaultdict(list)
    by_doc = defaultdict(list)
    for sp in meta_spans:
        by_doc[sp["doc_id"]].append((sp["idx"], sp["heading_level"]))
    for doc_id, lst in by_doc.items():
        if len(lst) < 2 or len(lst) > 40:
            continue
        for i in range(len(lst)):
            for j in range(i + 1, len(lst)):
                u, h1 = lst[i]
                v, h2 = lst[j]
                pair_sims[(min(h1, h2), max(h1, h2))].append(float(X[u] @ X[v]))
    pair_summary = {f"{a}-{b}": {"n": len(v), "mean_cos": float(np.mean(v))} for (a, b), v in sorted(pair_sims.items()) if len(v) >= 20}
    return {"by_heading_level": out, "within_doc_pairwise_cos": pair_summary}


def main():
    t0 = time.perf_counter()
    rng = np.random.default_rng(20261210)
    results = {"dispersion": [], "channels": [], "differential_and_notch": [], "warped_heading_probe": {}}

    # 1. Load h0_scale across gemma (768), jina (768), bge (384)
    bge_meta = json.loads((DATA / "h0_scale_bge_small_q.meta.json").read_text(encoding="utf-8"))
    n_h0s = bge_meta["n_spans"]
    spans_meta = bge_meta["spans"]
    edges_h0s = bge_meta["typed_edges"]

    X_gemma = load_f32_matrix(GF2_DATA / "h0_scale_gemma300_q4.spans.f32.bin", n_h0s, 768)
    X_jina = load_f32_matrix(GF2_DATA / "h0_scale_jina_v5_nano_q4f16.spans.f32.bin", n_h0s, 768)
    X_bge = load_f32_matrix(DATA / "h0_scale_bge_small_q.spans.f32.bin", n_h0s, 384)

    for pname, Xm in (("h0_scale_gemma_768", X_gemma), ("h0_scale_jina_768", X_jina), ("h0_scale_bge_384", X_bge)):
        results["dispersion"].append(dispersion_stats(Xm, f"{pname}/all", rng))
        # Category splits
        by_cat = defaultdict(list)
        for sp in spans_meta:
            by_cat[sp["category"]].append(sp["idx"])
        for cat, idxs in sorted(by_cat.items()):
            if len(idxs) >= 40:
                results["dispersion"].append(dispersion_stats(Xm[idxs], f"{pname}/cat:{cat}", rng))
        # Text-length buckets (control)
        short_i = [sp["idx"] for sp in spans_meta if sp["char_len"] < 350]
        med_i = [sp["idx"] for sp in spans_meta if 350 <= sp["char_len"] <= 850]
        long_i = [sp["idx"] for sp in spans_meta if sp["char_len"] > 850]
        for bname, idxs in (("short_lt350", short_i), ("med_350_850", med_i), ("long_gt850", long_i)):
            results["dispersion"].append(dispersion_stats(Xm[idxs], f"{pname}/len:{bname}", rng))
        results["warped_heading_probe"][pname] = fit_warped_heading_depth(spans_meta, Xm)

    # Edge spectroscopy on h0_scale AST edges (same-space and heterogeneous!)
    by_ek = defaultdict(list)
    for e in edges_h0s:
        by_ek[e["kind"]].append((e["u"], e["v"]))

    for ek in ("ast_parent_to_child", "ast_child_to_parent", "ast_sibling"):
        pairs = by_ek[ek]
        u_arr = np.array([p[0] for p in pairs])
        v_arr = np.array([p[1] for p in pairs])
        g_arr = [spans_meta[p[0]]["doc_id"] for p in pairs]
        # Same-space
        for mname, Xm in (("gemma", X_gemma), ("jina", X_jina), ("bge384", X_bge)):
            results["channels"].append(analyze_channel(f"h0_scale:{ek}:{mname}->{mname}", Xm, Xm, u_arr, v_arr, g_arr, Xm, seed=11))
        # Cross-producer & Cross-dimensional
        results["channels"].append(analyze_channel(f"h0_scale:{ek}:bge384->gemma768", X_bge, X_gemma, u_arr, v_arr, g_arr, X_gemma, seed=12))
        results["channels"].append(analyze_channel(f"h0_scale:{ek}:gemma768->bge384", X_gemma, X_bge, u_arr, v_arr, g_arr, X_bge, seed=13))
        results["channels"].append(analyze_channel(f"h0_scale:{ek}:gemma768->jina768", X_gemma, X_jina, u_arr, v_arr, g_arr, X_jina, seed=14))
        results["channels"].append(analyze_channel(f"h0_scale:{ek}:jina768->gemma768", X_jina, X_gemma, u_arr, v_arr, g_arr, X_gemma, seed=15))

    # Build 2-hop triples for ast_parent_to_child -> ast_parent_to_child and ast_child_to_parent -> ast_child_to_parent
    adj_parent = defaultdict(list)
    adj_child = defaultdict(list)
    for u, v in by_ek["ast_parent_to_child"]:
        adj_parent[u].append(v)
    for u, v in by_ek["ast_child_to_parent"]:
        adj_child[u].append(v)
    triples_pp = []
    for u, mids in adj_parent.items():
        for y in mids:
            for w in adj_parent.get(y, []):
                triples_pp.append((u, y, w, spans_meta[u]["doc_id"]))
    triples_cc = []
    for u, mids in adj_child.items():
        for y in mids:
            for w in adj_child.get(y, []):
                triples_cc.append((u, y, w, spans_meta[u]["doc_id"]))
    pairs_p = [(u, v, spans_meta[u]["doc_id"]) for u, v in by_ek["ast_parent_to_child"]]
    pairs_c = [(u, v, spans_meta[u]["doc_id"]) for u, v in by_ek["ast_child_to_parent"]]
    for mname, Xm in (("gemma", X_gemma), ("jina", X_jina), ("bge384", X_bge)):
        results["differential_and_notch"].append(differential_logmap_and_notch(f"h0_scale:parent_to_child_2hop:{mname}", Xm, Xm, pairs_p, triples_pp))
        results["differential_and_notch"].append(differential_logmap_and_notch(f"h0_scale:child_to_parent_2hop:{mname}", Xm, Xm, pairs_c, triples_cc))

    # 2. Observatory (540 items x 9 roles including spec, early, late) + Factorial (1320 items x 6 roles)
    if (GF1_DATA / "observatory_corpus.json").exists():
        om = json.loads((GF1_DATA / "observatory_corpus.json").read_text(encoding="utf-8"))
        n_obs = len(om["items"])
        O_gemma = load_f32_matrix(GF1_DATA / "observatory_gemma300_q4.items.f32.bin", n_obs, 768)
        O_jina = load_f32_matrix(GF1_DATA / "observatory_jina_v5_nano_q4f16.items.f32.bin", n_obs, 768)
        for pname, Xm in (("observatory_gemma", O_gemma), ("observatory_jina", O_jina)):
            results["dispersion"].append(dispersion_stats(Xm, f"{pname}/all", rng))
            by_role = defaultdict(list)
            for idx_i, it in enumerate(om["items"]):
                by_role[it["role"]].append(idx_i)
            for rl, idxs in sorted(by_role.items()):
                results["dispersion"].append(dispersion_stats(Xm[idxs], f"{pname}/role:{rl}", rng))

        by_ent_tpl = defaultdict(dict)
        for idx_i, it in enumerate(om["items"]):
            by_ent_tpl[(it["entity_id"], it["template_id"])][it["role"]] = idx_i
        for r1, r2 in (("root_concept", "impl"), ("impl", "spec"), ("spec", "early"), ("early", "late"), ("root_concept", "spec"), ("sup", "ref"), ("hyp", "impl")):
            pu, pv, pg = [], [], []
            for (eid, _tpl), rmap in by_ent_tpl.items():
                if r1 in rmap and r2 in rmap:
                    pu.append(rmap[r1])
                    pv.append(rmap[r2])
                    pg.append(eid)
            if len(pu) >= 20:
                ua, va = np.array(pu), np.array(pv)
                for mname, Xm in (("gemma", O_gemma), ("jina", O_jina)):
                    results["channels"].append(analyze_channel(f"observatory:{r1}->{r2}:{mname}", Xm, Xm, ua, va, pg, Xm, seed=21))
                results["channels"].append(analyze_channel(f"observatory:{r1}->{r2}:gemma->jina", O_gemma, O_jina, ua, va, pg, O_jina, seed=22))

        tri_obs = []
        p_ri = []
        for (eid, _tpl), rmap in by_ent_tpl.items():
            if "root_concept" in rmap and "impl" in rmap:
                p_ri.append((rmap["root_concept"], rmap["impl"], eid))
                if "spec" in rmap:
                    tri_obs.append((rmap["root_concept"], rmap["impl"], rmap["spec"], eid))
        for mname, Xm in (("gemma", O_gemma), ("jina", O_jina)):
            results["differential_and_notch"].append(differential_logmap_and_notch(f"observatory:root->impl->spec:{mname}", Xm, Xm, p_ri, tri_obs))

    if (GF2_DATA / "factorial_corpus.json").exists():
        fm = json.loads((GF2_DATA / "factorial_corpus.json").read_text(encoding="utf-8"))
        n_fac = len(fm["items"])
        F_gemma = load_f32_matrix(GF2_DATA / "factorial_gemma300_q4.items.f32.bin", n_fac, 768)
        F_jina = load_f32_matrix(GF2_DATA / "factorial_jina_v5_nano_q4f16.items.f32.bin", n_fac, 768)
        for pname, Xm in (("factorial_gemma", F_gemma), ("factorial_jina", F_jina)):
            results["dispersion"].append(dispersion_stats(Xm, f"{pname}/all", rng))
        by_et_f = defaultdict(dict)
        for idx_i, it in enumerate(fm["items"]):
            by_et_f[(it["entity_id"], it["template_id"])][it["role"]] = idx_i
        for r1, r2 in (("root_concept", "impl"), ("impl", "hyp"), ("sup", "ref"), ("root_concept", "corr")):
            pu, pv, pg_ent, pg_tpl = [], [], [], []
            for (eid, tpl), rmap in by_et_f.items():
                if r1 in rmap and r2 in rmap:
                    pu.append(rmap[r1])
                    pv.append(rmap[r2])
                    pg_ent.append(eid)
                    pg_tpl.append(tpl)
            if len(pu) >= 20:
                ua, va = np.array(pu), np.array(pv)
                for mname, Xm in (("gemma", F_gemma), ("jina", F_jina)):
                    results["channels"].append(analyze_channel(f"factorial_by_ent:{r1}->{r2}:{mname}", Xm, Xm, ua, va, pg_ent, Xm, seed=25))
                    results["channels"].append(analyze_channel(f"factorial_by_tpl:{r1}->{r2}:{mname}", Xm, Xm, ua, va, pg_tpl, Xm, seed=26))

    # 3. Kammi Research Graph (if embedded!)
    k_json = DATA / "kammi_research_graph_corpus.json"
    k_gemma_bin = DATA / "kammi_research_graph_gemma300_q4.items.f32.bin"
    k_jina_bin = DATA / "kammi_research_graph_jina_v5_nano_q4f16.items.f32.bin"
    if k_json.exists() and k_gemma_bin.exists() and k_jina_bin.exists():
        km = json.loads(k_json.read_text(encoding="utf-8"))
        n_k = len(km["items"])
        K_gemma = load_f32_matrix(k_gemma_bin, n_k, 768)
        K_jina = load_f32_matrix(k_jina_bin, n_k, 768)
        results["dispersion"].append(dispersion_stats(K_gemma, "kammi_graph_gemma/all", rng))
        results["dispersion"].append(dispersion_stats(K_jina, "kammi_graph_jina/all", rng))
        by_kkind = defaultdict(list)
        for idx_i, it in enumerate(km["items"]):
            by_kkind[it["kind"]].append(idx_i)
        for kk, idxs in sorted(by_kkind.items()):
            if len(idxs) >= 15:
                results["dispersion"].append(dispersion_stats(K_gemma[idxs], f"kammi_graph_gemma/kind:{kk}", rng))
                results["dispersion"].append(dispersion_stats(K_jina[idxs], f"kammi_graph_jina/kind:{kk}", rng))
        # Typed edges
        k_edges = defaultdict(list)
        for e in km["edges"]:
            k_edges[e["kind"]].append((e["u"], e["v"]))
        for ek, pairs in sorted(k_edges.items()):
            if len(pairs) < 25:
                continue
            ua = np.array([p[0] for p in pairs])
            va = np.array([p[1] for p in pairs])
            ga = [km["items"][p[0]]["campaign"] for p in pairs]
            results["channels"].append(analyze_channel(f"kammi:{ek}:gemma->gemma", K_gemma, K_gemma, ua, va, ga, K_gemma, seed=31))
            results["channels"].append(analyze_channel(f"kammi:{ek}:jina->jina", K_jina, K_jina, ua, va, ga, K_jina, seed=32))
            results["channels"].append(analyze_channel(f"kammi:{ek}:gemma->jina", K_gemma, K_jina, ua, va, ga, K_jina, seed=33))

    results["elapsed_s"] = round(time.perf_counter() - t0, 2)
    out_p = ARTIFACTS / "stage_a_census_results.json"
    out_p.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"Wrote {out_p} in {results['elapsed_s']}s | dispersion={len(results['dispersion'])} | channels={len(results['channels'])} | diff_notch={len(results['differential_and_notch'])}")


if __name__ == "__main__":
    main()
