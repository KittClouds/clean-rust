"""Factorized Coordinate + Exact Canonical Token-ID Arbiter architectures for FF-LFM3-07."""
from collections import defaultdict
import time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from common07 import classification_metrics, contiguous_span_indices
import run_05bc as r05
import worlds_03 as w03


class SingleWordPointer(nn.Module):
    """FF05-style per-word linear softmax pointer (2,049 params)."""

    def __init__(self, hidden: int):
        super().__init__()
        self.proj = nn.Linear(hidden, 1)


class SpanPointerHead(nn.Module):
    """Multi-word contiguous span (start, end, length, pos) linear pointer (4,103 params)."""

    def __init__(self, hidden: int, max_span_words: int = 4):
        super().__init__()
        self.w_start = nn.Linear(hidden, 1)
        self.w_end = nn.Linear(hidden, 1)
        self.len_bias = nn.Parameter(torch.zeros(max_span_words))
        self.pos_scale = nn.Parameter(torch.zeros(1))


class CoordArbiter(nn.Module):
    """
    Modular factorized arbiter supporting:
      - Arm B: endpoint candidate + single-word query + exact token-ID match (6,155 params)
      - Arm C1: ordered candidate span pointers + w_v voice + single-word query + exact ID
      - Arm C2: direct holder/held span pointers + single-word query + exact ID
      - Arm D1: ordered candidate span pointers + w_v voice + multi-word query pointers + exact ID
      - Arm D2: direct holder/held span pointers + multi-word query pointers + exact ID
    """

    def __init__(self, hidden: int = 2048, arch_mode: str = "arm_d_ordered_voice", max_span_words: int = 4):
        super().__init__()
        self.hidden = hidden
        self.arch_mode = arch_mode
        self.max_span_words = max_span_words

        if arch_mode == "arm_b_exact_id":
            self.cand_mode, self.query_mode = "endpoints", "single_word"
        elif arch_mode == "arm_c1_ordered_voice":
            self.cand_mode, self.query_mode = "ordered_spans", "single_word"
        elif arch_mode == "arm_c2_direct_role":
            self.cand_mode, self.query_mode = "direct_spans", "single_word"
        elif arch_mode == "arm_d_ordered_voice":
            self.cand_mode, self.query_mode = "ordered_spans", "multi_spans"
        elif arch_mode == "arm_d_direct_role":
            self.cand_mode, self.query_mode = "direct_spans", "multi_spans"
        else:
            raise ValueError(f"Unknown arch_mode: {arch_mode}")

        if self.cand_mode in ("endpoints", "ordered_spans"):
            self.w_v = nn.Linear(hidden, 1)
        if self.cand_mode == "ordered_spans":
            self.c_p1 = SpanPointerHead(hidden, max_span_words)
            self.c_p2 = SpanPointerHead(hidden, max_span_words)
        elif self.cand_mode == "direct_spans":
            self.c_p1 = SpanPointerHead(hidden, max_span_words)
            self.c_p2 = SpanPointerHead(hidden, max_span_words)

        if self.query_mode == "single_word":
            self.q_w1 = SingleWordPointer(hidden)
            self.q_w2 = SingleWordPointer(hidden)
        else:
            self.q_p1 = SpanPointerHead(hidden, max_span_words)
            self.q_p2 = SpanPointerHead(hidden, max_span_words)

        # Bilinear 2-arg sufficiency gates (matching FF05 s_sup / s_cmp)
        self.s_sup = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))
        self.s_cmp = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))


def _span_logits_batched(
    head: SpanPointerHead,
    words_h: torch.Tensor,   # (B, ..., M, D)
    pos_w: torch.Tensor,     # (B, ..., M)
    sp_start: torch.Tensor,  # (..., S) long
    sp_end: torch.Tensor,    # (..., S) long
    sp_len_idx: torch.Tensor,# (..., S) long
    sp_mask: torch.Tensor,   # (B, ..., S) bool
    sym_offset: float = 0.0,
    temp: float = 0.35,
) -> tuple[torch.Tensor, torch.Tensor]:
    """Compute span logits and softmax probabilities over valid contiguous spans."""
    s_log = head.w_start(words_h).squeeze(-1)  # (..., M)
    e_log = head.w_end(words_h).squeeze(-1)    # (..., M)
    b_len = head.len_bias[sp_len_idx]          # (S,) or broadcastable

    # Gather start/end scores across span index list S along the word axis (-1)
    idx_s = sp_start.expand(*s_log.shape[:-1], sp_start.shape[-1])
    idx_e = sp_end.expand(*e_log.shape[:-1], sp_end.shape[-1])
    mid_pos = 0.5 * (torch.gather(pos_w, -1, idx_s) + torch.gather(pos_w, -1, idx_e))

    logits = (
        torch.gather(s_log, -1, idx_s)
        + torch.gather(e_log, -1, idx_e)
        + b_len
        + (head.pos_scale + sym_offset) * mid_pos
    )
    logits = logits.masked_fill(~sp_mask, -1e9)
    probs = F.softmax(logits / temp, dim=-1) * sp_mask.float()
    return logits, probs


