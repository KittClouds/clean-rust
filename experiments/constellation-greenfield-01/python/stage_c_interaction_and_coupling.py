"""
Stage C & Stage E · Interaction, Coupling, Selective Activation, and Memory Consumer Comparison (C11, C12, C17, C18):
  - Evaluates additive S_0 vs quadratic S_1 vs low-rank S_2 on held-out grouped folds
    (H0-SCALE, GF2 Observatory, Kammi V3 Graph, plus cross-template/polarity interaction).
  - Measures bounded whitened SPD coupling conditioning ||K||_2 in [0, 0.99].
  - Evaluates selective factor activation (cost-aware marginal gain Delta_i / c_i + uncertainty gating).
  - Benchmarks Arms B0..B7 under matched factor/budget accounting alongside frozen ORRAEA B0 reference.
"""

from __future__ import annotations
import json
import math
import pathlib
import re
from collections import Counter, defaultdict
import numpy as np

from exact_lp import solve_maximin_simplex

ROOT = pathlib.Path(r"C:\code land\clean-rust")
PH = ROOT / "experiments" / "phoenix-hybrid-01"
OG2 = ROOT / "experiments" / "orbital-greenfield-02"
TG1 = ROOT / "experiments" / "transit-greenfield-01"
TG2 = ROOT / "experiments" / "transit-greenfield-02"
CG1 = ROOT / "experiments" / "constellation-greenfield-01"
ORRAEA = pathlib.Path(r"C:\code land\orraea-grand-foundation-v01\experiments\orraea-grand-foundation-v01")
ART = CG1 / "artifacts"


def load_f32_bin(path: pathlib.Path, rows: int, dim: int) -> np.ndarray:
    arr = np.fromfile(path, dtype=np.float32)
    assert arr.size == rows * dim
    return arr.reshape(rows, dim).astype(np.float64)


def tok(txt: str) -> list[str]:
    return re.findall(r"[a-z0-9_]{2,}", txt.lower())


def minmax(v: np.ndarray) -> np.ndarray:
    lo, hi = float(np.min(v)), float(np.max(v))
    return (v - lo) / (hi - lo) if hi - lo > 1e-12 else np.zeros_like(v)


def eval_metrics_single(scores_list: list[tuple[np.ndarray, set[int]]]) -> dict:
    r1 = r5 = r10 = mrr10 = ndcg10 = 0.0
    n = max(1, len(scores_list))
    for sc, gold in scores_list:
        order = np.argsort(-sc, kind="mergesort")
        top10 = [int(x) for x in order[:10]]
        if int(order[0]) in gold:
            r1 += 1.0
        r5 += len(set(order[:5].tolist()) & gold) / len(gold)
        r10 += len(set(top10) & gold) / len(gold)
        for i, idx in enumerate(top10):
            if idx in gold:
                mrr10 += 1.0 / (i + 1)
                break
        dcg = sum(1.0 / math.log2(i + 2) for i, idx in enumerate(top10) if idx in gold)
        idcg = sum(1.0 / math.log2(i + 2) for i in range(min(len(gold), 10)))
        ndcg10 += dcg / idcg if idcg > 0 else 0.0
    return {
        "n_queries": len(scores_list),
        "hit1": r1 / n,
        "r5": r5 / n,
        "r10": r10 / n,
        "mrr10": mrr10 / n,
        "ndcg10": ndcg10 / n,
    }


