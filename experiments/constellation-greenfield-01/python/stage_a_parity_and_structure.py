"""
Stage A · Reality Contact:
  C01 · Historical Hybrid Parity & Factorization Controls (H0-SCALE)
  C03 & C04 · Independent Compact Structural Geometry & Lorentz Sidecar Census (k in {2,4,8,16,32})
  C05 · Partial Factor Queries & Leak-Free Structural Anchor Recruitment
"""

from __future__ import annotations
import json
import math
import pathlib
import time
from collections import defaultdict, deque
import numpy as np

ROOT = pathlib.Path(r"C:\code land\clean-rust")
PH = ROOT / "experiments" / "phoenix-hybrid-01"
OG2 = ROOT / "experiments" / "orbital-greenfield-02"
TG1 = ROOT / "experiments" / "transit-greenfield-01"
CG1 = ROOT / "experiments" / "constellation-greenfield-01"
ART = CG1 / "artifacts"


def load_f32_bin(path: pathlib.Path, rows: int, dim: int) -> np.ndarray:
    arr = np.fromfile(path, dtype=np.float32)
    assert arr.size == rows * dim, f"{path}: expected {rows*dim}, got {arr.size}"
    return arr.reshape(rows, dim).astype(np.float64)


def span_structural_depth(sp: dict) -> float:
    h = max(1, int(sp["heading_level"]))
    intra = min(0.95, float(sp["start_byte"]) / 16384.0)
    return float((h - 1) + intra)


def poincare_distance_ball_f32_like(u: np.ndarray, v: np.ndarray, c: float) -> np.ndarray:
    """Vectorized exact reproduction of phoenix-hyperbolic/src/poincare.rs + hybrid_space.rs."""
    eps = 1e-5
    c = max(abs(float(c)), eps)
    sqrt_c = math.sqrt(c)
    diff_sq = np.sum((v - u[None, :]) ** 2, axis=1)
    nu_sq = float(np.sum(u * u))
    nv_sq = np.sum(v * v, axis=1)
    lam_u = max(1.0 - c * nu_sq, eps)
    lam_v = np.maximum(1.0 - c * nv_sq, eps)
    arg = 1.0 + (2.0 * c * diff_sq) / (lam_u * lam_v)
    arg = np.maximum(arg, 1.0)
    return np.arccosh(arg) / sqrt_c


def factorized_hyperbolic_distance(s: np.ndarray, hq: float, hd: np.ndarray, c: float) -> np.ndarray:
    """Exact scalarized hyperbolic distance using cosh(k d_H) = cosh(k(hq-hd)) + sinh(k hq)sinh(k hd)(1-s)."""
    kap = math.sqrt(max(float(c), 1e-5))
    cosh_val = np.cosh(kap * (hq - hd)) + math.sinh(kap * hq) * np.sinh(kap * hd) * (1.0 - np.clip(s, -1.0, 1.0))
    return np.arccosh(np.maximum(cosh_val, 1.0)) / kap


def eval_ranking_h0_scale(ranked_ids_per_q: dict[str, list[str]], queries: list[dict]) -> dict:
    r5s, r10s, mrrs, ndcgs = [], [], [], []
    per_q = {}
    for q in queries:
        if q.get("is_abstention_probe") or not q.get("relevant_span_ids"):
            continue
        gold = set(q["relevant_span_ids"])
        hits = ranked_ids_per_q[q["id"]]
        r5 = len(set(hits[:5]) & gold) / len(gold)
        r10 = len(set(hits[:10]) & gold) / len(gold)
        mrr = 0.0
        for idx, sid in enumerate(hits[:10]):
            if sid in gold:
                mrr = 1.0 / (idx + 1)
                break
        dcg = sum((1.0 / math.log2(i + 2)) for i, sid in enumerate(hits[:10]) if sid in gold)
        idcg = sum((1.0 / math.log2(i + 2)) for i in range(min(len(gold), 10)))
        ndcg = dcg / idcg if idcg > 0 else 0.0
        r5s.append(r5); r10s.append(r10); mrrs.append(mrr); ndcgs.append(ndcg)
        per_q[q["id"]] = {"r5": r5, "r10": r10, "mrr10": mrr, "ndcg10": ndcg}
    return {
        "n_answerable": len(ndcgs),
        "r5": float(np.mean(r5s)),
        "r10": float(np.mean(r10s)),
        "mrr10": float(np.mean(mrrs)),
        "ndcg10": float(np.mean(ndcgs)),
        "per_query": per_q,
    }


