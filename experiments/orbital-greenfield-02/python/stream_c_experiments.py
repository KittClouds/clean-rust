"""ORBITAL II Stream C (C3-C8): Displacement ANOVA, Nuisance-Resistant Subspaces, Identity Pareto & Locked Final Eval."""
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def normalize_rows(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12)


def canonical_j(d: int) -> np.ndarray:
    j0 = np.zeros((d, d), dtype=np.float64)
    for k in range(0, d - 1, 2):
        j0[k, k + 1] = -1.0
        j0[k + 1, k] = 1.0
    return j0


def polar_ortho(m: np.ndarray) -> np.ndarray:
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt


def skew_polar_with_prior(x: np.ndarray, y: np.ndarray, reg_j: np.ndarray, eps: float = 1e-4) -> np.ndarray:
    c = 0.5 * (y.T @ x - x.T @ y) + eps * reg_j
    p = polar_ortho(c)
    return 0.5 * (p - p.T)


def fit_angle(x: np.ndarray, j: np.ndarray, y: np.ndarray) -> float:
    return math.atan2(float(np.sum((x @ j.T) * y)), float(np.sum(x * y)))


def effective_rank(svals: np.ndarray) -> float:
    p = svals / np.maximum(np.sum(svals), 1e-12)
    p = p[p > 1e-12]
    return float(math.exp(-np.sum(p * np.log(p))))


def qr_orthonormalize(M: np.ndarray) -> np.ndarray:
    q, _ = np.linalg.qr(M, mode="reduced")
    return q


def solve_gevd_symmetric(A: np.ndarray, B: np.ndarray, k: int) -> np.ndarray:
    """Solves A v = lambda B v via eigendecomposition of B^{-1/2} A B^{-1/2} without scipy, returning QR-orthonormal V_k."""
    vals_b, vecs_b = np.linalg.eigh(0.5 * (B + B.T))
    inv_sqrt = vecs_b @ np.diag(1.0 / np.sqrt(np.maximum(vals_b, 1e-8))) @ vecs_b.T
    M = inv_sqrt @ (0.5 * (A + A.T)) @ inv_sqrt
    _, vecs_m = np.linalg.eigh(0.5 * (M + M.T))
    raw = inv_sqrt @ vecs_m[:, ::-1][:, :k]
    return qr_orthonormalize(raw)


def apply_local(x: np.ndarray, V: np.ndarray, Rk: np.ndarray, shift: np.ndarray | None = None, mode: str = "pure_rot") -> np.ndarray:
    p = x @ V
    if mode == "pure_rot":
        delta = p @ (Rk.T - np.eye(Rk.shape[0]))
        return normalize_rows(x + delta @ V.T)
    if mode == "local_shift":
        return normalize_rows(x + (shift @ V.T))
    if mode == "shift_rot_global_norm":
        z = p @ Rk.T + shift
        delta = z - p
        return normalize_rows(x + delta @ V.T)
    if mode == "shift_rot_block_norm":
        z = p @ Rk.T + shift
        p_norm = np.linalg.norm(p, axis=1, keepdims=True)
        z_norm = np.linalg.norm(z, axis=1, keepdims=True)
        scale = np.where((p_norm > 1e-10) & (z_norm > 1e-10), p_norm / np.maximum(z_norm, 1e-12), 1.0)
        z_scaled = np.where((p_norm > 1e-10) & (z_norm > 1e-10), scale * z, p)
        delta = z_scaled - p
        # Exact complement untouched + exact unit norm
        return x + delta @ V.T
    raise ValueError(mode)


def w_cosine_sim(preds: np.ndarray, pool: np.ndarray, W: np.ndarray | None = None) -> np.ndarray:
    if W is None:
        return preds @ pool.T
    Pw = preds @ W
    Qw = pool @ W
    pn = np.sqrt(np.maximum(np.sum(Pw * preds, axis=1, keepdims=True), 1e-12))
    qn = np.sqrt(np.maximum(np.sum(Qw * pool, axis=1, keepdims=True), 1e-12))
    return (Pw @ pool.T) / (pn @ qn.T)