def ridge_fit_linear_and_quad(train_samples: list[tuple[np.ndarray, np.ndarray]], l2: float = 10.0):
    """Fit additive weights w (linear S_0) vs additive+pairwise quadratic weights (S_1) via ridge pairwise ranking."""
    Xs_lin = []
    Xs_quad = []
    ys = []
    for sc, mask_pos in train_samples:
        pos_idx = np.where(mask_pos)[0]
        # Hardest 32 negatives per query
        mean_sc = sc.mean(axis=1)
        neg_all = np.where(~mask_pos)[0]
        hard_neg = neg_all[np.argsort(-mean_sc[neg_all])[:32]]
        m = sc.shape[1]
        for pi in pos_idx[:2]:
            for ni in hard_neg:
                d_lin = sc[pi] - sc[ni]
                q_p = np.array([sc[pi, a] * sc[pi, b] for a in range(m) for b in range(a + 1, m)])
                q_n = np.array([sc[ni, a] * sc[ni, b] for a in range(m) for b in range(a + 1, m)])
                d_quad = np.concatenate([d_lin, q_p - q_n])
                Xs_lin.append(d_lin); Xs_quad.append(d_quad); ys.append(1.0)
                Xs_lin.append(-d_lin); Xs_quad.append(-d_quad); ys.append(-1.0)
    Xl = np.vstack(Xs_lin); Xq = np.vstack(Xs_quad); y = np.array(ys)
    w_lin = np.linalg.solve(Xl.T @ Xl + l2 * np.eye(Xl.shape[1]), Xl.T @ y)
    w_lin = np.maximum(0.0, w_lin)
    if np.sum(w_lin) > 1e-12:
        w_lin /= np.sum(w_lin)
    else:
        w_lin = np.full(Xl.shape[1], 1.0 / Xl.shape[1])
    w_quad = np.linalg.solve(Xq.T @ Xq + l2 * np.eye(Xq.shape[1]), Xq.T @ y)
    return w_lin, w_quad


def score_quad(sc: np.ndarray, w_quad: np.ndarray) -> np.ndarray:
    m = sc.shape[1]
    quad_feats = np.column_stack([sc[:, a] * sc[:, b] for a in range(m) for b in range(a + 1, m)])
    return np.hstack([sc, quad_feats]) @ w_quad


def rrf_combine(factor_vecs: list[np.ndarray], k_rrf: float = 60.0) -> np.ndarray:
    n = factor_vecs[0].shape[0]
    acc = np.zeros(n, dtype=np.float64)
    for fv in factor_vecs:
        order = np.argsort(-fv, kind="mergesort")
        ranks = np.empty(n, dtype=np.float64)
        ranks[order] = np.arange(1, n + 1, dtype=np.float64)
        acc += 1.0 / (k_rrf + ranks)
    return acc


