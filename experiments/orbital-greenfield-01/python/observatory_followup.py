"""Focused follow-up probes on template mixing, Triangulation ablations, and H0-SCALE ground-truth retrieval."""
import json
import math
from pathlib import Path
import numpy as np

from observatory_experiments import (
    ARTIFACTS,
    DATA,
    apply_subspace_local,
    canonical_j,
    eval_same_entity_role_hit,
    fit_angle,
    load_observatory_vectors,
    load_scale_vectors,
    normalize_rows,
    polar_ortho,
    skew_polar_with_prior,
    to_complex_with_j,
)


def run_followup():
    out = {"contract": "orbital.observatory-followup/v1", "models": {}}
    for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        items, _, x_items, _ = load_observatory_vectors(mid, 768)
        by_etr = {(it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}
        groups = {}
        for idx, it in enumerate(items):
            groups.setdefault(it["group_id"], []).append((it["role"], idx))
        for it in items:
            it["_pool"] = groups[it["group_id"]]

        # 1. Mixed-template vs single-template Local Hopf (using entities from train_dev + eval_template split carefully)
        # Partition entities into first 6 and last 6 within train+eval_template combined? Wait: train_dev uses T0/T1 on entities 0..11,
        # eval_template uses T2/T3 on entities 0..11. Split by odd/even entities: train on even entities (T0,T1,T2), eval on odd entities T3!
        td_et_ents = sorted({it["entity_id"] for it in items if it["split"] in ("train_dev", "eval_template")})
        even_ents = set(td_et_ents[0::2])
        odd_ents = set(td_et_ents[1::2])
        mix_hits_h, mix_hits_p, glob_hits_h = [], [], []
        for rel in ["impl", "sup", "ref", "hyp", "corr", "spec", "late", "early"]:
            X_tr, Y_tr = [], []
            X_ev, r_ev = [], []
            for idx, it in enumerate(items):
                if it["role"] != "root_concept":
                    continue
                k = (it["entity_id"], it["template_id"], rel)
                if k not in by_etr:
                    continue
                ti = by_etr[k]
                if it["entity_id"] in even_ents and it["template_id"] in ("t0", "t1"):
                    X_tr.append(x_items[idx])
                    Y_tr.append(x_items[ti])
                elif it["entity_id"] in odd_ents and it["template_id"] == "t2":
                    X_ev.append(x_items[idx])
                    r_ev.append(idx)
            X_tr, Y_tr, X_ev = np.array(X_tr), np.array(Y_tr), np.array(X_ev)
            _, _, vt = np.linalg.svd(Y_tr - X_tr, full_matrices=False)
            k_mix = min(10, vt.shape[0] - (vt.shape[0] % 2))
            Vk = vt[:k_mix].T
            Jk = skew_polar_with_prior(X_tr @ Vk, Y_tr @ Vk, canonical_j(k_mix), eps=1e-4)
            th_k = fit_angle(X_tr @ Vk, Jk, Y_tr @ Vk)
            Rk = math.cos(th_k) * np.eye(k_mix) + math.sin(th_k) * Jk
            Pk = polar_ortho((Y_tr @ Vk).T @ (X_tr @ Vk))
            Jg = skew_polar_with_prior(X_tr, Y_tr, canonical_j(768))
            th_g = fit_angle(X_tr, Jg, Y_tr)
            Rg = math.cos(th_g) * np.eye(768) + math.sin(th_g) * Jg

            mix_hits_h.append(eval_same_entity_role_hit(normalize_rows(apply_subspace_local(X_ev, Vk, Rk)), rel, items, x_items, r_ev)["same_entity_hit1"])
            mix_hits_p.append(eval_same_entity_role_hit(normalize_rows(apply_subspace_local(X_ev, Vk, Pk)), rel, items, x_items, r_ev)["same_entity_hit1"])
            glob_hits_h.append(eval_same_entity_role_hit(normalize_rows(X_ev @ Rg.T), rel, items, x_items, r_ev)["same_entity_hit1"])

        # 2. Triangulation ablation: Learned J_sr in V_sr vs Arbitrary paired J0 in V_sr vs Arbitrary paired J0 in full 768D
        X_sup_tr = np.array([x_items[i] for i, it in enumerate(items) if it["split"] == "train_dev" and it["role"] == "root_concept"])
        Y_sup_tr = np.array([x_items[by_etr[(it["entity_id"], it["template_id"], "sup")]] for it in items if it["split"] == "train_dev" and it["role"] == "root_concept"])
        Y_ref_tr = np.array([x_items[by_etr[(it["entity_id"], it["template_id"], "ref")]] for it in items if it["split"] == "train_dev" and it["role"] == "root_concept"])
        _, _, vt_sr = np.linalg.svd(np.vstack([Y_sup_tr - X_sup_tr, Y_ref_tr - X_sup_tr]), full_matrices=False)
        V_sr = vt_sr[:16].T
        J_sr = skew_polar_with_prior(X_sup_tr @ V_sr, Y_sup_tr @ V_sr, canonical_j(16), eps=1e-4)
        J_0_16 = canonical_j(16)
        V_eye = np.eye(768)
        J_0_768 = canonical_j(768)

        def tri_acc_mode(V_b, J_b):
            tr_s, tr_r = [], []
            for idx, it in enumerate(items):
                if it["split"] != "train_dev" or it["role"] != "root_concept":
                    continue
                k = (it["entity_id"], it["template_id"])
                zq = to_complex_with_j(x_items[idx][None, :], V_b, J_b)[0]
                za = to_complex_with_j(x_items[by_etr[(*k, "hyp")]][None, :], V_b, J_b)[0]
                zs = to_complex_with_j(x_items[by_etr[(*k, "sup")]][None, :], V_b, J_b)[0]
                zr = to_complex_with_j(x_items[by_etr[(*k, "ref")]][None, :], V_b, J_b)[0]
                tr_s.append(complex(np.vdot(zq, za) * np.vdot(za, zs) * np.vdot(zs, zq)).imag)
                tr_r.append(complex(np.vdot(zq, za) * np.vdot(za, zr) * np.vdot(zr, zq)).imag)
            sgn = 1.0 if float(np.mean(tr_s)) >= float(np.mean(tr_r)) else -1.0
            ev_ok = []
            for idx, it in enumerate(items):
                if it["split"] not in ("eval_entity", "eval_campaign") or it["role"] != "root_concept":
                    continue
                k = (it["entity_id"], it["template_id"])
                if not all((*k, r) in by_etr for r in ("hyp", "sup", "ref")):
                    continue
                zq = to_complex_with_j(x_items[idx][None, :], V_b, J_b)[0]
                za = to_complex_with_j(x_items[by_etr[(*k, "hyp")]][None, :], V_b, J_b)[0]
                zs = to_complex_with_j(x_items[by_etr[(*k, "sup")]][None, :], V_b, J_b)[0]
                zr = to_complex_with_j(x_items[by_etr[(*k, "ref")]][None, :], V_b, J_b)[0]
                bs = complex(np.vdot(zq, za) * np.vdot(za, zs) * np.vdot(zs, zq)).imag
                br = complex(np.vdot(zq, za) * np.vdot(za, zr) * np.vdot(zr, zq)).imag
                ev_ok.append(1.0 if sgn * (bs - br) > 0 else 0.0)
            return float(np.mean(ev_ok))

        # 3. H0-SCALE Ground Truth Answer Recall: Exact Cosine vs Projective J0
        sc_meta, sc_spans, sc_queries = load_scale_vectors(mid)
        j0 = canonical_j(768)
        sc_jq = sc_queries @ j0.T
        span_id_to_idx = {s["span_id"]: i for i, s in enumerate(sc_meta["spans"])}
        cos_r10, proj_r10, cos_mrr, proj_mrr = [], [], [], []
        for qi, qm in enumerate(sc_meta["queries"]):
            if qm.get("is_abstention_probe", False) or not qm["relevant_span_ids"]:
                continue
            gold = {span_id_to_idx[g] for g in qm["relevant_span_ids"] if g in span_id_to_idx}
            a = sc_spans @ sc_queries[qi]
            b = sc_spans @ sc_jq[qi]
            g_proj = np.hypot(a, b)
            ord_c = np.argsort(-a)[:10].tolist()
            ord_p = np.argsort(-g_proj)[:10].tolist()
            cos_r10.append(len(set(ord_c) & gold) / len(gold))
            proj_r10.append(len(set(ord_p) & gold) / len(gold))
            cos_mrr.append(next((1.0 / (r + 1) for r, i in enumerate(ord_c) if i in gold), 0.0))
            proj_mrr.append(next((1.0 / (r + 1) for r, i in enumerate(ord_p) if i in gold), 0.0))

        out["models"][mid] = {
            "mixed_template_unseen_t3_odd_entities": {
                "local_hopf_k16_mean_hit1": float(np.mean(mix_hits_h)),
                "local_procrustes_k16_mean_hit1": float(np.mean(mix_hits_p)),
                "global_hopf_mean_hit1": float(np.mean(glob_hits_h)),
            },
            "triangulation_structure_ablation": {
                "learned_Jsr_in_Vsr": tri_acc_mode(V_sr, J_sr),
                "arbitrary_J0_in_Vsr": tri_acc_mode(V_sr, J_0_16),
                "arbitrary_J0_full_768d": tri_acc_mode(V_eye, J_0_768),
            },
            "h0_scale_24q_ground_truth": {
                "cosine_recall10": float(np.mean(cos_r10)),
                "projective_j0_recall10": float(np.mean(proj_r10)),
                "cosine_mrr10": float(np.mean(cos_mrr)),
                "projective_j0_mrr10": float(np.mean(proj_mrr)),
            },
        }
    out_p = ARTIFACTS / "observatory_followup.json"
    out_p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    run_followup()
