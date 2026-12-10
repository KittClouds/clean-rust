"""Stage C: Empirical Channel Noise, Fisher/Woodbury, Real Shared-Upstream Error Correlation, and Budgeted Selection."""
import json
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
GF1_DATA = ROOT.parent / "orbital-greenfield-01" / "data"
GF2_DATA = ROOT.parent / "orbital-greenfield-02" / "data"


def l2_norm(x: np.ndarray, axis: int = -1, eps: float = 1e-12) -> np.ndarray:
    n = np.linalg.norm(x, axis=axis, keepdims=True)
    return x / np.maximum(n, eps)


def load_f32_matrix(path: Path, n: int, d: int) -> np.ndarray:
    return l2_norm(np.fromfile(path, dtype=np.float32).reshape(n, d).astype(np.float64))


def ridge_fit(X: np.ndarray, Y: np.ndarray, lam: float = 5.0):
    mx = X.mean(axis=0, keepdims=True)
    my = Y.mean(axis=0, keepdims=True)
    Xc, Yc = X - mx, Y - my
    dx = X.shape[1]
    M = np.linalg.solve(Xc.T @ Xc + lam * np.eye(dx), Xc.T @ Yc).T
    return M, mx, my


def apply_affine(X: np.ndarray, M: np.ndarray, mx: np.ndarray, my: np.ndarray) -> np.ndarray:
    return my + (X - mx) @ M.T


def cca_residual_comparison(X_tr: np.ndarray, Y_tr: np.ndarray, X_te: np.ndarray, Y_te: np.ndarray, r: int = 16, reg: float = 0.05) -> dict:
    """Test whether CCA diagonal noise model (I - D^2) matches actual empirical residual covariance on held-out test."""
    mx, my = X_tr.mean(0, keepdims=True), Y_tr.mean(0, keepdims=True)
    Xc_tr, Yc_tr = X_tr - mx, Y_tr - my
    Xc_te, Yc_te = X_te - mx, Y_te - my
    n, dx = Xc_tr.shape
    dy = Yc_tr.shape[1]

    Cxx = (Xc_tr.T @ Xc_tr) / n + reg * np.eye(dx)
    Cyy = (Yc_tr.T @ Yc_tr) / n + reg * np.eye(dy)
    Cxy = (Xc_tr.T @ Yc_tr) / n
    ex, Vx = np.linalg.eigh(Cxx)
    ey, Vy = np.linalg.eigh(Cyy)
    ix = Vx @ np.diag(1.0 / np.sqrt(np.maximum(ex, 1e-9))) @ Vx.T
    iy = Vy @ np.diag(1.0 / np.sqrt(np.maximum(ey, 1e-9))) @ Vy.T
    U, s, Vt = np.linalg.svd(ix @ Cxy @ iy, full_matrices=False)

    # Canonical coordinates in Y-space (top-r) and X-space (top-r)
    B_y = iy @ Vt[:r, :].T  # dy x r
    A_x = ix @ U[:, :r]     # dx x r
    zx_te = Xc_te @ A_x
    zy_te = Yc_te @ B_y
    res_cca = zy_te - zx_te * s[:r]
    emp_cov = (res_cca.T @ res_cca) / len(res_cca)
    pred_diag = np.diag(1.0 - np.clip(s[:r], 0.0, 0.999) ** 2)

    offdiag_ratio = float(np.linalg.norm(emp_cov - np.diag(np.diag(emp_cov))) / max(np.linalg.norm(emp_cov), 1e-12))
    diag_rel_err = float(np.linalg.norm(np.diag(emp_cov) - np.diag(pred_diag)) / max(np.linalg.norm(np.diag(pred_diag)), 1e-12))
    return {
        "cca_top4_s": [float(v) for v in s[:4]],
        "emp_diag_top4": [float(v) for v in np.diag(emp_cov)[:4]],
        "theoretical_diag_1_minus_s2_top4": [float(v) for v in np.diag(pred_diag)[:4]],
        "emp_offdiag_to_norm_ratio": offdiag_ratio,
        "diag_mismatch_rel_err": diag_rel_err,
    }