def load_factorial(model_id: str, dim: int = 768):
    corp = json.loads((DATA / "factorial_corpus.json").read_text(encoding="utf-8"))
    items = corp["items"]
    x = np.fromfile(DATA / f"factorial_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(items), dim).astype(np.float64)
    return items, normalize_rows(x)


def analyze_model(model_id: str) -> dict:
    items, x = load_factorial(model_id, 768)
    rels = ["impl", "sup", "ref", "hyp", "corr"]
    by_etr = {(it["split"], it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}

    # Gather balanced train_dev entities (E01..E10) across training templates (t00..t09)
    tr_ents = sorted({it["entity_id"] for it in items if it["split"] == "train_dev"})
    tr_tpls = sorted({it["template_id"] for it in items if it["split"] == "train_dev"})
    E, T = len(tr_ents), len(tr_tpls)

    # 1. C3: Exact Balanced Nested ANOVA + Template Effect Decomposition on train_dev (and E01..E10 across t00..t15)
    anova_census = {}
    for rel in rels:
        D = np.zeros((E, T, 768), dtype=np.float64)
        X0 = np.zeros((E, T, 768), dtype=np.float64)
        for ei, eid in enumerate(tr_ents):
            for ti, tid in enumerate(tr_tpls):
                i0 = by_etr[("train_dev", eid, tid, "root_concept")]
                i1 = by_etr[("train_dev", eid, tid, rel)]
                X0[ei, ti] = x[i0]
                D[ei, ti] = x[i1] - x[i0]
        d_bar = np.mean(D, axis=(0, 1))  # shared shift
        d_e = np.mean(D, axis=1)  # (E, 768) entity mean contrast across templates
        d_t = np.mean(D, axis=0)  # (T, 768) template mean effect across entities
        total_ss = float(np.sum(D * D))
        shift_ss = float(E * T * np.sum(d_bar * d_bar))
        entity_ss = float(T * np.sum((d_e - d_bar) ** 2))
        within_tpl_ss = float(np.sum((D - d_e[:, None, :]) ** 2))
        tpl_main_ss = float(E * np.sum((d_t - d_bar) ** 2))
        inter_ss = float(np.sum((D - d_e[:, None, :] - d_t[None, :, :] + d_bar) ** 2))

        _, sv_raw, _ = np.linalg.svd(D.reshape(-1, 768), full_matrices=False)
        _, sv_avg, _ = np.linalg.svd(d_e, full_matrices=False)
        # Cross-template cosine between train mean shift vs unseen eval_template shift
        D_un = []
        for eid in tr_ents:
            for tid in sorted({it["template_id"] for it in items if it["split"] == "eval_template"}):
                D_un.append(x[by_etr[("eval_template", eid, tid, rel)]] - x[by_etr[("eval_template", eid, tid, "root_concept")]])
        d_un_bar = np.mean(np.array(D_un), axis=0)
        cross_tpl_cos = float(np.dot(d_bar / max(1e-12, np.linalg.norm(d_bar)), d_un_bar / max(1e-12, np.linalg.norm(d_un_bar))))

        anova_census[rel] = {
            "total_ss": total_ss,
            "frac_shared_shift": shift_ss / total_ss,
            "frac_entity_coupled": entity_ss / total_ss,
            "frac_within_entity_linguistic": within_tpl_ss / total_ss,
            "frac_tpl_main_effect": tpl_main_ss / total_ss,
            "frac_entity_tpl_interaction": inter_ss / total_ss,
            "erank_raw_diff": effective_rank(sv_raw),
            "erank_paired_avg_diff": effective_rank(sv_avg),
            "train_vs_unseen_shift_cos": cross_tpl_cos,
        }

    # Pre-build evaluation pools cleanly! (NEVER include eval_final_reserved inside any DEV pool)
    dev_splits = ["eval_entity", "eval_template", "eval_campaign", "eval_proposition", "eval_joint"]
    split_pools = {sp: [i for i, it in enumerate(items) if it["split"] == sp] for sp in dev_splits + ["eval_final_reserved", "eval_natural"]}

    def evaluate_operator(rel: str, V: np.ndarray | None, op_fn, split_name: str, W_metric: np.ndarray | None = None, P_E: np.ndarray | None = None):
        pool_idxs = split_pools[split_name]
        pool_vecs = x[pool_idxs]
        pos_map = {oi: p for p, oi in enumerate(pool_idxs)}
        roots = [i for i in pool_idxs if items[i]["role"] == "root_concept"]
        tgt_idxs = [by_etr[(split_name, items[ri]["entity_id"], items[ri]["template_id"], rel)] for ri in roots]
        X_ev = x[roots]
        preds = normalize_rows(op_fn(X_ev))
        sc_full = w_cosine_sim(preds, pool_vecs, W_metric)
        full_h1, full_ex_h1, same6_h1, nonroot5_h1, full_mrr, full_ex_mrr, tgt_cos, wr_ent_ex_root = [], [], [], [], [], [], [], []
        nonroot_positions = [pos for pos, oi in enumerate(pool_idxs) if items[oi]["role"] != "root_concept"]
        for k_i, ri in enumerate(roots):
            it0 = items[ri]
            t_oi = tgt_idxs[k_i]
            t_pos = pos_map[t_oi]
            row = sc_full[k_i]
            best_pos = int(np.argmax(row))
            best_it = items[pool_idxs[best_pos]]
            full_h1.append(1.0 if best_pos == t_pos else 0.0)
            rank_full = int(np.sum(row > row[t_pos])) + 1
            full_mrr.append(1.0 / rank_full)
            tgt_cos.append(float(np.dot(preds[k_i], x[t_oi])))
            # Target-role full pool (excludes root_concept distractors cleanly)
            ex_scores = row[nonroot_positions]
            best_ex_pos = nonroot_positions[int(np.argmax(ex_scores))]
            best_ex_it = items[pool_idxs[best_ex_pos]]
            full_ex_h1.append(1.0 if best_ex_pos == t_pos else 0.0)
            rank_ex = int(np.sum(ex_scores > row[t_pos])) + 1
            full_ex_mrr.append(1.0 / rank_ex)
            wr_ent_ex_root.append(1.0 if best_ex_it["entity_id"] != it0["entity_id"] else 0.0)

            same_pos = [pos_map[oi] for oi in pool_idxs if items[oi]["group_id"] == it0["group_id"]]
            best_s = max(same_pos, key=lambda sp: row[sp])
            same6_h1.append(1.0 if best_s == t_pos else 0.0)
            same_nr = [pos_map[oi] for oi in pool_idxs if items[oi]["group_id"] == it0["group_id"] and items[oi]["role"] != "root_concept"]
            best_nr = max(same_nr, key=lambda sp: row[sp])
            nonroot5_h1.append(1.0 if best_nr == t_pos else 0.0)
        pe_leak = float(np.mean(np.linalg.norm((preds - X_ev) @ P_E, axis=1))) if P_E is not None and P_E.shape[1] > 0 else 0.0
        return {
            "n": len(roots),
            "full_pool_size": len(pool_idxs),
            "full_hit1": float(np.mean(full_h1)),
            "full_hit1_excl_root": float(np.mean(full_ex_h1)),
            "same6_hit1": float(np.mean(same6_h1)),
            "nonroot5_hit1": float(np.mean(nonroot5_h1)),
            "full_mrr": float(np.mean(full_mrr)),
            "full_mrr_excl_root": float(np.mean(full_ex_mrr)),
            "target_cos": float(np.mean(tgt_cos)),
            "wrong_entity_excl_root": float(np.mean(wr_ent_ex_root)),
            "pe_identity_leak": pe_leak,
        }

    # Global entity identity subspace P_E built from train_dev entity centroids (strictly train_dev!)
    ent_centroids = np.array([
        np.mean(x[[i for i, it in enumerate(items) if it["split"] == "train_dev" and it["entity_id"] == eid]], axis=0)
        for eid in tr_ents
    ])
    _, _, vt_ent = np.linalg.svd(ent_centroids - np.mean(ent_centroids, axis=0), full_matrices=False)
    # Build extended orthonormal identity basis over all 768D from entity+role diffs when m_E > 10? Wait: ent_centroids only has 10 entities -> rank <= 9!
    # So use ALL training entity-template x_{e, r_0, t} minus role mean to span up to 64 identity dims strictly from train_dev!
    X_root_tr_all = np.array([x[i] for i, it in enumerate(items) if it["split"] == "train_dev" and it["role"] == "root_concept"])
    _, _, vt_root_id = np.linalg.svd(X_root_tr_all - np.mean(X_root_tr_all, axis=0), full_matrices=False)

    # Helper to construct operators given training template subset
    def fit_and_eval_rel(rel: str, n_train_tpls: int = 10, rank_k: int = 16, gamma: float = 0.2, eta: float = 0.05, m_E: int = 0):
        use_tpls = tr_tpls[:n_train_tpls]
        X_all, Y_all, diffs_e_avg, X_e_avg, Y_e_avg = [], [], [], [], []
        tpl_resids = []
        for eid in tr_ents:
            d_list, x_list, y_list = [], [], []
            for tid in use_tpls:
                i0 = by_etr[("train_dev", eid, tid, "root_concept")]
                i1 = by_etr[("train_dev", eid, tid, rel)]
                X_all.append(x[i0]); Y_all.append(x[i1])
                d_list.append(x[i1] - x[i0]); x_list.append(x[i0]); y_list.append(x[i1])
            d_bar_e = np.mean(np.array(d_list), axis=0)
            diffs_e_avg.append(d_bar_e)
            X_e_avg.append(np.mean(np.array(x_list), axis=0))
            Y_e_avg.append(np.mean(np.array(y_list), axis=0))
            for d_single in d_list:
                tpl_resids.append(d_single - d_bar_e)
        X_all, Y_all = np.array(X_all), np.array(Y_all)
        diffs_e_avg = np.array(diffs_e_avg)
        tpl_resids = np.array(tpl_resids)
        X_e_avg, Y_e_avg = np.array(X_e_avg), np.array(Y_e_avg)

        # Ordinary difference SVD basis
        _, _, vt_ord = np.linalg.svd(Y_all - X_all, full_matrices=False)
        V_ord = qr_orthonormalize(vt_ord[:rank_k].T)

        # Nuisance-resistant GEVD: C_R v = lambda (C_T + gamma C_E + eta I) v
        C_R = (diffs_e_avg.T @ diffs_e_avg) / max(1, len(diffs_e_avg))
        C_T = (tpl_resids.T @ tpl_resids) / max(1, len(tpl_resids))
        Xc = X_all - np.mean(X_all, axis=0)
        C_E = (Xc.T @ Xc) / max(1, len(Xc))
        B = C_T + gamma * C_E + eta * np.eye(768)
        V_nr_raw = solve_gevd_symmetric(C_R, B, rank_k)

        P_E = vt_root_id[:m_E].T if m_E > 0 else np.zeros((768, 0))
        if m_E > 0:
            V_nr = qr_orthonormalize(V_nr_raw - P_E @ (P_E.T @ V_nr_raw))
        else:
            V_nr = V_nr_raw

        # Fit operators on both V_ord and V_nr using paired training samples
        def fit_block_ops(V):
            k_eff = V.shape[1]
            Xs, Ys = X_all @ V, Y_all @ V
            Jk = skew_polar_with_prior(Xs, Ys, canonical_j(k_eff), eps=1e-4)
            th = fit_angle(Xs, Jk, Ys)
            Rk_hopf = math.cos(th) * np.eye(k_eff) + math.sin(th) * Jk
            Rk_proc = polar_ortho(Ys.T @ Xs)
            Wk_ridge = np.linalg.solve(Xs.T @ Xs + 0.5 * np.eye(k_eff), Xs.T @ Ys).T
            # Paired average shift inside active block
            b_r = np.mean((Y_e_avg - X_e_avg) @ V, axis=0)
            # Fit shift-plus-rotation jointly: centered R_sr after removing mean shift
            Xsc = Xs - np.mean(Xs, axis=0)
            Ysc = Ys - np.mean(Ys, axis=0)
            R_sr = polar_ortho(Ysc.T @ Xsc)
            b_sr = np.mean(Ys, axis=0) - R_sr @ np.mean(Xs, axis=0)
            return Rk_hopf, Rk_proc, Wk_ridge, b_r, R_sr, b_sr

        Ro_h, Ro_p, Ro_r, bo_r, Ro_sr, bo_sr = fit_block_ops(V_ord)
        Rn_h, Rn_p, Rn_r, bn_r, Rn_sr, bn_sr = fit_block_ops(V_nr)
        W_mat = np.linalg.inv(C_T + eta * np.eye(768))
        mu_glob = np.mean(Y_e_avg - X_e_avg, axis=0)
        Rp_full = polar_ortho(Y_all.T @ X_all)

        return {
            "V_ord": V_ord, "V_nr": V_nr, "W_mat": W_mat, "P_E": P_E, "mu_glob": mu_glob,
            "ops": {
                "unmodified_input": (None, lambda xv: xv),
                "mean_offset_glob": (None, lambda xv: normalize_rows(xv + mu_glob)),
                "global_procrustes": (None, lambda xv: normalize_rows(xv @ Rp_full.T)),
                "ord_local_shift": (V_ord, lambda xv: apply_local(xv, V_ord, np.eye(V_ord.shape[1]), bo_r, "local_shift")),
                "ord_pure_hopf": (V_ord, lambda xv: apply_local(xv, V_ord, Ro_h, None, "pure_rot")),
                "ord_local_procrustes": (V_ord, lambda xv: apply_local(xv, V_ord, Ro_p, None, "pure_rot")),
                "ord_shift_rot_global": (V_ord, lambda xv: apply_local(xv, V_ord, Ro_sr, bo_sr, "shift_rot_global_norm")),
                "ord_shift_rot_block": (V_ord, lambda xv: apply_local(xv, V_ord, Ro_sr, bo_sr, "shift_rot_block_norm")),
                "nr_local_shift": (V_nr, lambda xv: apply_local(xv, V_nr, np.eye(V_nr.shape[1]), bn_r, "local_shift")),
                "nr_pure_hopf": (V_nr, lambda xv: apply_local(xv, V_nr, Rn_h, None, "pure_rot")),
                "nr_local_procrustes": (V_nr, lambda xv: apply_local(xv, V_nr, Rn_p, None, "pure_rot")),
                "nr_local_ridge": (V_nr, lambda xv: apply_local(xv, V_nr, Rn_r, None, "pure_rot")),
                "nr_shift_rot_global": (V_nr, lambda xv: apply_local(xv, V_nr, Rn_sr, bn_sr, "shift_rot_global_norm")),
                "nr_shift_rot_block": (V_nr, lambda xv: apply_local(xv, V_nr, Rn_sr, bn_sr, "shift_rot_block_norm")),
            },
        }

    # --- Experiment C6 + C7: Full Comparison across all DEV splits (T=10, k=16, m_E=0) ---
    dev_table = {sp: {} for sp in dev_splits}
    metric_2x2 = {sp: {} for sp in dev_splits}
    for rel in rels:
        bundle = fit_and_eval_rel(rel, n_train_tpls=10, rank_k=16, gamma=0.2, eta=0.05, m_E=0)
        W_m = bundle["W_mat"]
        for sp in dev_splits:
            for oname, (V, fn) in bundle["ops"].items():
                res = evaluate_operator(rel, V, fn, sp, None, None)
                dev_table[sp].setdefault(oname, []).append(res)
            # 2x2 factorial: (ord vs nr pure_hopf & shift_rot_global) x (cosine vs W_mat)
            for tag, fn in [
                ("ord_hopf_cos", bundle["ops"]["ord_pure_hopf"][1]),
                ("nr_hopf_cos", bundle["ops"]["nr_pure_hopf"][1]),
                ("ord_sr_cos", bundle["ops"]["ord_shift_rot_global"][1]),
                ("nr_sr_cos", bundle["ops"]["nr_shift_rot_global"][1]),
            ]:
                metric_2x2[sp].setdefault(tag, []).append(evaluate_operator(rel, None, fn, sp, None, None))
            for tag, fn in [
                ("ord_hopf_W", bundle["ops"]["ord_pure_hopf"][1]),
                ("nr_hopf_W", bundle["ops"]["nr_pure_hopf"][1]),
                ("ord_sr_W", bundle["ops"]["ord_shift_rot_global"][1]),
                ("nr_sr_W", bundle["ops"]["nr_shift_rot_global"][1]),
            ]:
                metric_2x2[sp].setdefault(tag, []).append(evaluate_operator(rel, None, fn, sp, W_m, None))

    def agg_split(tbl):
        return {
            sp: {
                op: {k: float(np.mean([r[k] for r in rows])) for k in rows[0]}
                for op, rows in ops_d.items()
            }
            for sp, ops_d in tbl.items()
        }

    # --- Experiment C4b: Template Diversity Sweep T in [2, 4, 8, 10] on eval_joint & eval_template ---
    tpl_sweep = {}
    for n_t in [2, 4, 8, 10]:
        rows_ord_jt, rows_nr_jt, rows_sr_jt = [], [], []
        for rel in rels:
            b = fit_and_eval_rel(rel, n_train_tpls=n_t, rank_k=16, gamma=0.2, eta=0.05, m_E=0)
            rows_ord_jt.append(evaluate_operator(rel, None, b["ops"]["ord_pure_hopf"][1], "eval_joint"))
            rows_nr_jt.append(evaluate_operator(rel, None, b["ops"]["nr_pure_hopf"][1], "eval_joint"))
            rows_sr_jt.append(evaluate_operator(rel, None, b["ops"]["nr_shift_rot_global"][1], "eval_joint"))
        tpl_sweep[f"T={n_t}"] = {
            "ord_pure_hopf_ex_root_h1": float(np.mean([r["full_hit1_excl_root"] for r in rows_ord_jt])),
            "nr_pure_hopf_ex_root_h1": float(np.mean([r["full_hit1_excl_root"] for r in rows_nr_jt])),
            "nr_shift_rot_ex_root_h1": float(np.mean([r["full_hit1_excl_root"] for r in rows_sr_jt])),
        }

    # --- Experiment C5: Identity Conservation Pareto Sweep m_E in [0, 8, 16, 32, 64] ---
    pareto_me = {}
    for me in [0, 8, 16, 32, 64]:
        rows_ee, rows_jt = [], []
        for rel in rels:
            b = fit_and_eval_rel(rel, n_train_tpls=10, rank_k=16, gamma=0.2, eta=0.05, m_E=me)
            pe_mat = vt_root_id[:me].T if me > 0 else vt_root_id[:16].T
            rows_ee.append(evaluate_operator(rel, None, b["ops"]["nr_shift_rot_block"][1], "eval_entity", None, pe_mat))
            rows_jt.append(evaluate_operator(rel, None, b["ops"]["nr_shift_rot_block"][1], "eval_joint", None, pe_mat))
        pareto_me[f"m_E={me}"] = {
            "eval_entity_ex_root_h1": float(np.mean([r["full_hit1_excl_root"] for r in rows_ee])),
            "eval_joint_ex_root_h1": float(np.mean([r["full_hit1_excl_root"] for r in rows_jt])),
            "eval_entity_pe_leak": float(np.mean([r["pe_identity_leak"] for r in rows_ee])),
            "eval_entity_tgt_cos": float(np.mean([r["target_cos"] for r in rows_ee])),
        }

    # --- Experiment C8: LOCKED FINAL EVALUATION on untouched eval_final_reserved & eval_natural ---
    # Lock operators from standard T=10, k=16, gamma=0.2, eta=0.05, m_E=0 DEV setup
    final_locked = {"eval_final_reserved": {}, "eval_natural": {}}
    final_ops = ["unmodified_input", "mean_offset_glob", "global_procrustes", "ord_pure_hopf", "ord_shift_rot_global", "nr_pure_hopf", "nr_local_procrustes", "nr_shift_rot_global", "nr_shift_rot_block"]
    for sp_f in ["eval_final_reserved", "eval_natural"]:
        tmp = {op: [] for op in final_ops}
        for rel in rels:
            b = fit_and_eval_rel(rel, n_train_tpls=10, rank_k=16, gamma=0.2, eta=0.05, m_E=0)
            for op in final_ops:
                tmp[op].append(evaluate_operator(rel, None, b["ops"][op][1], sp_f))
        final_locked[sp_f] = {op: {k: float(np.mean([r[k] for r in rows])) for k in rows[0]} for op, rows in tmp.items()}

    return {
        "model_id": model_id,
        "anova_displacement_census": anova_census,
        "dev_operators_by_split": agg_split(dev_table),
        "metric_2x2_factorial": agg_split(metric_2x2),
        "template_diversity_sweep_joint": tpl_sweep,
        "identity_protection_pareto_me": pareto_me,
        "locked_final_untouched_eval": final_locked,
    }


def main():
    out = {
        "contract": "orbital.stream-c-factorial-geometry/v1",
        "models": {mid: analyze_model(mid) for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]},
    }
    p = ARTIFACTS / "stream_c_factorial_results.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for mid, md in out["models"].items():
        print(f"\n=== STREAM C SUMMARY: {mid} ===")
        print("ANOVA mean across 5 rels:")
        keys_a = ["frac_shared_shift", "frac_entity_coupled", "frac_within_entity_linguistic", "frac_tpl_main_effect", "frac_entity_tpl_interaction", "erank_raw_diff", "erank_paired_avg_diff", "train_vs_unseen_shift_cos"]
        for ka in keys_a:
            print(f"  {ka:32s}: {sum(md['anova_displacement_census'][r][ka] for r in md['anova_displacement_census'])/5:.4f}")
        print("DEV eval_joint Excl-Root Full Hit@1 / nonroot5:")
        for op, ov in md["dev_operators_by_split"]["eval_joint"].items():
            print(f"  {op:24s}: full={ov['full_hit1']:.3f} ex_root={ov['full_hit1_excl_root']:.3f} nr5={ov['nonroot5_hit1']:.3f} wrong_e={ov['wrong_entity_excl_root']:.3f}")
        print("Template sweep (eval_joint ex_root):", md["template_diversity_sweep_joint"])
        print("Final Reserved (ex_root):", {k: round(v["full_hit1_excl_root"], 4) for k, v in md["locked_final_untouched_eval"]["eval_final_reserved"].items()})
        print("Natural Source (ex_root):", {k: round(v["full_hit1_excl_root"], 4) for k, v in md["locked_final_untouched_eval"]["eval_natural"].items()})


if __name__ == "__main__":
    main()
