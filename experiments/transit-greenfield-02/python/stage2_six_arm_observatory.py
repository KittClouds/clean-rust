"""Stages I-II: Centered Identity-Residual Anatomy, Contractive/Bi-Subspace Variants, Six-Arm Observatory & Disjoint Composition."""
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


def l2_norm(x: np.ndarray, axis: int = -1, eps: float = 1e-12) -> np.ndarray:
    n = np.linalg.norm(x, axis=axis, keepdims=True)
    return x / np.maximum(n, eps)


def load_f32_matrix(path: Path, n: int, d: int) -> np.ndarray:
    return l2_norm(np.fromfile(path, dtype=np.float32).reshape(n, d).astype(np.float64))


def polar_orthogonal(mat: np.ndarray) -> np.ndarray:
    U, _, Vt = np.linalg.svd(mat, full_matrices=False)
    return U @ Vt


def spectral_clip(mat: np.ndarray, max_sv: float = 1.0) -> np.ndarray:
    U, s, Vt = np.linalg.svd(mat, full_matrices=False)
    s_clipped = np.minimum(s, max_sv)
    return (U * s_clipped) @ Vt


def fit_residual_operator(
    X: np.ndarray,
    Y: np.ndarray,
    rank: int,
    mode: str = "contractive_shared",
    shared_basis: np.ndarray | None = None,
    lam: float = 5.0,
    centered: bool = True,
) -> dict:
    """
    Fit centered identity-residual operator:
      shared: f(x) = x + b + V (K - I) V^T (x - mu_in)
      bi_subspace: f(x) = x + b + U (K - I) V^T (x - mu_in)
      bi_isometry: M = R_0 (I + V (K - I) V^T), R_0 V = U
    """
    n, d = X.shape
    mu_in = X.mean(axis=0)
    mu_out = Y.mean(axis=0)
    b = mu_out - mu_in
    Xc = X - mu_in if centered else X.copy()
    Yc = Y - mu_out if centered else Y.copy()
    M_ridge = np.linalg.solve(Xc.T @ Xc + lam * np.eye(d), Xc.T @ Yc).T  # d x d

    if shared_basis is not None:
        V = shared_basis  # eff_r x d (orthonormal rows)
        U = V
    elif mode in ("orthogonal_shared", "contractive_shared", "unconstrained_shared", "uncentered_shared"):
        # Fit top-r role subspace of displacement
        delta_tr = (Y - X) - b if centered else (Y - X)
        _, _, Vt_d = np.linalg.svd(delta_tr, full_matrices=False)
        V = Vt_d[:min(rank, Vt_d.shape[0])]
        U = V
    else:
        _, _, Vt_in = np.linalg.svd(Xc, full_matrices=False)
        _, _, Vt_out = np.linalg.svd(Yc, full_matrices=False)
        eff_k = min(rank, Vt_in.shape[0], Vt_out.shape[0])
        V = Vt_in[:eff_k]
        U = Vt_out[:eff_k]

    eff_r = U.shape[0]
    K_raw = U @ M_ridge @ V.T  # eff_r x eff_r
    if mode.startswith("orthogonal"):
        K = polar_orthogonal(K_raw)
    elif mode.startswith("contractive") or mode == "bi_isometry":
        K = spectral_clip(K_raw, 1.0)
    else:
        K = K_raw

    R0 = None
    if mode == "bi_isometry":
        Ur, _, Vtr = np.linalg.svd(U.T @ V, full_matrices=False)
        R0 = Ur @ Vtr
        M_lin = R0 @ (np.eye(d) + V.T @ (K - np.eye(eff_r)) @ V)
        a_bias = b - (M_lin - np.eye(d)) @ mu_in + (R0 - np.eye(d)) @ mu_in
        return {"mode": mode, "rank": eff_r, "V": V, "U": U, "K": K, "mu_in": mu_in, "b": b, "M_lin": M_lin, "a_bias": a_bias, "op_norm": float(np.linalg.norm(M_lin, ord=2))}

    M_lin = np.eye(d) + U.T @ (K - np.eye(eff_r)) @ V
    a_bias = (b - (U.T @ (K - np.eye(eff_r)) @ V) @ mu_in) if centered else b
    return {"mode": mode, "rank": eff_r, "V": V, "U": U, "K": K, "mu_in": mu_in if centered else np.zeros(d), "b": b, "M_lin": M_lin, "a_bias": a_bias, "op_norm": float(np.linalg.norm(M_lin, ord=2))}


