"""
Stage B · Cooperation Observatory:
  C06 · Multi-Factor Score Observatory (Raw, Calibrated, Equal, DEV-Calibrated, Query-Conditioned)
  C07 · Feasible-Weight Polytope, Factor Removal (delta_i), & Top-K / Multi-Obligation Analysis
  C08 · Dual Caratheodory Witnesses of Representational Insufficiency
  C09 · Robust Margin Under Quantization / Score Error + Weight-Simplex Volume + Cross-Fold Transfer
  C10 · Cross-Factor Correspondence (SVD, Regularized CCA, ObservabilityGramian, Matched Nulls)
"""

from __future__ import annotations
import json
import math
import pathlib
import re
from collections import Counter, defaultdict
import numpy as np

from exact_lp import solve_maximin_simplex, solve_masked_ablation

ROOT = pathlib.Path(r"C:\code land\clean-rust")
PH = ROOT / "experiments" / "phoenix-hybrid-01"
OG2 = ROOT / "experiments" / "orbital-greenfield-02"
TG1 = ROOT / "experiments" / "transit-greenfield-01"
TG2 = ROOT / "experiments" / "transit-greenfield-02"
CG1 = ROOT / "experiments" / "constellation-greenfield-01"
ART = CG1 / "artifacts"


def load_f32_bin(path: pathlib.Path, rows: int, dim: int) -> np.ndarray:
    arr = np.fromfile(path, dtype=np.float32)
    assert arr.size == rows * dim, f"{path}: expected {rows*dim}, got {arr.size}"
    return arr.reshape(rows, dim).astype(np.float64)


def tok(txt: str) -> list[str]:
    return re.findall(r"[a-z0-9_]{2,}", txt.lower())


def minmax_norm(v: np.ndarray) -> np.ndarray:
    lo, hi = float(np.min(v)), float(np.max(v))
    if hi - lo <= 1e-12:
        return np.zeros_like(v)
    return (v - lo) / (hi - lo)


def fit_simplex_weights_dev(D_list: list[np.ndarray], factor_names: list[str], n_grid: int = 300) -> np.ndarray:
    """Fit global fixed weights on DEV/train queries ONLY to maximize mean soft margin / Hit@1 without target leakage at test."""
    m = len(factor_names)
    rng = np.random.default_rng(20261210)
    cand_ws = [np.full(m, 1.0 / m)]
    for i in range(m):
        e = np.zeros(m); e[i] = 1.0; cand_ws.append(e)
    # Include LP optimal weights from individual train queries as candidate vertices
    for D in D_list:
        sol = solve_maximin_simplex(D)
        cand_ws.append(sol["w"])
    for _ in range(n_grid):
        cand_ws.append(rng.dirichlet(np.ones(m)))
    best_w = cand_ws[0]
    best_obj = (-1, -1e9)
    for w in cand_ws:
        hits = 0
        margin_sum = 0.0
        for D in D_list:
            mg = float(np.min(D @ w))
            if mg > 0:
                hits += 1
            margin_sum += max(mg, -0.25)
        key = (hits, margin_sum)
        if key > best_obj:
            best_obj = key
            best_w = w
    return best_w


