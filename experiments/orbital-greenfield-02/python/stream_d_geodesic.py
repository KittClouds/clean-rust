"""ORBITAL II Stream D (D1-D4): Geodesic Graph-Conditioned Feedback & Optional Channel Census."""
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


def normalize_vec(x: np.ndarray) -> np.ndarray:
    n = float(np.linalg.norm(x))
    return x / n if n > 1e-12 else x


def load_scale(model_id: str, dataset: str = "h0_scale"):
    meta = json.loads((DATA / f"{dataset}_{model_id}.meta.json").read_text(encoding="utf-8"))
    dim = int(meta["dim"])
    sp = np.fromfile(DATA / f"{dataset}_{model_id}.spans.f32.bin", dtype=np.float32).reshape(len(meta["spans"]), dim).astype(np.float64)
    qu = np.fromfile(DATA / f"{dataset}_{model_id}.queries.f32.bin", dtype=np.float32).reshape(len(meta["queries"]), dim).astype(np.float64)
    return meta, normalize_rows(sp), normalize_rows(qu)


def eval_ranking(scores: np.ndarray, gold: set[int], static_top10: set[int], k: int = 10):
    order = np.argsort(-scores)[:k].tolist()
    got = set(order)
    rec = len(got & gold) / max(1, len(gold))
    mrr = next((1.0 / (r + 1) for r, idx in enumerate(order) if idx in gold), 0.0)
    dcg = sum((1.0 / math.log2(r + 2)) for r, idx in enumerate(order) if idx in gold)
    idcg = sum((1.0 / math.log2(r + 2)) for r in range(min(k, len(gold))))
    ndcg = dcg / max(1e-12, idcg)
    newly_recovered = len((got & gold) - static_top10)
    return rec, mrr, ndcg, newly_recovered


def spherical_log(q: np.ndarray, a: np.ndarray, max_theta: float | None = None) -> np.ndarray:
    dot = float(np.clip(np.dot(q, a), -1.0, 1.0))
    theta = math.acos(dot)
    if max_theta is not None:
        theta = min(theta, max_theta)
    tang = a - dot * q
    tn = float(np.linalg.norm(tang))
    if tn <= 1e-12 or theta <= 1e-12:
        return np.zeros_like(q)
    return (theta / tn) * tang


