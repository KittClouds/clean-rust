"""Stage IV: Symbiotic Missing-Edge Acquisition on Masked h0_scale, Masked Kammi V3 Lineage & GF-II Observatory."""
import json
import time
from collections import defaultdict
from pathlib import Path

import numpy as np

from stage2_six_arm_observatory import (
    compose_ops,
    evaluate_mixed_pool,
    fit_affine_bridge,
    fit_residual_operator,
    apply_twoband_exit,
    l2_norm,
    load_f32_matrix,
)

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
GF1_DATA = ROOT.parent / "transit-greenfield-01" / "data"
GF2_DATA = ROOT.parent / "orbital-greenfield-02" / "data"


def eval_masked_link_retrieval(
    Y_hat: np.ndarray,
    u_arr: np.ndarray,
    v_arr: np.ndarray,
    pool: np.ndarray,
    doc_ids: list[str] | None = None,
    candidate_mask_by_doc: bool = False,
) -> dict:
    """Evaluate ranking of true target v inside full pool (excluding exact self u) or within document scope."""
    Qn = l2_norm(Y_hat)
    sims = Qn @ pool.T
    ranks = []
    hits1, hits5, hits10 = 0, 0, 0
    for i in range(len(u_arr)):
        u, v = int(u_arr[i]), int(v_arr[i])
        row = sims[i].copy()
        row[u] = -1e9  # Exclude self-source
        if candidate_mask_by_doc and doc_ids is not None:
            du = doc_ids[u]
            allowed = np.array([d == du for d in doc_ids])
            row[~allowed] = -1e9
            row[u] = -1e9
        v_score = row[v]
        rk = int(np.sum(row > v_score)) + 1
        ranks.append(rk)
        if rk <= 1:
            hits1 += 1
        if rk <= 5:
            hits5 += 1
        if rk <= 10:
            hits10 += 1
    n = len(u_arr)
    return {
        "n_queries": n,
        "r1": hits1 / n,
        "r5": hits5 / n,
        "r10": hits10 / n,
        "mrr": float(np.mean(1.0 / np.array(ranks))),
    }


def run_h0_scale_masked_edges(rng: np.random.Generator) -> dict:
    meta = json.loads((GF1_DATA / "h0_scale_bge_small_q.meta.json").read_text(encoding="utf-8"))
    n_s = meta["n_spans"]
    spans = meta["spans"]
    doc_ids = [sp["doc_id"] for sp in spans]
    X_g = load_f32_matrix(GF2_DATA / "h0_scale_gemma300_q4.spans.f32.bin", n_s, 768)
    X_j = load_f32_matrix(GF2_DATA / "h0_scale_jina_v5_nano_q4f16.spans.f32.bin", n_s, 768)

    out = {}
    for ek in ("ast_sibling", "ast_child_to_parent"):
        pairs = [(e["u"], e["v"]) for e in meta["typed_edges"] if e["kind"] == ek]
        docs = sorted({doc_ids[u] for u, _ in pairs})
        perm = rng.permutation(len(docs))
        tr_d = {docs[i] for i in perm[:int(0.6 * len(docs))]}
        tr_p = np.array([(u, v) for u, v in pairs if doc_ids[u] in tr_d])
        te_p = np.array([(u, v) for u, v in pairs if doc_ids[u] not in tr_d])

        for mname, Xm in (("gemma", X_g), ("jina", X_j)):
            X_tr, Y_tr = Xm[tr_p[:, 0]], Xm[tr_p[:, 1]]
            X_te = Xm[te_p[:, 0]]
            shift = Y_tr.mean(0) - X_tr.mean(0)
            M_aff, a_aff = fit_affine_bridge(X_tr, Y_tr, lam=5.0)
            res_op = fit_residual_operator(X_tr, Y_tr, rank=16, mode="orthogonal_shared", lam=5.0)
            apply_res, _, _, U_b = compose_ops([res_op], reset_renorm=False)

            Y_aff = X_te @ M_aff.T + a_aff
            Z_res = apply_res(X_te)
            Z_res_k3 = apply_twoband_exit(Z_res, U_b, 3.0)
            Q_m5 = l2_norm(l2_norm(X_te) + 2.0 * l2_norm(Y_aff))

            # Full-pool vs Within-Document masked-edge recovery!
            out[f"{ek}_{mname}"] = {
                "full_pool_5040": {
                    "symbolic_masked": 0.0,
                    "ordinary_cosine": eval_masked_link_retrieval(X_te, te_p[:, 0], te_p[:, 1], Xm),
                    "M1_mean_offset": eval_masked_link_retrieval(X_te + shift, te_p[:, 0], te_p[:, 1], Xm),
                    "M2_affine": eval_masked_link_retrieval(Y_aff, te_p[:, 0], te_p[:, 1], Xm),
                    "M3_orth_res_k1": eval_masked_link_retrieval(Z_res, te_p[:, 0], te_p[:, 1], Xm),
                    "M4_orth_res_k3": eval_masked_link_retrieval(Z_res_k3, te_p[:, 0], te_p[:, 1], Xm),
                    "M5_factored_k2": eval_masked_link_retrieval(Q_m5, te_p[:, 0], te_p[:, 1], Xm),
                },
                "doc_scoped_masked": {
                    "ordinary_cosine": eval_masked_link_retrieval(X_te, te_p[:, 0], te_p[:, 1], Xm, doc_ids, True),
                    "M1_mean_offset": eval_masked_link_retrieval(X_te + shift, te_p[:, 0], te_p[:, 1], Xm, doc_ids, True),
                    "M2_affine": eval_masked_link_retrieval(Y_aff, te_p[:, 0], te_p[:, 1], Xm, doc_ids, True),
                    "M3_orth_res_k1": eval_masked_link_retrieval(Z_res, te_p[:, 0], te_p[:, 1], Xm, doc_ids, True),
                    "M5_factored_k2": eval_masked_link_retrieval(Q_m5, te_p[:, 0], te_p[:, 1], Xm, doc_ids, True),
                },
            }
    return out


