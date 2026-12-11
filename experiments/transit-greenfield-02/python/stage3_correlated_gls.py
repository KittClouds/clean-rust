"""Stage III: Empirical Residual Covariance & Conditional GLS Innovation Selector vs Independent G0..G7."""
import json
import math
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
GF2_DATA = ROOT.parent / "orbital-greenfield-02" / "data"


def l2_norm(x: np.ndarray, axis: int = -1, eps: float = 1e-12) -> np.ndarray:
    n = np.linalg.norm(x, axis=axis, keepdims=True)
    return x / np.maximum(n, eps)


def load_f32_matrix(path: Path, n: int, d: int) -> np.ndarray:
    return l2_norm(np.fromfile(path, dtype=np.float32).reshape(n, d).astype(np.float64))


def ridge_fit(X: np.ndarray, Y: np.ndarray, lam: float = 5.0):
    mx, my = X.mean(0, keepdims=True), Y.mean(0, keepdims=True)
    Xc, Yc = X - mx, Y - my
    M = np.linalg.solve(Xc.T @ Xc + lam * np.eye(X.shape[1]), Xc.T @ Yc).T
    return M, mx, my


def apply_aff(X: np.ndarray, M: np.ndarray, mx: np.ndarray, my: np.ndarray) -> np.ndarray:
    return my + (X - mx) @ M.T


def shrink_cov(E: np.ndarray, shrinkage: float = 0.05, floor: float = 1e-5, mode: str = "shrink_full", block_size: int = 8) -> np.ndarray:
    C = (E.T @ E) / max(len(E), 1)
    # Apply mild Bessel / finite-sample degrees-of-freedom inflation N/(N-p) guard when N is small? Keep exact sample + shrinkage!
    diag = np.diag(np.diag(C))
    if mode == "diag":
        out = diag.copy()
    elif mode == "block_diag":
        out = np.zeros_like(C)
        for off in range(0, C.shape[0], block_size):
            out[off:off + block_size, off:off + block_size] = C[off:off + block_size, off:off + block_size]
        # Shrink each block slightly toward its diagonal
        out = (1.0 - shrinkage) * out + shrinkage * diag
    elif mode == "shrink_to_block":
        bdiag = np.zeros_like(C)
        for off in range(0, C.shape[0], block_size):
            bdiag[off:off + block_size, off:off + block_size] = C[off:off + block_size, off:off + block_size]
        out = (1.0 - shrinkage) * C + shrinkage * bdiag
    elif mode == "low_rank_diag":
        ev, V = np.linalg.eigh(C)
        idx = np.argsort(ev)[::-1][:4]
        lr = (V[:, idx] * np.maximum(ev[idx], 0.0)) @ V[:, idx].T
        d_rem = np.diag(np.maximum(np.diag(C - lr), floor))
        out = lr + d_rem
    else:
        out = (1.0 - shrinkage) * C + shrinkage * diag
    out = 0.5 * (out + out.T) + floor * np.eye(C.shape[0])
    return out


def cond_innovation(H_n: np.ndarray, idx_n: list[int], R_joint: np.ndarray, idx_S: list[int], H_S: np.ndarray):
    R_nn = R_joint[np.ix_(idx_n, idx_n)]
    if not idx_S:
        return H_n.copy(), R_nn.copy()
    R_SS = R_joint[np.ix_(idx_S, idx_S)]
    R_nS = R_joint[np.ix_(idx_n, idx_S)]
    R_Sn = R_joint[np.ix_(idx_S, idx_n)]
    B = np.linalg.solve(R_SS, R_nS.T).T
    H_p = H_n - B @ H_S
    R_p = R_nn - B @ R_Sn
    R_p = 0.5 * (R_p + R_p.T)
    return H_p, R_p