def _build_span_lookup(max_w: int, max_span_words: int = 4) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
    """Enumerate spans for a padded grid of width max_w -> (sp_s, sp_e, sp_len_idx, w_inc)."""
    pairs = contiguous_span_indices(max_w, max_span_words=max_span_words)
    sp_s = torch.tensor([i for i, _ in pairs], dtype=torch.long)
    sp_e = torch.tensor([j for _, j in pairs], dtype=torch.long)
    sp_len_idx = torch.tensor([j - i for i, j in pairs], dtype=torch.long)
    w_inc = torch.zeros((len(pairs), max_w), dtype=torch.float32)
    for s_i, (i, j) in enumerate(pairs):
        w_inc[s_i, i : j + 1] = 1.0
    return sp_s, sp_e, sp_len_idx, w_inc


def _prepare_padded_batch(
    feat: dict,
    u_idxs: np.ndarray,
    c_m: np.ndarray,
    c_s: np.ndarray,
    q_m: np.ndarray,
    q_s: np.ndarray,
    max_span_words: int = 4,
    annotations: list[dict] | None = None,
) -> dict:
    """Pack variable-sized unique feature rows into dense padded tensors for fast batched train/eval."""
    n = len(u_idxs)
    d = len(c_m)
    max_k = max([len(feat["c_l15_mean"][int(u)]) for u in u_idxs] + [1])
    max_wc = max([len(cw) for u in u_idxs for cw in feat["c_l15_words"][int(u)]] + [1])
    max_wq = max([len(feat["q_l15_words"][int(u)]) for u in u_idxs] + [1])

    sp_cs, sp_ce, sp_clen, wc_inc = _build_span_lookup(max_wc, max_span_words)
    sp_qs, sp_qe, sp_qlen, wq_inc = _build_span_lookup(max_wq, max_span_words)
    max_sc = len(sp_cs)
    max_sq = len(sp_qs)

    # Map local contiguous span index -> padded grid span index
    c_grid_map = {(int(i), int(j)): idx for idx, (i, j) in enumerate(zip(sp_cs.tolist(), sp_ce.tolist()))}
    q_grid_map = {(int(i), int(j)): idx for idx, (i, j) in enumerate(zip(sp_qs.tolist(), sp_qe.tolist()))}

    c_mean = np.zeros((n, max_k, d), dtype=np.float32)
    c_words = np.zeros((n, max_k, max_wc, d), dtype=np.float32)
    c_pos = np.zeros((n, max_k, max_wc), dtype=np.float32)
    c_cmask = np.zeros((n, max_k), dtype=bool)
    c_wmask = np.zeros((n, max_k, max_wc), dtype=bool)
    c_smask = np.zeros((n, max_k, max_sc), dtype=bool)

    q_words = np.zeros((n, max_wq, d), dtype=np.float32)
    q_pos = np.zeros((n, max_wq), dtype=np.float32)
    q_wmask = np.zeros((n, max_wq), dtype=bool)
    q_smask = np.zeros((n, max_sq), dtype=bool)

    eq_grid = np.zeros((n, max_k, max_sc, max_sq), dtype=np.float32)
    inv_grid = np.zeros((n, max_sq), dtype=np.float32)

    gold_q1 = np.full(n, -1, dtype=np.int64)
    gold_q2 = np.full(n, -1, dtype=np.int64)
    gold_ca1 = np.full((n, max_k), -1, dtype=np.int64)
    gold_ca2 = np.full((n, max_k), -1, dtype=np.int64)
    gold_ch = np.full((n, max_k), -1, dtype=np.int64)
    gold_co = np.full((n, max_k), -1, dtype=np.int64)

    for b_i, u in enumerate(u_idxs):
        u = int(u)
        qh = (feat["q_l15_words"][u] - q_m) / q_s
        qh = qh / np.maximum(np.linalg.norm(qh, axis=-1, keepdims=True), 1e-6)
        mwq = len(qh)
        q_words[b_i, :mwq] = qh
        q_pos[b_i, :mwq] = np.linspace(-1.0, 1.0, mwq, dtype=np.float32)
        q_wmask[b_i, :mwq] = True

        q_local_to_grid = np.array([q_grid_map[sp] for sp in feat["q_spans"][u]], dtype=np.int64)
        q_smask[b_i, q_local_to_grid] = True
        inv_grid[b_i, q_local_to_grid] = feat["inv_hits"][u]

        nc = len(feat["c_l15_mean"][u])
        if nc > 0:
            cm_n = (feat["c_l15_mean"][u] - c_m) / c_s
            c_mean[b_i, :nc] = cm_n
            c_cmask[b_i, :nc] = True
            for j in range(nc):
                cw = (feat["c_l15_words"][u][j] - c_m) / c_s
                cw = cw / np.maximum(np.linalg.norm(cw, axis=-1, keepdims=True), 1e-6)
                mwc = len(cw)
                c_words[b_i, j, :mwc] = cw
                c_pos[b_i, j, :mwc] = np.linspace(-1.0, 1.0, mwc, dtype=np.float32)
                c_wmask[b_i, j, :mwc] = True

                c_l2g = np.array([c_grid_map[sp] for sp in feat["c_spans"][u][j]], dtype=np.int64)
                c_smask[b_i, j, c_l2g] = True
                # Assign eq matrix
                eq_grid[b_i, j][np.ix_(c_l2g, q_local_to_grid)] = feat["eq_mats"][u][j]

        if annotations is not None:
            ann = annotations[b_i]
            gold_q1[b_i] = int(q_local_to_grid[ann["q_subj_idx"]])
            gold_q2[b_i] = int(q_local_to_grid[ann["q_obj_idx"]])
            for j, ca in enumerate(ann["cands"]):
                c_l2g = [c_grid_map[sp] for sp in feat["c_spans"][u][j]]
                gold_ca1[b_i, j] = c_l2g[ca["arg1_idx"]]
                gold_ca2[b_i, j] = c_l2g[ca["arg2_idx"]]
                gold_ch[b_i, j] = c_l2g[ca["holder_idx"]]
                gold_co[b_i, j] = c_l2g[ca["held_idx"]]

    return {
        "c_mean": c_mean,
        "c_words": c_words,
        "c_pos": c_pos,
        "c_cmask": c_cmask,
        "c_wmask": c_wmask,
        "c_smask": c_smask,
        "q_words": q_words,
        "q_pos": q_pos,
        "q_wmask": q_wmask,
        "q_smask": q_smask,
        "eq_grid": eq_grid,
        "inv_grid": inv_grid,
        "sp_cs": sp_cs,
        "sp_ce": sp_ce,
        "sp_clen": sp_clen,
        "wc_inc": wc_inc,
        "sp_qs": sp_qs,
        "sp_qe": sp_qe,
        "sp_qlen": sp_qlen,
        "wq_inc": wq_inc,
        "q_grid_map": q_grid_map,
        "c_grid_map": c_grid_map,
        "gold_q1": gold_q1,
        "gold_q2": gold_q2,
        "gold_ca1": gold_ca1,
        "gold_ca2": gold_ca2,
        "gold_ch": gold_ch,
        "gold_co": gold_co,
    }