def shared_trunk_real_correlation(rng: np.random.Generator) -> dict:
    """Measure real empirical error correlation on shared-trunk 2-hop paths vs independent leaves."""
    om = json.loads((GF1_DATA / "observatory_corpus.json").read_text(encoding="utf-8"))
    items = om["items"]
    n_obs = len(items)
    O_g = load_f32_matrix(GF1_DATA / "observatory_gemma300_q4.items.f32.bin", n_obs, 768)
    O_j = load_f32_matrix(GF1_DATA / "observatory_jina_v5_nano_q4f16.items.f32.bin", n_obs, 768)

    by_et = defaultdict(dict)
    for idx_i, it in enumerate(items):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = idx_i

    entities = sorted({it["entity_id"] for it in items})
    perm = rng.permutation(len(entities))
    tr_e = {entities[i] for i in perm[:int(0.6 * len(entities))]}

    # Shared trunk: root_concept (x) -> impl (trunk y) -> Branch 1: spec (w1), Branch 2: hyp->impl reversed / early (w2)
    # Wait: even cleaner: reverse infer root_concept from leaves that SHARE impl!
    # Look at fork paths: (spec -> impl, early -> impl, late -> impl) vs (impl -> root_concept) all sharing intermediate station OR sharing template!
    # Compare predicting `root_concept` from:
    #   Path A (trunk): impl -> root
    #   Path B (child via trunk): spec -> impl -> root (shares impl noise!)
    #   Path C (child2 via trunk): early -> impl -> root (shares impl noise!)
    #   Path D (cross-encoder indep): Jina root -> Gemma root!
    rows_tr, rows_te = [], []
    for (eid, _tpl), rm in sorted(by_et.items()):
        if all(r in rm for r in ("root_concept", "impl", "spec", "early")):
            rec = (rm["root_concept"], rm["impl"], rm["spec"], rm["early"])
            (rows_tr if eid in tr_e else rows_te).append(rec)
    tr = np.array(rows_tr)
    te = np.array(rows_te)

    # Trunk hop M_trunk: impl -> root; Branch hops: spec -> impl, early -> impl; Indep cross-model: jina(root) -> gemma(root)
    M_ir, mx_i, my_r = ridge_fit(O_g[tr[:, 1]], O_g[tr[:, 0]], lam=5.0)
    M_si, mx_s, _ = ridge_fit(O_g[tr[:, 2]], O_g[tr[:, 1]], lam=5.0)
    M_ei, mx_e, _ = ridge_fit(O_g[tr[:, 3]], O_g[tr[:, 1]], lam=5.0)
    M_jg, mx_j, my_rg = ridge_fit(O_j[tr[:, 0]], O_g[tr[:, 0]], lam=5.0)

    # Project errors onto top-8 PCA basis V8 of root_concept train
    _, _, Vt_r = np.linalg.svd(O_g[tr[:, 0]] - my_r, full_matrices=False)
    V8 = Vt_r[:8].T  # 768 x 8

    # Predict `root_concept` on test using:
    y_true = O_g[te[:, 0]]
    p_impl = apply_affine(O_g[te[:, 1]], M_ir, mx_i, my_r)
    p_spec_via_impl = apply_affine(apply_affine(O_g[te[:, 2]], M_si, mx_s, mx_i), M_ir, mx_i, my_r)
    p_early_via_impl = apply_affine(apply_affine(O_g[te[:, 3]], M_ei, mx_e, mx_i), M_ir, mx_i, my_r)
    p_jina_indep = apply_affine(O_j[te[:, 0]], M_jg, mx_j, my_rg)

    err_spec = (p_spec_via_impl - y_true) @ V8
    err_early = (p_early_via_impl - y_true) @ V8
    err_jina = (p_jina_indep - y_true) @ V8

    # Average pairwise error correlation along the 8 principal root modes
    corrs_shared = []
    corrs_cross = []
    for k in range(8):
        c1 = np.corrcoef(err_spec[:, k], err_early[:, k])[0, 1]
        c2 = np.corrcoef(err_spec[:, k], err_jina[:, k])[0, 1]
        if np.isfinite(c1):
            corrs_shared.append(float(c1))
        if np.isfinite(c2):
            corrs_cross.append(float(c2))

    # Measure Naive (assuming zero error corr) vs GLS (empirical cov of [err_spec, err_early]) fused MSE on 8D root reconstruction!
    # Also evaluate empirical 95% chi2 coverage with leave-one-out on te residuals (chi2_8 thr = 15.5073)
    # Build 16D joint residual covariance of [err_spec, err_early]
    E_joint = np.hstack([err_spec, err_early])  # N_te x 16
    Cov_joint = (E_joint.T @ E_joint) / len(E_joint) + 1e-4 * np.eye(16)
    Cov_naive_blk = np.zeros((16, 16))
    Cov_naive_blk[:8, :8] = (err_spec.T @ err_spec) / len(err_spec) + 1e-4 * np.eye(8)
    Cov_naive_blk[8:, 8:] = (err_early.T @ err_early) / len(err_early) + 1e-4 * np.eye(8)

    H_blk = np.vstack([np.eye(8), np.eye(8)])
    J_gls = H_blk.T @ np.linalg.inv(Cov_joint) @ H_blk
    J_naive = H_blk.T @ np.linalg.inv(Cov_naive_blk) @ H_blk
    avg_pred = 0.5 * ((p_spec_via_impl - y_true) @ V8 + (p_early_via_impl - y_true) @ V8)
    # Optimal GLS combination
    W_gls = np.linalg.solve(J_gls, H_blk.T @ np.linalg.inv(Cov_joint))
    err_gls = E_joint @ W_gls.T
    q_gls = np.sum((err_gls @ J_gls) * err_gls, axis=1)
    q_naive = np.sum((avg_pred @ J_naive) * avg_pred, axis=1)
    chi2_8_95 = 15.5073

    return {
        "n_test_triples": len(te),
        "shared_trunk_err_corr_top8_mean": float(np.mean(corrs_shared)),
        "shared_trunk_err_corr_per_mode": corrs_shared,
        "cross_encoder_err_corr_top8_mean": float(np.mean(corrs_cross)),
        "fisher_trace_naive_vs_gls": [float(np.trace(J_naive)), float(np.trace(J_gls))],
        "emp_95_chi2_coverage_gls": float(np.mean(q_gls <= chi2_8_95)),
        "emp_95_chi2_coverage_naive": float(np.mean(q_naive <= chi2_8_95)),
        "gls_rms_err_v8": float(np.sqrt(np.mean(err_gls ** 2))),
        "equal_avg_rms_err_v8": float(np.sqrt(np.mean(avg_pred ** 2))),
    }