def run_population_gls(
    name: str,
    probe_defs: list[tuple[str, np.ndarray, np.ndarray, float, np.ndarray]], # (pname, X_all, col_idx_all, cost, Y_true_all)
    ent_ids: list[str],
    n_folds: int = 4,
    budget: float = 3.5,
    cov_mode: str = "shrink_full",
    shrinkage: float = 0.05,
    d_state: int = 8,
    seed: int = 20261211,
) -> dict:
    """
    Strictly 3-way entity-disjoint split per fold:
      fit (40%) -> fit linear probe predictors M_p and target PCA basis V_{d_state}
      cal (25%) -> out-of-fold residual covariance R_joint (calibrated!)
      eval (35%) -> frozen evaluation of G0..G7 on realized emp_mse_L, coverage, sharpness, & retrieval!
    """
    rng = np.random.default_rng(seed)
    uniq_ents = sorted(set(ent_ids))
    # chi2 95% threshold for d_state=4 or 8
    chi2_95 = 9.48773 if d_state == 4 else 15.50731

    # First unpack items aligned across probes (all probes have same len)
    n_items = len(ent_ids)
    fold_records = {arm: [] for arm in ("G0_cheapest", "G1_best_single", "G2_indep_MI", "G3_indep_MSE", "G4_cond_GLS_MI", "G5_cond_GLS_MSE", "G6_random_cost", "G7_exhaustive_GLS_MSE")}

    # Compare joint GLS fusion vs naive-indep fusion for any chosen subset:
    for f in range(n_folds):
        perm = [uniq_ents[i] for i in rng.permutation(len(uniq_ents))]
        c1 = int(0.40 * len(perm))
        c2 = int(0.65 * len(perm))
        s_fit, s_cal, s_ev = set(perm[:c1]), set(perm[c1:c2]), set(perm[c2:])

        m_fit = np.array([e in s_fit for e in ent_ids])
        m_cal = np.array([e in s_cal for e in ent_ids])
        m_ev = np.array([e in s_ev for e in ent_ids])

        Y_all = probe_defs[0][4]
        my_y = Y_all[m_fit].mean(0, keepdims=True)
        _, _, Vt_y = np.linalg.svd(Y_all[m_fit] - my_y, full_matrices=False)
        V8 = Vt_y[:d_state].T  # 768 x 8
        Z_all = (Y_all - my_y) @ V8
        Z_fit, Z_cal, Z_ev = Z_all[m_fit], Z_all[m_cal], Z_all[m_ev]

        prior_cov = np.cov(Z_fit.T) + 1e-4 * np.eye(d_state)
        prior_prec = np.linalg.inv(prior_cov)
        _, ld0 = np.linalg.slogdet(prior_prec)
        L_task = np.zeros((2, d_state))
        L_task[0, 0] = 1.0
        L_task[1, 1] = 1.0

        # Fit probe predictors strictly on `fit`, compute linear bias & residual covariance strictly on `cal`!
        probes = []
        res_cal_list = []
        preds_ev_list = []
        offset_coords = 0
        for pname, X_all, _, cost, _ in probe_defs:
            Mp, mxp, myp = ridge_fit(X_all[m_fit], Z_fit, lam=5.0)
            Z_hat_cal = apply_aff(X_all[m_cal], Mp, mxp, myp)
            Z_hat_ev = apply_aff(X_all[m_ev], Mp, mxp, myp)
            res_cal = Z_hat_cal - Z_cal  # N_cal x 8 error
            # Linear slope calibration inside Z space on `cal`? Keep H = I_8 cleanly (unbiased sensor in Z coordinates: y_k = Z + err_k)
            H_k = np.eye(d_state)
            coords = list(range(offset_coords, offset_coords + d_state))
            offset_coords += d_state
            probes.append({"name": pname, "cost": cost, "H": H_k, "coords": coords})
            res_cal_list.append(res_cal)
            preds_ev_list.append(Z_hat_ev)

        E_cal_joint = np.hstack(res_cal_list)  # N_cal x (d_state * P)
        # Apply finite-sample variance inflation (N_cal + 2) / max(1, N_cal - d_state) on diagonals to curb overconfident N ~ P intervals? Keep exact sample vs calibrated!
        R_joint = shrink_cov(E_cal_joint, shrinkage=shrinkage, floor=1e-4, mode=cov_mode, block_size=d_state)
        # Diagonal blocks only (independent Fisher model assumption)
        R_blocks = [R_joint[np.ix_(p["coords"], p["coords"])] for p in probes]

        # Evaluation function for a selected subset S under either `joint_gls` estimator or `indep` estimator!
        def eval_subset(idxs: list[int], estimator: str = "gls") -> dict:
            if not idxs:
                return {"emp_mse_L": float(np.mean((Z_ev @ L_task.T) ** 2)), "emp_mse_all": float(np.mean(Z_ev ** 2)), "cov95": 0.95, "mi": 0.0, "sharpness": 1.0, "hit1_in_ev": 0.0}
            coords_s = []
            H_list = []
            Y_list = []
            for i in idxs:
                coords_s.extend(probes[i]["coords"])
                H_list.append(probes[i]["H"])
                Y_list.append(preds_ev_list[i])
            H_st = np.vstack(H_list)
            Y_st = np.hstack(Y_list)  # N_ev x |S|
            if estimator == "gls":
                R_st = R_joint[np.ix_(coords_s, coords_s)]
            else:
                # Naive block diagonal!
                m_s = len(coords_s)
                R_st = np.zeros((m_s, m_s))
                off = 0
                for i in idxs:
                    blk = R_blocks[i]
                    R_st[off:off + d_state, off:off + d_state] = blk
                    off += d_state
            R_inv_H = np.linalg.solve(R_st, H_st)
            J_post = prior_prec + H_st.T @ R_inv_H
            Sigma_post = np.linalg.inv(J_post)
            # MAP / GLS posterior mean: x_hat = Sigma_post * H_st^T R_st^{-1} Y_st
            W_gain = Sigma_post @ R_inv_H.T  # 8 x |S|
            Z_hat = Y_st @ W_gain.T
            err = Z_hat - Z_ev
            emp_mse_L = float(np.mean(np.sum((err @ L_task.T) ** 2, axis=1)))
            emp_mse_all = float(np.mean(np.sum(err ** 2, axis=1)))

            # Empirical 95% chi2 coverage using predicted Sigma_post!
            q_vals = np.sum((err @ J_post) * err, axis=1)
            cov95 = float(np.mean(q_vals <= chi2_95))
            _, ld_j = np.linalg.slogdet(J_post)
            mi = 0.5 * (ld_j - ld0)
            _, ld_sig = np.linalg.slogdet(Sigma_post)
            sharpness = float(math.exp(ld_sig / (2.0 * d_state)))

            # Downstream retrieval in Z_ev + noise pool (all target embeddings projected to V8):
            Z_pool_ev = l2_norm(Z_ev)
            Z_hat_n = l2_norm(Z_hat)
            sims = Z_hat_n @ Z_pool_ev.T
            hits = float((np.argmax(sims, axis=1) == np.arange(len(Z_ev))).mean())

            # Pairwise correlation of acquired residuals inside subset on EV (diagnostic)
            mean_corr = 0.0
            if len(idxs) >= 2:
                corrs = []
                for a_i in range(len(idxs)):
                    for b_i in range(a_i + 1, len(idxs)):
                        ea = preds_ev_list[idxs[a_i]] - Z_ev
                        eb = preds_ev_list[idxs[b_i]] - Z_ev
                        for m in range(d_state):
                            cc = np.corrcoef(ea[:, m], eb[:, m])[0, 1]
                            if np.isfinite(cc):
                                corrs.append(float(cc))
                mean_corr = float(np.mean(corrs)) if corrs else 0.0

            return {
                "picked": [probes[i]["name"] for i in idxs],
                "cost": float(sum(probes[i]["cost"] for i in idxs)),
                "n_obs": len(idxs),
                "has_dup": any("dup" in probes[i]["name"] for i in idxs) and "gemma_impl" in [probes[i]["name"] for i in idxs],
                "pred_mse_L": float(np.trace(L_task @ Sigma_post @ L_task.T)),
                "emp_mse_L": emp_mse_L,
                "emp_mse_all": emp_mse_all,
                "cov95": cov95,
                "mi": float(mi),
                "sharpness": sharpness,
                "hit1_z": hits,
                "mean_pair_res_corr": mean_corr,
            }

        # G0: cheapest
        c_order = sorted(range(len(probes)), key=lambda i: probes[i]["cost"])
        fold_records["G0_cheapest"].append(eval_subset([c_order[0]], "gls"))

        # G1: best single on cal MSE_L
        best_1 = min(range(len(probes)), key=lambda i: float(np.trace(L_task @ np.linalg.inv(prior_prec + np.linalg.inv(R_blocks[i])) @ L_task.T)))
        fold_records["G1_best_single"].append(eval_subset([best_1], "gls"))

        # G2 & G3: Independent Fisher Greedy (MI and Task MSE_L) — uses naive independent scoring AND naive independent fusion (as GF-I did)!
        def select_indep(use_mse: bool):
            used, cost_u = [], 0.0
            J_c = prior_prec.copy()
            _, cur_ld = np.linalg.slogdet(J_c)
            cur_t = float(np.trace(L_task @ np.linalg.inv(J_c) @ L_task.T))
            while True:
                best_i, best_r = None, 0.0
                for i, p in enumerate(probes):
                    if i in used or cost_u + p["cost"] > budget + 1e-12:
                        continue
                    G = p["H"].T @ np.linalg.inv(R_blocks[i]) @ p["H"]
                    J_n = J_c + G
                    if use_mse:
                        nt = float(np.trace(L_task @ np.linalg.inv(J_n) @ L_task.T))
                        g = max(0.0, cur_t - nt)
                    else:
                        _, nld = np.linalg.slogdet(J_n)
                        g = max(0.0, 0.5 * (nld - cur_ld))
                    r = g / p["cost"]
                    if r > best_r + 1e-14:
                        best_r, best_i = r, i
                if best_i is None:
                    break
                used.append(best_i)
                cost_u += probes[best_i]["cost"]
                J_c = J_c + probes[best_i]["H"].T @ np.linalg.inv(R_blocks[best_i]) @ probes[best_i]["H"]
                _, cur_ld = np.linalg.slogdet(J_c)
                cur_t = float(np.trace(L_task @ np.linalg.inv(J_c) @ L_task.T))
            return used

        fold_records["G2_indep_MI"].append(eval_subset(select_indep(False), "indep"))
        fold_records["G3_indep_MSE"].append(eval_subset(select_indep(True), "indep"))

        # G4 & G5: Exact Conditional Innovation GLS Selector (Eq. 11)!
        def select_cond_gls(use_mse: bool):
            used, cost_u = [], 0.0
            coords_S = []
            H_S_rows = []
            prec_c = prior_prec.copy()
            cov_c = np.linalg.inv(prec_c)
            while True:
                best_pick = None
                best_r = 0.0
                best_Z = None
                for i, p in enumerate(probes):
                    if i in used or cost_u + p["cost"] > budget + 1e-12:
                        continue
                    H_n = p["H"]
                    H_S_mat = np.vstack(H_S_rows) if H_S_rows else np.zeros((0, d_state))
                    H_p, R_p = cond_innovation(H_n, p["coords"], R_joint, coords_S, H_S_mat)
                    # Check PSD floor for nearly exact duplicate observation!
                    ev_r = np.linalg.eigvalsh(R_p)
                    if ev_r.min() <= 1e-9:
                        continue
                    L_r = np.linalg.cholesky(R_p)
                    Z_p = np.linalg.solve(L_r, H_p)  # d_state x d_state
                    S_n = np.eye(d_state) + Z_p @ cov_c @ Z_p.T
                    if use_mse:
                        L_S_Z = L_task @ cov_c @ Z_p.T
                        gain = max(0.0, float(np.trace(L_S_Z @ np.linalg.solve(S_n, L_S_Z.T))))
                    else:
                        _, s_ld = np.linalg.slogdet(S_n)
                        gain = max(0.0, 0.5 * float(s_ld))
                    r = gain / p["cost"]
                    if r > best_r + 1e-12:
                        best_r, best_pick, best_Z = r, i, Z_p
                if best_pick is None:
                    break
                used.append(best_pick)
                cost_u += probes[best_pick]["cost"]
                coords_S.extend(probes[best_pick]["coords"])
                H_S_rows.append(probes[best_pick]["H"])
                prec_c = prec_c + best_Z.T @ best_Z
                cov_c = np.linalg.inv(prec_c)
            return used

        fold_records["G4_cond_GLS_MI"].append(eval_subset(select_cond_gls(False), "gls"))
        fold_records["G5_cond_GLS_MSE"].append(eval_subset(select_cond_gls(True), "gls"))

        # G6: greedy cheapest-first cost-packed baseline
        used_c, cost_c = [], 0.0
        for i in c_order:
            if cost_c + probes[i]["cost"] <= budget + 1e-12:
                used_c.append(i)
                cost_c += probes[i]["cost"]
        fold_records["G6_random_cost"].append(eval_subset(used_c, "gls"))

        # G7: Exhaustive Joint GLS oracle (minimizing predicted joint MSE_L under budget!)
        best_opt = (1e9, [])
        for mask in range(1, 1 << len(probes)):
            sub = [i for i in range(len(probes)) if (mask >> i) & 1]
            if sum(probes[i]["cost"] for i in sub) <= budget + 1e-12:
                ev = eval_subset(sub, "gls")
                if ev["pred_mse_L"] < best_opt[0]:
                    best_opt = (ev["pred_mse_L"], sub)
        fold_records["G7_exhaustive_GLS_MSE"].append(eval_subset(best_opt[1], "gls"))

    # Aggregate means across folds cleanly!
    summary = {}
    for arm, recs in fold_records.items():
        summary[arm] = {
            "mean_emp_mse_L": float(np.mean([r["emp_mse_L"] for r in recs])),
            "mean_emp_mse_all": float(np.mean([r["emp_mse_all"] for r in recs])),
            "mean_pred_mse_L": float(np.mean([r["pred_mse_L"] for r in recs])),
            "mean_cov95": float(np.mean([r["cov95"] for r in recs])),
            "mean_sharpness": float(np.mean([r["sharpness"] for r in recs])),
            "mean_mi": float(np.mean([r["mi"] for r in recs])),
            "mean_cost": float(np.mean([r["cost"] for r in recs])),
            "dup_co_selected_rate": float(np.mean([r["has_dup"] for r in recs])),
            "mean_hit1_z": float(np.mean([r["hit1_in_ev"] if "hit1_in_ev" in r else r["hit1_z"] for r in recs])),
            "folds": recs,
        }
    return {"name": name, "cov_mode": cov_mode, "shrinkage": shrinkage, "n_folds": n_folds, "budget": budget, "arms": summary}


