"""Phase B & C: Minimal Architectural Comparison (Global Linear vs Global MLP vs Factorized Arbitration)."""
from collections import Counter, defaultdict
import gc
import time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from common05 import (
    ARTIFACTS_DIR,
    LFM3Extractor,
    classification_metrics,
    ensure_05_dirs,
    eval_linear_probe,
    fit_linear_probe,
    paired_family_bootstrap,
    write_json,
)
from run_03 import _family_summary as _family_summary_03, _hash_tfidf
from run_04ab import _eval_view, _paired_preservation, _paired_truth_change
import worlds_02 as w02
import worlds_03 as w03
import worlds_05 as w05


def _auroc(y_bin: np.ndarray, scores: np.ndarray) -> float | None:
    pos = scores[y_bin == 1]
    neg = scores[y_bin == 0]
    if len(pos) == 0 or len(neg) == 0:
        return None
    diff = pos[:, None] - neg[None, :]
    return float((np.sum(diff > 0) + 0.5 * np.sum(diff == 0)) / (len(pos) * len(neg)))


def _word_spans(text: str, cs: int, ce: int) -> list[tuple[int, int]]:
    """Pure punctuation/whitespace word-boundary splitter (zero grammar regexes)."""
    sub = text[cs:ce]
    out = []
    i = 0
    while i < len(sub):
        while i < len(sub) and sub[i] in " ,.:;?":
            i += 1
        if i >= len(sub):
            break
        j = i
        while j < len(sub) and sub[j] not in " ,.:;?":
            j += 1
        out.append((cs + i, cs + j))
        i = j
    return out