def run_c01_parity() -> dict:
    meta = json.loads((OG2 / "data" / "h0_scale_gemma300_q4.meta.json").read_text(encoding="utf-8"))
    corp = json.loads((PH / "corpus" / "h0_scale_corpus.json").read_text(encoding="utf-8"))
    q_file = json.loads((PH / "queries" / "dev_queries_h0_scale.json").read_text(encoding="utf-8"))
    queries = q_file["queries"]
    em = json.loads((PH / "reports" / "h0_scale_per_query_eval_matrix.json").read_text(encoding="utf-8"))

    spans_by_id = {sp["span_id"]: sp for sp in corp["spans"]}
    span_ids_ordered = [sp["span_id"] for sp in meta["spans"]]
    span_nums_ordered = [sp["numeric_id"] for sp in meta["spans"]]
    n_spans = len(span_ids_ordered)
    dim = 768

    S = load_f32_bin(OG2 / "data" / "h0_scale_gemma300_q4.spans.f32.bin", n_spans, dim)
    S /= np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-12)
    q_meta_list = meta["queries"]
    q_idx_by_id = {q["id"]: i for i, q in enumerate(q_meta_list)}
    Q = load_f32_bin(OG2 / "data" / "h0_scale_gemma300_q4.queries.f32.bin", len(q_meta_list), dim)
    Q /= np.maximum(np.linalg.norm(Q, axis=1, keepdims=True), 1e-12)

    depths = np.array([span_structural_depth(spans_by_id[sid]) for sid in span_ids_ordered], dtype=np.float64)
    h_c1 = np.maximum(0.45 * np.log1p(depths), np.where(depths > 0.0, 0.15, 0.0))
    h_c1 = np.minimum(h_c1, 12.0)

    def rank_from_scores(sc_vec: np.ndarray) -> list[str]:
        # Match sorted by (-score, numeric_id)
        order = sorted(range(n_spans), key=lambda i: (-float(sc_vec[i]), int(span_nums_ordered[i])))[:24]
        return [span_ids_ordered[i] for i in order]

    # Precompute full Poincare coords for c=1.0, depth_scale=0.45 AND HybridConfig::default (depth_scale=1.0!)
    # Note in pinned phoenix-hybrid-01/src/geometry.rs:254,277,337:
    # hybrid_pts_c1 used depth_scale=0.45 (cloned from the c=1.0 sweep), while q_hp used HybridSpaceConfig::default() (depth_scale=1.0)!
    h_hyb_d = h_c1  # depth_scale=0.45 on spans!
    r_hyb_d = np.tanh(0.5 * h_hyb_d)
    P_hyb_d = S * r_hyb_d[:, None]
    hq_hyb = max(1.0 * math.log1p(0.5), 0.15)  # HybridSpaceConfig::default() depth_scale=1.0 on query depth=0.5
    rq_hyb = math.tanh(0.5 * hq_hyb)

    h_p100_d = h_c1
    r_p100_d = np.tanh(0.5 * h_p100_d)
    P_p100_d = S * r_p100_d[:, None]
    hq_p100 = max(0.45 * math.log1p(1.0), 0.15)
    rq_p100 = math.tanh(0.5 * hq_p100)

    ranks = defaultdict(dict)
    max_score_diff_hyb = 0.0
    max_score_diff_p100 = 0.0

    for q in queries:
        qid = q["id"]
        qv = Q[q_idx_by_id[qid]]
        cos = np.clip(S @ qv, -1.0, 1.0)

        # 1. geom_sphere_cosine
        ranks["geom_sphere_cosine"][qid] = rank_from_scores(cos)

        # 2. geom_poincare_c100 (original ball formula vs factorized scalar formula)
        d_ball_p100 = poincare_distance_ball_f32_like(qv * rq_p100, P_p100_d, 1.0)
        d_fact_p100 = factorized_hyperbolic_distance(cos, hq_p100, h_p100_d, 1.0)
        sc_ball_p100 = np.exp(-d_ball_p100)
        sc_fact_p100 = np.exp(-d_fact_p100)
        max_score_diff_p100 = max(max_score_diff_p100, float(np.max(np.abs(sc_ball_p100 - sc_fact_p100))))
        ranks["geom_poincare_c100_repro"][qid] = rank_from_scores(sc_ball_p100)
        ranks["geom_poincare_c100_factorized"][qid] = rank_from_scores(sc_fact_p100)

        # 3. geom_hybrid_interior (original HybridPointMetric 0.72/0.28 vs factorized scalar)
        d_ball_hyb = poincare_distance_ball_f32_like(qv * rq_hyb, P_hyb_d, 1.0)
        d_fact_hyb = factorized_hyperbolic_distance(cos, hq_hyb, h_hyb_d, 1.0)
        dist_ball = 0.72 * (1.0 - cos) + 0.28 * d_ball_hyb
        dist_fact = 0.72 * (1.0 - cos) + 0.28 * d_fact_hyb
        sc_hyb_ball = 1.0 / (1.0 + dist_ball)
        sc_hyb_fact = 1.0 / (1.0 + dist_fact)
        max_score_diff_hyb = max(max_score_diff_hyb, float(np.max(np.abs(sc_hyb_ball - sc_hyb_fact))))
        ranks["geom_hybrid_interior_repro"][qid] = rank_from_scores(sc_hyb_ball)
        ranks["geom_hybrid_interior_factorized"][qid] = rank_from_scores(sc_hyb_fact)

        # 4. geom_cos_plus_depth_ctrl
        sc_ctrl = 0.72 * cos + 0.28 * np.exp(-np.abs(math.log1p(0.5) - np.log1p(depths)))
        ranks["geom_cos_plus_depth_ctrl_repro"][qid] = rank_from_scores(sc_ctrl)

        # 5. Mandatory historical controls:
        # 5a. Equal-radius hyperbolic control (hd == hq_hyb everywhere)
        d_eq_rad = factorized_hyperbolic_distance(cos, hq_hyb, np.full_like(h_hyb_d, hq_hyb), 1.0)
        ranks["ctrl_equal_radius_hybrid"][qid] = rank_from_scores(1.0 / (1.0 + (0.72 * (1.0 - cos) + 0.28 * d_eq_rad)))
        # 5b. Root-radius degeneracy (hq == 0 in Poincare-only)
        d_root = factorized_hyperbolic_distance(cos, 0.0, h_hyb_d, 1.0)
        ranks["ctrl_root_degeneracy_poincare"][qid] = rank_from_scores(np.exp(-d_root))
        # 5c. Independent structural depth only (w_s=0)
        ranks["ctrl_depth_only_l1"][qid] = rank_from_scores(-np.abs(math.log1p(0.5) - np.log1p(depths)))
        # 5d. Varying arbitrary query heights (q_depth = 0.0, 2.0, 5.0) in HybridInterior
        for qd_val in (0.0, 2.0, 5.0):
            hq_v = max(1.0 * math.log1p(qd_val), 0.15) if qd_val > 0.0 else 0.0
            d_v = factorized_hyperbolic_distance(cos, hq_v, h_hyb_d, 1.0)
            ranks[f"ctrl_hybrid_qdepth_{qd_val}"][qid] = rank_from_scores(1.0 / (1.0 + (0.72 * (1.0 - cos) + 0.28 * d_v)))

    summaries = {name: eval_ranking_h0_scale(rmap, queries) for name, rmap in ranks.items()}

    # Compare directly against pinned historical per-query eval matrix
    hist_refs = {
        "geom_sphere_cosine": em["geom_sphere_cosine"],
        "geom_poincare_c100_repro": em["geom_poincare_c100"],
        "geom_hybrid_interior_repro": em["geom_hybrid_interior"],
        "geom_cos_plus_depth_ctrl_repro": em["geom_cos_plus_depth_ctrl"],
    }
    parity_diffs = {}
    for name, ref_rows in hist_refs.items():
        cur_pq = summaries[name]["per_query"]
        diffs = [abs(cur_pq[r["query_id"]]["ndcg10"] - r["ndcg_at_10"]) for r in ref_rows if r["query_id"] in cur_pq]
        parity_diffs[name] = {"max_ndcg_abs_diff": max(diffs), "mean_ndcg_abs_diff": float(np.mean(diffs))}

    # Diagnostic summary on why depth_ctrl & hybrid_interior beat pure cosine on H0-SCALE:
    gold_ids = {sid for q in queries if not q.get("is_abstention_probe") for sid in q["relevant_span_ids"]}
    gold_mask = np.array([sid in gold_ids for sid in span_ids_ordered])
    depth_diag = {
        "gold_mean_heading_depth": float(np.mean(depths[gold_mask])),
        "non_gold_mean_heading_depth": float(np.mean(depths[~gold_mask])),
        "gold_abs_diff_to_q05": float(np.mean(np.abs(np.log1p(0.5) - np.log1p(depths[gold_mask])))),
        "non_gold_abs_diff_to_q05": float(np.mean(np.abs(np.log1p(0.5) - np.log1p(depths[~gold_mask])))),
    }

    return {
        "max_factorized_score_abs_diff_hybrid": max_score_diff_hyb,
        "max_factorized_score_abs_diff_poincare_c100": max_score_diff_p100,
        "historical_ndcg_parity_diffs": parity_diffs,
        "depth_distribution_diagnostic": depth_diag,
        "methods": {k: {m: v[m] for m in ("r5", "r10", "mrr10", "ndcg10")} for k, v in summaries.items()},
    }