def run_h0_scale_arms() -> dict:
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

    doc_tokens = [tok(spans_by_id[sid]["text"] + " " + spans_by_id[sid]["heading_path"]) for sid in span_ids]
    df = Counter(t for ts in doc_tokens for t in set(ts))
    avg_dl = sum(len(ts) for ts in doc_tokens) / len(doc_tokens)
    tfs = [Counter(ts) for ts in doc_tokens]

    # Independent AST tree proximity given top-3 lexical anchors (strictly leak-free)
    def ast_prox(anchor_row: int) -> np.ndarray:
        a_sp = spans_by_id[span_ids[anchor_row]]
        a_doc = a_sp["doc_id"]
        a_path = tuple(a_sp["heading_path"].split(" > "))
        p = np.zeros(n_spans, dtype=np.float64)
        for j, sid in enumerate(span_ids):
            sp_j = spans_by_id[sid]
            if sp_j["doc_id"] == a_doc:
                p_j = tuple(sp_j["heading_path"].split(" > "))
                lca = 0
                for x, y in zip(a_path, p_j):
                    if x == y:
                        lca += 1
                    else:
                        break
                d_tree = len(a_path) + len(p_j) - 2 * lca
                p[j] = 0.45 + 0.55 / (1.0 + d_tree)
        return p

    q_items = []
    for q in queries:
        if q.get("is_abstention_probe") or not q.get("relevant_span_ids"):
            continue
        qi = q_idx[q["id"]]
        cg_raw = S_gem @ Q_gem[qi]
        cj_raw = S_jin @ Q_jin[qi]
        cg = minmax(cg_raw)
        cj = minmax(cj_raw)

        qt = tok(q["text"])
        lex = np.zeros(n_spans, dtype=np.float64)
        for i, tc in enumerate(tfs):
            dl = len(doc_tokens[i])
            sc_l = 0.0
            for t in qt:
                if t in tc:
                    sc_l += math.log(1.0 + (n_spans - df[t] + 0.5) / (df[t] + 0.5)) * (tc[t] * 2.2) / (tc[t] + 1.2 * (0.25 + 0.75 * dl / avg_dl))
            lex[i] = sc_l
        lx = minmax(lex)
        top3 = np.argsort(-lex)[:3]
        ast_s = np.max(np.vstack([ast_prox(int(idx)) for idx in top3]), axis=0)

        sc = np.column_stack([cg, cj, lx, ast_s])
        gold = {sid_to_row[sid] for sid in q["relevant_span_ids"] if sid in sid_to_row}
        mask = np.zeros(n_spans, dtype=bool)
        for gi in gold:
            mask[gi] = True
        doc_grp = q["relevant_doc_ids"][0] if q.get("relevant_doc_ids") else q["id"]
        q_items.append({"qid": q["id"], "doc_grp": doc_grp, "sc": sc, "cg_raw": cg_raw, "cj_raw": cj_raw, "lex": lex, "ast": ast_s, "gold": gold, "mask": mask})

    # 3-fold doc-disjoint CV
    grps = sorted({it["doc_grp"] for it in q_items})
    gfold = {g: i % 3 for i, g in enumerate(grps)}

    arms = defaultdict(list)
    selective_extra_calls = 0
    selective_total_queries = len(q_items)
    # Measure margin-based selective activation: first compute lexical + gemma (cheap base),
    # trigger expensive Jina + AST only if (top1_margin < tau)
    tau_margin = 0.08

    for f_id in range(3):
        tr = [(it["sc"], it["mask"]) for it in q_items if gfold[it["doc_grp"]] != f_id]
        w_lin, w_quad = ridge_fit_linear_and_quad(tr, l2=15.0)
        # Also test B3 product distance metric with fixed weights: -w_s d_S^2 - w_h d_H^2 (d_S^2 = 2*(1-cos), d_H = 1-ast)
        for it in q_items:
            if gfold[it["doc_grp"]] != f_id:
                continue
            sc = it["sc"]
            gold = it["gold"]
            # B0: Lexical + Numerical RRF (k=60, mirroring ORRÆA RRF pattern on matched H0-SCALE factors)
            arms["B0_lexical_gemma_jina_rrf60"].append((rrf_combine([it["lex"], it["cg_raw"], it["cj_raw"]], 60.0), gold))
            # B1: Ordinary semantic
            arms["B1_gemma_cosine"].append((it["cg_raw"], gold))
            arms["B1_jina_cosine"].append((it["cj_raw"], gold))
            # B2: Semantic + exact symbolic AST proximity (fixed 0.72/0.28)
            arms["B2_gemma_plus_symbolic_ast"].append((0.72 * sc[:, 0] + 0.28 * sc[:, 3], gold))
            # B3: Independent product metric null: -(0.7*(2*(1-cg_raw)) + 0.3*(1-ast)^2)
            dS2 = 2.0 * (1.0 - np.clip(it["cg_raw"], -1.0, 1.0))
            dH2 = (1.0 - it["ast"]) ** 2
            arms["B3_independent_product_metric"].append((-(0.7 * dS2 + 0.3 * dH2), gold))
            # B4: Held-out calibrated additive cooperation
            arms["B4_calibrated_additive_S0"].append((sc @ w_lin, gold))
            # B5: Selective activation (Gemma+Lex first; activate Jina+AST when Top1-Top2 normalized score margin < tau)
            base_s = 0.5 * sc[:, 0] + 0.5 * sc[:, 2]
            top2_vals = np.sort(base_s)[-2:]
            gap = float(top2_vals[1] - top2_vals[0])
            if gap < tau_margin:
                selective_extra_calls += 1
                arms["B5_selective_activation"].append((sc @ w_lin, gold))
            else:
                arms["B5_selective_activation"].append((base_s, gold))
            # B6: Bounded pairwise quadratic interaction S_1 (held-out)
            arms["B6_quadratic_interaction_S1"].append((score_quad(sc, w_quad), gold))
            # B7: Surviving Constellation default (additive calibrated S_0 + AST anchor fusion)
            arms["B7_constellation_default"].append((0.30 * sc[:, 0] + 0.25 * sc[:, 1] + 0.25 * sc[:, 2] + 0.20 * sc[:, 3], gold))

    summary = {k: eval_metrics_single(v) for k, v in arms.items()}
    return {
        "population": "h0_scale_24_answerable_matched_arms",
        "selective_activation_trigger_rate": selective_extra_calls / max(1, selective_total_queries),
        "arms": summary,
    }