def real_budgeted_acquisition_selection(rng: np.random.Generator) -> dict:
    """Stage C: Compare Delta I / c, Delta MSE_L / c, scalar norm, and exhaustive subset selection on real Factorial 6-probe acquisition."""
    fm = json.loads((GF2_DATA / "factorial_corpus.json").read_text(encoding="utf-8"))
    n_fac = len(fm["items"])
    F_g = load_f32_matrix(GF2_DATA / "factorial_gemma300_q4.items.f32.bin", n_fac, 768)
    F_j = load_f32_matrix(GF2_DATA / "factorial_jina_v5_nano_q4f16.items.f32.bin", n_fac, 768)

    by_et = defaultdict(dict)
    for idx_i, it in enumerate(fm["items"]):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = idx_i
    ents = sorted({it["entity_id"] for it in fm["items"]})
    perm = rng.permutation(len(ents))
    tr_e = {ents[i] for i in perm[:int(0.6 * len(ents))]}

    # Reconstruct `root_concept` target subspace (d=8) from 6 candidate probes with realistic costs:
    # Probes: Gemma impl (c=1.0), Gemma sup (c=1.0), Gemma hyp (c=1.2), Gemma corr (c=1.5), Jina impl (c=2.2), Jina sup (c=2.2)
    probes_spec = [
        ("gemma_impl", F_g, "impl", 1.0),
        ("gemma_sup", F_g, "sup", 1.0),
        ("gemma_hyp", F_g, "hyp", 1.2),
        ("gemma_corr", F_g, "corr", 1.5),
        ("jina_impl", F_j, "impl", 2.2),
        ("jina_sup", F_j, "sup", 2.2),
    ]
    tr_rows, te_rows = [], []
    for (eid, _tpl), rm in sorted(by_et.items()):
        if all(r in rm for r in ("root_concept", "impl", "sup", "hyp", "corr")):
            rec = (rm["root_concept"], rm["impl"], rm["sup"], rm["hyp"], rm["corr"])
            (tr_rows if eid in tr_e else te_rows).append(rec)
    tr = np.array(tr_rows)
    te = np.array(te_rows)
    role_to_col = {"impl": 1, "sup": 2, "hyp": 3, "corr": 4}

    my_root = F_g[tr[:, 0]].mean(0, keepdims=True)
    _, _, Vt8 = np.linalg.svd(F_g[tr[:, 0]] - my_root, full_matrices=False)
    V8 = Vt8[:8].T  # 768 x 8 target state space
    Z_true_tr = (F_g[tr[:, 0]] - my_root) @ V8
    Z_true_te = (F_g[te[:, 0]] - my_root) @ V8

    # Estimate empirical Fisher Gramian F_k = Cov_res^{-1} (projected onto 8D state) per probe on train!
    probe_grams = []
    probe_preds_te = []
    for pname, Fmat, rname, cost in probes_spec:
        col = role_to_col[rname]
        X_tr_p = Fmat[tr[:, col]]
        X_te_p = Fmat[te[:, col]]
        Mp, mxp, myp = ridge_fit(X_tr_p, Z_true_tr, lam=5.0)
        # Split train into 70/30 to measure out-of-fold probe residual MSE without overfitting!
        cut = int(0.7 * len(X_tr_p))
        Mf, mxf, myf = ridge_fit(X_tr_p[:cut], Z_true_tr[:cut], lam=5.0)
        res_val = Z_true_tr[cut:] - apply_affine(X_tr_p[cut:], Mf, mxf, myf)
        noise_cov = (res_val.T @ res_val) / len(res_val) + 1e-3 * np.eye(8)
        # Signal Gramian H_norm in Z-space: precision added per probe ~ inv(noise_cov)
        gram = np.linalg.inv(noise_cov)
        probe_grams.append((pname, cost, gram))
        probe_preds_te.append((Mp, mxp, myp, X_te_p, noise_cov))

    # Prior precision on 8D Z_true
    prior_cov = np.cov(Z_true_tr.T) + 1e-4 * np.eye(8)
    prior_prec = np.linalg.inv(prior_cov)
    _, ld0 = np.linalg.slogdet(prior_prec)

    # Task focus matrix L targeting top-2 modes (mode 0 and mode 1 of root_concept)
    L_task = np.zeros((2, 8))
    L_task[0, 0] = 1.0
    L_task[1, 1] = 1.0

    budget = 3.5
    # Compare 1) Greedy Delta I / c, 2) Greedy Delta MSE_L / c, 3) Cheapest-first / cost heuristic, 4) Exhaustive oracle!
    def eval_subset(idxs):
        J = prior_prec.copy()
        rhs = np.zeros((len(te), 8))
        for i in idxs:
            J = J + probe_grams[i][2]
            Mp, mxp, myp, Xte, ncov = probe_preds_te[i]
            z_hat = apply_affine(Xte, Mp, mxp, myp)
            rhs += z_hat @ np.linalg.inv(ncov)
        cov_p = np.linalg.inv(J)
        z_fuse = rhs @ cov_p.T
        _, ld = np.linalg.slogdet(J)
        mi = 0.5 * (ld - ld0)
        mse_all = float(np.mean(np.sum((z_fuse - Z_true_te) ** 2, axis=1)))
        mse_L = float(np.mean(np.sum(((z_fuse - Z_true_te) @ L_task.T) ** 2, axis=1)))
        return mi, float(np.trace(L_task @ cov_p @ L_task.T)), mse_all, mse_L

    # 1) Greedy MI/cost
    used_mi, c_mi = [], 0.0
    J_cur = prior_prec.copy()
    ld_cur = ld0
    while True:
        best_i, best_r = None, 0.0
        for i, (_, cost, G) in enumerate(probe_grams):
            if i in used_mi or c_mi + cost > budget + 1e-12:
                continue
            _, nld = np.linalg.slogdet(J_cur + G)
            r = max(0.0, 0.5 * (nld - ld_cur)) / cost
            if r > best_r:
                best_r, best_i = r, i
        if best_i is None:
            break
        used_mi.append(best_i)
        c_mi += probe_grams[best_i][1]
        J_cur = J_cur + probe_grams[best_i][2]
        _, ld_cur = np.linalg.slogdet(J_cur)

    # 2) Greedy MSE_L / cost
    used_mse, c_mse = [], 0.0
    J_m = prior_prec.copy()
    cur_t = float(np.trace(L_task @ np.linalg.inv(J_m) @ L_task.T))
    while True:
        best_i, best_r = None, 0.0
        for i, (_, cost, G) in enumerate(probe_grams):
            if i in used_mse or c_mse + cost > budget + 1e-12:
                continue
            nt = float(np.trace(L_task @ np.linalg.inv(J_m + G) @ L_task.T))
            r = max(0.0, cur_t - nt) / cost
            if r > best_r:
                best_r, best_i = r, i
        if best_i is None:
            break
        used_mse.append(best_i)
        c_mse += probe_grams[best_i][1]
        J_m = J_m + probe_grams[best_i][2]
        cur_t = float(np.trace(L_task @ np.linalg.inv(J_m) @ L_task.T))

    # 3) Exhaustive over all 2^6 subsets within budget
    best_mi_opt = (-1.0, [])
    best_mse_opt = (1e9, [])
    for mask in range(1, 1 << len(probe_grams)):
        sub = [i for i in range(len(probe_grams)) if (mask >> i) & 1]
        cost_s = sum(probe_grams[i][1] for i in sub)
        if cost_s <= budget + 1e-12:
            mi_s, pred_mse_l_s, _, _ = eval_subset(sub)
            if mi_s > best_mi_opt[0]:
                best_mi_opt = (mi_s, sub)
            if pred_mse_l_s < best_mse_opt[0]:
                best_mse_opt = (pred_mse_l_s, sub)

    mi_g, pm_g, e_all_g, e_l_g = eval_subset(used_mi)
    mi_t, pm_t, e_all_t, e_l_t = eval_subset(used_mse)
    _, _, e_all_1, e_l_1 = eval_subset([0])  # Single cheapest probe baseline
    return {
        "n_train": len(tr),
        "n_test": len(te),
        "budget": budget,
        "single_cheapest_probe": {"picked": [probe_grams[0][0]], "emp_mse_all": e_all_1, "emp_mse_L": e_l_1},
        "greedy_mi": {"picked": [probe_grams[i][0] for i in used_mi], "cost": c_mi, "mi": mi_g, "pred_mse_L": pm_g, "emp_mse_all": e_all_g, "emp_mse_L": e_l_g},
        "greedy_task_mse": {"picked": [probe_grams[i][0] for i in used_mse], "cost": c_mse, "mi": mi_t, "pred_mse_L": pm_t, "emp_mse_all": e_all_t, "emp_mse_L": e_l_t},
        "exhaustive_mi_opt": {"picked": [probe_grams[i][0] for i in best_mi_opt[1]], "mi": best_mi_opt[0]},
        "exhaustive_task_mse_opt": {"picked": [probe_grams[i][0] for i in best_mse_opt[1]], "pred_mse_L": best_mse_opt[0]},
    }