def lorentz_distance_mat(P: np.ndarray, Q: np.ndarray | None = None, eps: float = 1e-9) -> np.ndarray:
    """Exact Lorentz distance matrix on unit hyperboloid (x0^2 - ||x_space||^2 = 1)."""
    if Q is None:
        Q = P
    inner = -(P[:, 0:1] @ Q[:, 0:1].T) + (P[:, 1:] @ Q[:, 1:].T)
    return np.arccosh(np.maximum(1.0 + eps, -inner))


def fit_lorentz_structural(D_target: np.ndarray, dim: int, steps: int = 350, lr: float = 0.35, seed: int = 20261210) -> tuple[np.ndarray, float]:
    """Fit independent Lorentz H^{dim} coordinates (stored as dim+1 floats on hyperboloid) purely from structural distances."""
    t0 = time.perf_counter()
    rng = np.random.default_rng(seed)
    n = D_target.shape[0]
    V = rng.normal(0.0, 0.35, size=(n, dim))
    scale_c = 1.0
    for step in range(steps):
        norms_sq = np.sum(V * V, axis=1, keepdims=True)
        x0 = np.sqrt(1.0 + norms_sq)
        inner = -(x0 @ x0.T) + (V @ V.T)
        acosh_arg = np.maximum(1.0 + 1e-7, -inner)
        D_pred = np.arccosh(acosh_arg) / scale_c
        err = D_pred - D_target
        np.fill_diagonal(err, 0.0)
        denom = scale_c * np.sqrt(np.maximum(acosh_arg ** 2 - 1.0, 1e-6))
        # Normalize per-row (1/n) rather than 1/n^2 so convergence rate is size-invariant
        w_ij = (2.0 / n) * err / denom
        np.fill_diagonal(w_ij, 0.0)
        wx0 = w_ij @ x0
        wV = w_ij @ V
        grad_V = (wx0 / x0) * V - wV
        grad_V = np.clip(grad_V, -3.0, 3.0)
        cur_lr = lr * (0.5 + 0.5 * math.cos(math.pi * step / steps))
        V -= cur_lr * grad_V
        vn = np.linalg.norm(V, axis=1, keepdims=True)
        V = np.where(vn > 6.5, V * (6.5 / np.maximum(vn, 1e-9)), V)
    x0 = np.sqrt(1.0 + np.sum(V * V, axis=1, keepdims=True))
    return np.hstack([x0, V]), (time.perf_counter() - t0) * 1000.0