def _forward_chunk(
    model: CoordArbiter,
    batch_t: dict,
    sym_q: float = 0.0,
    sym_c: float = 0.0,
    hard_eval: bool = False,
    temp: float = 0.35,
) -> dict:
    """Differentiable forward (training/soft ranking) or hard discrete exact-ID forward."""
    B, K = batch_t["c_cmask"].shape
    # 1. Query distributions
    if model.query_mode == "single_word":
        # Score word axis (only single-word indices 0..M-1)
        qw = batch_t["q_words"]
        qp = batch_t["q_pos"]
        qwm = batch_t["q_wmask"]
        l1 = (model.q_w1.proj(qw).squeeze(-1) - sym_q * qp).masked_fill(~qwm, -1e9)
        l2 = (model.q_w2.proj(qw).squeeze(-1) + sym_q * qp).masked_fill(~qwm, -1e9)
        w_p1 = F.softmax(l1 / temp, dim=-1) * qwm.float()
        w_p2 = F.softmax(l2 / temp, dim=-1) * qwm.float()
        # Map single-word indices (i, i) to padded span grid S_q
        sw_idx = batch_t["q_single_grid_idx"]
        pq1 = torch.zeros((B, batch_t["inv_grid"].shape[1]), device=qw.device)
        pq2 = torch.zeros_like(pq1)
        pq1.scatter_(1, sw_idx.unsqueeze(0).expand(B, -1), w_p1)
        pq2.scatter_(1, sw_idx.unsqueeze(0).expand(B, -1), w_p2)
        q_ov = (w_p1 * w_p2).sum(dim=-1)
    else:
        lq1, pq1 = _span_logits_batched(
            model.q_p1, batch_t["q_words"], batch_t["q_pos"],
            batch_t["sp_qs"], batch_t["sp_qe"], batch_t["sp_qlen"], batch_t["q_smask"], sym_offset=-sym_q, temp=temp,
        )
        lq2, pq2 = _span_logits_batched(
            model.q_p2, batch_t["q_words"], batch_t["q_pos"],
            batch_t["sp_qs"], batch_t["sp_qe"], batch_t["sp_qlen"], batch_t["q_smask"], sym_offset=sym_q, temp=temp,
        )
        occ1 = pq1 @ batch_t["wq_inc"]
        occ2 = pq2 @ batch_t["wq_inc"]
        q_ov = (occ1 * occ2).sum(dim=-1)

    # Hard vs soft query vectors in span grid
    if hard_eval:
        q1_idx = pq1.argmax(dim=-1)
        q2_idx = pq2.argmax(dim=-1)
        q1_use = F.one_hot(q1_idx, num_classes=pq1.shape[1]).float()
        q2_use = F.one_hot(q2_idx, num_classes=pq2.shape[1]).float()
    else:
        q1_idx = pq1.argmax(dim=-1)
        q2_idx = pq2.argmax(dim=-1)
        q1_use, q2_use = pq1, pq2

    # Inventory completeness from exact canonical span hits
    m1 = (q1_use * batch_t["inv_grid"]).sum(dim=-1)
    m2 = (q2_use * batch_t["inv_grid"]).sum(dim=-1)
    cmp_logit = model.s_cmp[0] * m1 + model.s_cmp[1] * m2 + model.s_cmp[2] * m1 * m2 + model.s_cmp[3]

    # 2. Candidate distributions
    if model.cand_mode in ("endpoints", "ordered_spans"):
        v = torch.sigmoid(model.w_v(batch_t["c_mean"]) * 1.5).squeeze(-1)  # (B, K)
    else:
        v = torch.zeros((B, K), device=batch_t["c_mean"].device)

    if model.cand_mode == "endpoints":
        # Candidate endpoint word indices (0,0) and (n_w-1, n_w-1)
        ep1_idx = torch.zeros((B, K), dtype=torch.long, device=v.device)
        ep2_idx = batch_t["c_last_grid_idx"]
        S_c = batch_t["c_smask"].shape[-1]
        pa1 = F.one_hot(ep1_idx, num_classes=S_c).float() * batch_t["c_cmask"].unsqueeze(-1).float()
        pa2 = F.one_hot(ep2_idx, num_classes=S_c).float() * batch_t["c_cmask"].unsqueeze(-1).float()
        c_ov = torch.zeros((B,), device=v.device)
        lc1, lc2 = None, None
    else:
        lc1, pa1 = _span_logits_batched(
            model.c_p1, batch_t["c_words"], batch_t["c_pos"],
            batch_t["sp_cs"], batch_t["sp_ce"], batch_t["sp_clen"], batch_t["c_smask"], sym_offset=-sym_c, temp=temp,
        )
        lc2, pa2 = _span_logits_batched(
            model.c_p2, batch_t["c_words"], batch_t["c_pos"],
            batch_t["sp_cs"], batch_t["sp_ce"], batch_t["sp_clen"], batch_t["c_smask"], sym_offset=sym_c, temp=temp,
        )
        occ_c1 = pa1 @ batch_t["wc_inc"]
        occ_c2 = pa2 @ batch_t["wc_inc"]
        c_ov = ((occ_c1 * occ_c2).sum(dim=-1) * batch_t["c_cmask"].float()).sum(dim=-1)

    if hard_eval:
        a1_idx = pa1.argmax(dim=-1)
        a2_idx = pa2.argmax(dim=-1)
        S_c = pa1.shape[-1]
        a1_use = F.one_hot(a1_idx, num_classes=S_c).float()
        a2_use = F.one_hot(a2_idx, num_classes=S_c).float()
        if model.cand_mode in ("endpoints", "ordered_spans"):
            is_pas = (v >= 0.5).float().unsqueeze(-1)
            ph_use = (1.0 - is_pas) * a1_use + is_pas * a2_use
            po_use = is_pas * a1_use + (1.0 - is_pas) * a2_use
            h_idx = torch.where(v >= 0.5, a2_idx, a1_idx)
            o_idx = torch.where(v >= 0.5, a1_idx, a2_idx)
        else:
            ph_use, po_use = a1_use, a2_use
            h_idx, o_idx = a1_idx, a2_idx
    else:
        a1_idx = pa1.argmax(dim=-1)
        a2_idx = pa2.argmax(dim=-1)
        if model.cand_mode in ("endpoints", "ordered_spans"):
            vu = v.unsqueeze(-1)
            ph_use = (1.0 - vu) * pa1 + vu * pa2
            po_use = vu * pa1 + (1.0 - vu) * pa2
            h_idx = torch.where(v >= 0.5, a2_idx, a1_idx)
            o_idx = torch.where(v >= 0.5, a1_idx, a2_idx)
        else:
            ph_use, po_use = pa1, pa2
            h_idx, o_idx = a1_idx, a2_idx

    # Exact canonical token-ID match score: (B, K, S_c) x (B, K, S_c, S_q) x (B, 1, S_q) -> (B, K)
    s1 = torch.einsum("bkc,bkcq,bq->bk", ph_use, batch_t["eq_grid"], q1_use)
    s2 = torch.einsum("bkc,bkcq,bq->bk", po_use, batch_t["eq_grid"], q2_use)
    cand_logits = model.s_sup[0] * s1 + model.s_sup[1] * s2 + model.s_sup[2] * s1 * s2 + model.s_sup[3]
    cand_logits_masked = cand_logits.masked_fill(~batch_t["c_cmask"], -1e9)

    return {
        "cand_logits": cand_logits_masked,
        "cmp_logit": cmp_logit,
        "q_ov": q_ov,
        "c_ov": c_ov,
        "v": v,
        "q1_idx": q1_idx,
        "q2_idx": q2_idx,
        "a1_idx": a1_idx,
        "a2_idx": a2_idx,
        "h_idx": h_idx,
        "o_idx": o_idx,
        "lq1": lq1 if model.query_mode != "single_word" else l1,
        "lq2": lq2 if model.query_mode != "single_word" else l2,
        "lc1": lc1,
        "lc2": lc2,
        "s1": s1,
        "s2": s2,
    }


