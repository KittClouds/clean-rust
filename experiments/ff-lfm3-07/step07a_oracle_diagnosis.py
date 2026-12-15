"""Phase A: Diagnostic-Only Coordinate Oracle Interventions on DEV_07 (Frozen System C)."""
from collections import defaultdict
import time

import numpy as np
import torch
import torch.nn.functional as F

from common07 import (
    ARTIFACTS_DIR,
    FROZEN_06_CKPT,
    LFM3Extractor,
    classification_metrics,
    ensure_07_dirs,
    extract_07_features,
    write_json,
)
import run_05bc as r05
from step06a_frozen_replication import load_frozen_systemc
import worlds_03 as w03
import worlds_05 as w05
import worlds_07 as w07


def _span_emb_from_words(words_emb: np.ndarray, sp_tuple: tuple[int, int]) -> np.ndarray:
    """Normalized mean word embedding across inclusive word indices (i, j)."""
    i, j = sp_tuple
    v = words_emb[i : j + 1].mean(axis=0)
    return v / (np.linalg.norm(v) + 1e-8)


def _eval_oracle_mode(
    bundle: dict,
    feat: dict,
    rows: list[dict],
    u_idxs: np.ndarray,
    annotations: list[dict],
    mode: str,
) -> dict:
    """
    DIAGNOSTIC ONLY: Never used in Phases B/C/D operational systems.
    Modes:
      - 'baseline': exact Frozen_FF05_SystemC (ws[0], ws[-1], w_q1/w_q2, embed_tokens)
      - 'oracle_cand': oracle (arg1, arg2) spans + frozen w_v + learned w_q1/w_q2 + embed_tokens
      - 'oracle_query': ws[0]/ws[-1] + frozen w_v + oracle (q_subj, q_obj) spans + embed_tokens
      - 'oracle_both': oracle (arg1, arg2) + frozen w_v + oracle (q_subj, q_obj) + embed_tokens
      - 'oracle_both_exact_id': oracle (arg1, arg2) + frozen w_v + oracle (q_subj, q_obj) + exact token-ID match
    """
    t0 = time.perf_counter()
    model = bundle["model"]
    c_m, c_s, q_m, q_s = bundle["c_m"], bundle["c_s"], bundle["q_m"], bundle["q_s"]
    e_m_t = torch.as_tensor(bundle["e_m"], dtype=torch.float32)
    sb = float(bundle.get("sym_bias_eval", 0.05))

    use_ora_c = mode in ("oracle_cand", "oracle_both", "oracle_both_exact_id")
    use_ora_q = mode in ("oracle_query", "oracle_both", "oracle_both_exact_id")
    use_exact = mode in ("fixed_exact_id", "oracle_both_exact_id")

    by_v = defaultdict(list)
    with torch.inference_mode():
        for idx_row, (r, u, ann) in enumerate(zip(rows, u_idxs, annotations)):
            u = int(u)
            q_spans = feat["q_spans"][u]
            q_e_words = feat["q_embs"][u]
            qh_n = torch.as_tensor((feat["q_l15"][u] - q_m) / q_s, dtype=torch.float32)
            m_q = qh_n.shape[0]
            pos = torch.linspace(-1.0, 1.0, m_q)

            if use_ora_q:
                q1_idx = ann["q_subj_idx"]
                q2_idx = ann["q_obj_idx"]
                q1_ok = 1.0
                q2_ok = 1.0
                eq1_raw = torch.as_tensor(_span_emb_from_words(q_e_words, q_spans[q1_idx]), dtype=torch.float32)
                eq2_raw = torch.as_tensor(_span_emb_from_words(q_e_words, q_spans[q2_idx]), dtype=torch.float32)
                eq1 = F.normalize(eq1_raw - e_m_t, dim=-1)
                eq2 = F.normalize(eq2_raw - e_m_t, dim=-1)
            else:
                a1 = F.softmax((model.w_q1(qh_n).squeeze(-1) - sb * pos) / 0.3, dim=0)
                a2 = F.softmax((model.w_q2(qh_n).squeeze(-1) + sb * pos) / 0.3, dim=0)
                w1_pred = int(torch.argmax(a1).item())
                w2_pred = int(torch.argmax(a2).item())
                # Selected 1-word span index in q_spans
                q1_idx = q_spans.index((w1_pred, w1_pred))
                q2_idx = q_spans.index((w2_pred, w2_pred))
                q1_ok = float(q_spans[q1_idx] == q_spans[ann["q_subj_idx"]])
                q2_ok = float(q_spans[q2_idx] == q_spans[ann["q_obj_idx"]])
                q_e_c = F.normalize(torch.as_tensor(q_e_words, dtype=torch.float32) - e_m_t, dim=-1)
                eq1 = F.normalize((a1.unsqueeze(-1) * q_e_c).sum(dim=0), dim=-1)
                eq2 = F.normalize((a2.unsqueeze(-1) * q_e_c).sum(dim=0), dim=-1)

            if use_exact:
                inv_hits = feat["inv_hits"][u]
                m1 = torch.tensor(float(inv_hits[q1_idx]))
                m2 = torch.tensor(float(inv_hits[q2_idx]))
            else:
                inv_c = F.normalize(torch.as_tensor(feat["inv_embs"][u], dtype=torch.float32) - e_m_t, dim=-1)
                m1 = (inv_c @ eq1).max()
                m2 = (inv_c @ eq2).max()
            cmp_l = model.s_cmp[0] * m1 + model.s_cmp[1] * m2 + model.s_cmp[2] * m1 * m2 + model.s_cmp[3]
            p_closed = float(torch.sigmoid(cmp_l).item())

            nc = len(feat["c_l15"][u])
            voice_hits, h_hits, o_hits = [], [], []
            if nc == 0:
                p_sup = 0.0
                cand_logits = np.zeros((0,), dtype=np.float64)
            else:
                ch_n = torch.as_tensor((feat["c_l15"][u] - c_m) / c_s, dtype=torch.float32)
                v_prob = torch.sigmoid(model.w_v(ch_n) * 1.5).squeeze(-1)  # (nc,)
                scores = []
                for j in range(nc):
                    c_sp_list = feat["c_spans"][u][j]
                    c_info = ann["cands"][j]
                    v_j = float(v_prob[j].item())
                    v_pred = 1 if v_j >= 0.5 else 0
                    voice_hits.append(float(v_pred == c_info["is_passive"]))

                    if use_ora_c:
                        a1_idx = c_info["arg1_idx"]
                        a2_idx = c_info["arg2_idx"]
                    else:
                        nw = len(feat["c_w_spans"][u][j])
                        a1_idx = c_sp_list.index((0, 0))
                        a2_idx = c_sp_list.index((nw - 1, nw - 1))

                    h_sel_idx, o_sel_idx = (a2_idx, a1_idx) if v_pred == 1 else (a1_idx, a2_idx)
                    h_hits.append(float(c_sp_list[h_sel_idx] == c_sp_list[c_info["holder_idx"]]))
                    o_hits.append(float(c_sp_list[o_sel_idx] == c_sp_list[c_info["held_idx"]]))

                    if use_exact:
                        eq_j = feat["eq_mats"][u][j]
                        s1_t = torch.tensor(float(eq_j[h_sel_idx, q1_idx]))
                        s2_t = torch.tensor(float(eq_j[o_sel_idx, q2_idx]))
                    else:
                        if use_ora_c:
                            cw_emb = feat["c_word_embs"][u][j]
                            w1_t = F.normalize(torch.as_tensor(_span_emb_from_words(cw_emb, c_sp_list[a1_idx]), dtype=torch.float32) - e_m_t, dim=-1)
                            w2_t = F.normalize(torch.as_tensor(_span_emb_from_words(cw_emb, c_sp_list[a2_idx]), dtype=torch.float32) - e_m_t, dim=-1)
                        else:
                            w1_t = F.normalize(torch.as_tensor(feat["c_w1"][u][j], dtype=torch.float32) - e_m_t, dim=-1)
                            w2_t = F.normalize(torch.as_tensor(feat["c_w2"][u][j], dtype=torch.float32) - e_m_t, dim=-1)
                        eh = F.normalize((1.0 - v_prob[j]) * w1_t + v_prob[j] * w2_t, dim=-1)
                        eo = F.normalize(v_prob[j] * w1_t + (1.0 - v_prob[j]) * w2_t, dim=-1)
                        s1_t = eh @ eq1
                        s2_t = eo @ eq2

                    cl_j = float((model.s_sup[0] * s1_t + model.s_sup[1] * s2_t + model.s_sup[2] * s1_t * s2_t + model.s_sup[3]).item())
                    scores.append(cl_j)
                cand_logits = np.asarray(scores, dtype=np.float64)
                p_sup = float(1.0 / (1.0 + np.exp(-float(np.max(cand_logits)))))

            p_raw = np.array([p_sup, (1.0 - p_sup) * p_closed, (1.0 - p_sup) * (1.0 - p_closed)], dtype=np.float64)
            p_adj = w03.apply_operator(p_raw, "NOT") if r.get("operator_id") == "NOT" else p_raw
            decisive_idxs = [j for j, c in enumerate(ann["cands"]) if c["is_decisive"]]
            by_v[r["view"]].append((r, p_adj, cand_logits, decisive_idxs, q1_ok, q2_ok, voice_hits, h_hits, o_hits))

    view_out = {}
    for vname, recs in sorted(by_v.items()):
        vy = np.asarray([x[0]["label"] for x in recs], dtype=np.int64)
        preds = np.asarray([int(np.argmax(x[1])) for x in recs], dtype=np.int64)
        cm = classification_metrics(vy, preds, 3)
        cm["false_supported_rate"] = r05._false_supported_rate(vy, preds)
        cm["q_subj_span_acc"] = float(np.mean([x[4] for x in recs]))
        cm["q_obj_span_acc"] = float(np.mean([x[5] for x in recs]))
        vh = [h for x in recs for h in x[6]]
        hh = [h for x in recs for h in x[7]]
        oh = [h for x in recs for h in x[8]]
        cm["cand_voice_acc"] = float(np.mean(vh)) if vh else None
        cm["cand_holder_span_acc"] = float(np.mean(hh)) if hh else None
        cm["cand_held_span_acc"] = float(np.mean(oh)) if oh else None

        top1, mrr, auroc = [], [], []
        for x in recs:
            yt = x[0]["label"]
            sc = x[2]
            dec = x[3]
            if yt == 0 and len(sc) >= 2 and len(dec) == 1:
                gt_j = dec[0]
                top1.append(int(int(np.argmax(sc)) == gt_j))
                rank = int(np.where(np.argsort(-sc) == gt_j)[0][0]) + 1
                mrr.append(1.0 / rank)
                neg_s = np.delete(sc, gt_j)
                auroc.append(float((np.sum(sc[gt_j] > neg_s) + 0.5 * np.sum(sc[gt_j] == neg_s)) / len(neg_s)))
        cm["support_ranking"] = (
            {"n": len(top1), "top1_acc": float(np.mean(top1)), "mrr": float(np.mean(mrr)), "edge_auroc": float(np.mean(auroc))}
            if top1
            else None
        )
        view_out[vname] = cm

    return {"mode": mode, "eval_seconds": time.perf_counter() - t0, "views": view_out}