def fit_euclidean_structural(D_target: np.ndarray, dim: int, steps: int = 350, lr: float = 0.25, seed: int = 20261210) -> tuple[np.ndarray, float]:
    t0 = time.perf_counter()
    n = D_target.shape[0]
    # Classical MDS initialization followed by Stress-1 SGD refinement
    D2 = D_target ** 2
    J = np.eye(n) - np.ones((n, n)) / n
    B = -0.5 * J @ D2 @ J
    eigvals, eigvecs = np.linalg.eigh(B)
    idx = np.argsort(-eigvals)[:dim]
    pos_ev = np.maximum(eigvals[idx], 0.0)
    X = eigvecs[:, idx] * np.sqrt(pos_ev)[None, :]
    for step in range(steps):
        ns = np.sum(X * X, axis=1)
        dist = np.sqrt(np.maximum(ns[:, None] + ns[None, :] - 2.0 * (X @ X.T), 1e-8))
        w = (2.0 / n) * (dist - D_target) / dist
        np.fill_diagonal(w, 0.0)
        grad = np.sum(w, axis=1, keepdims=True) * X - (w @ X)
        grad = np.clip(grad, -3.0, 3.0)
        cur_lr = lr * (0.5 + 0.5 * math.cos(math.pi * step / steps))
        X -= cur_lr * grad
    return X, (time.perf_counter() - t0) * 1000.0


def lorentz_to_poincare(P: np.ndarray) -> np.ndarray:
    """Isometric stereographic projection H^k_{Lorentz} -> B^k_{Poincare} preserving exact hyperbolic distances."""
    return P[:, 1:] / (1.0 + P[:, 0:1])


def eval_structural_geometry_metrics(D_pred: np.ndarray, D_true: np.ndarray, is_parent_child: np.ndarray, is_sibling: np.ndarray, is_ancestor: np.ndarray) -> dict:
    iu = np.triu_indices(D_true.shape[0], k=1)
    yt = D_true[iu]
    yp = D_pred[iu]
    rmse = float(np.sqrt(np.mean((yp - yt) ** 2)))
    rel_dist = float(np.mean(np.abs(yp - yt) / np.maximum(yt, 1.0)))
    corr = float(np.corrcoef(yp, yt)[0, 1]) if np.std(yp) > 1e-12 and np.std(yt) > 1e-12 else 0.0

    # Mean distances on structural relations
    pc_mask = is_parent_child[iu]
    sib_mask = is_sibling[iu]
    anc_mask = is_ancestor[iu]
    non_anc = ~anc_mask & ~pc_mask & ~sib_mask
    # AUROC-like separation between parent-child vs random non-ancestor pairs
    pc_vals = yp[pc_mask]
    bg_vals = yp[non_anc]
    rng = np.random.default_rng(42)
    if len(pc_vals) > 0 and len(bg_vals) > 0:
        sample_bg = rng.choice(bg_vals, size=min(4000, len(bg_vals)), replace=False)
        pc_auc = float(np.mean(pc_vals[:, None] < sample_bg[None, :]))
    else:
        pc_auc = 0.5
    if len(sib_mask.nonzero()[0]) > 0 and len(bg_vals) > 0:
        sib_vals = yp[sib_mask]
        sample_bg = rng.choice(bg_vals, size=min(4000, len(bg_vals)), replace=False)
        sib_auc = float(np.mean(sib_vals[:, None] < sample_bg[None, :]))
    else:
        sib_auc = 0.5
    return {
        "rmse_vs_tree": rmse,
        "mean_rel_distortion": rel_dist,
        "pearson_r": corr,
        "parent_child_vs_bg_auroc": pc_auc,
        "sibling_vs_bg_auroc": sib_auc,
    }