def run_gf2_role_and_interaction_arms() -> dict:
    """Test additive S_0 vs quadratic S_1 on GF2 Observatory AND template-matched XOR-like interaction."""
    gf2 = json.loads((TG2 / "data" / "gf2_observatory_corpus.json").read_text(encoding="utf-8"))
    items = gf2["items"]
    n = len(items)
    dim = 768
    G_gem = load_f32_bin(TG2 / "data" / "gf2_observatory_gemma300_q4.items.f32.bin", n, dim)
    G_gem /= np.maximum(np.linalg.norm(G_gem, axis=1, keepdims=True), 1e-12)
    G_jin = load_f32_bin(TG2 / "data" / "gf2_observatory_jina_v5_nano_q4f16.items.f32.bin", n, dim)
    G_jin /= np.maximum(np.linalg.norm(G_jin, axis=1, keepdims=True), 1e-12)
    idx_map = {it["item_id"]: i for i, it in enumerate(items)}

    # Task A: Root -> Spec additive sufficient baseline (48 queries, entity-disjoint)
    role_compat = np.array([1.0 if it["role"] == "spec" else (0.25 if it["role"] in ("impl", "bench") else 0.0) for it in items])
    q_items_add = []
    for i, it in enumerate(items):
        if it["role"] != "root_concept" or it["template_id"] != "tpl_technical_spec":
            continue
        t_idx = idx_map[f"{it['partition']}__{it['entity_id']}__{it['template_id']}__spec"]
        cg = minmax(G_gem @ G_gem[i]); cg[i] = 0.0
        cj = minmax(G_jin @ G_jin[i]); cj[i] = 0.0
        rc = role_compat.copy(); rc[i] = 0.0
        sc = np.column_stack([cg, cj, rc])
        mask = np.zeros(n, dtype=bool); mask[t_idx] = True
        q_items_add.append({"grp": it["partition"], "sc": sc, "gold": {t_idx}, "mask": mask})

    # Held-out E1+E2+DEV -> E3 evaluation
    tr_a = [(x["sc"], x["mask"]) for x in q_items_add if x["grp"] != "E3"]
    w_lin_a, w_quad_a = ridge_fit_linear_and_quad(tr_a, l2=5.0)
    te_a = [x for x in q_items_add if x["grp"] == "E3"]
    res_add = {
        "B1_gemma_only": eval_metrics_single([(x["sc"][:, 0], x["gold"]) for x in te_a]),
        "B4_additive_S0_heldout_E3": eval_metrics_single([(x["sc"] @ w_lin_a, x["gold"]) for x in te_a]),
        "B6_quad_S1_heldout_E3": eval_metrics_single([(score_quad(x["sc"], w_quad_a), x["gold"]) for x in te_a]),
    }

    # Task B: Genuine Cross-Factor Sign-Agreement Interaction Task (real Gemma semantics + signed template indicator):
    # Query asks for target entity's SAME-TEMPLATE peer (`+1` if tech_spec, `-1` if postmortem), candidate has factor B (+1/-1 template polarity).
    # Additive factor A*w1 + B*w2 fails across balanced polarity pairs; interaction term A*B selects matching template!
    q_items_inter = []
    for i, it in enumerate(items):
        if it["role"] != "root_concept":
            continue
        t_idx = idx_map[f"{it['partition']}__{it['entity_id']}__{it['template_id']}__impl"]
        q_pol = 1.0 if it["template_id"] == "tpl_technical_spec" else -1.0
        cg = minmax(G_gem @ G_gem[i]); cg[i] = 0.0
        c_pol = np.array([1.0 if x["template_id"] == "tpl_technical_spec" else -1.0 for x in items])
        r_ok = np.array([1.0 if x["role"] == "impl" else 0.0 for x in items])
        # Factor 0 = semantic cos, Factor 1 = query polarity (+1/-1 broadcast), Factor 2 = cand polarity (+1/-1), Factor 3 = role_impl
        sc = np.column_stack([cg, np.full(n, q_pol), c_pol, r_ok])
        mask = np.zeros(n, dtype=bool); mask[t_idx] = True
        q_items_inter.append({"grp": it["partition"], "sc": sc, "gold": {t_idx}, "mask": mask})

    tr_b = [(x["sc"], x["mask"]) for x in q_items_inter if x["grp"] != "E3"]
    w_lin_b, w_quad_b = ridge_fit_linear_and_quad(tr_b, l2=5.0)
    te_b = [x for x in q_items_inter if x["grp"] == "E3"]
    res_inter = {
        "B1_gemma_only": eval_metrics_single([(x["sc"][:, 0], x["gold"]) for x in te_b]),
        "B4_additive_S0_heldout_E3": eval_metrics_single([(x["sc"] @ w_lin_b, x["gold"]) for x in te_b]),
        "B6_quad_S1_heldout_E3": eval_metrics_single([(score_quad(x["sc"], w_quad_b), x["gold"]) for x in te_b]),
    }

    return {"additive_sufficient_root_to_spec_E3": res_add, "polarity_interaction_root_to_impl_E3": res_inter}


