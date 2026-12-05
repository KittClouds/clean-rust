"""Phase 06C: Positional and Grammatical Role-Coordinate Stress on Frozen System C."""
from collections import defaultdict

import numpy as np
import torch
import torch.nn.functional as F

from common06 import ARTIFACTS_DIR, LFM3Extractor, ensure_06_dirs, write_json
from run_04ab import _eval_view
import run_05bc as r05
from step06a_frozen_replication import load_frozen_systemc
import worlds_05 as w05
import worlds_06 as w06


def main():
    ensure_06_dirs()
    bundle = load_frozen_systemc()
    ev06c = w06.generate_06c_role_stress(n_families=60)

    built_items = [
        w05.build_prompt_with_sentence_spans(
            w06.select_item_conditioned_06(r["observation_text"], r["question"]),
            r["question"],
        )
        for r in ev06c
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
    # Also extract per-word embeddings for every word inside each candidate sentence to measure true role-binding!
    tokenized = [ext.tokenize_with_offsets(it["text"]) for it in unique_items]
    lengths = [len(ids) for ids, _, _ in tokenized]
    by_len = defaultdict(list)
    for i, L in enumerate(lengths):
        by_len[L].append(i)

    n = len(unique_items)
    hidden = int(ext.config["hidden_size"])
    cand_word_embs = [None] * n  # list of list of (n_words, hidden)
    c_w1_l, c_w2_l, c_l15_l, q_e_l, q_l15_l, inv_e_l = [None] * n, [None] * n, [None] * n, [None] * n, [None] * n, [None] * n

    for L in sorted(by_len):
        idxs = by_len[L]
        for pos in range(0, len(idxs), 16):
            chunk = idxs[pos : pos + 16]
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
                _, offs, spec = tokenized[row_i]
                e_arr, h_arr = emb_b[b_i], l15_b[b_i]

                def _wm(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    v = e_arr[m].mean(axis=0)
                    return v / (np.linalg.norm(v) + 1e-8)

                def _hm(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    return h_arr[m].mean(axis=0)

                nc = it["n_candidates"]
                w1s, w2s, chs, cw_all = [], [], [], []
                for j in range(nc):
                    cs, ce = spans[f"c{j}"]
                    ws = r05._word_spans(txt, cs, ce)
                    w_vecs = np.stack([_wm(*w) for w in ws])
                    cw_all.append(w_vecs)
                    w1s.append(w_vecs[0])
                    w2s.append(w_vecs[-1])
                    chs.append(_hm(cs, ce))
                cand_word_embs[row_i] = cw_all
                c_w1_l[row_i] = np.stack(w1s)
                c_w2_l[row_i] = np.stack(w2s)
                c_l15_l[row_i] = np.stack(chs)
                qs, qe = spans["q"]
                qws = r05._word_spans(txt, qs, qe)
                q_e_l[row_i] = np.stack([_wm(*w) for w in qws])
                q_l15_l[row_i] = np.stack([_hm(*w) for w in qws])
                ivs, ive = spans["inv"]
                iws = r05._word_spans(txt, ivs, ive)
                inv_e_l[row_i] = np.stack([_wm(*w) for w in iws])
            del emb_b, l15_b

    del ext
    torch.cuda.empty_cache()

    model = bundle["model"]
    c_m, c_s, q_m, q_s = bundle["c_m"], bundle["c_s"], bundle["q_m"], bundle["q_s"]
    e_m_t = torch.as_tensor(bundle["e_m"], dtype=torch.float32)
    sb = bundle["sym_bias_eval"]

    # Evaluate both 3-way predictions AND independent role-binding accuracy
    by_view = defaultdict(list)
    for row_idx, r in enumerate(ev06c):
        u = int(row_uids_arr[row_idx])
        it = unique_items[u]
        txt = it["text"]
        cq = w06.compile_question_06(r["question"])
        qwords = [txt[a:b] for a, b in r05._word_spans(txt, *it["spans"]["q"])]

        with torch.inference_mode():
            w1 = torch.as_tensor(c_w1_l[u], dtype=torch.float32)
            w2 = torch.as_tensor(c_w2_l[u], dtype=torch.float32)
            ch_n = torch.as_tensor((c_l15_l[u] - c_m) / c_s, dtype=torch.float32)
            inv_c = F.normalize(torch.as_tensor(inv_e_l[u], dtype=torch.float32) - e_m_t, dim=-1)
            qe_c = F.normalize(torch.as_tensor(q_e_l[u], dtype=torch.float32) - e_m_t, dim=-1)
            qh_n = torch.as_tensor((q_l15_l[u] - q_m) / q_s, dtype=torch.float32)
            m = qh_n.shape[0]
            pos = torch.linspace(-1.0, 1.0, m)
            a1 = F.softmax((model.w_q1(qh_n).squeeze(-1) - sb * pos) / 0.3, dim=0)
            a2 = F.softmax((model.w_q2(qh_n).squeeze(-1) + sb * pos) / 0.3, dim=0)
            eq1 = F.normalize((a1.unsqueeze(-1) * qe_c).sum(dim=0), dim=-1)
            eq2 = F.normalize((a2.unsqueeze(-1) * qe_c).sum(dim=0), dim=-1)

            m1, m2 = (inv_c @ eq1).max(), (inv_c @ eq2).max()
            pcmp = float(torch.sigmoid(model.s_cmp[0] * m1 + model.s_cmp[1] * m2 + model.s_cmp[2] * m1 * m2 + model.s_cmp[3]).item())

            w1_c, w2_c = F.normalize(w1 - e_m_t, dim=-1), F.normalize(w2 - e_m_t, dim=-1)
            v = torch.sigmoid(model.w_v(ch_n) * 1.5).squeeze(-1)
            v_col = v.unsqueeze(-1)
            eh = F.normalize((1.0 - v_col) * w1_c + v_col * w2_c, dim=-1)
            eo = F.normalize(v_col * w1_c + (1.0 - v_col) * w2_c, dim=-1)
            s1, s2 = eh @ eq1, eo @ eq2
            cl = model.s_sup[0] * s1 + model.s_sup[1] * s2 + model.s_sup[2] * s1 * s2 + model.s_sup[3]
            psup = 1.0 / (1.0 + np.exp(-float(cl.max().item())))

            q_subj_ok = int(qwords[int(torch.argmax(a1).item())] == cq["subject"])
            q_obj_ok = int(qwords[int(torch.argmax(a2).item())] == cq["item"])

            voice_hits, hold_hits, held_hits = [], [], []
            true_pas = int(r["voice_kind"] == "passive")
            for j, cs in enumerate(it["cand_sentences"]):
                true_h, true_o = w06.extract_ground_truth_holds_role(cs)
                cws = [cs[a:b] for a, b in r05._word_spans(cs, 0, len(cs))]
                c_all_c = F.normalize(torch.as_tensor(cand_word_embs[u][j], dtype=torch.float32) - e_m_t, dim=-1)
                pred_h_word = cws[int(torch.argmax(c_all_c @ eh[j]).item())]
                pred_o_word = cws[int(torch.argmax(c_all_c @ eo[j]).item())]
                hold_hits.append(int(pred_h_word == true_h))
                held_hits.append(int(pred_o_word == true_o))
                voice_hits.append(int((float(v[j].item()) >= 0.5) == true_pas))

        pred = int(np.argmax([psup, (1.0 - psup) * pcmp, (1.0 - psup) * (1.0 - pcmp)]))
        by_view[r["view"]].append((r, pred, lengths[u], q_subj_ok, q_obj_ok, np.mean(voice_hits), np.mean(hold_hits), np.mean(held_hits)))

    stress_out = {}
    for vname, entries in sorted(by_view.items()):
        vy = np.asarray([e[0]["label"] for e in entries], dtype=np.int64)
        vp = np.asarray([e[1] for e in entries], dtype=np.int64)
        m = _eval_view(vy, vp, [e[2] for e in entries])
        m["false_supported_rate"] = r05._false_supported_rate(vy, vp)
        m["role_binding"] = {
            "q_subj_acc": float(np.mean([e[3] for e in entries])),
            "q_obj_acc": float(np.mean([e[4] for e in entries])),
            "cand_voice_acc": float(np.mean([e[5] for e in entries])),
            "cand_holder_bind_acc": float(np.mean([e[6] for e in entries])),
            "cand_held_bind_acc": float(np.mean([e[7] for e in entries])),
        }
        stress_out[vname] = m

    write_json(ARTIFACTS_DIR / "results_06c.json", {"stress_views": stress_out})

    print("\n=== FF-LFM3-06 PHASE 06C: POSITIONAL & GRAMMATICAL ROLE STRESS (FROZEN SYSTEM C) ===")
    for vname, m in stress_out.items():
        pc = m["per_class"]
        rb = m["role_binding"]
        print(
            f"  {vname:24s} | acc={m['accuracy']:6.1%} (SUP={pc['SUPPORTED']['acc']:5.1%} CONT={pc['CONTRADICTED']['acc']:5.1%} UNK={pc['UNKNOWN']['acc']:5.1%}) | "
            f"qS={rb['q_subj_acc']:5.1%} qO={rb['q_obj_acc']:5.1%} voice={rb['cand_voice_acc']:5.1%} holder={rb['cand_holder_bind_acc']:5.1%} held={rb['cand_held_bind_acc']:5.1%}"
        )
    print("RESULTS_06C_WRITTEN")


if __name__ == "__main__":
    main()