def run_c03_c04_structural_census() -> dict:
    # 1. H0-SCALE Real AST Document Forest: build per-document trees and select 20 rich multi-level docs (N ~ 240 spans)
    # Plus full 5,040-span AST index for exact tree/LCA & inductive feature evaluation!
    corp = json.loads((PH / "corpus" / "h0_scale_corpus.json").read_text(encoding="utf-8"))
    spans = corp["spans"]
    by_sid = {sp["span_id"]: sp for sp in spans}
    by_doc = defaultdict(list)
    for sp in spans:
        by_doc[sp["doc_id"]].append(sp)

    # Pick top 10 docs with deepest multi-level AST structure (~320 spans) for O(N^2) structural geometry sweep
    rich_docs = [did for did, sps in sorted(by_doc.items(), key=lambda kv: (-len({s["heading_level"] for s in kv[1]}), -len(kv[1]), kv[0])) if any(s.get("parent_span_id") for s in sps)][:10]
    sub_spans = [sp for did in rich_docs for sp in by_doc[did]]
    n_sub = len(sub_spans)
    sub_idx = {sp["span_id"]: i for i, sp in enumerate(sub_spans)}

    # Build true rooted forest (attach doc roots to a super-root with cross-doc edge weight=2, within-doc parent weight=1)
    adj = defaultdict(list)
    children = defaultdict(list)
    depths_ast = {}
    parent_map = {}
    for sp in sub_spans:
        u = sp["span_id"]
        p = sp.get("parent_span_id")
        if p and p in sub_idx:
            adj[u].append((p, 1.0))
            adj[p].append((u, 1.0))
            children[p].append(u)
            parent_map[u] = p
        else:
            adj["__SUPER_ROOT__"].append((u, 2.0))
            adj[u].append(("__SUPER_ROOT__", 2.0))
            parent_map[u] = "__SUPER_ROOT__"

    D_true = np.zeros((n_sub, n_sub), dtype=np.float64)
    is_pc = np.zeros((n_sub, n_sub), dtype=bool)
    is_sib = np.zeros((n_sub, n_sub), dtype=bool)
    is_anc = np.zeros((n_sub, n_sub), dtype=bool)
    for i, sp_i in enumerate(sub_spans):
        src = sp_i["span_id"]
        dist_map = {src: 0.0}
        q_bfs = deque([src])
        while q_bfs:
            cur = q_bfs.popleft()
            for nb, w in adj[cur]:
                nd = dist_map[cur] + w
                if nb not in dist_map or nd < dist_map[nb]:
                    dist_map[nb] = nd
                    q_bfs.append(nb)
        for j, sp_j in enumerate(sub_spans):
            D_true[i, j] = dist_map[sp_j["span_id"]]
            if sp_j.get("parent_span_id") == src or sp_i.get("parent_span_id") == sp_j["span_id"]:
                is_pc[i, j] = True
            if sp_i["doc_id"] == sp_j["doc_id"] and sp_i.get("parent_span_id") == sp_j.get("parent_span_id") and i != j:
                is_sib[i, j] = True
        # Mark ancestors within doc
        cur = sp_i.get("parent_span_id")
        while cur and cur in sub_idx:
            j = sub_idx[cur]
            is_anc[i, j] = True
            is_anc[j, i] = True
            cur = by_sid[cur].get("parent_span_id")

    # Depth difference & ancestry prefix baselines
    ast_depths = np.array([float(sp["heading_level"]) for sp in sub_spans])
    D_depth_diff = np.abs(ast_depths[:, None] - ast_depths[None, :])
    # Ancestry prefix distance based on heading_path split
    prefixes = [tuple(sp["heading_path"].split(" > ")) for sp in sub_spans]
    D_prefix = np.zeros_like(D_true)
    for i in range(n_sub):
        pi = prefixes[i]
        for j in range(n_sub):
            pj = prefixes[j]
            if sub_spans[i]["doc_id"] != sub_spans[j]["doc_id"]:
                D_prefix[i, j] = len(pi) + len(pj) + 2.0
            else:
                lca = 0
                for a, b in zip(pi, pj):
                    if a == b:
                        lca += 1
                    else:
                        break
                D_prefix[i, j] = float(len(pi) + len(pj) - 2 * lca)

    census_ast = {
        "n_spans": n_sub,
        "n_docs": len(rich_docs),
        "exact_tree_baseline": eval_structural_geometry_metrics(D_true, D_true, is_pc, is_sib, is_anc),
        "depth_diff_control": {**eval_structural_geometry_metrics(D_depth_diff, D_true, is_pc, is_sib, is_anc), "fp16_bytes_per_obj": 2},
        "ancestry_prefix_control": eval_structural_geometry_metrics(D_prefix, D_true, is_pc, is_sib, is_anc),
        "dimensions": {},
    }

    for k in (2, 4, 8, 16, 32):
        X_euc, ms_euc = fit_euclidean_structural(D_true, k)
        ns_e = np.sum(X_euc * X_euc, axis=1)
        D_euc = np.sqrt(np.maximum(ns_e[:, None] + ns_e[None, :] - 2.0 * (X_euc @ X_euc.T), 0.0))

        P_lor, ms_lor = fit_lorentz_structural(D_true, k)
        D_lor = lorentz_distance_mat(P_lor)
        # Monotonic Lorentz score: cosh(d_H) = -<p, q>_L -> convert back or measure ranking AUROC directly
        X_poin = lorentz_to_poincare(P_lor)
        # Verify Poincare distance agrees with Lorentz
        nu = np.sum(X_poin * X_poin, axis=1)
        diff_sq = np.maximum(nu[:, None] + nu[None, :] - 2.0 * (X_poin @ X_poin.T), 0.0)
        D_poin = np.arccosh(np.maximum(1.0 + 1e-9, 1.0 + 2.0 * diff_sq / np.maximum((1.0 - nu[:, None]) * (1.0 - nu[None, :]), 1e-9)))
        # FP16 Lorentz inner score quantization distortion
        P_fp16 = P_lor.astype(np.float16).astype(np.float64)
        inner_fp16 = -(P_fp16[:, 0:1] @ P_fp16[:, 0:1].T) + (P_fp16[:, 1:] @ P_fp16[:, 1:].T)
        D_lor_fp16 = np.arccosh(np.maximum(1.0 + 1e-9, -inner_fp16))

        census_ast["dimensions"][f"k={k}"] = {
            "euclidean": {
                **eval_structural_geometry_metrics(D_euc, D_true, is_pc, is_sib, is_anc),
                "fit_ms": ms_euc,
                "fp16_bytes_per_obj": 2 * k,
            },
            "lorentz": {
                **eval_structural_geometry_metrics(D_lor, D_true, is_pc, is_sib, is_anc),
                "fit_ms": ms_lor,
                "fp16_bytes_per_obj": 2 * (k + 1),
                "fp16_rmse_vs_tree": eval_structural_geometry_metrics(D_lor_fp16, D_true, is_pc, is_sib, is_anc)["rmse_vs_tree"],
            },
            "poincare_stereographic": {
                **eval_structural_geometry_metrics(D_poin, D_true, is_pc, is_sib, is_anc),
                "fp16_bytes_per_obj": 2 * k,
            },
        }

    # 2. Kammi V3 Multi-Parent DAG Census (explicitly test DAG multi-parent counts vs tree coercion)
    kammi = json.loads((TG1 / "data" / "kammi_research_graph_corpus.json").read_text(encoding="utf-8"))
    k_items = kammi["items"]
    k_edges = kammi["edges"]
    n_k = len(k_items)
    parents_k = defaultdict(set)
    k_adj = defaultdict(list)
    for e in k_edges:
        u, v = int(e["u"]), int(e["v"])
        parents_k[v].add(u)
        k_adj[u].append(v)
        k_adj[v].append(u)
    multi_parent_nodes = sum(1 for v, ps in parents_k.items() if len(ps) > 1)
    # Connected component BFS pairwise shortest-path over linked nodes
    linked_nodes = sorted({u for u in k_adj})
    sub_map = {u: i for i, u in enumerate(linked_nodes)}
    n_l = len(linked_nodes)
    D_dag = np.full((n_l, n_l), 8.0, dtype=np.float64)
    for i, src in enumerate(linked_nodes):
        dist_m = {src: 0.0}
        dq = deque([src])
        while dq:
            c_node = dq.popleft()
            for nb in k_adj[c_node]:
                if nb not in dist_m:
                    dist_m[nb] = dist_m[c_node] + 1.0
                    dq.append(nb)
        for dst, dval in dist_m.items():
            D_dag[i, sub_map[dst]] = dval
    np.fill_diagonal(D_dag, 0.0)
    is_dag_edge = np.zeros((n_l, n_l), dtype=bool)
    for e in k_edges:
        iu_l, iv_l = sub_map[int(e["u"])], sub_map[int(e["v"])]
        is_dag_edge[iu_l, iv_l] = True
        is_dag_edge[iv_l, iu_l] = True

    dag_dims = {}
    for k in (2, 4, 8, 16):
        Xe, _ = fit_euclidean_structural(D_dag, k, steps=200)
        De = np.sqrt(np.sum((Xe[:, None, :] - Xe[None, :, :]) ** 2, axis=2))
        Pl, _ = fit_lorentz_structural(D_dag, k, steps=200)
        Dl = lorentz_distance_mat(Pl)
        dag_dims[f"k={k}"] = {
            "euclidean": eval_structural_geometry_metrics(De, D_dag, is_dag_edge, np.zeros_like(is_dag_edge), is_dag_edge),
            "lorentz": eval_structural_geometry_metrics(Dl, D_dag, is_dag_edge, np.zeros_like(is_dag_edge), is_dag_edge),
        }

    return {
        "h0_scale_ast_forest": census_ast,
        "kammi_v3_dag": {
            "total_nodes": n_k,
            "linked_nodes": n_l,
            "total_edges": len(k_edges),
            "multi_parent_nodes": multi_parent_nodes,
            "max_in_degree": max((len(ps) for ps in parents_k.values()), default=0),
            "note": "DAG has multi-parent nodes; symbolic DAG edges preserved explicitly rather than truncated to spanning tree.",
            "dimensions": dag_dims,
        },
    }