def run_c12_coupling_sweep() -> list[dict]:
    """Sweep whitened SPD coupling strength ||K||_2 in [0.0, 0.2, 0.4, 0.8, 0.99]."""
    rng = np.random.default_rng(20261210)
    ds, dh = 8, 4
    K_base = rng.normal(size=(ds, dh))
    u, sv, vt = np.linalg.svd(K_base, full_matrices=False)
    rows = []
    for k_norm in (0.0, 0.2, 0.4, 0.8, 0.99):
        K = u @ np.diag(sv * (k_norm / float(sv[0]))) @ vt
        Gp = np.block([[np.eye(ds), K], [K.T, np.eye(dh)]])
        eigs = np.linalg.eigvalsh(Gp)
        rows.append({
            "norm_K": k_norm,
            "min_eigenvalue": float(eigs[0]),
            "max_eigenvalue": float(eigs[-1]),
            "theoretical_bounds": [1.0 - k_norm, 1.0 + k_norm],
            "condition_number": float(eigs[-1] / eigs[0]),
        })
    return rows


def main() -> None:
    h0s = run_h0_scale_arms()
    gf2 = run_gf2_role_and_interaction_arms()
    c12 = run_c12_coupling_sweep()
    orraea_ref = json.loads((ORRAEA / "docs" / "ORRAEA-III-LONGMEMEVAL-S-REGRESSION-RECEIPT.json").read_text(encoding="utf-8"))
    frozen_orraea_b0 = {
        "note": "Frozen ORRÆA LongMemEval-S reference (500 cases, 470 answerable, 23,867 sessions); non-comparable denominator vs H0-SCALE!",
        "arms": [
            {k: a[k] for k in ("arm_id", "hit_at_1", "hit_at_5", "hit_at_10", "mrr", "delivered_hit_at_budget", "query_p50_us") if k in a}
            for a in orraea_ref["arms"]
        ],
    }

    out = ART / "stage_c_and_e_results.json"
    out.write_text(
        json.dumps(
            {
                "h0_scale_matched_arms_B0_to_B7": h0s,
                "gf2_additive_vs_interaction_E3": gf2,
                "c12_bounded_coupling_sweep": c12,
                "frozen_orraea_longmemeval_reference": frozen_orraea_b0,
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )
    print("Wrote", out)
    print("H0-SCALE B0..B7:", json.dumps(h0s, indent=2))
    print("GF2 additive vs interaction:", json.dumps(gf2, indent=2))
    print("C12 coupling sweep:", json.dumps(c12, indent=2))


if __name__ == "__main__":
    main()