def run_kammi_masked_lineage(rng: np.random.Generator) -> dict:
    km = json.loads((GF1_DATA / "kammi_research_graph_corpus.json").read_text(encoding="utf-8"))
    n_k = len(km["items"])
    camps = [it["campaign"] for it in km["items"]]
    K_g = load_f32_matrix(GF1_DATA / "kammi_research_graph_gemma300_q4.items.f32.bin", n_k, 768)
    K_j = load_f32_matrix(GF1_DATA / "kammi_research_graph_jina_v5_nano_q4f16.items.f32.bin", n_k, 768)

    out = {}
    for ek in ("produced", "derived_from"):
        pairs = [(e["u"], e["v"]) for e in km["edges"] if e["kind"] == ek]
        # Disjoint by campaign if enough distinct campaigns; else note split mode
        ucamps = sorted({camps[u] for u, _ in pairs})
        if len(ucamps) >= 6:
            perm = rng.permutation(len(ucamps))
            tr_c = {ucamps[i] for i in perm[:int(0.6 * len(ucamps))]}
            tr_p = np.array([(u, v) for u, v in pairs if camps[u] in tr_c])
            te_p = np.array([(u, v) for u, v in pairs if camps[u] not in tr_c])
            split_kind = "campaign_disjoint"
        else:
            perm = rng.permutation(len(pairs))
            cut = int(0.6 * len(pairs))
            tr_p = np.array([pairs[i] for i in perm[:cut]])
            te_p = np.array([pairs[i] for i in perm[cut:]])
            split_kind = "edge_random_fallback"

        for mname, Xm in (("gemma", K_g), ("jina", K_j)):
            X_tr, Y_tr = Xm[tr_p[:, 0]], Xm[tr_p[:, 1]]
            X_te = Xm[te_p[:, 0]]
            shift = Y_tr.mean(0) - X_tr.mean(0)
            M_aff, a_aff = fit_affine_bridge(X_tr, Y_tr, lam=5.0)
            res_op = fit_residual_operator(X_tr, Y_tr, rank=min(16, len(tr_p)), mode="orthogonal_shared", lam=5.0)
            apply_res, _, _, U_b = compose_ops([res_op], reset_renorm=False)
            Y_aff = X_te @ M_aff.T + a_aff
            Z_res = apply_res(X_te)
            Q_m5 = l2_norm(l2_norm(X_te) + 2.0 * l2_norm(Y_aff))

            out[f"kammi_{ek}_{mname}"] = {
                "split_kind": split_kind,
                "n_tr": len(tr_p),
                "n_te": len(te_p),
                "symbolic_masked": 0.0,
                "ordinary_cosine": eval_masked_link_retrieval(X_te, te_p[:, 0], te_p[:, 1], Xm),
                "M1_mean_offset": eval_masked_link_retrieval(X_te + shift, te_p[:, 0], te_p[:, 1], Xm),
                "M2_affine": eval_masked_link_retrieval(Y_aff, te_p[:, 0], te_p[:, 1], Xm),
                "M3_orth_res_k1": eval_masked_link_retrieval(Z_res, te_p[:, 0], te_p[:, 1], Xm),
                "M5_factored_k2": eval_masked_link_retrieval(Q_m5, te_p[:, 0], te_p[:, 1], Xm),
            }
    return out