def _to_device_tensors(pad: dict, feat: dict, u_idxs: np.ndarray, device: torch.device) -> dict:
    """Move padded arrays cleanly to target device + add single-word / last-word index maps."""
    c_grid_map = pad["c_grid_map"]
    q_grid_map = pad["q_grid_map"]
    n, max_k = pad["c_cmask"].shape
    max_wq = pad["q_words"].shape[1]
    q_sw_grid = np.array([q_grid_map[(w, w)] for w in range(max_wq)], dtype=np.int64)
    c_last_grid = np.zeros((n, max_k), dtype=np.int64)
    for b_i, u in enumerate(u_idxs):
        u = int(u)
        for j, cws in enumerate(feat["c_w_spans"][u]):
            lw = max(0, len(cws) - 1)
            c_last_grid[b_i, j] = c_grid_map[(lw, lw)]

    out = {}
    for k, val in pad.items():
        if isinstance(val, np.ndarray):
            dt = torch.bool if val.dtype == bool else (torch.long if val.dtype == np.int64 else torch.float32)
            out[k] = torch.as_tensor(val, dtype=dt, device=device)
        elif isinstance(val, torch.Tensor):
            out[k] = val.to(device)
    out["q_single_grid_idx"] = torch.as_tensor(q_sw_grid, dtype=torch.long, device=device)
    out["c_last_grid_idx"] = torch.as_tensor(c_last_grid, dtype=torch.long, device=device)
    return out