def compose_ops(hops: list[dict], reset_renorm: bool = False):
    """Return callable or (M_comp, a_comp, U_band) applying sequence without/with intermediate renorm."""
    d = hops[0]["mu_in"].shape[0]
    M_comp = np.eye(d)
    t_comp = np.zeros(d)
    for h in hops:
        M_comp = h["M_lin"] @ M_comp
        t_comp = h["M_lin"] @ t_comp + h["a_bias"]
    # Build orthonormal band basis from training shifts + output bases of hops
    raw_dirs = [h["U"] for h in hops] + [h["b"][None, :] for h in hops] + [t_comp[None, :]]
    stack = np.vstack(raw_dirs)
    Q, s, Vt = np.linalg.svd(stack, full_matrices=False)
    keep = s > 1e-6
    U_band = Vt[keep][:min(32, int(keep.sum()))]  # r_band x d orthonormal rows

    def apply(X: np.ndarray) -> np.ndarray:
        if not reset_renorm:
            return X @ M_comp.T + t_comp
        cur = X.copy()
        for h in hops:
            cur = l2_norm(cur @ h["M_lin"].T + h["a_bias"])
        return cur

    return apply, M_comp, t_comp, U_band


def fit_affine_bridge(X: np.ndarray, Y: np.ndarray, lam: float = 5.0):
    mx = X.mean(0, keepdims=True)
    my = Y.mean(0, keepdims=True)
    dx = X.shape[1]
    M = np.linalg.solve((X - mx).T @ (X - mx) + lam * np.eye(dx), (X - mx).T @ (Y - my)).T
    a = my.ravel() - M @ mx.ravel()
    return M, a


def apply_twoband_exit(Z: np.ndarray, U_band: np.ndarray, kappa: float, W_metric: np.ndarray | None = None) -> np.ndarray:
    """Decompose unnormalized state Z into z_par + z_perp, apply kappa weighting (and optional metric W)."""
    c = Z @ U_band.T
    Z_par = c @ U_band
    Z_perp = Z - Z_par
    weighted = kappa * Z_par + Z_perp
    if W_metric is not None:
        weighted = weighted @ W_metric.T
    return l2_norm(weighted)


def solve_kappa_interval_for_query(q_scores_par: np.ndarray, q_scores_perp: np.ndarray, pos_idx: int) -> tuple[float, float] | None:
    """Exact linear feasibility solver for Hit@1: kappa * s_par[pos] + s_perp[pos] > kappa * s_par[j] + s_perp[j] for all j != pos."""
    lo, hi = 0.0, 1e9
    sp_p, su_p = q_scores_par[pos_idx], q_scores_perp[pos_idx]
    for j in range(len(q_scores_par)):
        if j == pos_idx:
            continue
        a = sp_p - q_scores_par[j]  # need a * kappa + b > 0 -> a * kappa > -b
        b = su_p - q_scores_perp[j]
        if abs(a) <= 1e-12:
            if b <= 0.0:
                return None
        elif a > 0.0:
            lo = max(lo, -b / a)
        else:
            hi = min(hi, -b / a)
        if lo >= hi:
            return None
    return (lo, min(hi, 100.0))


def evaluate_mixed_pool(
    preds: np.ndarray,
    pool_vecs: np.ndarray,
    target_ids: np.ndarray,
    source_ids: np.ndarray,
    pool_entity_ids: list[str],
    pool_roles: list[str],
    q_entity_ids: list[str],
    target_role: str,
) -> dict:
    """Evaluate predictions over ONE full mixed candidate pool with mutually exclusive terminal error taxonomy."""
    Qn = l2_norm(preds)
    sims = Qn @ pool_vecs.T  # n_q x n_pool
    n_q = sims.shape[0]
    ranks = []
    margins = []
    cats = {"hit1": 0, "stayed_root": 0, "wrong_role": 0, "wrong_entity": 0, "other_distractor": 0}
    for i in range(n_q):
        row = sims[i]
        order = np.argsort(-row)
        top1 = int(order[0])
        tgt = int(target_ids[i])
        src = int(source_ids[i])
        rk = int(np.where(order == tgt)[0][0]) + 1
        ranks.append(rk)
        best_other = row[order[1]] if top1 == tgt else row[top1]
        margins.append(float(row[tgt] - best_other))
        if top1 == tgt:
            cats["hit1"] += 1
        elif top1 == src:
            cats["stayed_root"] += 1
        elif pool_entity_ids[top1] == q_entity_ids[i]:
            cats["wrong_role"] += 1
        elif pool_roles[top1] == target_role:
            cats["wrong_entity"] += 1
        else:
            cats["other_distractor"] += 1

    ranks_a = np.array(ranks)
    return {
        "n_queries": n_q,
        "hit1": cats["hit1"] / n_q,
        "r5": float((ranks_a <= 5).mean()),
        "r10": float((ranks_a <= 10).mean()),
        "mrr": float((1.0 / ranks_a).mean()),
        "mean_margin": float(np.mean(margins)),
        "errors": {k: v / n_q for k, v in cats.items()},
    }