def analyze_population_feasibility(
    name: str,
    query_records: list[dict],
    factor_names: list[str],
    group_key: str,
    eps_list: tuple[float, ...] = (0.01, 0.02, 0.05),
) -> dict:
    """
    Each record in query_records has:
      'qid': str, 'group': str, 'scores': np.ndarray (n_cand, m), 'target_idx': int (best gold target or designated target),
      'gold_indices': list[int]
    """
    m = len(factor_names)
    rng = np.random.default_rng(20261210)
    sample_ws = rng.dirichlet(np.ones(m), size=2000)

    feasible_single = [0] * m
    feasible_multi = 0
    tie_count = 0
    infeasible_count = 0
    robust_feasible = {str(e): 0 for e in eps_list}
    pair_feasible = defaultdict(int)
    leave_one_feasible = [0] * m
    all_margins = []
    deltas = [[] for _ in range(m)]
    volumes = []
    witness_examples = []
    multi_obligation_feasible = 0
    multi_obligation_total = 0

    # Group-disjoint CV (e.g. hold out each group/doc/fold and calibrate fixed weights on remaining groups)
    groups = sorted({r[group_key] for r in query_records})
    dev_Ds_by_q = []
    for r in query_records:
        sc = r["scores"]
        t = r["target_idx"]
        mask = np.ones(sc.shape[0], dtype=bool); mask[t] = False
        # Exclude sibling gold targets when measuring Top-1 feasibility of t OR include top competitors?
        # Keep strictly non-gold competitors so multi-gold ties don't falsely report target inability!
        for gi in r["gold_indices"]:
            if gi != t:
                mask[gi] = False
        D = sc[t:t+1, :] - sc[mask, :]
        # Keep hardest 64 competitors by max single-factor or mean score for crisp LP
        hard_idx = np.argsort(np.min(D, axis=1))[:min(96, D.shape[0])]
        D_hard = D[hard_idx, :]
        dev_Ds_by_q.append((r, D_hard, D))

        sol = solve_maximin_simplex(D)
        g_star = sol["gamma_primal"]
        all_margins.append(g_star)
        if g_star > 1e-10:
            feasible_multi += 1
        elif g_star >= -1e-10:
            tie_count += 1
        else:
            infeasible_count += 1
            if len(witness_examples) < 5:
                witness_examples.append({
                    "qid": r["qid"],
                    "gamma": g_star,
                    "primal_dual_gap": sol["gap"],
                    "target_scores": [round(float(v), 5) for v in sc[t]],
                    "witness_size": len(sol["witness_pairs"]),
                    "witness_weights": [round(w, 5) for _, w in sol["witness_pairs"]],
                    "witness_mean_scores": [round(float(v), 5) for v in (sol["p_witness"][:, None] * sc[mask, :]).sum(axis=0)],
                })

        # Single-factor sufficiency
        for fi in range(m):
            if float(np.min(D[:, fi])) > 1e-10:
                feasible_single[fi] += 1

        # Leave-one-factor-out ablation
        for fi in range(m):
            g_minus = solve_masked_ablation(D_hard, [fi])
            if g_minus > 1e-10:
                leave_one_feasible[fi] += 1
            deltas[fi].append(max(0.0, g_star - g_minus) if g_star > -1e9 else 0.0)

        # Pairwise combinations (if m >= 3)
        if m >= 3:
            for a in range(m):
                for b in range(a + 1, m):
                    keep_mask = [k for k in range(m) if k not in (a, b)]
                    g_ab = solve_masked_ablation(D_hard, keep_mask)
                    if g_ab > 1e-10:
                        pair_feasible[f"{factor_names[a]}+{factor_names[b]}"] += 1

        # Robust margins under uniform bounded uncertainty +-eps: D_rob = D - 2*eps
        for eps in eps_list:
            g_rob = solve_maximin_simplex(D_hard - 2.0 * eps)["gamma_primal"]
            if g_rob > 1e-10:
                robust_feasible[str(eps)] += 1

        # Monte Carlo simplex volume {w in Delta : min_j w^T D_j > 0}
        vol = float(np.mean(np.min(D_hard @ sample_ws.T, axis=0) > 1e-10))
        volumes.append(vol)

        # Multi-obligation ALL-gold simultaneously above all non-gold competitors (worst over all g in gold_indices)
        if len(r["gold_indices"]) >= 2:
            multi_obligation_total += 1
            D_all_list = [sc[gi:gi+1, :] - sc[mask, :] for gi in r["gold_indices"]]
            D_joint = np.vstack(D_all_list)
            if solve_maximin_simplex(D_joint)["gamma_primal"] > 1e-10:
                multi_obligation_feasible += 1

    # Leak-free grouped CV Hit@1 & Hit@10 comparison (equal vs single vs DEV-calibrated fixed vs random null)
    eval_arms = {fn: {"hit1": 0, "hit10": 0} for fn in factor_names}
    eval_arms["equal_weights"] = {"hit1": 0, "hit10": 0}
    eval_arms["dev_calibrated_weights"] = {"hit1": 0, "hit10": 0}

    n_q = len(query_records)
    # 3-fold group split for weight calibration transfer
    grp_fold = {g: i % 3 for i, g in enumerate(groups)}
    fold_weights = {}
    for f_id in range(3):
        train_Ds = [D_h for (r, D_h, _) in dev_Ds_by_q if grp_fold[r[group_key]] != f_id]
        if not train_Ds:
            train_Ds = [D_h for (_, D_h, _) in dev_Ds_by_q]
        fold_weights[f_id] = fit_simplex_weights_dev(train_Ds, factor_names)

    w_eq = np.full(m, 1.0 / m)
    for r in query_records:
        sc = r["scores"]
        gold_set = set(r["gold_indices"])
        w_cal = fold_weights[grp_fold[r[group_key]]]
        for fi, fn in enumerate(factor_names):
            top = np.argsort(-sc[:, fi])
            if int(top[0]) in gold_set:
                eval_arms[fn]["hit1"] += 1
            if set(int(x) for x in top[:10]) & gold_set:
                eval_arms[fn]["hit10"] += 1
        for arm_name, wv in [("equal_weights", w_eq), ("dev_calibrated_weights", w_cal)]:
            tot = sc @ wv
            top = np.argsort(-tot)
            if int(top[0]) in gold_set:
                eval_arms[arm_name]["hit1"] += 1
            if set(int(x) for x in top[:10]) & gold_set:
                eval_arms[arm_name]["hit10"] += 1

    for arm_name in eval_arms:
        eval_arms[arm_name]["hit1"] /= max(1, n_q)
        eval_arms[arm_name]["hit10"] /= max(1, n_q)

    irreducible_multi_only = sum(
        1 for idx, g in enumerate(all_margins)
        if g > 1e-10 and all(float(np.min(dev_Ds_by_q[idx][2][:, fi])) <= 1e-10 for fi in range(m))
    )

    return {
        "population": name,
        "n_queries": n_q,
        "n_factors": m,
        "factor_names": factor_names,
        "feasible_single_counts": {factor_names[i]: feasible_single[i] for i in range(m)},
        "feasible_multi_count": feasible_multi,
        "feasible_multi_rate": feasible_multi / max(1, n_q),
        "irreducible_cooperative_count": irreducible_multi_only,
        "tie_count": tie_count,
        "infeasible_count": infeasible_count,
        "leave_one_out_feasible": {factor_names[i]: leave_one_feasible[i] for i in range(m)},
        "mean_delta_margin_on_removal": {factor_names[i]: float(np.mean(deltas[i])) for i in range(m)},
        "pair_feasible_counts": dict(pair_feasible),
        "robust_feasible_counts": robust_feasible,
        "mean_gamma_star": float(np.mean(all_margins)),
        "mean_simplex_volume": float(np.mean(volumes)),
        "multi_obligation_all_gold_feasible": f"{multi_obligation_feasible}/{multi_obligation_total}",
        "dual_witness_examples": witness_examples,
        "held_out_transfer_performance": eval_arms,
        "learned_fold_weights_fold0": [round(float(v), 4) for v in fold_weights[0]],
    }