def fit_coord_arbiter(
    feat: dict,
    u_tr: np.ndarray,
    y_tr: np.ndarray,
    arch_mode: str,
    aux_span_weight: float = 0.0,
    annotations_tr: list[dict] | None = None,
    epochs: int = 240,
    seed: int = 20261117,
    device_str: str = "cuda",
) -> dict:
    """Fit CoordArbiter cleanly with exact full-batch gradient accumulation across chunks."""
    t0 = time.perf_counter()
    torch.manual_seed(seed)
    device = torch.device(device_str if (device_str == "cuda" and torch.cuda.is_available()) else "cpu")

    c_cat = np.concatenate([feat["c_l15_mean"][int(u)] for u in u_tr if len(feat["c_l15_mean"][int(u)]) > 0], axis=0)
    c_m, c_s = c_cat.mean(axis=0), np.maximum(c_cat.std(axis=0), 1e-5)
    q_cat = np.concatenate([feat["q_l15_words"][int(u)] for u in u_tr], axis=0)
    q_m, q_s = q_cat.mean(axis=0), np.maximum(q_cat.std(axis=0), 1e-5)

    pad = _prepare_padded_batch(feat, u_tr, c_m, c_s, q_m, q_s, max_span_words=4, annotations=annotations_tr)
    bt = _to_device_tensors(pad, feat, u_tr, device)
    yt = torch.as_tensor(y_tr, dtype=torch.long, device=device)

    model = CoordArbiter(hidden=len(c_m), arch_mode=arch_mode, max_span_words=4).to(device)
    pg_main, pg_gate = [], []
    for pname, p in model.named_parameters():
        if pname in ("s_sup", "s_cmp") or "len_bias" in pname or "pos_scale" in pname:
            pg_gate.append(p)
        else:
            pg_main.append(p)
    opt = torch.optim.AdamW(
        [
            {"params": pg_main, "weight_decay": 0.05, "lr": 3.5e-2},
            {"params": pg_gate, "weight_decay": 0.0, "lr": 5e-2},
        ]
    )

    n = len(u_tr)
    chunk_sz = 270
    use_weak_warmup = (aux_span_weight == 0.0)
    if use_weak_warmup:
        model.s_sup.requires_grad_(False)
        model.s_cmp.requires_grad_(False)

    for ep in range(epochs):
        if use_weak_warmup and ep == 70:
            model.s_sup.requires_grad_(True)
            model.s_cmp.requires_grad_(True)
        sym_q = max(0.0, 0.35 * (1.0 - ep / 50.0))
        sym_c = max(0.0, 0.35 * (1.0 - ep / 50.0)) if model.cand_mode == "ordered_spans" else 0.0
        temp = max(0.35, 1.0 - 0.65 * (ep / 80.0)) if use_weak_warmup else 0.35
        opt.zero_grad()

        for start in range(0, n, chunk_sz):
            end = min(n, start + chunk_sz)
            sl = {
                k: (v[start:end] if (isinstance(v, torch.Tensor) and v.ndim >= 1 and v.shape[0] == n) else v)
                for k, v in bt.items()
            }
            ys = yt[start:end]
            out = _forward_chunk(model, sl, sym_q=sym_q, sym_c=sym_c, hard_eval=False, temp=temp)

            cmask = sl["c_cmask"]
            valid_c = cmask.any(dim=1)
            pos_r = valid_c & (ys == 0)
            neg_r = valid_c & (ys != 0)
            loss = torch.tensor(0.0, device=device)

            if pos_r.any():
                mx_p = out["cand_logits"][pos_r].max(dim=1).values
                loss = loss + F.binary_cross_entropy_with_logits(mx_p, torch.ones_like(mx_p)) * pos_r.sum()
            if neg_r.any():
                cl_neg = out["cand_logits"][neg_r]
                cm_neg = cmask[neg_r]
                mx_n = cl_neg.max(dim=1).values
                bce_all = F.binary_cross_entropy_with_logits(cl_neg, torch.zeros_like(cl_neg), reduction="none")
                mean_cand = (bce_all * cm_neg.float()).sum(dim=1) / cm_neg.sum(dim=1).clamp(min=1).float()
                loss = loss + (0.5 * F.binary_cross_entropy_with_logits(mx_n, torch.zeros_like(mx_n)) + 0.5 * mean_cand).sum()

            ns_r = (ys == 1) | (ys == 2)
            if ns_r.any():
                y_cl = (ys[ns_r] == 1).float()
                loss = loss + F.binary_cross_entropy_with_logits(out["cmp_logit"][ns_r], y_cl) * ns_r.sum()

            # Non-overlap regularization on slots
            loss = loss + 0.5 * (out["q_ov"].sum() + out["c_ov"].sum())

            # Optional training-time-only auxiliary span supervision (Phase C comparison)
            if aux_span_weight > 0.0:
                assert annotations_tr is not None
                if model.query_mode != "single_word":
                    loss = loss + aux_span_weight * (
                        F.cross_entropy(out["lq1"], sl["gold_q1"], reduction="sum")
                        + F.cross_entropy(out["lq2"], sl["gold_q2"], reduction="sum")
                    )
                if out["lc1"] is not None and cmask.any():
                    tgt1 = sl["gold_ch"] if model.cand_mode == "direct_spans" else sl["gold_ca1"]
                    tgt2 = sl["gold_co"] if model.cand_mode == "direct_spans" else sl["gold_ca2"]
                    loss = loss + aux_span_weight * (
                        F.cross_entropy(out["lc1"][cmask], tgt1[cmask], reduction="sum")
                        + F.cross_entropy(out["lc2"][cmask], tgt2[cmask], reduction="sum")
                    )

            (loss / float(n)).backward()
        opt.step()

    model.eval()
    return {
        "model": model.cpu(),
        "c_m": c_m,
        "c_s": c_s,
        "q_m": q_m,
        "q_s": q_s,
        "arch_mode": arch_mode,
        "aux_span_weight": aux_span_weight,
        "parameters": int(sum(p.numel() for p in model.parameters())),
        "fit_seconds": time.perf_counter() - t0,
    }