def build_woodbury_metric(X_train: np.ndarray, eta: float = 0.25, rank: int = 32) -> np.ndarray:
    Xc = X_train - X_train.mean(0, keepdims=True)
    _, s, Vt = np.linalg.svd(Xc, full_matrices=False)
    kk = min(rank, len(s))
    vals = (s[:kk] ** 2) / max(len(X_train), 1)
    U = Vt[:kk]  # k x d
    inv_eta = 1.0 / eta
    w_scale = vals * inv_eta / (vals + eta)
    return inv_eta * np.eye(X_train.shape[1]) - (U.T * w_scale) @ U


def run_six_arm_fold(
    X_emb: np.ndarray,
    items: list[dict],
    roles_chain: list[str],
    e1_set: set[str],
    e2_set: set[str],
    dev_set: set[str],
    e3_set: set[str],
    matched_joint_train: bool = False,
    rank: int = 16,
    op_mode: str = "contractive_shared",
) -> dict:
    """Run M0 (if matched) .. M5 across disjoint or matched splits against full mixed pool."""
    pool_vecs = X_emb
    pool_eids = [it["entity_id"] for it in items]
    pool_roles = [it["role"] for it in items]

    by_et = defaultdict(dict)
    for idx_i, it in enumerate(items):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = idx_i

    def collect_chains(ents):
        rows = []
        for (eid, tpl), rm in sorted(by_et.items()):
            if eid in ents and all(r in rm for r in roles_chain):
                rows.append((eid, tpl, [rm[r] for r in roles_chain]))
        return rows

    ch_e1 = collect_chains(e1_set)
    ch_e2 = collect_chains(e2_set)
    ch_dev = collect_chains(dev_set)
    ch_e3 = collect_chains(e3_set)

    idx_e1 = np.array([c[2] for c in ch_e1])
    idx_e2 = np.array([c[2] for c in ch_e2])
    idx_dev = np.array([c[2] for c in ch_dev])
    idx_e3 = np.array([c[2] for c in ch_e3])

    k_hops = len(roles_chain) - 1
    assert k_hops >= 2

    # Assign disjoint hop training sets: hop h even uses E1 (or E1 U E2 if matched), odd uses E2!
    if matched_joint_train:
        hop_sets = [np.vstack([idx_e1, idx_e2]) for _ in range(k_hops)]
    else:
        hop_sets = [idx_e1 if (h % 2 == 0) else idx_e2 for h in range(k_hops)]

    # Fit shift-only offsets, dense affine maps, and identity-residual operators per hop
    shifts = []
    aff_hops = []
    res_hops = []
    shared_v = None
    if "shared" in op_mode:
        # Derive shared basis V once from hop 0 training displacements
        X0, Y0 = X_emb[hop_sets[0][:, 0]], X_emb[hop_sets[0][:, 1]]
        d0 = (Y0 - X0) - (Y0.mean(0) - X0.mean(0))
        _, _, Vt0 = np.linalg.svd(d0, full_matrices=False)
        shared_v = Vt0[:min(rank, Vt0.shape[0])]

    centered_flag = op_mode != "uncentered_shared"
    for h in range(k_hops):
        Xh = X_emb[hop_sets[h][:, h]]
        Yh = X_emb[hop_sets[h][:, h + 1]]
        shifts.append(Yh.mean(0) - Xh.mean(0))
        aff_hops.append(fit_affine_bridge(Xh, Yh, lam=5.0))
        res_hops.append(fit_residual_operator(Xh, Yh, rank=rank, mode=op_mode, shared_basis=shared_v, lam=5.0, centered=centered_flag))

    # Telescoping diagnostic
    sum_b = np.sum(shifts, axis=0)
    mu_src_all = X_emb[np.vstack([idx_e1, idx_e2])[:, 0]].mean(0)
    mu_dst_all = X_emb[np.vstack([idx_e1, idx_e2])[:, k_hops]].mean(0)
    telescoping_gap = float(np.linalg.norm(sum_b - (mu_dst_all - mu_src_all)))

    # Composed residual & affine predictors
    apply_res, M_res, t_res, U_band = compose_ops(res_hops, reset_renorm=False)
    apply_res_renorm, _, _, _ = compose_ops(res_hops, reset_renorm=True)

    def apply_aff_chain(X):
        cur = X.copy()
        for Mh, ah in aff_hops:
            cur = cur @ Mh.T + ah
        return cur

    # Fit optional Woodbury W strictly from E1 U E2 training corpus!
    W_met = build_woodbury_metric(X_emb[np.concatenate([idx_e1[:, k_hops], idx_e2[:, k_hops]])], eta=0.35, rank=24)

    # Tune kappa separately on DEV partition (0..10 grid)! Never touch E3 for policy tuning!
    X_dev_src = X_emb[idx_dev[:, 0]]
    Z_dev_res = apply_res(X_dev_src)
    Y_dev_aff = apply_aff_chain(X_dev_src)
    dev_tgt = idx_dev[:, k_hops]
    dev_src = idx_dev[:, 0]
    dev_eids = [c[0] for c in ch_dev]

    kappa_grid = (0.5, 1.0, 2.0, 3.0, 5.0, 8.0, 12.0, 16.0)
    best_k_m4, best_score_m4 = 1.0, -1.0
    best_k_m4w, best_score_m4w = 1.0, -1.0
    best_k_m5, best_score_m5 = 1.0, -1.0
    best_k_m5off, best_score_m5off = 1.0, -1.0

    for kp in kappa_grid:
        s4 = evaluate_mixed_pool(apply_twoband_exit(Z_dev_res, U_band, kp, None), pool_vecs, dev_tgt, dev_src, pool_eids, pool_roles, dev_eids, roles_chain[-1])
        if (s4["hit1"], s4["mrr"]) > (best_score_m4, -1.0) and s4["hit1"] > best_score_m4 or (s4["hit1"] == best_score_m4 and s4["mrr"] > 0):
            if s4["hit1"] + 0.01 * s4["mrr"] > best_score_m4:
                best_score_m4 = s4["hit1"] + 0.01 * s4["mrr"]
                best_k_m4 = kp
        s4w = evaluate_mixed_pool(apply_twoband_exit(Z_dev_res, U_band, kp, W_met), pool_vecs, dev_tgt, dev_src, pool_eids, pool_roles, dev_eids, roles_chain[-1])
        if s4w["hit1"] + 0.01 * s4w["mrr"] > best_score_m4w:
            best_score_m4w = s4w["hit1"] + 0.01 * s4w["mrr"]
            best_k_m4w = kp
        # M5 fused exact single-vector: normalize(x_hat + kp * a_hat)
        q5 = l2_norm(l2_norm(X_dev_src) + kp * l2_norm(Y_dev_aff))
        s5 = evaluate_mixed_pool(q5, pool_vecs, dev_tgt, dev_src, pool_eids, pool_roles, dev_eids, roles_chain[-1])
        if s5["hit1"] + 0.01 * s5["mrr"] > best_score_m5:
            best_score_m5 = s5["hit1"] + 0.01 * s5["mrr"]
            best_k_m5 = kp
        q5o = l2_norm(l2_norm(X_dev_src + sum_b) + kp * l2_norm(Y_dev_aff))
        s5o = evaluate_mixed_pool(q5o, pool_vecs, dev_tgt, dev_src, pool_eids, pool_roles, dev_eids, roles_chain[-1])
        if s5o["hit1"] + 0.01 * s5o["mrr"] > best_score_m5off:
            best_score_m5off = s5o["hit1"] + 0.01 * s5o["mrr"]
            best_k_m5off = kp

    # Now evaluate ALL arms cleanly on frozen E3!
    X_e3_src = X_emb[idx_e3[:, 0]]
    e3_tgt = idx_e3[:, k_hops]
    e3_src = idx_e3[:, 0]
    e3_eids = [c[0] for c in ch_e3]
    Z_e3_res = apply_res(X_e3_src)
    Y_e3_aff = apply_aff_chain(X_e3_src)

    arms = {}
    arms["identity"] = evaluate_mixed_pool(X_e3_src, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    if matched_joint_train:
        arms["M0_direct_mean_offset"] = evaluate_mixed_pool(X_e3_src + (mu_dst_all - mu_src_all), pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
        M_dir, a_dir = fit_affine_bridge(X_emb[hop_sets[0][:, 0]], X_emb[hop_sets[0][:, k_hops]], lam=5.0)
        arms["direct_affine"] = evaluate_mixed_pool(X_e3_src @ M_dir.T + a_dir, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
        res_dir = fit_residual_operator(X_emb[hop_sets[0][:, 0]], X_emb[hop_sets[0][:, k_hops]], rank=rank, mode=op_mode, shared_basis=shared_v, lam=5.0)
        apply_rd, _, _, U_rd = compose_ops([res_dir], reset_renorm=False)
        arms["direct_identity_residual_twoband"] = evaluate_mixed_pool(apply_twoband_exit(apply_rd(X_e3_src), U_rd, best_k_m4, None), pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])

    arms["M1_composed_mean_offset"] = evaluate_mixed_pool(X_e3_src + sum_b, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    arms["M2_composed_affine"] = evaluate_mixed_pool(Y_e3_aff, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    arms["M3_identity_residual_k1"] = evaluate_mixed_pool(Z_e3_res, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    arms["M3_step_renorm_control"] = evaluate_mixed_pool(apply_res_renorm(X_e3_src), pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    arms["M4_identity_residual_twoband"] = evaluate_mixed_pool(apply_twoband_exit(Z_e3_res, U_band, best_k_m4, None), pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    arms["M4_with_W_metric"] = evaluate_mixed_pool(apply_twoband_exit(Z_e3_res, U_band, best_k_m4w, W_met), pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])

    # M5 factored single-vector vs shortlist rerank(L=20)
    q_m5 = l2_norm(l2_norm(X_e3_src) + best_k_m5 * l2_norm(Y_e3_aff))
    arms["M5_factored_single_vec"] = evaluate_mixed_pool(q_m5, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])
    q_m5_off = l2_norm(l2_norm(X_e3_src + sum_b) + best_k_m5off * l2_norm(Y_e3_aff))
    arms["M5_factored_mean_offset_anchor"] = evaluate_mixed_pool(q_m5_off, pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])

    # Shortlist rerank comparator: top-20 from entity anchor X_e3_src, then rank within shortlist by M5 score!
    s_anchor = l2_norm(X_e3_src) @ pool_vecs.T
    s_role = l2_norm(Y_e3_aff) @ pool_vecs.T
    sl_ranks = []
    sl_hits = 0
    for i in range(len(X_e3_src)):
        top20 = np.argsort(-s_anchor[i])[:20]
        tgt = int(e3_tgt[i])
        if tgt in top20:
            scores_20 = s_anchor[i, top20] + best_k_m5 * s_role[i, top20]
            ord20 = top20[np.argsort(-scores_20)]
            rk = int(np.where(ord20 == tgt)[0][0]) + 1
            if rk == 1:
                sl_hits += 1
        else:
            rk = len(pool_vecs)  # Missed shortlist completely!
        sl_ranks.append(rk)
    arms["M5_shortlist20_rerank"] = {
        "hit1": sl_hits / len(X_e3_src),
        "r10": float((np.array(sl_ranks) <= 10).mean()),
        "shortlist20_recall": float((np.array(sl_ranks) < len(pool_vecs)).mean()),
        "mrr": float((1.0 / np.array(sl_ranks)).mean()),
    }

    # Swapped order control on k_hops == 2: apply hop1 before hop0!
    if k_hops == 2:
        apply_swap, _, _, _ = compose_ops([res_hops[1], res_hops[0]], reset_renorm=False)
        arms["swapped_order_M4"] = evaluate_mixed_pool(apply_twoband_exit(apply_swap(X_e3_src), U_band, best_k_m4, None), pool_vecs, e3_tgt, e3_src, pool_eids, pool_roles, e3_eids, roles_chain[-1])

    # Feasible kappa interval diagnostic on E3 for M4 (z_par, z_perp)!
    Z_par = (Z_e3_res @ U_band.T) @ U_band
    Z_perp = Z_e3_res - Z_par
    S_par = Z_par @ pool_vecs.T
    S_perp = Z_perp @ pool_vecs.T
    feasible_iv = []
    for i in range(len(X_e3_src)):
        iv = solve_kappa_interval_for_query(S_par[i], S_perp[i], int(e3_tgt[i]))
        if iv is not None:
            feasible_iv.append(iv)

    return {
        "chain": "->".join(roles_chain),
        "mode": op_mode,
        "rank": rank,
        "matched_joint": matched_joint_train,
        "telescoping_gap_norm": telescoping_gap,
        "hop_op_norms": [h["op_norm"] for h in res_hops],
        "dev_kappas": {"M4": best_k_m4, "M4_W": best_k_m4w, "M5": best_k_m5, "M5_off": best_k_m5off},
        "e3_feasible_kappa_rate": len(feasible_iv) / len(X_e3_src),
        "e3_feasible_kappa_median_bounds": [float(np.median([x[0] for x in feasible_iv])), float(np.median([x[1] for x in feasible_iv]))] if feasible_iv else None,
        "arms": arms,
    }


def main():
    t0 = time.perf_counter()
    corpus = json.loads((DATA / "gf2_observatory_corpus.json").read_text(encoding="utf-8"))
    items = corpus["items"]
    n_it = len(items)
    X_g = load_f32_matrix(DATA / "gf2_observatory_gemma300_q4.items.f32.bin", n_it, 768)
    X_j = load_f32_matrix(DATA / "gf2_observatory_jina_v5_nano_q4f16.items.f32.bin", n_it, 768)

    # Default frozen partition + 2 rotated disjoint partitions of the 48 entities!
    all_ents = sorted({it["entity_id"] for it in items})
    e1_0 = {it["entity_id"] for it in items if it["partition"] == "E1"}
    e2_0 = {it["entity_id"] for it in items if it["partition"] == "E2"}
    dev_0 = {it["entity_id"] for it in items if it["partition"] == "DEV"}
    e3_0 = {it["entity_id"] for it in items if it["partition"] == "E3"}

    # Rotations preserving disjointness & exact domain balance
    rng = np.random.default_rng(20261211)
    perm1 = [all_ents[i] for i in rng.permutation(len(all_ents))]
    e1_1, e2_1, dev_1, e3_1 = set(perm1[:16]), set(perm1[16:32]), set(perm1[32:40]), set(perm1[40:])
    perm2 = [all_ents[i] for i in rng.permutation(len(all_ents))]
    e1_2, e2_2, dev_2, e3_2 = set(perm2[:16]), set(perm2[16:32]), set(perm2[32:40]), set(perm2[40:])
    folds = [("frozen_stratified", e1_0, e2_0, dev_0, e3_0), ("rot1", e1_1, e2_1, dev_1, e3_1), ("rot2", e1_2, e2_2, dev_2, e3_2)]

    out = {"six_arm_folds": [], "operator_variant_ablation": [], "heterogeneous_disjoint_bridge": []}

    # 1. Six-arm evaluation across Gemma & Jina, Disjoint & Matched, 2-hop & 3-hop, over all 3 folds
    for mname, Xm in (("gemma", X_g), ("jina", X_j)):
        for fname, f1, f2, fd, f3 in folds:
            for chain in (["root_concept", "impl", "spec"], ["root_concept", "impl", "spec", "early"]):
                r_disj = run_six_arm_fold(Xm, items, chain, f1, f2, fd, f3, matched_joint_train=False, rank=16, op_mode="contractive_shared")
                r_disj["model"] = mname
                r_disj["fold"] = fname
                out["six_arm_folds"].append(r_disj)
                if fname == "frozen_stratified":
                    r_mat = run_six_arm_fold(Xm, items, chain, f1, f2, fd, f3, matched_joint_train=True, rank=16, op_mode="contractive_shared")
                    r_mat["model"] = mname
                    r_mat["fold"] = fname
                    out["six_arm_folds"].append(r_mat)

    # 2. Rank & Operator Mode Ablation on frozen_stratified (Gemma 2-hop)
    for rk in (4, 8, 16, 32, 64):
        res_rk = run_six_arm_fold(X_g, items, ["root_concept", "impl", "spec"], e1_0, e2_0, dev_0, e3_0, matched_joint_train=False, rank=rk, op_mode="contractive_shared")
        out["operator_variant_ablation"].append({"ablation": f"rank_{rk}_contractive", **{k: res_rk["arms"][k] for k in ("M3_identity_residual_k1", "M4_identity_residual_twoband", "M5_factored_single_vec")}})
    for mode in ("orthogonal_shared", "contractive_shared", "unconstrained_shared", "uncentered_shared", "bi_subspace", "bi_isometry"):
        res_m = run_six_arm_fold(X_g, items, ["root_concept", "impl", "spec"], e1_0, e2_0, dev_0, e3_0, matched_joint_train=False, rank=16, op_mode=mode)
        out["operator_variant_ablation"].append({
            "ablation": f"mode_{mode}",
            "hop_op_norms": res_m["hop_op_norms"],
            "M3": res_m["arms"]["M3_identity_residual_k1"],
            "M4": res_m["arms"]["M4_identity_residual_twoband"],
            "M5": res_m["arms"]["M5_factored_single_vec"],
        })

    # 3. Heterogeneous Disjoint Bridge: Gemma(E1) root->impl composed with Gemma->Jina impl->spec fitted strictly on E2 -> eval on E3 in Jina pool!
    by_et = defaultdict(dict)
    for idx_i, it in enumerate(items):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = idx_i
    e1_rows = np.array([[rm["root_concept"], rm["impl"]] for (eid, _), rm in sorted(by_et.items()) if eid in e1_0])
    e2_rows = np.array([[rm["impl"], rm["spec"]] for (eid, _), rm in sorted(by_et.items()) if eid in e2_0])
    e3_rows = [(eid, rm["root_concept"], rm["spec"]) for (eid, _), rm in sorted(by_et.items()) if eid in e3_0]
    e3_arr = np.array([[r[1], r[2]] for r in e3_rows])
    e3_eids = [r[0] for r in e3_rows]
    pool_eids = [it["entity_id"] for it in items]
    pool_roles = [it["role"] for it in items]

    # Hop 1 in Gemma (E1 only): M1_g (affine) vs residual
    M_g1, a_g1 = fit_affine_bridge(X_g[e1_rows[:, 0]], X_g[e1_rows[:, 1]], lam=5.0)
    r_g1 = fit_residual_operator(X_g[e1_rows[:, 0]], X_g[e1_rows[:, 1]], rank=16, mode="contractive_shared")
    # Hop 2 Gemma -> Jina (E2 only, disjoint entities!)
    M_gj2, a_gj2 = fit_affine_bridge(X_g[e2_rows[:, 0]], X_j[e2_rows[:, 1]], lam=5.0)
    # Also direct cross-space Gemma(root) -> Jina(impl) anchor map on E1 to provide Jina-space entity anchor for M5!
    M_anc, a_anc = fit_affine_bridge(X_g[e1_rows[:, 0]], X_j[e1_rows[:, 0]], lam=5.0)

    pred_aff_bridge = (X_g[e3_arr[:, 0]] @ M_g1.T + a_g1) @ M_gj2.T + a_gj2
    pred_res_bridge = ((X_g[e3_arr[:, 0]] @ r_g1["M_lin"].T + r_g1["a_bias"]) @ M_gj2.T + a_gj2)
    anc_j = X_g[e3_arr[:, 0]] @ M_anc.T + a_anc
    q_m5_bridge = l2_norm(l2_norm(anc_j) + 2.0 * l2_norm(pred_aff_bridge))
    out["heterogeneous_disjoint_bridge"] = {
        "description": "Zero-shot disjoint-entity heterogeneous bridge Gemma(E1: root->impl) o Gemma->Jina(E2: impl->spec) evaluated on E3 inside Jina mixed pool (no shared entities between hops)",
        "composed_affine_bridge": evaluate_mixed_pool(pred_aff_bridge, X_j, e3_arr[:, 1], e3_arr[:, 0], pool_eids, pool_roles, e3_eids, "spec"),
        "identity_residual_plus_bridge": evaluate_mixed_pool(pred_res_bridge, X_j, e3_arr[:, 1], e3_arr[:, 0], pool_eids, pool_roles, e3_eids, "spec"),
        "m5_cross_space_anchor_plus_bridge": evaluate_mixed_pool(q_m5_bridge, X_j, e3_arr[:, 1], e3_arr[:, 0], pool_eids, pool_roles, e3_eids, "spec"),
    }

    out["elapsed_s"] = round(time.perf_counter() - t0, 2)
    out_p = ARTIFACTS / "stage2_six_arm_results.json"
    out_p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Wrote {out_p} in {out['elapsed_s']}s")


if __name__ == "__main__":
    main()