def _extract_single_forward(ext: LFM3Extractor, unique_items: list[dict], batch_size: int = 16) -> dict:
    """
    ONE frozen LFM3 forward pass over unique prompts (exact-length batching, zero padding),
    extracting:
      - L14_conv@final & L15_global@qspan for Systems A & B
      - Per-sentence word-endpoint embeddings, sentence L15_global means, inv word embeddings,
        and question word (emb, L15_global) vectors for System C.
    """
    n = len(unique_items)
    hidden = int(ext.config["hidden_size"])
    tokenized = [ext.tokenize_with_offsets(it["text"]) for it in unique_items]
    lengths = [len(ids) for ids, _, _ in tokenized]
    assert max(lengths) <= 1024, f"Max tokens {max(lengths)} > 1024"

    by_len = defaultdict(list)
    for i, L in enumerate(lengths):
        by_len[L].append(i)

    l14_final = np.empty((n, hidden), dtype=np.float32)
    l15_q = np.empty((n, hidden), dtype=np.float32)
    c_w1_list: list[np.ndarray] = [None] * n  # type: ignore
    c_w2_list: list[np.ndarray] = [None] * n  # type: ignore
    c_l15_list: list[np.ndarray] = [None] * n  # type: ignore
    q_embs_list: list[np.ndarray] = [None] * n  # type: ignore
    q_l15_list: list[np.ndarray] = [None] * n  # type: ignore
    inv_embs_list: list[np.ndarray] = [None] * n  # type: ignore

    if ext.device == "cuda":
        torch.cuda.reset_peak_memory_stats()
        torch.cuda.synchronize()
    t0 = time.perf_counter()

    for L in sorted(by_len):
        idxs = by_len[L]
        for pos in range(0, len(idxs), batch_size):
            chunk = idxs[pos : pos + batch_size]
            batch_ids = [tokenized[i][0] for i in chunk]
            cap = ext._run_batch(batch_ids)
            with torch.inference_mode():
                ids_t = torch.tensor(batch_ids, dtype=torch.long, device=ext.device)
                emb_b = ext.model.embed_tokens(ids_t).float().cpu().numpy()
            l14_b = cap["L14_conv"].float().cpu().numpy()
            l15_b = cap["L15_global"].float().cpu().numpy()
            del cap, ids_t

            for b_i, row_i in enumerate(chunk):
                it = unique_items[row_i]
                txt = it["text"]
                spans = it["spans"]
                _, offs, spec = tokenized[row_i]
                e_arr = emb_b[b_i]
                h14 = l14_b[b_i]
                h15 = l15_b[b_i]

                l14_final[row_i] = h14[-1]
                qs, qe = spans["q"]
                qm = ext.span_token_mask(offs, spec, qs, qe)
                l15_q[row_i] = h15[qm].mean(axis=0)

                def _wemb(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    v = e_arr[m].mean(axis=0)
                    return v / (np.linalg.norm(v) + 1e-8)

                def _hl15(ws, we):
                    m = ext.span_token_mask(offs, spec, ws, we)
                    return h15[m].mean(axis=0)

                nc = it["n_candidates"]
                if nc == 0:
                    c_w1_list[row_i] = np.zeros((0, hidden), dtype=np.float32)
                    c_w2_list[row_i] = np.zeros((0, hidden), dtype=np.float32)
                    c_l15_list[row_i] = np.zeros((0, hidden), dtype=np.float32)
                else:
                    w1s, w2s, chs = [], [], []
                    for j in range(nc):
                        cs, ce = spans[f"c{j}"]
                        ws = _word_spans(txt, cs, ce)
                        w1s.append(_wemb(*ws[0]))
                        w2s.append(_wemb(*ws[-1]))
                        chs.append(_hl15(cs, ce))
                    c_w1_list[row_i] = np.stack(w1s, axis=0)
                    c_w2_list[row_i] = np.stack(w2s, axis=0)
                    c_l15_list[row_i] = np.stack(chs, axis=0)

                qws = _word_spans(txt, qs, qe)
                q_embs_list[row_i] = np.stack([_wemb(*w) for w in qws], axis=0)
                q_l15_list[row_i] = np.stack([_hl15(*w) for w in qws], axis=0)

                ivs, ive = spans["inv"]
                iws = _word_spans(txt, ivs, ive)
                inv_embs_list[row_i] = np.stack([_wemb(*w) for w in iws], axis=0)

            del emb_b, l14_b, l15_b

    if ext.device == "cuda":
        torch.cuda.synchronize()
    elapsed = time.perf_counter() - t0
    peak_vram = int(torch.cuda.max_memory_allocated()) if ext.device == "cuda" else 0
    gc.collect()

    return {
        "l14_final": l14_final,
        "l15_q": l15_q,
        "c_w1": c_w1_list,
        "c_w2": c_w2_list,
        "c_l15": c_l15_list,
        "q_embs": q_embs_list,
        "q_l15": q_l15_list,
        "inv_embs": inv_embs_list,
        "tok_lens": lengths,
        "extract_seconds": elapsed,
        "peak_cuda_bytes": peak_vram,
    }


def _fit_global_mlp(X_tr: np.ndarray, y_tr: np.ndarray, hidden_dim: int = 64, seed: int = 20261117) -> dict:
    t0 = time.perf_counter()
    torch.manual_seed(seed)
    Xf = X_tr.astype(np.float32)
    mean = Xf.mean(axis=0)
    std = np.maximum(Xf.std(axis=0), 1e-5)
    Xn = torch.as_tensor((Xf - mean) / std, dtype=torch.float32)
    yy = torch.as_tensor(y_tr, dtype=torch.long)

    net = nn.Sequential(
        nn.Linear(X_tr.shape[1], hidden_dim),
        nn.ReLU(),
        nn.Linear(hidden_dim, 3),
    )
    opt = torch.optim.AdamW(net.parameters(), lr=2e-3, weight_decay=0.05)
    for _ in range(350):
        opt.zero_grad()
        F.cross_entropy(net(Xn), yy).backward()
        opt.step()
    net.eval()
    return {
        "net": net,
        "mean": mean,
        "std": std,
        "parameters": int(sum(p.numel() for p in net.parameters())),
        "fit_seconds": time.perf_counter() - t0,
    }


def _eval_global_mlp(bundle: dict, X: np.ndarray) -> tuple[np.ndarray, np.ndarray, float]:
    t0 = time.perf_counter()
    Xn = torch.as_tensor((X.astype(np.float32) - bundle["mean"]) / bundle["std"], dtype=torch.float32)
    with torch.inference_mode():
        probs = F.softmax(bundle["net"](Xn), dim=-1).numpy()
    return probs.argmax(axis=1), probs, time.perf_counter() - t0


class _FactorizedArbiter(nn.Module):
    """
    6,155-param role-routing & residual-cosine factorized arbiter:
      - w_v: sentence-level active/passive voice router (2049 params)
      - w_q1, w_q2: query-slot role pointers over question words (4098 params)
      - s_sup, s_cmp: 4-param conjunction scorers over (s1, s2, s1*s2, 1)
    Trained purely on world-level labels y in {0, 1, 2} (zero candidate/voice/role labels).
    """

    def __init__(self, hidden: int = 2048):
        super().__init__()
        self.w_v = nn.Linear(hidden, 1)
        self.w_q1 = nn.Linear(hidden, 1)
        self.w_q2 = nn.Linear(hidden, 1)
        self.s_sup = nn.Parameter(torch.tensor([2.0, 2.0, 10.0, -5.0]))
        self.s_cmp = nn.Parameter(torch.tensor([2.0, 2.0, 10.0, -5.0]))

    def forward_one(self, w1, w2, ch_n, inv_e, q_e, qh_n, e_m_t, sym_bias: float = 0.2):
        m = qh_n.shape[0]
        pos = torch.linspace(-1.0, 1.0, m, device=qh_n.device)
        a1 = F.softmax((self.w_q1(qh_n).squeeze(-1) - sym_bias * pos) / 0.3, dim=0)
        a2 = F.softmax((self.w_q2(qh_n).squeeze(-1) + sym_bias * pos) / 0.3, dim=0)
        qe_c = F.normalize(q_e - e_m_t, dim=-1)
        inv_c = F.normalize(inv_e - e_m_t, dim=-1)
        eq1 = F.normalize((a1.unsqueeze(-1) * qe_c).sum(dim=0), dim=-1)
        eq2 = F.normalize((a2.unsqueeze(-1) * qe_c).sum(dim=0), dim=-1)

        m1 = (inv_c @ eq1).max()
        m2 = (inv_c @ eq2).max()
        cmp_logit = self.s_cmp[0] * m1 + self.s_cmp[1] * m2 + self.s_cmp[2] * m1 * m2 + self.s_cmp[3]

        if len(w1) == 0:
            return torch.zeros((0,), device=qh_n.device), cmp_logit, (a1 * a2).sum()

        w1_c = F.normalize(w1 - e_m_t, dim=-1)
        w2_c = F.normalize(w2 - e_m_t, dim=-1)
        v = torch.sigmoid(self.w_v(ch_n) * 1.5).squeeze(-1).unsqueeze(-1)
        eh = F.normalize((1.0 - v) * w1_c + v * w2_c, dim=-1)
        eo = F.normalize(v * w1_c + (1.0 - v) * w2_c, dim=-1)
        s1 = eh @ eq1
        s2 = eo @ eq2
        cand_logits = self.s_sup[0] * s1 + self.s_sup[1] * s2 + self.s_sup[2] * s1 * s2 + self.s_sup[3]
        return cand_logits, cmp_logit, (a1 * a2).sum()


def _fit_factorized(feat: dict, u_tr: np.ndarray, y_tr: np.ndarray, seed: int = 20261117) -> dict:
    t0 = time.perf_counter()
    torch.manual_seed(seed)
    c_cat = np.concatenate([feat["c_l15"][u] for u in u_tr if len(feat["c_l15"][u]) > 0], axis=0)
    c_m, c_s = c_cat.mean(axis=0), np.maximum(c_cat.std(axis=0), 1e-5)
    q_cat = np.concatenate([feat["q_l15"][u] for u in u_tr], axis=0)
    q_m, q_s = q_cat.mean(axis=0), np.maximum(q_cat.std(axis=0), 1e-5)
    e_m = np.concatenate([feat["q_embs"][u] for u in u_tr], axis=0).mean(axis=0)
    e_m_t = torch.as_tensor(e_m, dtype=torch.float32)

    tr_tensors = []
    for u, lbl in zip(u_tr, y_tr):
        w1 = torch.as_tensor(feat["c_w1"][u], dtype=torch.float32)
        w2 = torch.as_tensor(feat["c_w2"][u], dtype=torch.float32)
        ch = torch.as_tensor((feat["c_l15"][u] - c_m) / c_s, dtype=torch.float32) if len(w1) else torch.zeros((0, len(c_m)), dtype=torch.float32)
        inv_e = torch.as_tensor(feat["inv_embs"][u], dtype=torch.float32)
        q_e = torch.as_tensor(feat["q_embs"][u], dtype=torch.float32)
        qh = torch.as_tensor((feat["q_l15"][u] - q_m) / q_s, dtype=torch.float32)
        tr_tensors.append((int(lbl), w1, w2, ch, inv_e, q_e, qh))

    model = _FactorizedArbiter(hidden=len(c_m))
    opt = torch.optim.AdamW(
        [
            {"params": model.w_v.parameters(), "weight_decay": 0.05, "lr": 3e-2},
            {"params": list(model.w_q1.parameters()) + list(model.w_q2.parameters()), "weight_decay": 0.1, "lr": 3e-2},
            {"params": [model.s_sup, model.s_cmp], "weight_decay": 0.0, "lr": 5e-2},
        ]
    )
    n_ep = 220
    n_tr = float(len(tr_tensors))

    for ep in range(n_ep):
        sym_bias = max(0.05, 1.2 * (1.0 - ep / 80.0))
        opt.zero_grad()
        loss = torch.tensor(0.0)
        for lbl, w1, w2, ch, inv_e, q_e, qh in tr_tensors:
            cl, cmp_l, ov = model.forward_one(w1, w2, ch, inv_e, q_e, qh, e_m_t, sym_bias=sym_bias)
            if len(cl) > 0:
                mx = cl.max()
                if lbl == 0:
                    loss = loss + F.binary_cross_entropy_with_logits(mx, torch.tensor(1.0))
                else:
                    loss = loss + 0.5 * F.binary_cross_entropy_with_logits(mx, torch.tensor(0.0)) + 0.5 * F.binary_cross_entropy_with_logits(cl, torch.zeros_like(cl)).mean()
            if lbl in (1, 2):
                loss = loss + F.binary_cross_entropy_with_logits(cmp_l, torch.tensor(1.0 if lbl == 1 else 0.0))
            loss = loss + 0.5 * ov
        (loss / n_tr).backward()
        opt.step()
    model.eval()

    return {
        "model": model,
        "c_m": c_m,
        "c_s": c_s,
        "q_m": q_m,
        "q_s": q_s,
        "e_m": e_m,
        "parameters": int(sum(p.numel() for p in model.parameters())),
        "fit_seconds": time.perf_counter() - t0,
    }


def _eval_factorized(bundle: dict, feat: dict, u_idxs: np.ndarray) -> tuple[np.ndarray, np.ndarray, dict, float]:
    t0 = time.perf_counter()
    model = bundle["model"]
    c_m, c_s, q_m, q_s = bundle["c_m"], bundle["c_s"], bundle["q_m"], bundle["q_s"]
    e_m_t = torch.as_tensor(bundle["e_m"], dtype=torch.float32)
    n = len(u_idxs)
    p_sup = np.zeros(n, dtype=np.float64)
    p_closed = np.zeros(n, dtype=np.float64)
    cand_logits_list: list[np.ndarray] = []

    with torch.inference_mode():
        for i, u in enumerate(u_idxs):
            w1 = torch.as_tensor(feat["c_w1"][u], dtype=torch.float32)
            w2 = torch.as_tensor(feat["c_w2"][u], dtype=torch.float32)
            ch = torch.as_tensor((feat["c_l15"][u] - c_m) / c_s, dtype=torch.float32) if len(w1) else torch.zeros((0, len(c_m)), dtype=torch.float32)
            inv_e = torch.as_tensor(feat["inv_embs"][u], dtype=torch.float32)
            q_e = torch.as_tensor(feat["q_embs"][u], dtype=torch.float32)
            qh = torch.as_tensor((feat["q_l15"][u] - q_m) / q_s, dtype=torch.float32)
            cl, cmp_l, _ = model.forward_one(w1, w2, ch, inv_e, q_e, qh, e_m_t, sym_bias=0.05)
            p_closed[i] = float(torch.sigmoid(cmp_l).item())
            if len(cl) > 0:
                arr = cl.numpy().astype(np.float64)
                cand_logits_list.append(arr)
                p_sup[i] = 1.0 / (1.0 + np.exp(-float(np.max(arr))))
            else:
                cand_logits_list.append(np.zeros((0,), dtype=np.float64))

    probs = np.stack([p_sup, (1.0 - p_sup) * p_closed, (1.0 - p_sup) * (1.0 - p_closed)], axis=1)
    return probs.argmax(axis=1), probs, {"p_sup": p_sup, "p_closed": p_closed, "cand_logits": cand_logits_list}, time.perf_counter() - t0


def _false_supported_rate(y_true: np.ndarray, y_pred: np.ndarray) -> float | None:
    ns = (y_true == 1) | (y_true == 2)
    if not ns.any():
        return None
    return float(np.mean(y_pred[ns] == 0))


def main():
    ensure_05_dirs()
    train05 = w05.build_05_train_matched()
    ev05 = w05.generate_05c_eval(n_families=60)
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = []
    for r in ev02_raw:
        if r["view"] == "eval_unseen_passive_neg":
            cq = w03.compile_question(r["question"])
            ev02.append({**r, "view": "eval_unseen_passive_neg_ub07", "question": cq["raw_canonical_preserving_style"], "operator_id": cq["operator_id"]})
        else:
            ev02.append({**r, "operator_id": "IDENTITY"})

    all_rows = train05 + ev05 + ev03 + ev02
    n_tr, n_05, n_03 = len(train05), len(ev05), len(ev03)

    prompts, built_items, cand_sents_all = [], [], []
    for r in all_rows:
        mode = r.get("filter_mode", "ub09")
        sel_obs = w05.select_item_conditioned_05(r["observation_text"], r["question"]) if mode == "ub09" else r["observation_text"]
        built = w05.build_prompt_with_sentence_spans(sel_obs, r["question"])
        prompts.append(built["text"])
        built_items.append(built)
        cand_sents_all.append(built["cand_sentences"])

    unique_items, t2u, row_uids = [], {}, []
    for built in built_items:
        txt = built["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(built)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    feat = _extract_single_forward(ext, unique_items, batch_size=16)
    del ext
    torch.cuda.empty_cache()
    print(
        f"EXTRACTED_05BC unique={len(unique_items)} total_rows={len(all_rows)} "
        f"sec={feat['extract_seconds']:.2f} max_tok={max(feat['tok_lens'])} peak_vram_gb={feat['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    tr_idx = list(range(0, n_tr))
    ev05_views, ev03_views, ev02_views = defaultdict(list), defaultdict(list), defaultdict(list)
    for i in range(n_tr, n_tr + n_05):
        ev05_views[all_rows[i]["view"]].append(i)
    for i in range(n_tr + n_05, n_tr + n_05 + n_03):
        ev03_views[all_rows[i]["view"]].append(i)
    for i in range(n_tr + n_05 + n_03, len(all_rows)):
        ev02_views[all_rows[i]["view"]].append(i)

    def _global_x(idxs):
        u = row_uids_arr[idxs]
        return np.concatenate([feat["l14_final"][u], feat["l15_q"][u]], axis=1)

    y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
    X_tr_g = _global_x(tr_idx)
    u_tr = row_uids_arr[tr_idx]

    t_a = time.perf_counter()
    sys_a = fit_linear_probe(X_tr_g, y_tr, c_reg=1.0)
    sys_a["wall_fit_sec"] = time.perf_counter() - t_a
    sys_b = _fit_global_mlp(X_tr_g, y_tr, hidden_dim=64, seed=20261117)
    sys_c = _fit_factorized(feat, u_tr, y_tr, seed=20261117)

    tr_exposure = {
        "rows": len(tr_idx),
        "unique_prompts": len({row_uids_arr[i] for i in tr_idx}),
        "by_label": [int(np.sum(y_tr == c)) for c in range(3)],
        "by_view": dict(Counter(all_rows[i]["view"] for i in tr_idx)),
        "by_k_bucket": dict(Counter(all_rows[i]["k_size_bucket"] for i in tr_idx)),
        "by_slice": dict(Counter(all_rows[i]["train_slice"] for i in tr_idx)),
    }

    ev03_groups = {
        "fam_active_swap_and_rev": ["eval03_active_base", "eval03_active_swap_query", "eval03_active_rev_trap"],
        "fam_unseen_entrust_all": [
            "eval03_unseen_entrust", "eval03_unseen_entrust_swap_query",
            "eval03_unseen_entrust_rev_trap", "eval03_unseen_entrust_neg_ub07",
        ],
    }
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": [
            "eval_active_rev_trap", "eval_active_swap_query",
            "eval_unseen_passive_rev_custody", "eval_unseen_passive_rev_ledger", "eval_unseen_passive_neg_ub07",
        ],
    }

    fams05 = sorted({r["family_id"] for r in ev05})
    systems_out, fam_vecs = {}, {}

    for sys_name in ("SystemA_GlobalLinear", "SystemB_GlobalMLP", "SystemC_Factorized"):
        def _predict_idxs(idxs):
            u = row_uids_arr[idxs]
            t0 = time.perf_counter()
            if sys_name == "SystemA_GlobalLinear":
                preds, probs, _ = eval_linear_probe(sys_a, _global_x(idxs))
                aux = None
            elif sys_name == "SystemB_GlobalMLP":
                preds, probs, _ = _eval_global_mlp(sys_b, _global_x(idxs))
                aux = None
            else:
                preds, probs, aux, _ = _eval_factorized(sys_c, feat, u)
            return preds, probs, aux, time.perf_counter() - t0

        v05, pbv05, c_aux_by_v = {}, {}, {}
        inf_sec_05 = 0.0
        for vname, idxs in sorted(ev05_views.items()):
            vrows = [all_rows[idx] for idx in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            preds, probs, aux, dt = _predict_idxs(idxs)
            inf_sec_05 += dt
            v_toks = [feat["tok_lens"][row_uids_arr[idx]] for idx in idxs]
            m = _eval_view(vy, preds, v_toks)
            m["false_supported_rate"] = _false_supported_rate(vy, preds)
            v05[vname] = m
            pbv05[vname] = (vrows, vy, preds)
            if aux is not None:
                c_aux_by_v[vname] = (vrows, vy, preds, probs, aux, idxs)

        preserving = {}
        for vname in (
            "ladder_active_k2", "ladder_active_k3", "ladder_active_k4", "ladder_active_k5", "ladder_active_k8",
            "ov_subj_only_k5", "ov_obj_only_k5", "ov_unrelated_ub09_k5", "ov_unrelated_raw_k5", "filler_inv_k8",
        ):
            preserving[f"from_act_k1_to_{vname}"] = _paired_preservation(*pbv05["ladder_active_k1"], *pbv05[vname])
        for vname in ("ladder_entrust_k3", "ladder_entrust_k4", "ladder_entrust_k5", "ladder_entrust_k8"):
            preserving[f"from_ent_k1_to_{vname}"] = _paired_preservation(*pbv05["ladder_entrust_k1"], *pbv05[vname])

        changing = {
            "low_unk_to_sup": _paired_truth_change(*pbv05["mc_base_unk_low"], *pbv05["mc_unk_to_sup_low"]),
            "low_unk_to_cont": _paired_truth_change(*pbv05["mc_base_unk_low"], *pbv05["mc_unk_to_cont_low"]),
            "high_unk_to_sup": _paired_truth_change(*pbv05["mc_base_unk_high"], *pbv05["mc_unk_to_sup_high"]),
            "high_unk_to_cont": _paired_truth_change(*pbv05["mc_base_unk_high"], *pbv05["mc_unk_to_cont_high"]),
        }

        def _fvec(vlist):
            return [
                int(all(int(pbv05[v][1][i] == pbv05[v][2][i]) for v in vlist for i, r in enumerate(pbv05[v][0]) if r["family_id"] == f))
                for f in fams05
            ]

        fv05 = {
            "act_k1_to_k5": _fvec(["ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k4", "ladder_active_k5"]),
            "act_all_k1_to_k8": _fvec(["ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k4", "ladder_active_k5", "ladder_active_k8"]),
            "act_k4_unseen": _fvec(["ladder_active_k4"]),
            "act_k5": _fvec(["ladder_active_k5"]),
            "act_k8": _fvec(["ladder_active_k8"]),
            "entrust_all": _fvec(["ladder_entrust_k1", "ladder_entrust_k3", "ladder_entrust_k4", "ladder_entrust_k5", "ladder_entrust_k8"]),
            "unseen_retains_all": _fvec(["unseen_retains_k1", "unseen_retains_k4", "unseen_retains_k5"]),
            "unseen_assigned_all": _fvec(["unseen_assigned_k1", "unseen_assigned_k4", "unseen_assigned_k5"]),
            "swap_all": _fvec(["swap_active_k1", "swap_active_k3", "swap_active_k5", "swap_active_k8", "swap_entrust_k1", "swap_entrust_k5", "swap_assigned_k1", "swap_assigned_k5"]),
        }

        def _eval_reg(views_map, groups_map):
            vm, pbv = {}, {}
            for vname, idxs in views_map.items():
                vrows = [all_rows[idx] for idx in idxs]
                vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
                _, probs, _, _ = _predict_idxs(idxs)
                p_adj = np.array(probs, copy=True)
                for k, r in enumerate(vrows):
                    if r.get("operator_id") == "NOT":
                        p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
                preds = p_adj.argmax(axis=1)
                pbv[vname] = (vrows, vy, preds)
                cm = classification_metrics(vy, preds, 3)
                cm["false_supported_rate"] = _false_supported_rate(vy, preds)
                vm[vname] = cm
            fs, gv = _family_summary_03(pbv, groups_map)
            return vm, fs, gv

        v03, f03, g03 = _eval_reg(ev03_views, ev03_groups)
        v02, f02, g02 = _eval_reg(ev02_views, ev02_groups)
        fam_vecs[sys_name] = {**fv05, "ff03_full": g03["fam_full"], "ff02_full": g02["fam_full"]}

        mech = None
        if sys_name == "SystemC_Factorized":
            top1_hits, mrrs, edge_aurocs = [], [], []
            all_sup_y, all_sup_p, ns_y_closed, ns_p_closed = [], [], [], []
            k_infl = defaultdict(list)

            for vname, (vrows, vy, _, _, aux, idxs) in c_aux_by_v.items():
                all_sup_y.append((vy == 0).astype(np.int64))
                all_sup_p.append(aux["p_sup"])
                ns_mask = (vy == 1) | (vy == 2)
                if ns_mask.any():
                    ns_y_closed.append((vy[ns_mask] == 1).astype(np.int64))
                    ns_p_closed.append(aux["p_closed"][ns_mask])
                for loc_i, (r, yt, g_idx) in enumerate(zip(vrows, vy, idxs)):
                    if yt in (1, 2) and vname.startswith("ladder_active_k"):
                        k_infl[int(r["k_size"])].append(float(aux["p_sup"][loc_i]))
                    if yt == 0 and len(cand_sents_all[g_idx]) >= 2:
                        gt_j = w05.decisive_candidate_index(cand_sents_all[g_idx], r["question"])
                        if gt_j is not None:
                            scores = aux["cand_logits"][loc_i]
                            top1_hits.append(int(int(np.argmax(scores)) == gt_j))
                            order = np.argsort(-scores)
                            rank = int(np.where(order == gt_j)[0][0]) + 1
                            mrrs.append(1.0 / rank)
                            pos_s = scores[gt_j]
                            neg_s = np.delete(scores, gt_j)
                            edge_aurocs.append(float((np.sum(pos_s > neg_s) + 0.5 * np.sum(pos_s == neg_s)) / len(neg_s)))

            all_sup_y_c, all_sup_p_c = np.concatenate(all_sup_y), np.concatenate(all_sup_p)
            ns_y_c, ns_p_c = np.concatenate(ns_y_closed), np.concatenate(ns_p_closed)
            inv_m_rows = c_aux_by_v["filler_inv_k8"]
            inv_ns_m = (inv_m_rows[1] == 1) | (inv_m_rows[1] == 2)
            mech = {
                "candidate_ranking_supported_k>=2": {
                    "n": len(top1_hits),
                    "top1_acc": float(np.mean(top1_hits)),
                    "mrr": float(np.mean(mrrs)),
                    "mean_edge_auroc": float(np.mean(edge_aurocs)),
                },
                "sup_detection_auroc_all_eval05": _auroc(all_sup_y_c, all_sup_p_c),
                "abstention_cont_vs_unk_all_eval05": {
                    "n_non_sup": int(len(ns_y_c)),
                    "auroc": _auroc(ns_y_c, ns_p_c),
                    "binary_acc_at_0.5": float(np.mean((ns_p_c >= 0.5).astype(np.int64) == ns_y_c)),
                },
                "abstention_filler_inv_k8": {
                    "auroc": _auroc((inv_m_rows[1][inv_ns_m] == 1).astype(np.int64), inv_m_rows[4]["p_closed"][inv_ns_m]),
                    "binary_acc_at_0.5": float(np.mean((inv_m_rows[4]["p_closed"][inv_ns_m] >= 0.5).astype(np.int64) == (inv_m_rows[1][inv_ns_m] == 1).astype(np.int64))),
                },
                "neg_max_p_sup_by_k_inflation_check": {
                    str(k): {"mean_p_sup": float(np.mean(vals)), "max_p_sup": float(np.max(vals)), "frac_gt_0.5": float(np.mean(np.asarray(vals) >= 0.5))}
                    for k, vals in sorted(k_infl.items())
                },
            }

        tr_preds_g, _, _, _ = _predict_idxs(tr_idx)
        bundle = sys_a if sys_name == "SystemA_GlobalLinear" else (sys_b if sys_name == "SystemB_GlobalMLP" else sys_c)
        systems_out[sys_name] = {
            "parameters": int(bundle["parameters"]),
            "fit_seconds": float(bundle["wall_fit_sec"] if sys_name == "SystemA_GlobalLinear" else bundle["fit_seconds"]),
            "eval05_inference_seconds": float(inf_sec_05),
            "train_acc": float(np.mean(tr_preds_g == y_tr)),
            "ff05_views": v05,
            "ff05_meaning_preserving": preserving,
            "ff05_meaning_changing": changing,
            "ff05_family_consistency": {k: int(sum(v)) for k, v in fv05.items()},
            "ff03_views": v03,
            "ff03_family": f03,
            "ff02_views": v02,
            "ff02_family": f02,
            "mechanistic_decomposition": mech,
        }

    paired_cis = {}
    for comp_name, a_k, b_k in [
        ("C_vs_A", "SystemC_Factorized", "SystemA_GlobalLinear"),
        ("C_vs_B", "SystemC_Factorized", "SystemB_GlobalMLP"),
        ("B_vs_A", "SystemB_GlobalMLP", "SystemA_GlobalLinear"),
    ]:
        paired_cis[comp_name] = {
            mkey: paired_family_bootstrap(fam_vecs[a_k][mkey], fam_vecs[b_k][mkey])
            for mkey in fam_vecs[a_k]
        }

    def _sym_train_only(obs: str, q: str) -> int:
        try:
            return w03.symbolic_parser_predict(obs, q, "train_only_02")
        except ValueError:
            return -1

    baselines = {}
    for sym_name, allowed in [("symbolic_full_grammar", "all"), ("symbolic_train_only_02", "train_only_02")]:
        bviews = {}
        for vname, idxs in sorted(ev05_views.items()):
            vrows = [all_rows[idx] for idx in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            preds = np.asarray(
                [w05.symbolic_parser_predict_05(r["observation_text"], r["question"]) if allowed == "all" else _sym_train_only(r["observation_text"], r["question"]) for r in vrows],
                dtype=np.int64,
            )
            fails = int(np.sum(preds < 0))
            p_safe = np.where(preds < 0, (vy + 1) % 3, preds)
            m = classification_metrics(vy, p_safe, 3)
            m["parse_failures"] = fails
            bviews[vname] = m
        baselines[sym_name] = bviews

    X_tf_tr, idf = _hash_tfidf([prompts[i] for i in tr_idx], dim=2048)
    m_tf = fit_linear_probe(X_tf_tr, y_tr, c_reg=1.0)
    tf_views = {}
    for vname, idxs in sorted(ev05_views.items()):
        vy = np.asarray([all_rows[idx]["label"] for idx in idxs], dtype=np.int64)
        X_ev_t, _ = _hash_tfidf([prompts[idx] for idx in idxs], dim=2048, idf=idf)
        preds, _, _ = eval_linear_probe(m_tf, X_ev_t)
        tf_views[vname] = classification_metrics(vy, preds, 3)
    baselines["tfidf_train05"] = tf_views

    write_json(
        ARTIFACTS_DIR / "results_05bc.json",
        {
            "counts": {
                "unique_extracted_texts": len(unique_items),
                "total_rows": len(all_rows),
                "extract_seconds": feat["extract_seconds"],
                "peak_cuda_bytes": feat["peak_cuda_bytes"],
                "max_tokens": int(max(feat["tok_lens"])),
                "train_exposure": tr_exposure,
            },
            "systems": systems_out,
            "paired_bootstrap_cis": paired_cis,
            "baselines": baselines,
        },
    )

    print("\n=== FF-LFM3-05 PHASE B/C SUMMARY ===")
    for sname in ("SystemA_GlobalLinear", "SystemB_GlobalMLP", "SystemC_Factorized"):
        s = systems_out[sname]
        vs = s["ff05_views"]
        print(
            f"\n[{sname}] params={s['parameters']} tr_acc={s['train_acc']:.3f} fit={s['fit_seconds']:.2f}s inf={s['eval05_inference_seconds']:.3f}s "
            f"FF03={s['ff03_family']['fam_full']}/80 FF02={s['ff02_family']['fam_full']}/80"
        )
        print("  fam05:", s["ff05_family_consistency"])
        for vname in (
            "ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k4", "ladder_active_k5", "ladder_active_k8",
            "ladder_entrust_k1", "ladder_entrust_k4", "ladder_entrust_k5", "ladder_entrust_k8",
            "unseen_retains_k1", "unseen_retains_k4", "unseen_retains_k5",
            "unseen_assigned_k1", "unseen_assigned_k4", "unseen_assigned_k5",
            "ov_subj_only_k5", "ov_obj_only_k5", "ov_unrelated_ub09_k5", "ov_unrelated_raw_k5", "filler_inv_k8",
            "swap_active_k5", "swap_active_k8", "swap_entrust_k5", "swap_assigned_k5",
        ):
            m = vs[vname]
            pc = m["per_class"]
            sup = f"{pc['SUPPORTED']['acc']:.1%}" if "SUPPORTED" in pc else "-"
            cnt = f"{pc['CONTRADICTED']['acc']:.1%}" if "CONTRADICTED" in pc else "-"
            unk = f"{pc['UNKNOWN']['acc']:.1%}" if "UNKNOWN" in pc else "-"
            fs = f"{m['false_supported_rate']:.1%}" if m["false_supported_rate"] is not None else "-"
            print(f"  {vname:22s} | acc={m['accuracy']:6.1%} | SUP={sup:6s} CONT={cnt:6s} UNK={unk:6s} | falseSUP={fs}")
        print("  Meaning-changing:", {k: round(v["exact_pair_transition_rate"], 3) for k, v in s["ff05_meaning_changing"].items()})
        if s["mechanistic_decomposition"]:
            print("  Mechanistic:", s["mechanistic_decomposition"])
    print("\n=== PAIRED CIs (C vs A, C vs B) ===")
    for cname in ("C_vs_A", "C_vs_B"):
        for mkey in ("act_all_k1_to_k8", "act_k5", "act_k8", "entrust_all", "unseen_retains_all", "unseen_assigned_all", "swap_all", "ff03_full", "ff02_full"):
            c = paired_cis[cname][mkey]
            print(f"  {cname} {mkey:20s}: {c['a_pass']}/{c['n_families']} vs {c['b_pass']}/{c['n_families']} diff={c['diff_prop']:+.3f} CI95={c['ci95_diff']} (+only={c['a_only']},-only={c['b_only']})")
    print("RESULTS_05BC_WRITTEN")


if __name__ == "__main__":
    main()