def eval_coord_arbiter(
    bundle: dict,
    feat: dict,
    rows: list[dict],
    u_idxs: np.ndarray,
    annotations: list[dict] | None = None,
    hard_eval: bool = True,
) -> dict:
    """
    PURE INFERENCE EVALUATION:
    Notice `annotations` is NEVER passed to `_forward_chunk` — it is ONLY used AFTER predictions
    are generated to score span localization accuracy (`q_subj`, `q_obj`, `holder`, `held`, `voice`).
    """
    t0 = time.perf_counter()
    model = bundle["model"].cpu().eval()
    c_m, c_s, q_m, q_s = bundle["c_m"], bundle["c_s"], bundle["q_m"], bundle["q_s"]

    n = len(u_idxs)
    probs_raw = np.zeros((n, 3), dtype=np.float64)
    q1_hits_all = [0.0] * n
    q2_hits_all = [0.0] * n
    row_c_metrics = [None] * n  # list of tuples per row when annotations provided

    eval_chunk = 512
    with torch.inference_mode():
        for start in range(0, n, eval_chunk):
            end = min(n, start + eval_chunk)
            u_sub = u_idxs[start:end]
            ann_sub = annotations[start:end] if annotations is not None else None
            pad = _prepare_padded_batch(feat, u_sub, c_m, c_s, q_m, q_s, max_span_words=4, annotations=ann_sub)
            bt = _to_device_tensors(pad, feat, u_sub, torch.device("cpu"))

            out_h = _forward_chunk(model, bt, sym_q=0.0, sym_c=0.0, hard_eval=hard_eval)
            out_s = _forward_chunk(model, bt, sym_q=0.0, sym_c=0.0, hard_eval=False)

            cmask_np = pad["c_cmask"]
            p_closed_np = torch.sigmoid(out_h["cmp_logit"]).numpy().astype(np.float64)
            cl_hard_np = out_h["cand_logits"].numpy().astype(np.float64)
            cl_soft_np = out_s["cand_logits"].numpy().astype(np.float64)

            q1_p = out_h["q1_idx"].numpy()
            q2_p = out_h["q2_idx"].numpy()
            h_p = out_h["h_idx"].numpy()
            o_p = out_h["o_idx"].numpy()
            v_p = (out_h["v"].numpy() >= 0.5).astype(np.int64)
            s1_h = out_h["s1"].numpy()
            s2_h = out_h["s2"].numpy()

            for loc_i in range(end - start):
                g_i = start + loc_i
                if cmask_np[loc_i].any():
                    mx = float(np.max(cl_hard_np[loc_i, cmask_np[loc_i]]))
                    ps = 1.0 / (1.0 + np.exp(-mx))
                else:
                    ps = 0.0
                pc = p_closed_np[loc_i]
                probs_raw[g_i] = [ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)]

                if ann_sub is not None:
                    q1_hits_all[g_i] = float(q1_p[loc_i] == pad["gold_q1"][loc_i])
                    q2_hits_all[g_i] = float(q2_p[loc_i] == pad["gold_q2"][loc_i])
                    nc = int(cmask_np[loc_i].sum())
                    ann = ann_sub[loc_i]
                    ch_hits, co_hits, cv_hits = [], [], []
                    tp_eq, fp_eq = 0, 0
                    for j in range(nc):
                        ch_hits.append(float(h_p[loc_i, j] == pad["gold_ch"][loc_i, j]))
                        co_hits.append(float(o_p[loc_i, j] == pad["gold_co"][loc_i, j]))
                        cv_hits.append(float(v_p[loc_i, j] == ann["cands"][j]["is_passive"]))
                        if s1_h[loc_i, j] > 0.5 and s2_h[loc_i, j] > 0.5:
                            if ann["cands"][j]["is_decisive"]:
                                tp_eq += 1
                            else:
                                fp_eq += 1
                    row_c_metrics[g_i] = (
                        ch_hits,
                        co_hits,
                        cv_hits,
                        tp_eq,
                        fp_eq,
                        cl_hard_np[loc_i, :nc] + 1e-3 * cl_soft_np[loc_i, :nc] if nc > 0 else np.zeros((0,), dtype=np.float64),
                    )

    probs_adj = np.array(probs_raw, copy=True)
    for i, r in enumerate(rows):
        if r.get("operator_id") == "NOT":
            probs_adj[i] = w03.apply_operator(probs_adj[i], "NOT")
    preds = probs_adj.argmax(axis=1)

    by_v = defaultdict(list)
    for i, r in enumerate(rows):
        by_v[r["view"]].append(i)

    view_metrics = {}
    pbv = {}
    for vname, idxs in sorted(by_v.items()):
        idxs_arr = np.asarray(idxs, dtype=np.int64)
        vy = np.asarray([rows[i]["label"] for i in idxs], dtype=np.int64)
        vp = preds[idxs_arr]
        cm = classification_metrics(vy, vp, 3)
        cm["false_supported_rate"] = r05._false_supported_rate(vy, vp)
        pbv[vname] = ([rows[i] for i in idxs], vy, vp)

        if annotations is not None:
            q1_hits = [q1_hits_all[i] for i in idxs]
            q2_hits = [q2_hits_all[i] for i in idxs]
            h_hits, o_hits, v_hits, eq_tp, eq_fp = [], [], [], 0, 0
            top1_d, mrr_d, auroc_d = [], [], []
            for i in idxs:
                ch_hits, co_hits, cv_hits, tp_eq, fp_eq, sc = row_c_metrics[i]  # type: ignore[misc]
                h_hits.extend(ch_hits)
                o_hits.extend(co_hits)
                v_hits.extend(cv_hits)
                eq_tp += tp_eq
                eq_fp += fp_eq
                ann = annotations[i]
                if rows[i]["label"] == 0 and len(sc) >= 2:
                    decs = [j for j, c in enumerate(ann["cands"]) if c["is_decisive"]]
                    if len(decs) == 1:
                        gt_j = decs[0]
                        top1_d.append(int(int(np.argmax(sc)) == gt_j))
                        rank = int(np.where(np.argsort(-sc) == gt_j)[0][0]) + 1
                        mrr_d.append(1.0 / rank)
                        neg_s = np.delete(sc, gt_j)
                        auroc_d.append(float((np.sum(sc[gt_j] > neg_s) + 0.5 * np.sum(sc[gt_j] == neg_s)) / len(neg_s)))

            cm["q_subj_span_acc"] = float(np.mean(q1_hits))
            cm["q_obj_span_acc"] = float(np.mean(q2_hits))
            cm["cand_holder_span_acc"] = float(np.mean(h_hits)) if h_hits else None
            cm["cand_held_span_acc"] = float(np.mean(o_hits)) if o_hits else None
            cm["cand_voice_acc"] = float(np.mean(v_hits)) if (v_hits and model.cand_mode != "direct_spans") else None
            cm["exact_match_precision"] = float(eq_tp / (eq_tp + eq_fp)) if (eq_tp + eq_fp) > 0 else None
            cm["support_ranking"] = (
                {"n": len(top1_d), "top1_acc": float(np.mean(top1_d)), "mrr": float(np.mean(mrr_d)), "edge_auroc": float(np.mean(auroc_d))}
                if top1_d
                else None
            )
        view_metrics[vname] = cm

    return {
        "eval_seconds": time.perf_counter() - t0,
        "probs": probs_adj,
        "preds": preds,
        "views": view_metrics,
        "pbv": pbv,
    }