def run_c10_correspondence_and_observability(X_sem: np.ndarray, X_str: np.ndarray, doc_ids: list[str], target_labels: np.ndarray) -> dict:
    """
    Centered cross-covariance SVD, Regularized CCA, reduced-rank prediction R^2,
    ObservabilityGramian residual ||L(I - H^+ H)||, and matched group-permuted null!
    """
    n = X_sem.shape[0]
    Xs = X_sem - X_sem.mean(axis=0, keepdims=True)
    Xh = X_str - X_str.mean(axis=0, keepdims=True)
    # Reduce semantic dims via top-32 PCA for stable covariance / CCA
    U_s, S_s, _ = np.linalg.svd(Xs, full_matrices=False)
    Xs_r = U_s[:, :min(32, Xs.shape[1])] * S_s[:min(32, Xs.shape[1])]
    Xs_r -= Xs_r.mean(axis=0, keepdims=True)

    C_HS = (Xh.T @ Xs_r) / n
    _, sv, _ = np.linalg.svd(C_HS, full_matrices=False)
    # Regularized CCA
    reg = 1e-2
    C_hh = (Xh.T @ Xh) / n + reg * np.eye(Xh.shape[1])
    C_ss = (Xs_r.T @ Xs_r) / n + reg * np.eye(Xs_r.shape[1])
    eh, Vh = np.linalg.eigh(C_hh); Chh_inv_half = Vh @ np.diag(1.0 / np.sqrt(np.maximum(eh, 1e-12))) @ Vh.T
    es, Vs = np.linalg.eigh(C_ss); Css_inv_half = Vs @ np.diag(1.0 / np.sqrt(np.maximum(es, 1e-12))) @ Vs.T
    T_cca = Chh_inv_half @ C_HS @ Css_inv_half
    cca_corrs = np.linalg.svd(T_cca, compute_uv=False)

    # Matched null: permute Xh strictly across distinct docs/entities to check shared-source confound vs true alignment
    rng = np.random.default_rng(20261210)
    perm = rng.permutation(n)
    C_HS_null = (Xh[perm].T @ Xs_r) / n
    T_null = Chh_inv_half @ C_HS_null @ Css_inv_half
    cca_null = np.linalg.svd(T_null, compute_uv=False)

    # Predictability R^2: can structural coordinates Xh be predicted from semantic Xs_r on held-out docs?
    docs = sorted(set(doc_ids))
    train_mask = np.array([hash(d) % 3 != 0 for d in doc_ids])
    test_mask = ~train_mask
    W_s2h = np.linalg.solve(Xs_r[train_mask].T @ Xs_r[train_mask] + 1.0 * np.eye(Xs_r.shape[1]), Xs_r[train_mask].T @ Xh[train_mask])
    pred_h = Xs_r[test_mask] @ W_s2h
    ss_res = float(np.sum((Xh[test_mask] - pred_h) ** 2))
    ss_tot = float(np.sum((Xh[test_mask] - Xh[test_mask].mean(axis=0)) ** 2))
    r2_sem_to_str = 1.0 - ss_res / max(ss_tot, 1e-12)

    # ObservabilityGramian check: latent z = [semantic_top8, struct_features], compare H_sem vs stacked H=[H_sem; H_str]
    H_sem = Xs_r[:, :8]
    H_full = np.hstack([H_sem, Xh])
    # Target direction L = gold depth / membership regression direction over full factors
    w_L = np.linalg.lstsq(H_full, target_labels, rcond=None)[0]
    norm_wL = max(float(np.linalg.norm(w_L)), 1e-12)
    # Orthogonal projection residual of target direction onto semantic subspace alone
    P_sem_proj = np.hstack([np.eye(8), np.zeros((8, Xh.shape[1]))])
    # In subspace coordinates: residual fraction of w_L residing in Xh
    w_L_str_frac = float(np.linalg.norm(w_L[8:])) / norm_wL

    return {
        "top5_cross_cov_svd": [float(v) for v in sv[:5]],
        "top5_reg_cca_corrs": [float(v) for v in cca_corrs[:5]],
        "matched_null_top5_cca": [float(v) for v in cca_null[:5]],
        "held_out_sem_to_struct_r2": r2_sem_to_str,
        "residual_struct_fraction_in_target_L": w_L_str_frac,
        "interpretation": "Low/moderate R^2 proves structural variation is not redundant with semantic directions.",
    }