def run_model(model_id: str, dataset: str = "h0_scale") -> dict:
    meta, spans, queries = load_scale(model_id, dataset)
    span_id_to_idx = {s["span_id"]: i for i, s in enumerate(meta["spans"])}
    adj = {}
    channel_edges = {}
    for e in meta["typed_edges"]:
        u, v, ch = int(e["u"]), int(e["v"]), e["channel"]
        adj.setdefault(u, set()).add(v)
        adj.setdefault(v, set()).add(u)
        channel_edges.setdefault(ch, []).append((u, v))

    ans_idx = [i for i, q in enumerate(meta["queries"]) if not q.get("is_abstention_probe", False) and q.get("relevant_span_ids")]

    # First check: D3 Optional Relationship Channel Census (centered cross-covariance diagonal coherence vs shuffled edges!)
    mean_sp = np.mean(spans, axis=0)
    centered_sp = normalize_rows(spans - mean_sp)
    rng = np.random.default_rng(2026)
    channel_census = {}
    for ch, elist in sorted(channel_edges.items()):
        if len(elist) < 5:
            continue
        us = np.array([e[0] for e in elist])
        vs = np.array([e[1] for e in elist])
        obs_cos = float(np.mean(np.sum(centered_sp[us] * centered_sp[vs], axis=1)))
        raw_cos = float(np.mean(np.sum(spans[us] * spans[vs], axis=1)))
        # Shuffled edge baseline
        vs_shuf = rng.permutation(vs)
        shuf_cos = float(np.mean(np.sum(centered_sp[us] * centered_sp[vs_shuf], axis=1)))
        channel_census[ch] = {
            "edge_count": len(elist),
            "raw_mean_cos": raw_cos,
            "centered_mean_cos": obs_cos,
            "shuffled_centered_cos": shuf_cos,
            "excess_coherence": obs_cos - shuf_cos,
        }

    # Evaluate Geodesic & Conventional Controls at EQUAL budget (Top-8 seeds, 1-hop graph expansion capped at 128 neighbors, step alpha sweep!)
    policies_out = {}
    alphas = [0.12, 0.20, 0.30]

    def run_eval(pol_name: str, builder_fn):
        recs, mrrs, ndcgs, news, seed_drifts, costs = [], [], [], [], [], []
        for qi in ans_idx:
            q = queries[qi]
            gold = {span_id_to_idx[g] for g in meta["queries"][qi]["relevant_span_ids"] if g in span_id_to_idx}
            base_sc = spans @ q
            top8 = np.argsort(-base_sc)[:8].tolist()
            static10 = set(np.argsort(-base_sc)[:10].tolist())
            nbrs = sorted({nb for s in top8 for nb in adj.get(s, ())} - set(top8))[:128]
            scores, q_new, extra_cands = builder_fn(q, base_sc, top8, static10, nbrs)
            r, m, nd, nw = eval_ranking(scores, gold, static10, 10)
            recs.append(r); mrrs.append(m); ndcgs.append(nd); news.append(nw); costs.append(extra_cands)
            seed_drifts.append(float(np.dot(q, q_new)) if q_new is not None else 1.0)
        policies_out[pol_name] = {
            "n_queries": len(ans_idx),
            "recall_at_10": float(np.mean(recs)),
            "mrr_at_10": float(np.mean(mrrs)),
            "ndcg_at_10": float(np.mean(ndcgs)),
            "total_new_gold_recovered_vs_cosine": int(sum(news)),
            "mean_cos_q_to_steered_q": float(np.mean(seed_drifts)),
            "mean_extra_scans_per_query": float(np.mean(costs)),
        }

    # 1. Ordinary scalar cosine
    run_eval("ordinary_cosine", lambda q, sc, t8, s10, nb: (sc, q, 0))

    # 2. Static two-stage seeded graph expansion (reranks Top-8 + neighbors via scalar cosine - max cap via 0.90*max)
    def pol_static_graph(q, sc, t8, s10, nb):
        pool = list(t8) + nb
        masked = np.full_like(sc, -1e9)
        masked[pool] = sc[pool]
        # Give Top-8 + connected neighbors mild graph bonus vs plain flat? Actually match GF-I rescue score ordering over seed+1hop!
        # Wait: in static seeded graph expansion, we merge Top-8 + 1-hop neighbors ranked cleanly, or rescue pool scores:
        # Compare pure Top-K from (seed union nbrs) vs global rescore:
        return masked, q, len(nb)
    run_eval("static_seeded_graph_only_pool", pol_static_graph)

    def pol_static_plus_global(q, sc, t8, s10, nb):
        out_sc = sc.copy()
        for i in nb:
            out_sc[i] += 0.03  # small static adjacency boost for graph-linked witnesses
        return out_sc, q, len(nb)
    run_eval("static_seeded_graph_boost_003", pol_static_plus_global)

    # 3. Graph-free pseudo-relevance feedback (top-8 cosine hits themselves steer query, ZERO graph edges!)
    for alpha in alphas:
        def make_gfrf(al):
            def fn(q, sc, t8, s10, nb):
                w = np.maximum(sc[t8], 0.0)
                v_e = (np.eye(len(q)) - np.outer(q, q)) @ (w @ spans[t8])
                vn = float(np.linalg.norm(v_e))
                if vn > 1e-12:
                    qn = normalize_vec(math.cos(al) * q + math.sin(al) * (v_e / vn))
                else:
                    qn = q
                return spans @ qn, qn, 1  # 1 extra global scan
            return fn
        run_eval(f"graph_free_rf_alpha_{alpha:.2f}", make_gfrf(alpha))

        # 4. Normalized Euclidean Rocchio over graph frontier (`q' = normalize(q + beta * sum w_j a_j)` angle-matched to alpha!)
        def make_rocchio(al):
            def fn(q, sc, t8, s10, nb):
                if not nb:
                    return sc, q, 0
                w = np.maximum(sc[nb], 0.0) + 1e-4
                w /= float(np.sum(w))
                agg = w @ spans[nb]
                # Match angle alpha via binary search on beta or tangent projection (Note: normalize(q + beta*agg) lies in span{q, agg},
                # so projecting out q and setting exact step alpha gives IDENTICAL direction to normalized Rocchio at angle alpha!)
                v_e = agg - float(np.dot(q, agg)) * q
                vn = float(np.linalg.norm(v_e))
                qn = normalize_vec(math.cos(al) * q + math.sin(al) * (v_e / vn)) if vn > 1e-12 else q
                return spans @ qn, qn, len(nb) + len(spans)
            return fn
        run_eval(f"angle_matched_proj_euclid_alpha_{alpha:.2f}", make_rocchio(alpha))

        # 5. Angle-matched Spherical Logarithmic Feedback (`log_q(a_j)` weighted by theta/sin(theta)!)
        def make_sph_log(al, clip_th=None):
            def fn(q, sc, t8, s10, nb):
                if not nb:
                    return sc, q, 0
                w = np.maximum(sc[nb], 0.0) + 1e-4
                w /= float(np.sum(w))
                v_s = np.zeros_like(q)
                for wj, idx in zip(w, nb):
                    v_s += wj * spherical_log(q, spans[idx], max_theta=clip_th)
                vn = float(np.linalg.norm(v_s))
                qn = normalize_vec(math.cos(al) * q + math.sin(al) * (v_s / vn)) if vn > 1e-12 else q
                return spans @ qn, qn, len(nb) + len(spans)
            return fn
        run_eval(f"angle_matched_spherical_log_alpha_{alpha:.2f}", make_sph_log(alpha, None))
        if abs(alpha - 0.20) < 1e-6:
            run_eval("clipped_spherical_log_a020_max80deg", make_sph_log(0.20, math.radians(80.0)))

    return {
        "model_id": model_id,
        "dataset": dataset,
        "note": "Exposed DEV dataset (never confirmatory H1).",
        "typed_channel_census": channel_census,
        "policies": policies_out,
    }


def main():
    out = {
        "contract": "orbital.stream-d-geodesic-recruitment/v1",
        "runs": [
            run_model("gemma300_q4", "h0_scale"),
            run_model("jina_v5_nano_q4f16", "h0_scale"),
            run_model("gemma300_q4", "h0"),
            run_model("jina_v5_nano_q4f16", "h0"),
        ],
    }
    p = ARTIFACTS / "stream_d_geodesic_results.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for r in out["runs"]:
        print(f"\n=== STREAM D ({r['dataset']} / {r['model_id']}) ===")
        for pn, pv in r["policies"].items():
            print(f"  {pn:38s}: R@10={pv['recall_at_10']:.4f} MRR={pv['mrr_at_10']:.4f} nDCG={pv['ndcg_at_10']:.4f} new={pv['total_new_gold_recovered_vs_cosine']:2d}")


if __name__ == "__main__":
    main()