def run_c05_partial_anchors() -> dict:
    """
    Evaluate leak-free partial query structural anchors on H0-SCALE:
    Query lacks native structural coordinate -> test:
      - semantic_only (missing factor disabled globally)
      - anchor_lexical_top1 (structural proximity to QPS-style lexical top-1 hit)
      - anchor_lexical_top3_separate_max (max structural proximity across top-3 lexical hypotheses)
      - anchor_lexical_top3_weighted (normalized lexical score weights across top-3 anchors)
      - exact_symbolic_doc_scope (if query cites doc_id or filename, filter/boost matching docs)
      - diagnostic_oracle_anchor (first gold relevant span as anchor - DIAGNOSTIC UPPER BOUND ONLY!)
    """
    meta = json.loads((OG2 / "data" / "h0_scale_gemma300_q4.meta.json").read_text(encoding="utf-8"))
    corp = json.loads((PH / "corpus" / "h0_scale_corpus.json").read_text(encoding="utf-8"))
    q_file = json.loads((PH / "queries" / "dev_queries_h0_scale.json").read_text(encoding="utf-8"))
    queries = q_file["queries"]

    spans_by_id = {sp["span_id"]: sp for sp in corp["spans"]}
    span_ids_ordered = [sp["span_id"] for sp in meta["spans"]]
    span_nums_ordered = [sp["numeric_id"] for sp in meta["spans"]]
    sid_to_row = {sid: i for i, sid in enumerate(span_ids_ordered)}
    n_spans = len(span_ids_ordered)
    dim = 768

    S = load_f32_bin(OG2 / "data" / "h0_scale_gemma300_q4.spans.f32.bin", n_spans, dim)
    S /= np.maximum(np.linalg.norm(S, axis=1, keepdims=True), 1e-12)
    q_meta_list = meta["queries"]
    q_idx_by_id = {q["id"]: i for i, q in enumerate(q_meta_list)}
    Q = load_f32_bin(OG2 / "data" / "h0_scale_gemma300_q4.queries.f32.bin", len(q_meta_list), dim)
    Q /= np.maximum(np.linalg.norm(Q, axis=1, keepdims=True), 1e-12)

    # Compute fast deterministic BM25-like lexical scores over H0-SCALE span texts + doc titles (strictly leak-free!)
    import re
    from collections import Counter
    def tok(txt: str) -> list[str]:
        return re.findall(r"[a-z0-9_]{2,}", txt.lower())

    doc_tokens = [tok(spans_by_id[sid]["text"] + " " + spans_by_id[sid]["heading_path"]) for sid in span_ids_ordered]
    df = Counter()
    for ts in doc_tokens:
        for t in set(ts):
            df[t] += 1
    avg_dl = sum(len(ts) for ts in doc_tokens) / len(doc_tokens)
    tfs = [Counter(ts) for ts in doc_tokens]

    # Build fast doc/parent lookup for exact within-doc tree distance from any anchor row
    def tree_proximity_from_anchor(anchor_row: int) -> np.ndarray:
        a_sp = spans_by_id[span_ids_ordered[anchor_row]]
        a_doc = a_sp["doc_id"]
        a_path = tuple(a_sp["heading_path"].split(" > "))
        a_par = a_sp.get("parent_span_id")
        prox = np.zeros(n_spans, dtype=np.float64)
        for j, sid in enumerate(span_ids_ordered):
            sp_j = spans_by_id[sid]
            if sp_j["doc_id"] != a_doc:
                continue
            # Same doc base proximity 0.4 + AST hierarchy proximity
            p_j = tuple(sp_j["heading_path"].split(" > "))
            lca = 0
            for x, y in zip(a_path, p_j):
                if x == y:
                    lca += 1
                else:
                    break
            d_tree = len(a_path) + len(p_j) - 2 * lca
            # Exact parent/child or sibling edge bonus
            edge_b = 0.2 if (sp_j.get("parent_span_id") == a_sp["span_id"] or a_par == sid or (a_par and sp_j.get("parent_span_id") == a_par)) else 0.0
            prox[j] = 0.4 + 0.4 / (1.0 + d_tree) + edge_b
        return np.clip(prox, 0.0, 1.0)

    def rank_ids(sc_vec: np.ndarray) -> list[str]:
        order = sorted(range(n_spans), key=lambda i: (-float(sc_vec[i]), int(span_nums_ordered[i])))[:24]
        return [span_ids_ordered[i] for i in order]

    policies = defaultdict(dict)
    anchor_hit_rate = {"top1_in_gold_doc": 0, "top3_in_gold_doc": 0, "n_eval": 0}
    w_s, w_h = 0.72, 0.28

    for q in queries:
        qid = q["id"]
        qv = Q[q_idx_by_id[qid]]
        cos = np.clip(S @ qv, -1.0, 1.0)
        q_toks = tok(q["text"])
        lex = np.zeros(n_spans, dtype=np.float64)
        for i, tc in enumerate(tfs):
            dl = len(doc_tokens[i])
            sc_l = 0.0
            for t in q_toks:
                if t in tc:
                    idf = math.log(1.0 + (n_spans - df[t] + 0.5) / (df[t] + 0.5))
                    tf = tc[t]
                    sc_l += idf * (tf * 2.2) / (tf + 1.2 * (0.25 + 0.75 * dl / avg_dl))
            lex[i] = sc_l

        top3_lex = np.argsort(-lex)[:3]
        if not q.get("is_abstention_probe") and q.get("relevant_doc_ids"):
            gdocs = set(q["relevant_doc_ids"])
            anchor_hit_rate["n_eval"] += 1
            if spans_by_id[span_ids_ordered[int(top3_lex[0])]]["doc_id"] in gdocs:
                anchor_hit_rate["top1_in_gold_doc"] += 1
            if any(spans_by_id[span_ids_ordered[int(idx)]]["doc_id"] in gdocs for idx in top3_lex):
                anchor_hit_rate["top3_in_gold_doc"] += 1

        policies["semantic_only"][qid] = rank_ids(cos)

        prox_list = [tree_proximity_from_anchor(int(idx)) for idx in top3_lex]
        policies["anchor_lex_top1"][qid] = rank_ids(w_s * cos + w_h * prox_list[0])
        policies["anchor_lex_top3_separate_max"][qid] = rank_ids(w_s * cos + w_h * np.max(np.vstack(prox_list), axis=0))
        lex_w = lex[top3_lex]
        lex_w = lex_w / np.maximum(np.sum(lex_w), 1e-9) if np.sum(lex_w) > 0 else np.full(3, 1.0 / 3.0)
        prox_w = sum(float(lex_w[k]) * prox_list[k] for k in range(3))
        policies["anchor_lex_top3_weighted"][qid] = rank_ids(w_s * cos + w_h * prox_w)

        # Explicit symbolic doc scope when query contains exact doc filename stem
        q_low = q["text"].lower()
        doc_match = np.array([1.0 if (spans_by_id[sid]["doc_title"].lower().replace(".md", "") in q_low and len(spans_by_id[sid]["doc_title"]) > 5) else 0.0 for sid in span_ids_ordered])
        policies["exact_symbolic_doc_cue"][qid] = rank_ids(w_s * cos + w_h * doc_match)

        # Diagnostic oracle anchor (first relevant span — NEVER usable at inference!)
        if q.get("relevant_span_ids"):
            orow = sid_to_row[q["relevant_span_ids"][0]]
            policies["diagnostic_oracle_anchor"][qid] = rank_ids(w_s * cos + w_h * tree_proximity_from_anchor(orow))
        else:
            policies["diagnostic_oracle_anchor"][qid] = rank_ids(cos)

    return {
        "anchor_recruitment_doc_accuracy": anchor_hit_rate,
        "policies": {k: {m: v[m] for m in ("r5", "r10", "mrr10", "ndcg10")} for k, v in ( (p, eval_ranking_h0_scale(rm, queries)) for p, rm in policies.items() )},
    }


def main() -> None:
    print("Running C01 Historical Hybrid Parity...")
    c01 = run_c01_parity()
    print("  C01 parity diffs:", c01["historical_ndcg_parity_diffs"])
    print("  C01 methods:", json.dumps(c01["methods"], indent=2))

    print("Running C03/C04 Structural Geometry Census (k=2..32)...")
    c03_c04 = run_c03_c04_structural_census()
    print("  AST k=8 lorentz vs euclidean:", c03_c04["h0_scale_ast_forest"]["dimensions"]["k=8"])

    print("Running C05 Partial Factor Anchor Recruitment (H0-SCALE)...")
    c05 = run_c05_partial_anchors()
    print("  C05 policies:", json.dumps(c05, indent=2))

    out = ART / "stage_a_parity_and_structure.json"
    out.write_text(json.dumps({"c01_historical_parity": c01, "c03_c04_structural_census": c03_c04, "c05_partial_anchors": c05}, indent=2) + "\n", encoding="utf-8")
    print("Wrote", out)


if __name__ == "__main__":
    main()