def run_symbiotic_masking_curve(rng: np.random.Generator) -> dict:
    """GF-II Observatory 2-hop chain root->impl->spec: sweep masking fraction p in {0.0, 0.25, 0.50, 0.75, 1.0}."""
    corpus = json.loads((DATA / "gf2_observatory_corpus.json").read_text(encoding="utf-8"))
    items = corpus["items"]
    n_it = len(items)
    X_g = load_f32_matrix(DATA / "gf2_observatory_gemma300_q4.items.f32.bin", n_it, 768)
    X_j = load_f32_matrix(DATA / "gf2_observatory_jina_v5_nano_q4f16.items.f32.bin", n_it, 768)

    by_et = defaultdict(dict)
    for i, it in enumerate(items):
        by_et[(it["entity_id"], it["template_id"])][it["role"]] = i
    e1 = {it["entity_id"] for it in items if it["partition"] == "E1"}
    e2 = {it["entity_id"] for it in items if it["partition"] == "E2"}
    e3 = {it["entity_id"] for it in items if it["partition"] == "E3"}

    idx_e1 = np.array([[rm["root_concept"], rm["impl"], rm["spec"]] for (e, _), rm in sorted(by_et.items()) if e in e1])
    idx_e2 = np.array([[rm["root_concept"], rm["impl"], rm["spec"]] for (e, _), rm in sorted(by_et.items()) if e in e2])
    c_e3 = [(e, rm["root_concept"], rm["impl"], rm["spec"]) for (e, _), rm in sorted(by_et.items()) if e in e3]
    idx_e3 = np.array([[c[1], c[2], c[3]] for c in c_e3])
    e3_eids = [c[0] for c in c_e3]
    pool_eids = [it["entity_id"] for it in items]
    pool_roles = [it["role"] for it in items]

    out = {}
    for mname, Xm in (("gemma", X_g), ("jina", X_j)):
        M1_aff, a1 = fit_affine_bridge(Xm[idx_e1[:, 0]], Xm[idx_e1[:, 1]], lam=5.0)
        M2_aff, a2 = fit_affine_bridge(Xm[idx_e2[:, 1]], Xm[idx_e2[:, 2]], lam=5.0)
        r1 = fit_residual_operator(Xm[idx_e1[:, 0]], Xm[idx_e1[:, 1]], rank=16, mode="orthogonal_shared", lam=5.0)
        r2 = fit_residual_operator(Xm[idx_e2[:, 1]], Xm[idx_e2[:, 2]], rank=16, mode="orthogonal_shared", shared_basis=r1["V"], lam=5.0)
        apply_res, _, _, _ = compose_ops([r1, r2], reset_renorm=False)

        # Anchor evaluation of E3 continuous M4_orth vs M5_factored vs M1 vs identity
        Y_aff = (Xm[idx_e3[:, 0]] @ M1_aff.T + a1) @ M2_aff.T + a2
        Q_m5 = l2_norm(l2_norm(Xm[idx_e3[:, 0]]) + 2.0 * l2_norm(Y_aff))
        Q_orth = l2_norm(apply_res(Xm[idx_e3[:, 0]]))

        res_m5 = evaluate_mixed_pool(Q_m5, Xm, idx_e3[:, 2], idx_e3[:, 0], pool_eids, pool_roles, e3_eids, "spec")
        res_orth = evaluate_mixed_pool(Q_orth, Xm, idx_e3[:, 2], idx_e3[:, 0], pool_eids, pool_roles, e3_eids, "spec")
        res_cos = evaluate_mixed_pool(Xm[idx_e3[:, 0]], Xm, idx_e3[:, 2], idx_e3[:, 0], pool_eids, pool_roles, e3_eids, "spec")

        # Symbiotic curve: if symbolic edge intact (fraction 1-p), hit1=1.0; if masked (fraction p), recruit continuous fallback!
        curve = {}
        n_q = len(idx_e3)
        for p_mask in (0.0, 0.25, 0.50, 0.75, 1.0):
            # Deterministic first-k masking so numbers are exact nested fractions of E3 queries
            k_mask = int(round(p_mask * n_q))
            sym_only = (n_q - k_mask) / n_q
            sym_plus_cos = ((n_q - k_mask) + k_mask * res_cos["hit1"]) / n_q
            sym_plus_orth = ((n_q - k_mask) + k_mask * res_orth["hit1"]) / n_q
            sym_plus_m5 = ((n_q - k_mask) + k_mask * res_m5["hit1"]) / n_q
            curve[f"mask_{int(p_mask*100)}pct"] = {
                "symbolic_only_hit1": sym_only,
                "symbiotic_cos_fallback_hit1": sym_plus_cos,
                "symbiotic_orth_res_hit1": sym_plus_orth,
                "symbiotic_m5_fallback_hit1": sym_plus_m5,
            }
        out[mname] = {"continuous_only_e3": {"cosine": res_cos["hit1"], "orth_res": res_orth["hit1"], "m5": res_m5["hit1"]}, "masking_curve": curve}
    return out


def main():
    t0 = time.perf_counter()
    rng = np.random.default_rng(20261211)
    out = {
        "h0_scale_masked_ast": run_h0_scale_masked_edges(rng),
        "kammi_masked_v3_lineage": run_kammi_masked_lineage(rng),
        "gf2_symbiotic_masking_curve": run_symbiotic_masking_curve(rng),
    }
    out["elapsed_s"] = round(time.perf_counter() - t0, 2)
    p = ARTIFACTS / "stage4_missing_edge_results.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"Wrote {p} in {out['elapsed_s']}s")


if __name__ == "__main__":
    main()
