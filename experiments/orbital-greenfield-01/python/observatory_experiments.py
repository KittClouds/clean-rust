"""ORBITAL Greenfield I: Embedding Observatory over real Gemma-300M & Jina-v5-Nano vectors."""
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def normalize_rows(x: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(x, axis=-1, keepdims=True)
    return x / np.maximum(n, 1e-12)


def canonical_j(d: int) -> np.ndarray:
    j0 = np.zeros((d, d), dtype=np.float64)
    for k in range(0, d - 1, 2):
        j0[k, k + 1] = -1.0
        j0[k + 1, k] = 1.0
    return j0


def polar_ortho(m: np.ndarray) -> np.ndarray:
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt


def skew_polar_with_prior(x: np.ndarray, y: np.ndarray, reg_j: np.ndarray, eps: float = 1e-6) -> np.ndarray:
    c = 0.5 * (y.T @ x - x.T @ y) + eps * reg_j
    p = polar_ortho(c)
    return 0.5 * (p - p.T)


def fit_angle(x: np.ndarray, j: np.ndarray, y: np.ndarray) -> float:
    a = float(np.sum(x * y))
    b = float(np.sum((x @ j.T) * y))
    return math.atan2(b, a)


def apply_subspace_local(x: np.ndarray, v: np.ndarray, rk: np.ndarray) -> np.ndarray:
    proj = x @ v  # (N, k)
    delta = proj @ (rk.T - np.eye(rk.shape[0]))
    return x + delta @ v.T


def to_complex_paired(x: np.ndarray) -> np.ndarray:
    return x[..., 0::2] + 1j * x[..., 1::2]


def to_complex_with_j(x: np.ndarray, basis_v: np.ndarray, j_k: np.ndarray) -> np.ndarray:
    """Builds gauge-fixed paired complex coordinates in learned 2D eigenplanes of J_k."""
    # Real Schur / skew-symmetric eigendecomposition via i * J_k (Hermitian!)
    vals, vecs = np.linalg.eigh(1j * j_k)
    # Positive eigenvalues +k pair with complex conjugate eigenvectors
    pos_idx = np.where(vals > 1e-6)[0]
    proj = x @ basis_v  # (..., k)
    # (vecs[:, pos_idx])^dagger * sqrt(2) gives unitary complex coordinates in C^{k/2}
    u_pos = vecs[:, pos_idx] * math.sqrt(2.0)
    z = proj @ np.conj(u_pos)
    return normalize_rows(z)


def effective_rank(svals: np.ndarray) -> float:
    p = svals / np.maximum(np.sum(svals), 1e-12)
    p = p[p > 1e-12]
    return float(math.exp(-np.sum(p * np.log(p))))


def load_observatory_vectors(model_id: str, dim: int = 768):
    corpus = json.loads((DATA / "observatory_corpus.json").read_text(encoding="utf-8"))
    items = corpus["items"]
    queries = corpus["queries"]
    x_items = np.fromfile(DATA / f"observatory_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(items), dim).astype(np.float64)
    x_queries = np.fromfile(DATA / f"observatory_{model_id}.queries.f32.bin", dtype=np.float32).reshape(len(queries), dim).astype(np.float64)
    return items, queries, normalize_rows(x_items), normalize_rows(x_queries)


def load_scale_vectors(model_id: str):
    meta = json.loads((DATA / f"h0_scale_{model_id}.meta.json").read_text(encoding="utf-8"))
    dim = int(meta["dim"])
    sp = np.fromfile(DATA / f"h0_scale_{model_id}.spans.f32.bin", dtype=np.float32).reshape(len(meta["spans"]), dim).astype(np.float64)
    qu = np.fromfile(DATA / f"h0_scale_{model_id}.queries.f32.bin", dtype=np.float32).reshape(len(meta["queries"]), dim).astype(np.float64)
    return meta, normalize_rows(sp), normalize_rows(qu)


def eval_same_entity_role_hit(pred: np.ndarray, target_role: str, items_by_group, item_vecs: np.ndarray, eval_indices, split_pool_indices=None):
    """Evaluates BOTH hard same-entity 9-role discrimination AND full-split cross-entity+role retrieval."""
    hits1 = 0
    mrr = 0.0
    full_hits1 = 0
    full_mrr = 0.0
    ranks = []
    sims_target = []
    split_vecs = item_vecs[split_pool_indices] if split_pool_indices is not None else None
    split_pos_map = {orig_idx: pos for pos, orig_idx in enumerate(split_pool_indices)} if split_pool_indices is not None else {}
    for k, idx_root in enumerate(eval_indices):
        it_root = items_by_group[idx_root]
        pool_indices = it_root["_pool"]
        pool_roles = [r for r, _ in pool_indices]
        pool_vecs = item_vecs[[i for _, i in pool_indices]]
        sc = pool_vecs @ pred[k]
        order = np.argsort(-sc)
        ranked_roles = [pool_roles[o] for o in order]
        pos = ranked_roles.index(target_role)
        ranks.append(pos + 1)
        if pos == 0:
            hits1 += 1
        mrr += 1.0 / (pos + 1)
        tgt_idx = [i for r, i in pool_indices if r == target_role][0]
        sims_target.append(float(np.dot(pred[k], item_vecs[tgt_idx])))
        if split_vecs is not None and tgt_idx in split_pos_map:
            sc_full = split_vecs @ pred[k]
            tgt_pos = split_pos_map[tgt_idx]
            tgt_score = sc_full[tgt_pos]
            rank_full = int(np.sum(sc_full > tgt_score)) + 1
            if rank_full == 1:
                full_hits1 += 1
            full_mrr += 1.0 / rank_full
    n = max(1, len(eval_indices))
    res = {
        "n": len(eval_indices),
        "target_cos_mean": float(np.mean(sims_target)),
        "same_entity_hit1": hits1 / n,
        "same_entity_mrr": mrr / n,
    }
    if split_vecs is not None:
        res["full_split_hit1"] = full_hits1 / n
        res["full_split_mrr"] = full_mrr / n
        res["full_split_pool_size"] = len(split_pool_indices)
    return res


def analyze_model(model_id: str) -> dict:
    items, queries, x_items, _ = load_observatory_vectors(model_id, 768)
    dim = 768
    j0 = canonical_j(dim)

    # Index items by (entity_id, template_id, role)
    by_etr = {}
    groups = {}
    for idx, it in enumerate(items):
        by_etr[(it["entity_id"], it["template_id"], it["role"])] = idx
        groups.setdefault(it["group_id"], []).append((it["role"], idx))
    for idx, it in enumerate(items):
        it["_pool"] = groups[it["group_id"]]

    # Pairs to analyze across train_dev vs eval_entity, eval_template, eval_campaign
    rel_list = ["impl", "sup", "ref", "hyp", "corr", "spec", "late", "early"]
    def gather_pairs(split_filter: str, src_role: str, dst_role: str):
        xs, ys, root_idxs, tgt_idxs = [], [], [], []
        seen = set()
        for idx, it in enumerate(items):
            if it["split"] != split_filter or it["role"] != src_role:
                continue
            key = (it["entity_id"], it["template_id"])
            if key in seen or (key[0], key[1], dst_role) not in by_etr:
                continue
            seen.add(key)
            ti = by_etr[(key[0], key[1], dst_role)]
            xs.append(x_items[idx])
            ys.append(x_items[ti])
            root_idxs.append(idx)
            tgt_idxs.append(ti)
        return np.array(xs), np.array(ys), root_idxs, tgt_idxs

    # === Experiment 1 & 2: Global Orbit vs Local Orbit vs Strong Controls across splits ===
    orbit_results = {}
    local_rank_by_rel = {}
    learned_local_ops = {}

    for rel in rel_list:
        X_tr, Y_tr, _, _ = gather_pairs("train_dev", "root_concept", rel)
        # Symmetry diagnostic: variance of x^T y across training pairs
        diag_cos = np.sum(X_tr * Y_tr, axis=1)
        mean_diag_cos = float(np.mean(diag_cos))
        std_diag_cos = float(np.std(diag_cos))

        # Mean-offset translation control
        mu_tr = np.mean(Y_tr - X_tr, axis=0)
        # Global Ridge (regularized against 768D overfitting with N=24)
        W_ridge = np.linalg.solve(X_tr.T @ X_tr + 2.0 * np.eye(dim), X_tr.T @ Y_tr).T
        # Affine control
        mu_x, mu_y = np.mean(X_tr, axis=0), np.mean(Y_tr, axis=0)
        Xc, Yc = X_tr - mu_x, Y_tr - mu_y
        W_aff = np.linalg.solve(Xc.T @ Xc + 2.0 * np.eye(dim), Xc.T @ Yc).T
        b_aff = mu_y - W_aff @ mu_x
        # Global Orthogonal Procrustes
        R_proc = polar_ortho(Y_tr.T @ X_tr)
        # Global Hopf Rotation R_theta = cos(theta) I + sin(theta) J
        J_glob = skew_polar_with_prior(X_tr, Y_tr, j0)
        th_glob = fit_angle(X_tr, J_glob, Y_tr)
        R_hopf_glob = math.cos(th_glob) * np.eye(dim) + math.sin(th_glob) * J_glob
        # Arbitrary canonical J_0 optimal angle control
        th_j0 = fit_angle(X_tr, j0, Y_tr)
        R_j0 = math.cos(th_j0) * np.eye(dim) + math.sin(th_j0) * j0

        # Local Subspace discovery from SVD(Y_tr - X_tr) WITHOUT oracle rank
        diff_tr = Y_tr - X_tr
        _, svals, vt_diff = np.linalg.svd(diff_tr, full_matrices=False)
        cum_var = np.cumsum(svals**2) / np.maximum(np.sum(svals**2), 1e-12)
        # Auto-select even rank capturing >= 85% variance, clamped [4, min(20, max_even)]
        raw_k = int(np.searchsorted(cum_var, 0.85) + 1)
        k_auto = max(4, min(16, raw_k + (raw_k % 2)))
        V_k = vt_diff[:k_auto].T  # (768, k_auto)
        X_sub = X_tr @ V_k
        Y_sub = Y_tr @ V_k
        j0_k = canonical_j(k_auto)
        Jk_loc = skew_polar_with_prior(X_sub, Y_sub, j0_k, eps=1e-4)
        # Local Hopf angle fit using projections inside subspace V_k:
        th_loc = fit_angle(X_sub, Jk_loc, Y_sub)
        Rk_hopf = math.cos(th_loc) * np.eye(k_auto) + math.sin(th_loc) * Jk_loc
        # Matched low-rank Procrustes & Low-rank Ridge in the SAME subspace V_k:
        Rk_proc = polar_ortho(Y_sub.T @ X_sub)
        Wk_ridge = np.linalg.solve(X_sub.T @ X_sub + 0.5 * np.eye(k_auto), X_sub.T @ Y_sub).T
        mu_sub = np.mean(Y_sub - X_sub, axis=0)

        learned_local_ops[rel] = (V_k, Jk_loc, th_loc, Rk_hopf)
        local_rank_by_rel[rel] = {
            "k_auto": k_auto,
            "erank_diff": effective_rank(svals),
            "mean_train_cos": mean_diag_cos,
            "std_train_cos": std_diag_cos,
            "global_angle_deg": math.degrees(th_glob),
            "local_angle_deg": math.degrees(th_loc),
            "train_participation": float(np.mean(np.sum((X_tr @ V_k) ** 2, axis=1))),
        }

        split_evals = {}
        for sp_name in ["eval_entity", "eval_template", "eval_campaign"]:
            X_ev, Y_ev, root_idxs, _ = gather_pairs(sp_name, "root_concept", rel)
            if len(X_ev) == 0:
                continue
            sp_pool = [i for i, it in enumerate(items) if it["split"] == sp_name]
            preds = {
                "unmodified_input": X_ev,
                "canonical_j0": normalize_rows(X_ev @ R_j0.T),
                "mean_offset": normalize_rows(X_ev + mu_tr),
                "global_ridge": normalize_rows(X_ev @ W_ridge.T),
                "global_affine": normalize_rows(X_ev @ W_aff.T + b_aff),
                "global_procrustes": normalize_rows(X_ev @ R_proc.T),
                "hopf_global": normalize_rows(X_ev @ R_hopf_glob.T),
                "local_hopf_auto": normalize_rows(apply_subspace_local(X_ev, V_k, Rk_hopf)),
                "local_procrustes_ctrl": normalize_rows(apply_subspace_local(X_ev, V_k, Rk_proc)),
                "local_ridge_ctrl": normalize_rows(apply_subspace_local(X_ev, V_k, Wk_ridge)),
                "local_offset_ctrl": normalize_rows(X_ev + (mu_sub @ V_k.T)),
            }
            # Shuffled entity-pairing & shuffled role negative controls (refitting V_k fresh!)
            rng_p = np.random.default_rng(101)
            perm = rng_p.permutation(len(Y_tr))
            Y_ent_perm = Y_tr[perm]
            _, _, vt_ep = np.linalg.svd(Y_ent_perm - X_tr, full_matrices=False)
            Vk_ep = vt_ep[:k_auto].T
            Jk_ep = skew_polar_with_prior(X_tr @ Vk_ep, Y_ent_perm @ Vk_ep, j0_k, eps=1e-4)
            th_ep = fit_angle(X_tr @ Vk_ep, Jk_ep, Y_ent_perm @ Vk_ep)
            Rk_ep = math.cos(th_ep) * np.eye(k_auto) + math.sin(th_ep) * Jk_ep
            preds["entity_permuted_null"] = normalize_rows(apply_subspace_local(X_ev, Vk_ep, Rk_ep))

            # Role-shuffled control: randomly assign target roles across all 9 roles
            all_roles = ["root_concept", "impl", "sup", "ref", "hyp", "corr", "spec", "late", "early"]
            Y_role_perm = np.array([
                x_items[by_etr[(it["entity_id"], it["template_id"], rng_p.choice(all_roles))]]
                for it in items if it["split"] == "train_dev" and it["role"] == "root_concept"
            ])
            _, _, vt_rp = np.linalg.svd(Y_role_perm - X_tr, full_matrices=False)
            Vk_rp = vt_rp[:k_auto].T
            Jk_rp = skew_polar_with_prior(X_tr @ Vk_rp, Y_role_perm @ Vk_rp, j0_k, eps=1e-4)
            th_rp = fit_angle(X_tr @ Vk_rp, Jk_rp, Y_role_perm @ Vk_rp)
            Rk_rp = math.cos(th_rp) * np.eye(k_auto) + math.sin(th_rp) * Jk_rp
            preds["role_permuted_null"] = normalize_rows(apply_subspace_local(X_ev, Vk_rp, Rk_rp))

            split_evals[sp_name] = {
                mname: eval_same_entity_role_hit(pv, rel, items, x_items, root_idxs, sp_pool)
                for mname, pv in preds.items()
            }
        orbit_results[rel] = split_evals

    # === Experiment 3: Shared Orbit vs Incompatible Orbit & Multitask Real Control ===
    # Compare group 1 ("impl", "spec", "sup") vs incompatible opposition ("sup", "ref")
    rng_s = np.random.default_rng(42)
    def run_shared_vs_sep(group_rels, label):
        Xs, Ys = {}, {}
        X_ev_m, root_ev_m = {}, {}
        for r in group_rels:
            xt, yt, _, _ = gather_pairs("train_dev", "root_concept", r)
            xe, ye, ri, _ = gather_pairs("eval_entity", "root_concept", r)
            Xs[r], Ys[r] = xt, yt
            X_ev_m[r], root_ev_m[r] = xe, ri
        # Shared top-k PCA subspace across all training differences in group
        all_diffs = np.vstack([Ys[r] - Xs[r] for r in group_rels])
        _, _, vt_s = np.linalg.svd(all_diffs, full_matrices=False)
        k_sh = 16
        V_s = vt_s[:k_sh].T
        J_shared = canonical_j(k_sh)
        thetas = {r: 0.3 for r in group_rels}
        for _ in range(8):
            k_acc = np.zeros((k_sh, k_sh))
            for r in group_rels:
                x_sub, y_sub = Xs[r] @ V_s, Ys[r] @ V_s
                thetas[r] = fit_angle(x_sub, J_shared, y_sub)
                k_acc += math.sin(thetas[r]) * 0.5 * (y_sub.T @ x_sub - x_sub.T @ y_sub)
            p = polar_ortho(k_acc + 1e-5 * canonical_j(k_sh))
            J_shared = 0.5 * (p - p.T)
        # Matched Multitask Shared Real Linear Control in same V_s: average subspace + per-rel residual or joint SVD
        shared_scores, sep_scores, multireal_scores = [], [], []
        for r in group_rels:
            th = thetas[r]
            Rk = math.cos(th) * np.eye(k_sh) + math.sin(th) * J_shared
            p_sh = normalize_rows(apply_subspace_local(X_ev_m[r], V_s, Rk))
            shared_scores.append(eval_same_entity_role_hit(p_sh, r, items, x_items, root_ev_m[r])["same_entity_hit1"])

            V_i, J_i, th_i, R_i = learned_local_ops[r]
            p_sep = normalize_rows(apply_subspace_local(X_ev_m[r], V_i, R_i))
            sep_scores.append(eval_same_entity_role_hit(p_sep, r, items, x_items, root_ev_m[r])["same_entity_hit1"])

            x_sub, y_sub = Xs[r] @ V_s, Ys[r] @ V_s
            Rk_real = polar_ortho(y_sub.T @ x_sub)
            p_mr = normalize_rows(apply_subspace_local(X_ev_m[r], V_s, Rk_real))
            multireal_scores.append(eval_same_entity_role_hit(p_mr, r, items, x_items, root_ev_m[r])["same_entity_hit1"])
        return {
            "label": label,
            "relations": group_rels,
            "shared_hopf_mean_hit1": float(np.mean(shared_scores)),
            "separate_local_hopf_mean_hit1": float(np.mean(sep_scores)),
            "shared_subspace_procrustes_mean_hit1": float(np.mean(multireal_scores)),
            "fitted_angles_deg": {r: math.degrees(thetas[r]) for r in group_rels},
        }

    shared_experiments = [
        run_shared_vs_sep(["impl", "spec", "sup"], "engineering_positive_family"),
        run_shared_vs_sep(["sup", "ref"], "opposing_evidence_family"),
        run_shared_vs_sep(["early", "late"], "temporal_state_family"),
    ]

    # === Experiment 4 & 5: Triangulation (B3) & Holonomy (4-cycles) on REAL Embeddings ===
    # Test distinguishing 'sup' vs 'ref' on held-out items using 'root' + reference 'hyp'
    # Project onto learned contrast subspace for ('sup' vs 'ref') and test canonical J0 too!
    X_sup_tr, Y_sup_tr, _, _ = gather_pairs("train_dev", "root_concept", "sup")
    X_ref_tr, Y_ref_tr, _, _ = gather_pairs("train_dev", "root_concept", "ref")
    _, _, vt_sr = np.linalg.svd(np.vstack([Y_sup_tr - X_sup_tr, Y_ref_tr - X_ref_tr]), full_matrices=False)
    V_sr = vt_sr[:16].T
    J_sr = skew_polar_with_prior(X_sup_tr @ V_sr, Y_sup_tr @ V_sr, canonical_j(16), eps=1e-4)

    # Fit triangulation polarity & matched real-bilinear baseline strictly on train_dev!
    tr_im_s, tr_im_r, tr_real_diff_s, tr_real_diff_r = [], [], [], []
    for idx, it in enumerate(items):
        if it["split"] != "train_dev" or it["role"] != "root_concept":
            continue
        key = (it["entity_id"], it["template_id"])
        if not all((key[0], key[1], r) in by_etr for r in ("hyp", "sup", "ref")):
            continue
        vq = x_items[idx]
        va = x_items[by_etr[(key[0], key[1], "hyp")]]
        vs = x_items[by_etr[(key[0], key[1], "sup")]]
        vr = x_items[by_etr[(key[0], key[1], "ref")]]
        zq = to_complex_with_j(vq[None, :], V_sr, J_sr)[0]
        za = to_complex_with_j(va[None, :], V_sr, J_sr)[0]
        zs = to_complex_with_j(vs[None, :], V_sr, J_sr)[0]
        zr = to_complex_with_j(vr[None, :], V_sr, J_sr)[0]
        tr_im_s.append(complex(np.vdot(zq, za) * np.vdot(za, zs) * np.vdot(zs, zq)).imag)
        tr_im_r.append(complex(np.vdot(zq, za) * np.vdot(za, zr) * np.vdot(zr, zq)).imag)
        # Real matched bilinear features: (q.d, a.d)
        tr_real_diff_s.append(np.array([np.dot(vq, vs), np.dot(va, vs)]))
        tr_real_diff_r.append(np.array([np.dot(vq, vr), np.dot(va, vr)]))
    sign_im = 1.0 if float(np.mean(tr_im_s)) >= float(np.mean(tr_im_r)) else -1.0
    w_real_lin = np.mean(np.array(tr_real_diff_s) - np.array(tr_real_diff_r), axis=0)

    # Check gauge invariance error, bound compliance, and sup-vs-ref orientation separation on heldout entities
    tri_errs, tri_mags, tri_im_sup, tri_im_ref, tri_rho = [], [], [], [], []
    tri_real_cos_sup, tri_real_cos_ref = [], []
    tri_real_bilin_sup, tri_real_bilin_ref = [], []
    cyc_phases_fwd, cyc_phases_rev, cyc_mags = [], [], []
    sync_dense_cons, sync_tree_cons = [], []
    sync_dense_rec_err, sync_tree_rec_err = [], []

    for split_t in ["eval_entity", "eval_campaign"]:
        for idx, it in enumerate(items):
            if it["split"] != split_t or it["role"] != "root_concept":
                continue
            key = (it["entity_id"], it["template_id"])
            if not all((key[0], key[1], r) in by_etr for r in ("hyp", "sup", "ref", "impl", "corr")):
                continue
            vq = x_items[idx]
            va = x_items[by_etr[(key[0], key[1], "hyp")]]
            vd_sup = x_items[by_etr[(key[0], key[1], "sup")]]
            vd_ref = x_items[by_etr[(key[0], key[1], "ref")]]
            v_imp = x_items[by_etr[(key[0], key[1], "impl")]]

            # Complex coordinates in learned subspace V_sr
            zq = to_complex_with_j(vq[None, :], V_sr, J_sr)[0]
            za = to_complex_with_j(va[None, :], V_sr, J_sr)[0]
            zs = to_complex_with_j(vd_sup[None, :], V_sr, J_sr)[0]
            zr = to_complex_with_j(vd_ref[None, :], V_sr, J_sr)[0]

            rho = abs(complex(np.vdot(zq, za)))
            bound = 0.5 * rho * math.sqrt(max(0.0, 1.0 - rho * rho))
            b_sup = complex(np.vdot(zq, za) * np.vdot(za, zs) * np.vdot(zs, zq))
            b_ref = complex(np.vdot(zq, za) * np.vdot(za, zr) * np.vdot(zr, zq))
            assert abs(b_sup.imag) <= bound + 1e-10
            tri_rho.append(rho)
            tri_mags.append(abs(b_sup))
            tri_im_sup.append(b_sup.imag)
            tri_im_ref.append(b_ref.imag)
            tri_real_cos_sup.append(float(np.dot(vq, vd_sup)))
            tri_real_cos_ref.append(float(np.dot(vq, vd_ref)))
            tri_real_bilin_sup.append(float(np.dot(w_real_lin, [np.dot(vq, vd_sup), np.dot(va, vd_sup)])))
            tri_real_bilin_ref.append(float(np.dot(w_real_lin, [np.dot(vq, vd_ref), np.dot(va, vd_ref)])))

            # Gauge check: random vertex phase rotations
            alphas = np.exp(1j * rng_s.uniform(-math.pi, math.pi, size=3))
            b_gauge = complex(np.vdot(alphas[0]*zq, alphas[1]*za) * np.vdot(alphas[1]*za, alphas[2]*zs) * np.vdot(alphas[2]*zs, alphas[0]*zq))
            tri_errs.append(abs(b_sup - b_gauge))

            # 4-cycle Holonomy: (root -> impl -> sup -> hyp -> root) forward vs reversed
            z_imp = to_complex_with_j(v_imp[None, :], V_sr, J_sr)[0]
            b4_fwd = complex(np.vdot(zq, z_imp) * np.vdot(z_imp, zs) * np.vdot(zs, za) * np.vdot(za, zq))
            b4_rev = complex(np.vdot(zq, za) * np.vdot(za, zs) * np.vdot(zs, z_imp) * np.vdot(z_imp, zq))
            cyc_phases_fwd.append(math.atan2(b4_fwd.imag, b4_fwd.real))
            cyc_phases_rev.append(math.atan2(b4_rev.imag, b4_rev.real))
            cyc_mags.append(abs(b4_fwd))

            # Synchronization on 4-node graph vs tree (with 1 adversarial sign flip on edge 2-3):
            nodes = [zq, z_imp, zs, za]
            n4 = len(nodes)
            H_clean = np.zeros((n4, n4), dtype=np.complex128)
            for a_i in range(n4):
                for b_i in range(n4):
                    if a_i != b_i:
                        ov = np.vdot(nodes[a_i], nodes[b_i])
                        H_clean[a_i, b_i] = ov / max(abs(ov), 1e-12)
            H_dense = H_clean.copy()
            # Tree subgraph: 0-1, 1-2, 2-3 (with 1 corrupted phase on 2-3)
            H_tree = np.zeros((n4, n4), dtype=np.complex128)
            for a_i, b_i in [(0, 1), (1, 2), (2, 3)]:
                ph = H_clean[a_i, b_i]
                if (a_i, b_i) == (2, 3):
                    ph = -ph  # corrupted edge in tree vs dense!
                H_tree[a_i, b_i] = ph
                H_tree[b_i, a_i] = np.conj(ph)
                if (a_i, b_i) == (2, 3):
                    H_dense[2, 3] = ph
                    H_dense[3, 2] = np.conj(ph)
            evals_c, evecs_c = np.linalg.eigh(H_clean)
            ph_c = evecs_c[:, -1] / np.maximum(np.abs(evecs_c[:, -1]), 1e-12)
            evals_d, evecs_d = np.linalg.eigh(H_dense)
            ph_d = evecs_d[:, -1] / np.maximum(np.abs(evecs_d[:, -1]), 1e-12)
            evals_t, evecs_t = np.linalg.eigh(H_tree)
            ph_t = evecs_t[:, -1] / np.maximum(np.abs(evecs_t[:, -1]), 1e-12)
            # Align global phase to node 0 and measure clean recovery agreement on (0,1,2,3)
            ph_c /= ph_c[0]; ph_d /= ph_d[0]; ph_t /= ph_t[0]
            cons_d = float(np.mean([np.real(np.conj(ph_d[u]) * H_dense[u, v] * ph_d[v]) for u in range(4) for v in range(u+1, 4)]))
            cons_t = float(np.mean([np.real(np.conj(ph_t[u]) * H_tree[u, v] * ph_t[v]) for u, v in [(0,1),(1,2),(2,3)]]))
            rec_err_d = float(np.mean([abs(math.atan2((ph_d[u]*np.conj(ph_c[u])).imag, (ph_d[u]*np.conj(ph_c[u])).real)) for u in range(1, 4)]))
            rec_err_t = float(np.mean([abs(math.atan2((ph_t[u]*np.conj(ph_c[u])).imag, (ph_t[u]*np.conj(ph_c[u])).real)) for u in range(1, 4)]))
            sync_dense_cons.append(cons_d)
            sync_tree_cons.append(cons_t)
            sync_dense_rec_err.append(rec_err_d)
            sync_tree_rec_err.append(rec_err_t)

    tri_pair_acc = float(np.mean([1.0 if sign_im * (s - r) > 0 else 0.0 for s, r in zip(tri_im_sup, tri_im_ref)]))
    cos_pair_acc = float(np.mean([1.0 if s > r else 0.0 for s, r in zip(tri_real_cos_sup, tri_real_cos_ref)]))
    bilin_pair_acc = float(np.mean([1.0 if s > r else 0.0 for s, r in zip(tri_real_bilin_sup, tri_real_bilin_ref)]))

    # === Experiment 6: Aperture M-direction Scan on real H0-SCALE 5,040 vectors ===
    sc_meta, sc_spans, sc_queries = load_scale_vectors(model_id)
    sc_ans = [i for i, q in enumerate(sc_meta["queries"]) if not q.get("is_abstention_probe", False)]
    # Exact canonical projective similarity vs M=8, M=16 directional bounds
    sc_j_q = sc_queries @ j0.T
    ap_summary = {}
    for m_dir, l_top in [(8, 20), (16, 10)]:
        certs, recalls, unions = 0, [], []
        for qi in sc_ans:
            a = sc_spans @ sc_queries[qi]
            b = sc_spans @ sc_j_q[qi]
            exact_g = np.hypot(a, b)
            exact_top10 = set(np.argsort(-exact_g)[:10].tolist())
            union = set()
            t_max = -1.0
            for j in range(m_dir):
                th = 2.0 * math.pi * j / m_dir
                s_dir = math.cos(th) * a + math.sin(th) * b
                top_j = np.argsort(-s_dir)[:l_top]
                t_max = max(t_max, float(s_dir[top_j[-1]]))
                union.update(top_j.tolist())
            unions.append(len(union))
            u_list = list(union)
            u_order = np.argsort(-exact_g[u_list])[:10]
            got10 = {u_list[i] for i in u_order}
            recalls.append(len(got10 & exact_top10) / 10.0)
            kth = float(np.sort(exact_g[u_list])[-10]) if len(u_list) >= 10 else 0.0
            bound = t_max / math.cos(math.pi / m_dir) if t_max > 0 else float("inf")
            if kth > bound:
                certs += 1
        ap_summary[f"m{m_dir}_l{l_top}"] = {
            "recall10_vs_exact_proj": float(np.mean(recalls)),
            "exact_cert_rate": certs / len(sc_ans),
            "mean_union_size": float(np.mean(unions)),
            "corpus_size": len(sc_spans),
        }

    # Check correlation & overlap of H0-SCALE empirical cosines with 58deg cap
    all_q_cos = sc_spans @ sc_queries.T
    frac_gt_cos58 = float(np.mean(all_q_cos >= math.cos(math.radians(58.0))))
    cos_quantiles = [float(x) for x in np.quantile(all_q_cos, [0.5, 0.9, 0.99, 0.999])]

    return {
        "model_id": model_id,
        "local_subspace_diagnostics": local_rank_by_rel,
        "orbit_and_local_results": orbit_results,
        "shared_orbit_results": shared_experiments,
        "triangulation_and_holonomy": {
            "n_heldout_triangles": len(tri_im_sup),
            "mean_rho_qa": float(np.mean(tri_rho)),
            "mean_abs_bargmann": float(np.mean(tri_mags)),
            "max_gauge_invariance_err": float(np.max(tri_errs)) if tri_errs else 0.0,
            "mean_im_sup": float(np.mean(tri_im_sup)) if tri_im_sup else 0.0,
            "mean_im_ref": float(np.mean(tri_im_ref)) if tri_im_ref else 0.0,
            "triangulation_sup_vs_ref_pair_acc": tri_pair_acc,
            "plain_cosine_sup_vs_ref_pair_acc": cos_pair_acc,
            "matched_real_bilinear_pair_acc": bilin_pair_acc,
            "mean_4cycle_mag": float(np.mean(cyc_mags)),
            "fwd_minus_rev_4cycle_abs_phase_mean": float(np.mean(np.abs(np.array(cyc_phases_fwd) - np.array(cyc_phases_rev)))),
            "sync_4node_dense_mean_consistency": float(np.mean(sync_dense_cons)),
            "sync_4node_tree_corrupted_edge_consistency": float(np.mean(sync_tree_cons)),
            "sync_4node_dense_clean_phase_err_rad": float(np.mean(sync_dense_rec_err)),
            "sync_4node_tree_clean_phase_err_rad": float(np.mean(sync_tree_rec_err)),
        },
        "h0_scale_aperture": {
            "frac_cos_ge_58deg": frac_gt_cos58,
            "cos_quantiles_50_90_99_999": cos_quantiles,
            "certified_union": ap_summary,
        },
    }


def cross_producer_alignment() -> dict:
    """Tests whether Gemma-300M and Jina-v5-Nano learned Procrustes-aligned relational subspaces correspond."""
    items_g, _, x_g, _ = load_observatory_vectors("gemma300_q4", 768)
    items_j, _, x_j, _ = load_observatory_vectors("jina_v5_nano_q4f16", 768)
    assert len(items_g) == len(items_j)
    tr_idx = [i for i, it in enumerate(items_g) if it["split"] == "train_dev"]
    ev_idx = [i for i, it in enumerate(items_g) if it["split"] in ("eval_entity", "eval_campaign")]
    W_g2j = polar_ortho(x_j[tr_idx].T @ x_g[tr_idx])
    pred_j = normalize_rows(x_g[ev_idx] @ W_g2j.T)
    aligned_cos = float(np.mean(np.sum(pred_j * x_j[ev_idx], axis=1)))
    raw_cos = float(np.mean(np.sum(x_g[ev_idx] * x_j[ev_idx], axis=1)))
    # Top-1 identity matching across all eval items after Gemma -> Jina orthogonal map
    sim_mat = pred_j @ x_j[ev_idx].T
    hit1 = float(np.mean(np.argmax(sim_mat, axis=1) == np.arange(len(ev_idx))))
    return {
        "train_pairs": len(tr_idx),
        "heldout_pairs": len(ev_idx),
        "raw_cross_producer_cos": raw_cos,
        "procrustes_aligned_cos": aligned_cos,
        "heldout_cross_model_hit1": hit1,
    }


def main() -> None:
    report = {
        "contract": "orbital.observatory-experiments/v1",
        "models": {},
    }
    for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        print(f"[observatory] Analyzing {mid}...")
        report["models"][mid] = analyze_model(mid)
    report["cross_producer_alignment"] = cross_producer_alignment()

    out_path = ARTIFACTS / "observatory_experiments.json"
    out_path.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(f"Observatory analysis complete -> {out_path}")


if __name__ == "__main__":
    main()