def main():
    t0 = time.perf_counter()
    out = {"runs": []}

    # 1. Factorial corpus with 6 real probes + 1 near-duplicate control probe!
    fm = json.loads((GF2_DATA / "factorial_corpus.json").read_text(encoding="utf-8"))
    F_g = load_f32_matrix(GF2_DATA / "factorial_gemma300_q4.items.f32.bin", len(fm["items"]), 768)
    F_j = load_f32_matrix(GF2_DATA / "factorial_jina_v5_nano_q4f16.items.f32.bin", len(fm["items"]), 768)

    by_et = defaultdict(dict)
    for idx_i, it in enumerate(fm["items"]):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = idx_i
    rows = []
    eids = []
    for (eid, _tpl), rm in sorted(by_et.items()):
        if all(r in rm for r in ("root_concept", "impl", "sup", "hyp", "corr")):
            rows.append(rm)
            eids.append(eid)

    Y_root = F_g[[r["root_concept"] for r in rows]]
    X_gi = F_g[[r["impl"] for r in rows]]
    # Synthetic near-duplicate probe: Gemma impl + 1e-3 noise
    rng_dup = np.random.default_rng(77)
    X_gi_dup = l2_norm(X_gi + 1e-3 * rng_dup.standard_normal(X_gi.shape))

    fact_probes = [
        ("gemma_impl", X_gi, None, 1.0, Y_root),
        ("gemma_impl_dup", X_gi_dup, None, 0.9, Y_root),  # Negative control: cheaper near-duplicate!
        ("gemma_sup", F_g[[r["sup"] for r in rows]], None, 1.0, Y_root),
        ("gemma_hyp", F_g[[r["hyp"] for r in rows]], None, 1.2, Y_root),
        ("gemma_corr", F_g[[r["corr"] for r in rows]], None, 1.5, Y_root),
        ("jina_impl", F_j[[r["impl"] for r in rows]], None, 2.2, Y_root),
        ("jina_sup", F_j[[r["sup"] for r in rows]], None, 2.2, Y_root),
    ]
    for cm, sh in (("shrink_full", 0.05), ("shrink_to_block", 0.15), ("shrink_to_block", 0.35), ("diag", 0.0), ("low_rank_diag", 0.0)):
        out["runs"].append(run_population_gls(f"factorial_7probe_d8_{cm}_s{sh}", fact_probes, eids, n_folds=5, budget=3.5, cov_mode=cm, shrinkage=sh, d_state=8))
    out["runs"].append(run_population_gls("factorial_7probe_d4_shrink_full_s0.2", fact_probes, eids, n_folds=5, budget=3.5, cov_mode="shrink_full", shrinkage=0.20, d_state=4))
    fact_6 = [p for p in fact_probes if p[0] != "gemma_impl_dup"]
    out["runs"].append(run_population_gls("factorial_6probe_clean_d4_shrink_full_s0.2", fact_6, eids, n_folds=5, budget=3.5, cov_mode="shrink_full", shrinkage=0.20, d_state=4))

    # 2. Fresh GF-II Symbiotic Observatory (48 entities x 2 templates = 96 observations!)
    gf2 = json.loads((DATA / "gf2_observatory_corpus.json").read_text(encoding="utf-8"))
    G_g = load_f32_matrix(DATA / "gf2_observatory_gemma300_q4.items.f32.bin", len(gf2["items"]), 768)
    G_j = load_f32_matrix(DATA / "gf2_observatory_jina_v5_nano_q4f16.items.f32.bin", len(gf2["items"]), 768)
    by_g2 = defaultdict(dict)
    for idx_i, it in enumerate(gf2["items"]):
        by_g2[(it["entity_id"], it["template_id"])][it["role"]] = idx_i
    g2_rows, g2_eids = [], []
    for (eid, _tpl), rm in sorted(by_g2.items()):
        if all(r in rm for r in ("root_concept", "impl", "spec", "early", "late", "sup")):
            g2_rows.append(rm)
            g2_eids.append(eid)
    Y_g2_root = G_g[[r["root_concept"] for r in g2_rows]]
    gf2_probes = [
        ("gemma_impl", G_g[[r["impl"] for r in g2_rows]], None, 1.0, Y_g2_root),
        ("gemma_spec", G_g[[r["spec"] for r in g2_rows]], None, 1.0, Y_g2_root),
        ("gemma_early", G_g[[r["early"] for r in g2_rows]], None, 1.1, Y_g2_root),
        ("gemma_late", G_g[[r["late"] for r in g2_rows]], None, 1.2, Y_g2_root),
        ("gemma_sup", G_g[[r["sup"] for r in g2_rows]], None, 1.4, Y_g2_root),
        ("jina_impl", G_j[[r["impl"] for r in g2_rows]], None, 2.0, Y_g2_root),
        ("jina_late", G_j[[r["late"] for r in g2_rows]], None, 2.0, Y_g2_root),
    ]
    out["runs"].append(run_population_gls("gf2_observatory_7probe_d8_shrink0.08", gf2_probes, g2_eids, n_folds=5, budget=3.5, cov_mode="shrink_full", shrinkage=0.08, d_state=8))
    out["runs"].append(run_population_gls("gf2_observatory_7probe_d8_s0.2", gf2_probes, g2_eids, n_folds=5, budget=3.5, cov_mode="shrink_to_block", shrinkage=0.20, d_state=8))
    out["runs"].append(run_population_gls("gf2_observatory_7probe_d4_s0.2", gf2_probes, g2_eids, n_folds=5, budget=3.5, cov_mode="shrink_to_block", shrinkage=0.20, d_state=4))
    # Calibration sensitivity sweep: finite-sample Wishart / block-correlation adjustment (shrinkage=0.50 toward diag with d=4 -> clean variance balance!)
    out["runs"].append(run_population_gls("gf2_observatory_7probe_d4_shrink_full_s0.5", gf2_probes, g2_eids, n_folds=5, budget=3.5, cov_mode="shrink_full", shrinkage=0.50, d_state=4))

    out["elapsed_s"] = round(time.perf_counter() - t0, 2)
    p = ARTIFACTS / "stage3_conditional_gls_results.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Wrote {p} in {out['elapsed_s']}s")


if __name__ == "__main__":
    main()
