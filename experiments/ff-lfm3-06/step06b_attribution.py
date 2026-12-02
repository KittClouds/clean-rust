"""Phase 06B: Structure-Matched Controls and Fixed-Head Component Ablations."""
from collections import defaultdict
import hashlib
import re
import time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from common06 import (
    ARTIFACTS_DIR,
    LFM3Extractor,
    classification_metrics,
    ensure_06_dirs,
    eval_linear_probe,
    fit_linear_probe,
    paired_family_bootstrap,
    write_json,
)
from run_03 import _family_summary as _family_summary_03, _hash_tfidf
import run_05bc as r05
from step06a_frozen_replication import eval_frozen_systemc, load_frozen_systemc
import worlds_02 as w02
import worlds_03 as w03
import worlds_05 as w05
import worlds_06 as w06


def _extract_rand_emb_table(vocab_size: int, dim: int = 2048, seed: int = 999) -> np.ndarray:
    rng = np.random.default_rng(seed)
    tbl = rng.standard_normal((vocab_size, dim), dtype=np.float32)
    tbl /= np.maximum(np.linalg.norm(tbl, axis=1, keepdims=True), 1e-8)
    return tbl


def _extract_with_optional_rand_emb(
    ext: LFM3Extractor,
    unique_items: list[dict],
    rand_table: np.ndarray,
    batch_size: int = 16,
) -> tuple[dict, dict]:
    """Extract L15 + BOTH LFM3 embed_tokens AND fixed random token-ID embeddings in one pass."""
    n = len(unique_items)
    hidden = int(ext.config["hidden_size"])
    tokenized = [ext.tokenize_with_offsets(it["text"]) for it in unique_items]
    lengths = [len(ids) for ids, _, _ in tokenized]

    by_len = defaultdict(list)
    for i, L in enumerate(lengths):
        by_len[L].append(i)

    c_w1_lfm, c_w2_lfm, c_l15_list = [None] * n, [None] * n, [None] * n
    q_embs_lfm, q_l15_list, inv_embs_lfm = [None] * n, [None] * n, [None] * n
    c_w1_rnd, c_w2_rnd, q_embs_rnd, inv_embs_rnd = [None] * n, [None] * n, [None] * n, [None] * n

    for L in sorted(by_len):
        idxs = by_len[L]
        for pos in range(0, len(idxs), batch_size):
            chunk = idxs[pos : pos + batch_size]
            batch_ids = [tokenized[i][0] for i in chunk]
            cap = ext._run_batch(batch_ids)
            with torch.inference_mode():
                ids_t = torch.tensor(batch_ids, dtype=torch.long, device=ext.device)
                emb_b = ext.model.embed_tokens(ids_t).float().cpu().numpy()
            l15_b = cap["L15_global"].float().cpu().numpy()
            del cap, ids_t

            for b_i, row_i in enumerate(chunk):
                it = unique_items[row_i]
                txt, spans = it["text"], it["spans"]
                ids, offs, spec = tokenized[row_i]
                e_lfm = emb_b[b_i]
                e_rnd = rand_table[np.asarray(ids, dtype=np.int64)]
                h15 = l15_b[b_i]

                def _wm(arr, ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    v = arr[m].mean(axis=0)
                    return v / (np.linalg.norm(v) + 1e-8)

                def _hm(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    return h15[m].mean(axis=0)

                nc = it["n_candidates"]
                if nc == 0:
                    z = np.zeros((0, hidden), dtype=np.float32)
                    c_w1_lfm[row_i], c_w2_lfm[row_i], c_l15_list[row_i] = z, z, z
                    c_w1_rnd[row_i], c_w2_rnd[row_i] = z, z
                else:
                    w1l, w2l, w1r, w2r, chs = [], [], [], [], []
                    for j in range(nc):
                        cs, ce = spans[f"c{j}"]
                        ws = r05._word_spans(txt, cs, ce)
                        w1l.append(_wm(e_lfm, *ws[0]))
                        w2l.append(_wm(e_lfm, *ws[-1]))
                        w1r.append(_wm(e_rnd, *ws[0]))
                        w2r.append(_wm(e_rnd, *ws[-1]))
                        chs.append(_hm(cs, ce))
                    c_w1_lfm[row_i], c_w2_lfm[row_i] = np.stack(w1l), np.stack(w2l)
                    c_w1_rnd[row_i], c_w2_rnd[row_i] = np.stack(w1r), np.stack(w2r)
                    c_l15_list[row_i] = np.stack(chs)

                qs, qe = spans["q"]
                qws = r05._word_spans(txt, qs, qe)
                q_embs_lfm[row_i] = np.stack([_wm(e_lfm, *w) for w in qws])
                q_embs_rnd[row_i] = np.stack([_wm(e_rnd, *w) for w in qws])
                q_l15_list[row_i] = np.stack([_hm(*w) for w in qws])

                ivs, ive = spans["inv"]
                iws = r05._word_spans(txt, ivs, ive)
                inv_embs_lfm[row_i] = np.stack([_wm(e_lfm, *w) for w in iws])
                inv_embs_rnd[row_i] = np.stack([_wm(e_rnd, *w) for w in iws])
            del emb_b, l15_b

    feat_lfm = {
        "c_w1": c_w1_lfm, "c_w2": c_w2_lfm, "c_l15": c_l15_list,
        "q_embs": q_embs_lfm, "q_l15": q_l15_list, "inv_embs": inv_embs_lfm, "tok_lens": lengths,
    }
    feat_rnd = {
        "c_w1": c_w1_rnd, "c_w2": c_w2_rnd, "c_l15": c_l15_list,
        "q_embs": q_embs_rnd, "q_l15": q_l15_list, "inv_embs": inv_embs_rnd, "tok_lens": lengths,
    }
    return feat_lfm, feat_rnd


def _fit_factorized_vectorized(feat: dict, u_tr: np.ndarray, y_tr: np.ndarray, seed: int = 20261117) -> dict:
    """Fast padded batch implementation of System C for refitting RandEmb+L15 & LFM3 parity check."""
    t0 = time.perf_counter()
    torch.manual_seed(seed)
    c_cat = np.concatenate([feat["c_l15"][u] for u in u_tr if len(feat["c_l15"][u]) > 0], axis=0)
    c_m, c_s = c_cat.mean(axis=0), np.maximum(c_cat.std(axis=0), 1e-5)
    q_cat = np.concatenate([feat["q_l15"][u] for u in u_tr], axis=0)
    q_m, q_s = q_cat.mean(axis=0), np.maximum(q_cat.std(axis=0), 1e-5)
    e_m = np.concatenate([feat["q_embs"][u] for u in u_tr], axis=0).mean(axis=0)
    e_m_t = torch.as_tensor(e_m, dtype=torch.float32)

    n = len(u_tr)
    d = len(c_m)
    max_k = max(len(feat["c_w1"][u]) for u in u_tr)
    max_m = max(len(feat["q_embs"][u]) for u in u_tr)
    max_p = max(len(feat["inv_embs"][u]) for u in u_tr)

    w1_p = np.zeros((n, max_k, d), dtype=np.float32)
    w2_p = np.zeros((n, max_k, d), dtype=np.float32)
    ch_p = np.zeros((n, max_k, d), dtype=np.float32)
    cmask = np.zeros((n, max_k), dtype=bool)
    qe_p = np.zeros((n, max_m, d), dtype=np.float32)
    qh_p = np.zeros((n, max_m, d), dtype=np.float32)
    qmask = np.zeros((n, max_m), dtype=bool)
    pos_p = np.zeros((n, max_m), dtype=np.float32)
    inv_p = np.zeros((n, max_p, d), dtype=np.float32)
    imask = np.zeros((n, max_p), dtype=bool)

    for i, u in enumerate(u_tr):
        k = len(feat["c_w1"][u])
        if k > 0:
            w1_p[i, :k] = feat["c_w1"][u]
            w2_p[i, :k] = feat["c_w2"][u]
            ch_p[i, :k] = (feat["c_l15"][u] - c_m) / c_s
            cmask[i, :k] = True
        m = len(feat["q_embs"][u])
        qe_p[i, :m] = feat["q_embs"][u]
        qh_p[i, :m] = (feat["q_l15"][u] - q_m) / q_s
        qmask[i, :m] = True
        pos_p[i, :m] = np.linspace(-1.0, 1.0, m, dtype=np.float32)
        p = len(feat["inv_embs"][u])
        inv_p[i, :p] = feat["inv_embs"][u]
        imask[i, :p] = True

    w1_c = F.normalize(torch.as_tensor(w1_p) - e_m_t, dim=-1)
    w2_c = F.normalize(torch.as_tensor(w2_p) - e_m_t, dim=-1)
    ch_t = torch.as_tensor(ch_p)
    cm_t = torch.as_tensor(cmask)
    qe_c = F.normalize(torch.as_tensor(qe_p) - e_m_t, dim=-1)
    qh_t = torch.as_tensor(qh_p)
    qm_t = torch.as_tensor(qmask)
    pos_t = torch.as_tensor(pos_p)
    inv_c = F.normalize(torch.as_tensor(inv_p) - e_m_t, dim=-1)
    im_t = torch.as_tensor(imask)
    yt = torch.as_tensor(y_tr, dtype=torch.long)

    model = r05._FactorizedArbiter(hidden=d)
    opt = torch.optim.AdamW(
        [
            {"params": model.w_v.parameters(), "weight_decay": 0.05, "lr": 3e-2},
            {"params": list(model.w_q1.parameters()) + list(model.w_q2.parameters()), "weight_decay": 0.1, "lr": 3e-2},
            {"params": [model.s_sup, model.s_cmp], "weight_decay": 0.0, "lr": 5e-2},
        ]
    )
    valid_c = cm_t.any(dim=1)
    pos_r = valid_c & (yt == 0)
    neg_r = valid_c & (yt != 0)
    ns_r = (yt == 1) | (yt == 2)
    y_closed = (yt[ns_r] == 1).float()

    for ep in range(220):
        sb = max(0.05, 1.2 * (1.0 - ep / 80.0))
        opt.zero_grad()
        l1 = ((model.w_q1(qh_t).squeeze(-1) - sb * pos_t) / 0.3).masked_fill(~qm_t, -1e4)
        l2 = ((model.w_q2(qh_t).squeeze(-1) + sb * pos_t) / 0.3).masked_fill(~qm_t, -1e4)
        a1 = F.softmax(l1, dim=1)
        a2 = F.softmax(l2, dim=1)
        eq1 = F.normalize((a1.unsqueeze(-1) * qe_c).sum(dim=1), dim=-1)
        eq2 = F.normalize((a2.unsqueeze(-1) * qe_c).sum(dim=1), dim=-1)

        m1 = torch.einsum("npd,nd->np", inv_c, eq1).masked_fill(~im_t, -1e4).max(dim=1).values
        m2 = torch.einsum("npd,nd->np", inv_c, eq2).masked_fill(~im_t, -1e4).max(dim=1).values
        cmp_l = model.s_cmp[0] * m1 + model.s_cmp[1] * m2 + model.s_cmp[2] * m1 * m2 + model.s_cmp[3]

        v = torch.sigmoid(model.w_v(ch_t) * 1.5)
        eh = F.normalize((1.0 - v) * w1_c + v * w2_c, dim=-1)
        eo = F.normalize(v * w1_c + (1.0 - v) * w2_c, dim=-1)
        s1 = torch.einsum("nkd,nd->nk", eh, eq1)
        s2 = torch.einsum("nkd,nd->nk", eo, eq2)
        cl = model.s_sup[0] * s1 + model.s_sup[1] * s2 + model.s_sup[2] * s1 * s2 + model.s_sup[3]

        cl_m = cl.masked_fill(~cm_t, -1e4)
        mx = cl_m.max(dim=1).values
        loss_pos = F.binary_cross_entropy_with_logits(mx[pos_r], torch.ones(int(pos_r.sum())))
        loss_neg_mx = F.binary_cross_entropy_with_logits(mx[neg_r], torch.zeros(int(neg_r.sum())))
        # Match exact sample-mean over negative candidates per row:
        per_cand_bce = F.binary_cross_entropy_with_logits(cl[neg_r], torch.zeros_like(cl[neg_r]), reduction="none")
        cm_neg = cm_t[neg_r].float()
        loss_neg_all = ((per_cand_bce * cm_neg).sum(dim=1) / cm_neg.sum(dim=1)).mean()
        loss_sup = (loss_pos * int(pos_r.sum()) + (0.5 * loss_neg_mx + 0.5 * loss_neg_all) * int(neg_r.sum())) / n
        loss_cmp = F.binary_cross_entropy_with_logits(cmp_l[ns_r], y_closed) * (int(ns_r.sum()) / n)
        loss_ov = 0.5 * (a1 * a2).sum(dim=1).mean()
        (loss_sup + loss_cmp + loss_ov).backward()
        opt.step()
    model.eval()
    return {
        "model": model, "c_m": c_m, "c_s": c_s, "q_m": q_m, "q_s": q_s, "e_m": e_m,
        "sym_bias_eval": 0.05, "parameters": int(sum(p.numel() for p in model.parameters())),
        "fit_seconds": time.perf_counter() - t0,
    }


def _eval_fixed_ablation(bundle: dict, feat: dict, u_idxs: np.ndarray, abl_mode: str) -> np.ndarray:
    """Evaluate fixed-head component ablations on the frozen FF05 System C weights."""
    model = bundle["model"]
    c_m, c_s, q_m, q_s = bundle["c_m"], bundle["c_s"], bundle["q_m"], bundle["q_s"]
    e_m_t = torch.as_tensor(bundle["e_m"], dtype=torch.float32)
    sb = bundle["sym_bias_eval"]
    preds = []
    with torch.inference_mode():
        for u in u_idxs:
            w1 = torch.as_tensor(feat["c_w1"][u], dtype=torch.float32)
            w2 = torch.as_tensor(feat["c_w2"][u], dtype=torch.float32)
            ch_n = torch.as_tensor((feat["c_l15"][u] - c_m) / c_s, dtype=torch.float32) if len(w1) else torch.zeros((0, len(c_m)), dtype=torch.float32)
            inv_c = F.normalize(torch.as_tensor(feat["inv_embs"][u], dtype=torch.float32) - e_m_t, dim=-1)
            qe_c = F.normalize(torch.as_tensor(feat["q_embs"][u], dtype=torch.float32) - e_m_t, dim=-1)
            qh_n = torch.as_tensor((feat["q_l15"][u] - q_m) / q_s, dtype=torch.float32)
            m = qh_n.shape[0]
            pos = torch.linspace(-1.0, 1.0, m)
            if abl_mode == "uniform_qslots":
                a1 = torch.full((m,), 1.0 / m)
                a2 = torch.full((m,), 1.0 / m)
            else:
                a1 = F.softmax((model.w_q1(qh_n).squeeze(-1) - sb * pos) / 0.3, dim=0)
                a2 = F.softmax((model.w_q2(qh_n).squeeze(-1) + sb * pos) / 0.3, dim=0)
            eq1 = F.normalize((a1.unsqueeze(-1) * qe_c).sum(dim=0), dim=-1)
            eq2 = F.normalize((a2.unsqueeze(-1) * qe_c).sum(dim=0), dim=-1)

            if abl_mode == "no_completeness":
                pcmp = 0.5
            else:
                m1 = (inv_c @ eq1).max()
                m2 = (inv_c @ eq2).max()
                cmp_l = model.s_cmp[0] * m1 + model.s_cmp[1] * m2 + model.s_cmp[2] * m1 * m2 + model.s_cmp[3]
                pcmp = float(torch.sigmoid(cmp_l).item())

            if len(w1) == 0:
                psup = 0.0
            else:
                w1_c = F.normalize(w1 - e_m_t, dim=-1)
                w2_c = F.normalize(w2 - e_m_t, dim=-1)
                if abl_mode == "voice_mid":
                    v = torch.full((len(w1), 1), 0.5)
                elif abl_mode == "voice_active":
                    v = torch.zeros((len(w1), 1))
                else:
                    v = torch.sigmoid(model.w_v(ch_n) * 1.5).squeeze(-1).unsqueeze(-1)
                eh = F.normalize((1.0 - v) * w1_c + v * w2_c, dim=-1)
                eo = F.normalize(v * w1_c + (1.0 - v) * w2_c, dim=-1)
                s1, s2 = eh @ eq1, eo @ eq2
                cl = model.s_sup[0] * s1 + model.s_sup[1] * s2 + model.s_sup[2] * s1 * s2 + model.s_sup[3]
                agg_l = float(cl.mean().item()) if abl_mode == "mean_agg" else float(cl.max().item())
                psup = 1.0 / (1.0 + np.exp(-agg_l))
            probs = np.array([psup, (1.0 - psup) * pcmp, (1.0 - psup) * (1.0 - pcmp)])
            preds.append(probs)
    return np.stack(preds, axis=0)


def _qword_ctx_feats(words: list[str], dim: int = 1024, idf: np.ndarray | None = None) -> np.ndarray:
    """Classical char-ngram context representation per word in q: prev_word + cur_shape + next_word."""
    rows_tok = []
    n = len(words)
    for i, w in enumerate(words):
        prev_w = "<BOS>" if i == 0 else words[i - 1].lower()
        next_w = "<EOS>" if i == n - 1 else words[i + 1].lower()
        toks = [f"P_{prev_w}", f"N_{next_w}", f"W_{w.lower()}"]
        for tag, s in [("P", prev_w), ("N", next_w), ("W", w.lower())]:
            pad = f"<{s}>"
            for ng in (3, 4):
                if len(pad) >= ng:
                    toks.extend(f"{tag}{ng}_{pad[k:k+ng]}" for k in range(len(pad) - ng + 1))
        rows_tok.append(toks)
    mat = np.zeros((n, dim), dtype=np.float64)
    for r_i, toks in enumerate(rows_tok):
        for tok in toks:
            h = int.from_bytes(hashlib.blake2b(tok.encode("utf-8"), digest_size=8).digest(), "big")
            col = h % dim
            sign = 1.0 if ((h >> 63) & 1) == 0 else -1.0
            mat[r_i, col] += sign
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    return np.divide(mat, np.maximum(norms, 1e-12))


def _fit_and_eval_str_syntax(train05: list[dict], eval_sets: dict[str, list[dict]]) -> dict:
    """
    Structure-matched classical control (ZERO LFM3):
      - Same sentence & word endpoints as System C
      - Normalized exact word equality for entity matching & inventory completeness
      - Classical TF-IDF linear voice classifier (fit ONLY on TRAIN_05 active_02 vs passive_02 sentences)
      - Classical linear context q-slot pointer (fit ONLY on TRAIN_05 questions)
    """
    t0 = time.perf_counter()
    # 1. Fit classical voice detector on TRAIN_05 candidate sentences
    v_sents, v_lbls = [], []
    for r in train05:
        sel = w05.select_item_conditioned_05(r["observation_text"], r["question"])
        b = w05.build_prompt_with_sentence_spans(sel, r["question"])
        lbl = 1 if "passive" in r["view"] else 0
        for cs in b["cand_sentences"]:
            v_sents.append(cs)
            v_lbls.append(lbl)
    X_v_tr, idf_v = _hash_tfidf(v_sents, dim=1024)
    voice_cls = fit_linear_probe(X_v_tr, np.asarray(v_lbls, dtype=np.int64), c_reg=1.0)

    # 2. Fit classical query-word slot detector [non_ent, subj, obj] on TRAIN_05 questions
    q_feats, q_lbls = [], []
    for r in train05:
        words = [r["question"][a:b] for a, b in r05._word_spans(r["question"], 0, len(r["question"]))]
        subj, item = r["subject"], r["item"]
        q_feats.append(_qword_ctx_feats(words, dim=1024))
        for w in words:
            q_lbls.append(1 if w == subj else (2 if w == item else 0))
    X_q_tr = np.concatenate(q_feats, axis=0)
    qrole_cls = fit_linear_probe(X_q_tr, np.asarray(q_lbls, dtype=np.int64), c_reg=1.0)
    fit_sec = time.perf_counter() - t0
    params = int(voice_cls["parameters"] + qrole_cls["parameters"])

    out = {"parameters": params, "fit_seconds": fit_sec}
    for sname, rows in eval_sets.items():
        all_c_sents = []
        parsed = []
        for r in rows:
            mode = r.get("filter_mode", "ub09")
            sel = w06.select_item_conditioned_06(r["observation_text"], r["question"]) if mode == "ub09" else r["observation_text"]
            b = w05.build_prompt_with_sentence_spans(sel, r["question"])
            qwords = [r["question"][a:b_] for a, b_ in r05._word_spans(r["question"], 0, len(r["question"]))]
            iwords = [b["inv_sentence"][a:b_] for a, b_ in r05._word_spans(b["inv_sentence"], 0, len(b["inv_sentence"]))]
            c_endpoints = []
            for cs in b["cand_sentences"]:
                ws = r05._word_spans(cs, 0, len(cs))
                c_endpoints.append((cs[ws[0][0]:ws[0][1]].lower(), cs[ws[-1][0]:ws[-1][1]].lower()))
                all_c_sents.append(cs)
            parsed.append((r, b["cand_sentences"], c_endpoints, qwords, [w.lower() for w in iwords]))

        v_probs_all = np.zeros((0, 2))
        if all_c_sents:
            X_v_ev, _ = _hash_tfidf(all_c_sents, dim=1024, idf=idf_v)
            _, v_probs_all, _ = eval_linear_probe(voice_cls, X_v_ev)

        probs_out = []
        ptr = 0
        for r, csents, ceps, qwords, iwords_low in parsed:
            k = len(csents)
            qX = _qword_ctx_feats(qwords, dim=1024)
            _, qprobs, _ = eval_linear_probe(qrole_cls, qX)
            q_subj = qwords[int(np.argmax(qprobs[:, 1]))].lower()
            q_obj = qwords[int(np.argmax(qprobs[:, 2]))].lower()

            sup_hit = False
            for j in range(k):
                is_pas = v_probs_all[ptr + j, 1] >= 0.5
                h_str, o_str = (ceps[j][1], ceps[j][0]) if is_pas else ceps[j]
                if h_str == q_subj and o_str == q_obj:
                    sup_hit = True
            ptr += k
            closed = (q_subj in iwords_low) and (q_obj in iwords_low)
            p = np.array([1.0, 0.0, 0.0]) if sup_hit else (np.array([0.0, 1.0, 0.0]) if closed else np.array([0.0, 0.0, 1.0]))
            if r.get("operator_id") == "NOT":
                p = w03.apply_operator(p, "NOT")
            probs_out.append(p)
        out[sname] = np.stack(probs_out, axis=0)
    return out


def main():
    ensure_06_dirs()
    bundle_lfm = load_frozen_systemc()
    train05 = w05.build_05_train_matched()

    # Focused 06A subset + FF03 + FF02 for 06B attribution comparison
    ev06a_full = w06.generate_06a_prospective(n_families=60)
    keep06a_views = {
        "ladder06_active_k1", "ladder06_active_k5", "ladder06_active_k8", "ladder06_active_k10",
        "unseen06_guards_k1", "unseen06_guards_k5", "unseen06_guards_k8",
        "unseen06_steward_k1", "unseen06_steward_k5", "unseen06_steward_k8",
        "unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_lodged_k8",
        "unseen06_custody_k1", "unseen06_custody_k5",
        "filler06_inv_k8", "swap06_active_k8", "swap06_steward_k5",
    }
    ev06a_sub = [r for r in ev06a_full if r["view"] in keep06a_views]
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = []
    for r in ev02_raw:
        if r["view"] == "eval_unseen_passive_neg":
            cq = w03.compile_question(r["question"])
            ev02.append({**r, "view": "eval_unseen_passive_neg_ub07", "question": cq["raw_canonical_preserving_style"], "operator_id": cq["operator_id"]})
        else:
            ev02.append({**r, "operator_id": "IDENTITY"})

    all_rows = train05 + ev06a_sub + ev03 + ev02
    built_items = [
        w05.build_prompt_with_sentence_spans(
            w06.select_item_conditioned_06(r["observation_text"], r["question"]) if r.get("filter_mode", "ub09") == "ub09" else r["observation_text"],
            r["question"],
        )
        for r in all_rows
    ]
    unique_items, t2u, row_uids = [], {}, []
    for it in built_items:
        txt = it["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(it)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    vocab_sz = int(ext.model.embed_tokens.weight.shape[0])
    rand_tbl = _extract_rand_emb_table(vocab_sz, dim=int(ext.config["hidden_size"]), seed=999)
    feat_lfm, feat_rnd = _extract_with_optional_rand_emb(ext, unique_items, rand_tbl, batch_size=16)
    del ext
    torch.cuda.empty_cache()

    n_tr, n_06, n_03 = len(train05), len(ev06a_sub), len(ev03)
    u_tr = row_uids_arr[:n_tr]
    y_tr = np.asarray([r["label"] for r in train05], dtype=np.int64)
    refit_lfm_fast = _fit_factorized_vectorized(feat_lfm, u_tr, y_tr, seed=20261117)
    refit_rnd_l15 = _fit_factorized_vectorized(feat_rnd, u_tr, y_tr, seed=20261117)

    eval_slices = {
        "ev06a": (ev06a_sub, row_uids_arr[n_tr : n_tr + n_06]),
        "ev03": (ev03, row_uids_arr[n_tr + n_06 : n_tr + n_06 + n_03]),
        "ev02": (ev02, row_uids_arr[n_tr + n_06 + n_03 :]),
    }

    # Evaluate Refit_StrSyntax (classical structure-matched, zero LFM3)
    str_res = _fit_and_eval_str_syntax(train05, {"ev06a": ev06a_sub, "ev03": ev03, "ev02": ev02})

    def _score_probs(rows, probs_mat, groups_map=None):
        by_v = defaultdict(list)
        for i, r in enumerate(rows):
            by_v[r["view"]].append((r, probs_mat[i]))
        vm, pbv = {}, {}
        for vname, pairs in sorted(by_v.items()):
            vrows = [p[0] for p in pairs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            p_adj = np.stack([p[1] for p in pairs], axis=0)
            for k, r in enumerate(vrows):
                if r.get("operator_id") == "NOT":
                    p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
            preds = p_adj.argmax(axis=1)
            pbv[vname] = (vrows, vy, preds)
            cm = classification_metrics(vy, preds, 3)
            cm["false_supported_rate"] = r05._false_supported_rate(vy, preds)
            vm[vname] = cm
        if groups_map is None:
            return vm, pbv
        fs, gv = _family_summary_03(pbv, groups_map)
        return vm, fs, gv

    ev03_groups = {
        "fam_active_swap_and_rev": ["eval03_active_base", "eval03_active_swap_query", "eval03_active_rev_trap"],
        "fam_unseen_entrust_all": ["eval03_unseen_entrust", "eval03_unseen_entrust_swap_query", "eval03_unseen_entrust_rev_trap", "eval03_unseen_entrust_neg_ub07"],
    }
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": ["eval_active_rev_trap", "eval_active_swap_query", "eval_unseen_passive_rev_custody", "eval_unseen_passive_rev_ledger", "eval_unseen_passive_neg_ub07"],
    }

    systems_spec = [
        ("Frozen_FF05_SystemC", "frozen", lambda rows, u: eval_frozen_systemc(bundle_lfm, feat_lfm, u)[1]),
        ("FixedAbl_VoiceMid", "fixed_ablation", lambda rows, u: _eval_fixed_ablation(bundle_lfm, feat_lfm, u, "voice_mid")),
        ("FixedAbl_VoiceActive", "fixed_ablation", lambda rows, u: _eval_fixed_ablation(bundle_lfm, feat_lfm, u, "voice_active")),
        ("FixedAbl_UniformQSlots", "fixed_ablation", lambda rows, u: _eval_fixed_ablation(bundle_lfm, feat_lfm, u, "uniform_qslots")),
        ("FixedAbl_RandEmb_NoRefit", "fixed_ablation", lambda rows, u: eval_frozen_systemc(bundle_lfm, feat_rnd, u)[1]),
        ("FixedAbl_MeanAgg", "fixed_ablation", lambda rows, u: _eval_fixed_ablation(bundle_lfm, feat_lfm, u, "mean_agg")),
        ("FixedAbl_NoCompleteness", "fixed_ablation", lambda rows, u: _eval_fixed_ablation(bundle_lfm, feat_lfm, u, "no_completeness")),
        ("Refit_LFM3_VectorizedCheck", "refitted", lambda rows, u: eval_frozen_systemc(refit_lfm_fast, feat_lfm, u)[1]),
        ("Refit_RandEmb_L15", "refitted", lambda rows, u: eval_frozen_systemc(refit_rnd_l15, feat_rnd, u)[1]),
        ("Refit_StrSyntax", "refitted", None),
    ]

    fams06 = sorted({r["family_id"] for r in ev06a_sub})
    out_sys = {}
    fam_vecs = {}

    for sname, kind, fn in systems_spec:
        if sname == "Refit_StrSyntax":
            p06, p03, p02 = str_res["ev06a"], str_res["ev03"], str_res["ev02"]
            params = str_res["parameters"]
            fit_s = str_res["fit_seconds"]
        else:
            p06 = fn(*eval_slices["ev06a"])
            p03 = fn(*eval_slices["ev03"])
            p02 = fn(*eval_slices["ev02"])
            if sname == "Refit_RandEmb_L15":
                params, fit_s = refit_rnd_l15["parameters"], refit_rnd_l15["fit_seconds"]
            elif sname == "Refit_LFM3_VectorizedCheck":
                params, fit_s = refit_lfm_fast["parameters"], refit_lfm_fast["fit_seconds"]
            else:
                params, fit_s = bundle_lfm["parameters"], 0.0

        v06, pbv06 = _score_probs(ev06a_sub, p06)
        v03, f03, g03 = _score_probs(ev03, p03, ev03_groups)
        v02, f02, g02 = _score_probs(ev02, p02, ev02_groups)

        def _fv(vlist):
            return [int(all(int(pbv06[v][1][i] == pbv06[v][2][i]) for v in vlist for i, r in enumerate(pbv06[v][0]) if r["family_id"] == f)) for f in fams06]

        fv = {
            "act_k1_5_8_10": _fv(["ladder06_active_k1", "ladder06_active_k5", "ladder06_active_k8", "ladder06_active_k10"]),
            "steward_all": _fv(["unseen06_steward_k1", "unseen06_steward_k5", "unseen06_steward_k8"]),
            "lodged_all": _fv(["unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_lodged_k8"]),
            "guards_all": _fv(["unseen06_guards_k1", "unseen06_guards_k5", "unseen06_guards_k8"]),
            "custody06_all": _fv(["unseen06_custody_k1", "unseen06_custody_k5"]),
            "ff03_full": g03["fam_full"],
            "ff02_full": g02["fam_full"],
        }
        fam_vecs[sname] = fv
        out_sys[sname] = {
            "kind": kind,
            "parameters": params,
            "fit_seconds": fit_s,
            "ev06a_views": v06,
            "ev06a_fam": {k: int(sum(v)) for k, v in fv.items() if k not in ("ff03_full", "ff02_full")},
            "ff03_family": f03,
            "ff02_family": f02,
            "ff03_views": v03,
            "ff02_views": v02,
        }

    paired_vs_frozen = {
        sname: {k: paired_family_bootstrap(fam_vecs["Frozen_FF05_SystemC"][k], fam_vecs[sname][k]) for k in fam_vecs[sname]}
        for sname in fam_vecs
        if sname != "Frozen_FF05_SystemC"
    }

    write_json(
        ARTIFACTS_DIR / "results_06b.json",
        {"systems": out_sys, "paired_bootstrap_frozen_minus_alt": paired_vs_frozen},
    )

    print("\n=== FF-LFM3-06 PHASE 06B: ATTRIBUTION & ABLATIONS ===")
    for sname, _, _ in systems_spec:
        s = out_sys[sname]
        v = s["ev06a_views"]
        print(
            f"  {sname:26s} [{s['kind']:14s}] p={s['parameters']:6d} | act_k8={v['ladder06_active_k8']['accuracy']:5.1%} "
            f"k10={v['ladder06_active_k10']['accuracy']:5.1%} stew5={v['unseen06_steward_k5']['accuracy']:5.1%} "
            f"lodg5={v['unseen06_lodged_k5']['accuracy']:5.1%} grd5={v['unseen06_guards_k5']['accuracy']:5.1%} "
            f"cust5={v['unseen06_custody_k5']['accuracy']:5.1%} | FF03={s['ff03_family']['fam_full']:2d}/80 FF02={s['ff02_family']['fam_full']:2d}/80"
        )
    print("RESULTS_06B_WRITTEN")


if __name__ == "__main__":
    main()