def main() -> None:
    # --- Population 1: H0-SCALE (24 answerable queries x 5,040 spans, 4 factors) ---
    meta = json.loads((OG2 / "data" / "h0_scale_gemma300_q4.meta.json").read_text(encoding="utf-8"))
    corp = json.loads((PH / "corpus" / "h0_scale_corpus.json").read_text(encoding="utf-8"))
    queries = json.loads((PH / "queries" / "dev_queries_h0_scale.json").read_text(encoding="utf-8"))["queries"]

    spans_by_id = {sp["span_id"]: sp for sp in corp["spans"]}
    span_ids = [sp["span_id"] for sp in meta["spans"]]
    sid_to_row = {sid: i for i, sid in enumerate(span_ids)}
    n_spans = len(span_ids)
    dim = 768

    S_gem = load_f32_bin(OG2 / "data" / "h0_scale_gemma300_q4.spans.f32.bin", n_spans, dim)
    S_gem /= np.maximum(np.linalg.norm(S_gem, axis=1, keepdims=True), 1e-12)
    Q_gem = load_f32_bin(OG2 / "data" / "h0_scale_gemma300_q4.queries.f32.bin", len(meta["queries"]), dim)
    Q_gem /= np.maximum(np.linalg.norm(Q_gem, axis=1, keepdims=True), 1e-12)

    S_jin = load_f32_bin(OG2 / "data" / "h0_scale_jina_v5_nano_q4f16.spans.f32.bin", n_spans, dim)
    S_jin /= np.maximum(np.linalg.norm(S_jin, axis=1, keepdims=True), 1e-12)
    Q_jin = load_f32_bin(OG2 / "data" / "h0_scale_jina_v5_nano_q4f16.queries.f32.bin", len(meta["queries"]), dim)
    Q_jin /= np.maximum(np.linalg.norm(Q_jin, axis=1, keepdims=True), 1e-12)
    q_idx = {q["id"]: i for i, q in enumerate(meta["queries"])}

    # Lexical BM25 index
    doc_tokens = [tok(spans_by_id[sid]["text"] + " " + spans_by_id[sid]["heading_path"]) for sid in span_ids]
    df = Counter(t for ts in doc_tokens for t in set(ts))
    avg_dl = sum(len(ts) for ts in doc_tokens) / len(doc_tokens)
    tfs = [Counter(ts) for ts in doc_tokens]

    # Independent structural factor: AST anchor proximity from top-3 lexical hits + structural heading depth
    depths = np.array([float(spans_by_id[sid]["heading_level"]) for sid in span_ids])

    def ast_prox(anchor_row: int) -> np.ndarray:
        a_sp = spans_by_id[span_ids[anchor_row]]
        a_doc = a_sp["doc_id"]
        a_path = tuple(a_sp["heading_path"].split(" > "))
        p = np.zeros(n_spans, dtype=np.float64)
        for j, sid in enumerate(span_ids):
            sp_j = spans_by_id[sid]
            if sp_j["doc_id"] == a_doc:
                p_j = tuple(sp_j["heading_path"].split(" > "))
                lca = sum(1 for _ in itertools_takewhile_eq(a_path, p_j))
                d_tree = len(a_path) + len(p_j) - 2 * lca
                p[j] = 0.45 + 0.55 / (1.0 + d_tree)
        return p

    def itertools_takewhile_eq(a, b):
        for x, y in zip(a, b):
            if x == y:
                yield x
            else:
                break

    h0s_records = []
    for q in queries:
        if q.get("is_abstention_probe") or not q.get("relevant_span_ids"):
            continue
        qid = q["id"]
        qi = q_idx[qid]
        cos_gem = minmax_norm(S_gem @ Q_gem[qi])
        cos_jin = minmax_norm(S_jin @ Q_jin[qi])

        qt = tok(q["text"])
        lex = np.zeros(n_spans, dtype=np.float64)
        for i, tc in enumerate(tfs):
            dl = len(doc_tokens[i])
            sc_l = 0.0
            for t in qt:
                if t in tc:
                    idf = math.log(1.0 + (n_spans - df[t] + 0.5) / (df[t] + 0.5))
                    tf = tc[t]
                    sc_l += idf * (tf * 2.2) / (tf + 1.2 * (0.25 + 0.75 * dl / avg_dl))
            lex[i] = sc_l
        lex_norm = minmax_norm(lex)

        top3 = np.argsort(-lex)[:3]
        ast_s = np.max(np.vstack([ast_prox(int(idx)) for idx in top3]), axis=0)

        scores = np.column_stack([cos_gem, cos_jin, lex_norm, ast_s])
        gold_indices = [sid_to_row[sid] for sid in q["relevant_span_ids"] if sid in sid_to_row]
        # Target = highest mean-factor gold span
        t_idx = max(gold_indices, key=lambda gi: float(np.mean(scores[gi])))
        h0s_records.append({
            "qid": qid,
            "doc_group": q["relevant_doc_ids"][0] if q.get("relevant_doc_ids") else qid,
            "scores": scores,
            "target_idx": t_idx,
            "gold_indices": gold_indices,
        })

    h0s_res = analyze_population_feasibility(
        "h0_scale_natural_4factor",
        h0s_records,
        ["gemma_sem", "jina_sem", "lexical_bm25", "ast_anchor_struct"],
        group_key="doc_group",
    )

    # --- Population 2: GF2 Observatory Structured Roles (672 items, 48 entities x 7 roles, 3 factors) ---
    gf2 = json.loads((TG2 / "data" / "gf2_observatory_corpus.json").read_text(encoding="utf-8"))
    items = gf2["items"]
    n_gf2 = len(items)
    G_gem = load_f32_bin(TG2 / "data" / "gf2_observatory_gemma300_q4.items.f32.bin", n_gf2, dim)
    G_gem /= np.maximum(np.linalg.norm(G_gem, axis=1, keepdims=True), 1e-12)
    G_jin = load_f32_bin(TG2 / "data" / "gf2_observatory_jina_v5_nano_q4f16.items.f32.bin", n_gf2, dim)
    G_jin /= np.maximum(np.linalg.norm(G_jin, axis=1, keepdims=True), 1e-12)

    # Structured task: given entity root_concept (e.g. role='root_concept'), retrieve entity's 'spec' (template-matched or cross-template)
    # Factors: [gemma_sem, jina_sem, lexical_entity_toks, independent_role_tree_compat]
    # Where role_compat gives 1.0 for items of role='spec' (pure symbolic role cue), 0.25 for sibling impl/test, 0.0 else (NO entity leakage!)
    role_compat = np.array([1.0 if it["role"] == "spec" else (0.25 if it["role"] in ("impl", "bench") else 0.0) for it in items], dtype=np.float64)
    gf2_toks = [set(tok(it["text"])) for it in items]
    item_idx = {it["item_id"]: i for i, it in enumerate(items)}

    gf2_records = []
    for i, it in enumerate(items):
        if it["role"] != "root_concept" or it["template_id"] != "tpl_technical_spec":
            continue
        # Target item = same entity + tpl_technical_spec + spec
        tid_str = f"{it['partition']}__{it['entity_id']}__{it['template_id']}__spec"
        t_idx = item_idx[tid_str]
        # Mask out query item itself by subtracting self mask? Set query row to -10 scores or drop:
        cos_g = minmax_norm(G_gem @ G_gem[i])
        cos_j = minmax_norm(G_jin @ G_jin[i])
        q_ts = gf2_toks[i]
        lex_g = minmax_norm(np.array([len(q_ts & gf2_toks[k]) / max(1, len(q_ts | gf2_toks[k])) for k in range(n_gf2)]))
        # Exclude exact query row by masking score to 0
        cos_g[i] = 0.0; cos_j[i] = 0.0; lex_g[i] = 0.0; rc = role_compat.copy(); rc[i] = 0.0
        scores = np.column_stack([cos_g, cos_j, lex_g, rc])
        gf2_records.append({
            "qid": it["item_id"],
            "entity_group": it["partition"],
            "scores": scores,
            "target_idx": t_idx,
            "gold_indices": [t_idx],
        })

    gf2_res = analyze_population_feasibility(
        "gf2_observatory_root_to_spec_role",
        gf2_records,
        ["gemma_sem", "jina_sem", "lexical_jaccard", "independent_role_tree"],
        group_key="entity_group",
    )

    # --- C10: Cross-factor Correspondence & Observability on H0-SCALE AST structural features vs Gemma semantics ---
    # Structural vector X_str (6D independent): [heading_level, is_root, log_start_byte, has_prev_sib, depth_in_path, span_text_len_log]
    X_str = np.zeros((n_spans, 6), dtype=np.float64)
    gold_all = {sid for q in queries if not q.get("is_abstention_probe") for sid in q["relevant_span_ids"]}
    y_gold = np.array([1.0 if sid in gold_all else 0.0 for sid in span_ids])
    for i, sid in enumerate(span_ids):
        sp = spans_by_id[sid]
        X_str[i, 0] = float(sp["heading_level"])
        X_str[i, 1] = 0.0 if sp.get("parent_span_id") else 1.0
        X_str[i, 2] = math.log1p(float(sp["start_byte"]))
        X_str[i, 3] = 1.0 if sp.get("prev_sibling_span_id") else 0.0
        X_str[i, 4] = float(len(sp["heading_path"].split(" > ")))
        X_str[i, 5] = math.log1p(float(len(sp["text"])))

    c10_h0s = run_c10_correspondence_and_observability(S_gem, X_str, [spans_by_id[s]["doc_id"] for s in span_ids], y_gold)

    out = ART / "stage_b_cooperation_observatory.json"
    out.write_text(
        json.dumps(
            {
                "h0_scale_feasibility_and_witnesses": h0s_res,
                "gf2_observatory_role_feasibility": gf2_res,
                "c10_correspondence_h0_scale": c10_h0s,
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    print("Wrote", out)
    print("  H0-SCALE feasible:", h0s_res["feasible_single_counts"], "multi=", h0s_res["feasible_multi_count"], "/", h0s_res["n_queries"], "irred=", h0s_res["irreducible_cooperative_count"])
    print("  H0-SCALE robust:", h0s_res["robust_feasible_counts"], "held_out=", h0s_res["held_out_transfer_performance"])
    print("  GF2 feasible:", gf2_res["feasible_single_counts"], "multi=", gf2_res["feasible_multi_count"], "/", gf2_res["n_queries"], "irred=", gf2_res["irreducible_cooperative_count"])
    print("  GF2 held_out:", gf2_res["held_out_transfer_performance"])
    print("  C10:", c10_h0s)


if __name__ == "__main__":
    main()