def main():
    ensure_07_dirs()
    bundle = load_frozen_systemc(FROZEN_06_CKPT)
    dev_rows = w07.generate_07_dev_stress(n_families=40)

    built_items, annotations = [], []
    for r in dev_rows:
        sel = w07.select_item_conditioned_07(r["observation_text"], r["question"]) if r.get("filter_mode", "ub09") == "ub09" else r["observation_text"]
        b = w05.build_prompt_with_sentence_spans(sel, r["question"])
        built_items.append(b)
        annotations.append(w07.annotate_gold_spans(b, r["question"], max_span_words=4))

    unique_items, t2u, row_uids = [], {}, []
    for b in built_items:
        txt = b["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(b)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    feat = extract_07_features(ext, unique_items, batch_size=16, max_span_words=4, include_ff05_embs=True)
    del ext
    torch.cuda.empty_cache()

    modes = ["baseline", "fixed_exact_id", "oracle_cand", "oracle_query", "oracle_both", "oracle_both_exact_id"]
    results = {}
    for m in modes:
        results[m] = _eval_oracle_mode(bundle, feat, dev_rows, row_uids_arr, annotations, m)

    write_json(
        ARTIFACTS_DIR / "results_07a_oracle.json",
        {
            "dev_rows": len(dev_rows),
            "unique_prompts": len(unique_items),
            "extract_seconds": feat["extract_seconds"],
            "peak_cuda_bytes": feat["peak_cuda_bytes"],
            "interventions": results,
        },
    )

    key_views = [
        "ladder06_active_k8", "ladder06_active_k10",
        "unseen06_guards_k5", "unseen06_lodged_k5", "unseen06_audit_k1",
        "stress06_prefix_k5", "stress06_suffix_k5", "stress06_both_k5", "stress06_q_preamble_k5",
        "dev07_multiword_k1",
    ]
    print("\n=== FF-LFM3-07 PHASE A: DIAGNOSTIC ORACLE INTERVENTIONS ON DEV_07 ===")
    for vn in key_views:
        parts = []
        for m in modes:
            v = results[m]["views"][vn]
            parts.append(f"{m}={v['accuracy']*100:5.1f}% (q={v['q_subj_span_acc']*100:.0f}/{v['q_obj_span_acc']*100:.0f},c={v['cand_holder_span_acc']*100:.0f}/{v['cand_held_span_acc']*100:.0f})")
        print(f"  {vn:22s} | " + " | ".join(parts[:3]))
        print(f"  {'':22s} | " + " | ".join(parts[3:]))
    print("RESULTS_07A_WRITTEN")


if __name__ == "__main__":
    main()