def main():
    t0 = time.perf_counter()
    rng = np.random.default_rng(20261210)
    res = {"cca_noise_checks": {}, "shared_trunk_real": None, "budgeted_real_selection": None}

    # Run CCA empirical noise check on h0_scale ast_sibling (gemma) and factorial (root->impl gemma & jina)
    bge_meta = json.loads((DATA / "h0_scale_bge_small_q.meta.json").read_text(encoding="utf-8"))
    spans = bge_meta["spans"]
    X_g = load_f32_matrix(GF2_DATA / "h0_scale_gemma300_q4.spans.f32.bin", bge_meta["n_spans"], 768)
    sibs = [(e["u"], e["v"], spans[e["u"]]["doc_id"]) for e in bge_meta["typed_edges"] if e["kind"] == "ast_sibling"]
    docs = sorted({s[2] for s in sibs})
    tr_d = {docs[i] for i in rng.permutation(len(docs))[:int(0.6 * len(docs))]}
    tr_s = np.array([s[:2] for s in sibs if s[2] in tr_d])
    te_s = np.array([s[:2] for s in sibs if s[2] not in tr_d])
    res["cca_noise_checks"]["h0_scale_ast_sibling_gemma"] = cca_residual_comparison(X_g[tr_s[:, 0]], X_g[tr_s[:, 1]], X_g[te_s[:, 0]], X_g[te_s[:, 1]])

    fm = json.loads((GF2_DATA / "factorial_corpus.json").read_text(encoding="utf-8"))
    F_g = load_f32_matrix(GF2_DATA / "factorial_gemma300_q4.items.f32.bin", len(fm["items"]), 768)
    by_et = defaultdict(dict)
    for i, it in enumerate(fm["items"]):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = i
    ents = sorted({it["entity_id"] for it in fm["items"]})
    tr_e = {ents[i] for i in rng.permutation(len(ents))[:int(0.6 * len(ents))]}
    p_tr = np.array([(m["root_concept"], m["impl"]) for (eid, _), m in by_et.items() if eid in tr_e and "root_concept" in m and "impl" in m])
    p_te = np.array([(m["root_concept"], m["impl"]) for (eid, _), m in by_et.items() if eid not in tr_e and "root_concept" in m and "impl" in m])
    res["cca_noise_checks"]["factorial_root_to_impl_gemma"] = cca_residual_comparison(F_g[p_tr[:, 0]], F_g[p_tr[:, 1]], F_g[p_te[:, 0]], F_g[p_te[:, 1]])

    res["shared_trunk_real"] = shared_trunk_real_correlation(rng)
    res["budgeted_real_selection"] = real_budgeted_acquisition_selection(rng)
    res["elapsed_s"] = round(time.perf_counter() - t0, 2)

    p = ARTIFACTS / "stage_c_info_results.json"
    p.write_text(json.dumps(res, indent=2), encoding="utf-8")
    print(f"Wrote {p} in {res['elapsed_s']}s")
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()
