"""ORBITAL II Closing Checks: Stream C Two-Band (lambda_par, lambda_perp) on full_hit1 & Stream D ast_sibling-filtered graph expansion."""
import json
import math
from pathlib import Path
import numpy as np

from stream_c_experiments import (
    load_factorial,
    normalize_rows,
    polar_ortho,
    qr_orthonormalize,
    canonical_j,
    skew_polar_with_prior,
    fit_angle,
)
from stream_d_geodesic import eval_ranking, load_scale, normalize_vec, spherical_log

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def run_two_band_stream_c():
    out = {}
    band_grid = [
        (1.0, 1.0),   # standard pure_local (lambda_par=1, lambda_perp=1)
        (1.5, 0.7),
        (2.0, 0.5),
        (2.5, 0.4),
        (3.0, 0.3),
        (4.0, 0.2),
        (1.0, 0.0),   # pure active subspace only (lambda_perp=0 -> tests entity loss!)
    ]
    rels = ["impl", "sup", "ref", "hyp", "corr"]

    for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        items, x = load_factorial(mid, 768)
        by_etr = {(it["split"], it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}
        tr_ents = sorted({it["entity_id"] for it in items if it["split"] == "train_dev"})
        tr_tpls = sorted({it["template_id"] for it in items if it["split"] == "train_dev"})

        # Fit ordinary SVD rank-16 shift+rotation operators per relation on train_dev ONLY
        learned = {}
        for rel in rels:
            X_all, Y_all = [], []
            for eid in tr_ents:
                for tid in tr_tpls:
                    i0 = by_etr[("train_dev", eid, tid, "root_concept")]
                    i1 = by_etr[("train_dev", eid, tid, rel)]
                    X_all.append(x[i0]); Y_all.append(x[i1])
            X_all, Y_all = np.array(X_all), np.array(Y_all)
            _, _, vt = np.linalg.svd(Y_all - X_all, full_matrices=False)
            V = qr_orthonormalize(vt[:16].T)
            Xs, Ys = X_all @ V, Y_all @ V
            Xsc, Ysc = Xs - np.mean(Xs, axis=0), Ys - np.mean(Ys, axis=0)
            R_sr = polar_ortho(Ysc.T @ Xsc)
            b_sr = np.mean(Ys, axis=0) - R_sr @ np.mean(Xs, axis=0)
            learned[rel] = (V, R_sr, b_sr)

        def eval_split_grid(split_name: str):
            pool_idxs = [i for i, it in enumerate(items) if it["split"] == split_name]
            pool_vecs = x[pool_idxs]
            pos_map = {oi: p for p, oi in enumerate(pool_idxs)}
            roots = [i for i in pool_idxs if items[i]["role"] == "root_concept"]
            X_ev = x[roots]

            grid_res = {}
            for l_par, l_perp in band_grid:
                f_hits, f_ex_hits, s6_hits, wr_ent, stays_root = [], [], [], [], []
                nonroot_pos = [p for p, oi in enumerate(pool_idxs) if items[oi]["role"] != "root_concept"]
                for rel in rels:
                    V, R_sr, b_sr = learned[rel]
                    p_act = X_ev @ V
                    x_par = p_act @ V.T
                    x_perp = X_ev - x_par
                    z_act = p_act @ R_sr.T + b_sr
                    preds = normalize_rows(l_perp * x_perp + l_par * (z_act @ V.T))
                    sc_full = preds @ pool_vecs.T

                    for k_i, ri in enumerate(roots):
                        it0 = items[ri]
                        t_oi = by_etr[(split_name, it0["entity_id"], it0["template_id"], rel)]
                        t_pos = pos_map[t_oi]
                        row = sc_full[k_i]
                        best_pos = int(np.argmax(row))
                        best_it = items[pool_idxs[best_pos]]
                        f_hits.append(1.0 if best_pos == t_pos else 0.0)
                        wr_ent.append(1.0 if best_it["entity_id"] != it0["entity_id"] else 0.0)
                        stays_root.append(1.0 if (best_it["entity_id"] == it0["entity_id"] and best_it["role"] == "root_concept") else 0.0)

                        best_ex = nonroot_pos[int(np.argmax(row[nonroot_pos]))]
                        f_ex_hits.append(1.0 if best_ex == t_pos else 0.0)
                        same_pos = [pos_map[oi] for oi in pool_idxs if items[oi]["group_id"] == it0["group_id"]]
                        s6_hits.append(1.0 if max(same_pos, key=lambda sp: row[sp]) == t_pos else 0.0)

                tag = f"lp={l_par:.1f}_lx={l_perp:.1f}"
                grid_res[tag] = {
                    "lambda_par": l_par,
                    "lambda_perp": l_perp,
                    "full_hit1": float(np.mean(f_hits)),
                    "full_hit1_excl_root": float(np.mean(f_ex_hits)),
                    "same6_hit1": float(np.mean(s6_hits)),
                    "stayed_root_rate": float(np.mean(stays_root)),
                    "wrong_entity_rate": float(np.mean(wr_ent)),
                }
            return grid_res

        out[mid] = {
            sp: eval_split_grid(sp)
            for sp in ["eval_entity", "eval_campaign", "eval_template", "eval_joint", "eval_final_reserved", "eval_natural"]
        }
    return out


def run_ast_sibling_stream_d():
    out = {}
    for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        meta, spans, queries = load_scale(mid, "h0_scale")
        span_id_to_idx = {s["span_id"]: i for i, s in enumerate(meta["spans"])}
        adj_by_filter = {"all_edges": {}, "ast_sibling": {}, "ast_parent": {}, "sibling_plus_v3": {}}
        for e in meta["typed_edges"]:
            u, v, ch = int(e["u"]), int(e["v"]), e["channel"]
            adj_by_filter["all_edges"].setdefault(u, set()).add(v)
            adj_by_filter["all_edges"].setdefault(v, set()).add(u)
            if ch == "ast_sibling":
                adj_by_filter["ast_sibling"].setdefault(u, set()).add(v)
                adj_by_filter["ast_sibling"].setdefault(v, set()).add(u)
            elif ch == "ast_parent":
                adj_by_filter["ast_parent"].setdefault(u, set()).add(v)
                adj_by_filter["ast_parent"].setdefault(v, set()).add(u)
            if ch in ("ast_sibling",) or ch.startswith("v3_kind"):
                adj_by_filter["sibling_plus_v3"].setdefault(u, set()).add(v)
                adj_by_filter["sibling_plus_v3"].setdefault(v, set()).add(u)

        ans_idx = [i for i, q in enumerate(meta["queries"]) if not q.get("is_abstention_probe", False) and q.get("relevant_span_ids")]
        mid_res = {}

        for fname, adj in adj_by_filter.items():
            # Evaluate static_only_pool, static_boost_003, static_boost_005, and angle-matched spherical log (a=0.12)
            for mode in ["only_pool", "boost_003", "boost_005", "proj_euclid_a012", "spherical_log_a012"]:
                recs, mrrs, ndcgs, news, nbr_cnts = [], [], [], [], []
                for qi in ans_idx:
                    q = queries[qi]
                    gold = {span_id_to_idx[g] for g in meta["queries"][qi]["relevant_span_ids"] if g in span_id_to_idx}
                    base_sc = spans @ q
                    top8 = np.argsort(-base_sc)[:8].tolist()
                    static10 = set(np.argsort(-base_sc)[:10].tolist())
                    nbrs = sorted({nb for s in top8 for nb in adj.get(s, ())} - set(top8))[:128]
                    nbr_cnts.append(len(nbrs))

                    if mode == "only_pool":
                        sc = np.full_like(base_sc, -1e9)
                        pool = list(top8) + nbrs
                        sc[pool] = base_sc[pool]
                    elif mode == "boost_003":
                        sc = base_sc.copy()
                        for nb in nbrs: sc[nb] += 0.03
                    elif mode == "boost_005":
                        sc = base_sc.copy()
                        for nb in nbrs: sc[nb] += 0.05
                    elif mode == "proj_euclid_a012":
                        if not nbrs:
                            sc = base_sc
                        else:
                            w = np.maximum(base_sc[nbrs], 0.0) + 1e-4; w /= float(np.sum(w))
                            agg = w @ spans[nbrs]
                            ve = agg - float(np.dot(q, agg)) * q
                            vn = float(np.linalg.norm(ve))
                            qn = normalize_vec(math.cos(0.12) * q + math.sin(0.12) * (ve / vn)) if vn > 1e-12 else q
                            sc = spans @ qn
                    else:
                        if not nbrs:
                            sc = base_sc
                        else:
                            w = np.maximum(base_sc[nbrs], 0.0) + 1e-4; w /= float(np.sum(w))
                            vs = sum((wj * spherical_log(q, spans[nb]) for wj, nb in zip(w, nbrs)), np.zeros_like(q))
                            vn = float(np.linalg.norm(vs))
                            qn = normalize_vec(math.cos(0.12) * q + math.sin(0.12) * (vs / vn)) if vn > 1e-12 else q
                            sc = spans @ qn

                    r, m, nd, nw = eval_ranking(sc, gold, static10, 10)
                    recs.append(r); mrrs.append(m); ndcgs.append(nd); news.append(nw)
                mid_res[f"{fname}__{mode}"] = {
                    "mean_neighbors": float(np.mean(nbr_cnts)),
                    "recall_at_10": float(np.mean(recs)),
                    "mrr_at_10": float(np.mean(mrrs)),
                    "ndcg_at_10": float(np.mean(ndcgs)),
                    "new_gold_vs_cosine": int(sum(news)),
                }
        out[mid] = mid_res
    return out


def main():
    twoband = run_two_band_stream_c()
    sibling = run_ast_sibling_stream_d()
    res = {
        "contract": "orbital.v2-closing-checks/v1",
        "stream_c_two_band_lambda": twoband,
        "stream_d_ast_sibling_h0_scale": sibling,
    }
    p = ARTIFACTS / "closing_checks_cd.json"
    p.write_text(json.dumps(res, indent=2), encoding="utf-8")
    for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        print(f"\n=== STREAM C TWO-BAND (full_hit1 / wrong_ent / stayed_root): {mid} ===")
        for sp in ["eval_entity", "eval_campaign", "eval_final_reserved", "eval_natural"]:
            print(f"  [{sp}]")
            for tag, v in twoband[mid][sp].items():
                print(f"    {tag:16s}: full={v['full_hit1']:.3f} ex_root={v['full_hit1_excl_root']:.3f} same6={v['same6_hit1']:.3f} root={v['stayed_root_rate']:.3f} wr_e={v['wrong_entity_rate']:.3f}")
        print(f"\n=== STREAM D AST_SIBLING-FILTERED H0-SCALE: {mid} ===")
        for k, v in sibling[mid].items():
            print(f"  {k:36s}: nbrs={v['mean_neighbors']:5.1f} R@10={v['recall_at_10']:.4f} MRR={v['mrr_at_10']:.4f} nDCG={v['ndcg_at_10']:.4f} new={v['new_gold_vs_cosine']:2d}")


if __name__ == "__main__":
    main()
