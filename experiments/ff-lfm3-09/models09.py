"""Candidate models, symbolic/lexical baselines, and hybrid verified arbiters for FF-LFM3-09."""
from collections import defaultdict
import time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from arbiter07 import _build_span_lookup, _span_logits_batched, SpanPointerHead
from common09 import (
    ACTION_LABELS,
    D2_CKPT_PATH,
    PREMISE_LABELS,
    compile_negation_and_modality,
    contiguous_span_indices,
    eval_linear_probe,
    fit_linear_probe,
    word_spans,
)
from provider08 import D2GroundingProvider, PremiseReceipt, _norm_entropy, _span_ctx_feats, decide_applicability
import run_05bc as r05
import worlds_03 as w03
import worlds_05 as w05
import worlds_09 as w09


def _build_dual_stats(feat: dict, u_tr: np.ndarray) -> dict:
    """Compute per-depth standardization statistics strictly from training indices."""
    c14 = np.concatenate([w.astype(np.float32) for u in u_tr for w in feat["c_l14_words"][int(u)]], axis=0)
    c15 = np.concatenate([w.astype(np.float32) for u in u_tr for w in feat["c_l15_words"][int(u)]], axis=0)
    q14 = np.concatenate([feat["q_l14_words"][int(u)].astype(np.float32) for u in u_tr], axis=0)
    q15 = np.concatenate([feat["q_l15_words"][int(u)].astype(np.float32) for u in u_tr], axis=0)
    return {
        "c_m14": c14.mean(axis=0),
        "c_s14": np.maximum(c14.std(axis=0), 1e-5),
        "c_m15": c15.mean(axis=0),
        "c_s15": np.maximum(c15.std(axis=0), 1e-5),
        "q_m14": q14.mean(axis=0),
        "q_s14": np.maximum(q14.std(axis=0), 1e-5),
        "q_m15": q15.mean(axis=0),
        "q_s15": np.maximum(q15.std(axis=0), 1e-5),
    }


def _norm_concat_dual(x14: np.ndarray, m14: np.ndarray, s14: np.ndarray, x15: np.ndarray, m15: np.ndarray, s15: np.ndarray) -> np.ndarray:
    z14 = (x14.astype(np.float32) - m14) / s14
    z14 /= np.maximum(np.linalg.norm(z14, axis=-1, keepdims=True), 1e-6)
    z15 = (x15.astype(np.float32) - m15) / s15
    z15 /= np.maximum(np.linalg.norm(z15, axis=-1, keepdims=True), 1e-6)
    return np.concatenate([z14, z15], axis=-1) * float(1.0 / np.sqrt(2.0))


def _pack_dual_chunk(
    feat: dict,
    u_idxs: np.ndarray,
    stats: dict,
    max_span_words: int = 4,
    annotations: list[dict] | None = None,
) -> dict:
    """Pack a batch/chunk of dual-depth L14+L15 features into padded tensors cleanly."""
    n = len(u_idxs)
    d2 = 2 * int(feat["hidden"])
    max_k = max([len(feat["c_l15_words"][int(u)]) for u in u_idxs] + [1])
    max_wc = max([len(cw) for u in u_idxs for cw in feat["c_l15_words"][int(u)]] + [1])
    max_wq = max([len(feat["q_l15_words"][int(u)]) for u in u_idxs] + [1])

    sp_cs, sp_ce, sp_clen, wc_inc = _build_span_lookup(max_wc, max_span_words)
    sp_qs, sp_qe, sp_qlen, wq_inc = _build_span_lookup(max_wq, max_span_words)
    wc_norm = wc_inc / wc_inc.sum(dim=-1, keepdim=True).clamp(min=1.0)
    max_sc, max_sq = len(sp_cs), len(sp_qs)

    c_gmap = {(int(i), int(j)): idx for idx, (i, j) in enumerate(zip(sp_cs.tolist(), sp_ce.tolist()))}
    q_gmap = {(int(i), int(j)): idx for idx, (i, j) in enumerate(zip(sp_qs.tolist(), sp_qe.tolist()))}

    c_dual = np.zeros((n, max_k, max_wc, d2), dtype=np.float16)
    c_pos = np.zeros((n, max_k, max_wc), dtype=np.float32)
    c_widx = np.zeros((n, max_k, max_wc), dtype=np.float32)
    c_cmask = np.zeros((n, max_k), dtype=bool)
    c_wmask = np.zeros((n, max_k, max_wc), dtype=bool)
    c_smask = np.zeros((n, max_k, max_sc), dtype=bool)

    q_dual = np.zeros((n, max_wq, d2), dtype=np.float16)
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
    gold_v = np.zeros((n, max_k), dtype=np.float32)
    gold_dec = np.zeros((n, max_k), dtype=np.float32)

    for b_i, u in enumerate(u_idxs):
        u = int(u)
        qd = _norm_concat_dual(
            feat["q_l14_words"][u], stats["q_m14"], stats["q_s14"],
            feat["q_l15_words"][u], stats["q_m15"], stats["q_s15"],
        )
        mwq = len(qd)
        q_dual[b_i, :mwq] = qd
        q_pos[b_i, :mwq] = np.linspace(-1.0, 1.0, mwq, dtype=np.float32)
        q_wmask[b_i, :mwq] = True
        q_l2g = np.array([q_gmap[sp] for sp in feat["q_spans"][u]], dtype=np.int64)
        q_smask[b_i, q_l2g] = True
        inv_grid[b_i, q_l2g] = feat["inv_hits"][u]

        nc = len(feat["c_l15_words"][u])
        if nc > 0:
            c_cmask[b_i, :nc] = True
            for j in range(nc):
                cd = _norm_concat_dual(
                    feat["c_l14_words"][u][j], stats["c_m14"], stats["c_s14"],
                    feat["c_l15_words"][u][j], stats["c_m15"], stats["c_s15"],
                )
                mwc = len(cd)
                c_dual[b_i, j, :mwc] = cd
                c_pos[b_i, j, :mwc] = np.linspace(-1.0, 1.0, mwc, dtype=np.float32)
                c_widx[b_i, j, :mwc] = np.arange(mwc, dtype=np.float32)
                c_wmask[b_i, j, :mwc] = True
                c_l2g = np.array([c_gmap[sp] for sp in feat["c_spans"][u][j]], dtype=np.int64)
                c_smask[b_i, j, c_l2g] = True
                eq_grid[b_i, j][np.ix_(c_l2g, q_l2g)] = feat["eq_mats"][u][j]

        if annotations is not None:
            ann = annotations[b_i]
            gold_q1[b_i] = q_l2g[ann["q_subj_idx"]]
            gold_q2[b_i] = q_l2g[ann["q_obj_idx"]]
            for j, ca in enumerate(ann["cands"]):
                c_l2g = [c_gmap[sp] for sp in feat["c_spans"][u][j]]
                gold_ca1[b_i, j] = c_l2g[ca["arg1_idx"]]
                gold_ca2[b_i, j] = c_l2g[ca["arg2_idx"]]
                gold_ch[b_i, j] = c_l2g[ca["holder_idx"]]
                gold_co[b_i, j] = c_l2g[ca["held_idx"]]
                gold_v[b_i, j] = float(ca["is_passive"])
                gold_dec[b_i, j] = 1.0 if ca["is_decisive"] else 0.0

    # Precompute word index start & end grids for intervening predicate pooling
    sp_cs_np = sp_cs.numpy()
    sp_ce_np = sp_ce.numpy()
    return {
        "c_dual": c_dual,
        "c_pos": c_pos,
        "c_widx": c_widx,
        "c_cmask": c_cmask,
        "c_wmask": c_wmask,
        "c_smask": c_smask,
        "q_dual": q_dual,
        "q_pos": q_pos,
        "q_wmask": q_wmask,
        "q_smask": q_smask,
        "eq_grid": eq_grid,
        "inv_grid": inv_grid,
        "sp_cs": sp_cs,
        "sp_ce": sp_ce,
        "sp_clen": sp_clen,
        "wc_inc": wc_inc,
        "wc_norm": wc_norm,
        "sp_qs": sp_qs,
        "sp_qe": sp_qe,
        "sp_qlen": sp_qlen,
        "wq_inc": wq_inc,
        "sp_cs_idx": torch.as_tensor(sp_cs_np, dtype=torch.float32),
        "sp_ce_idx": torch.as_tensor(sp_ce_np, dtype=torch.float32),
        "gold_q1": gold_q1,
        "gold_q2": gold_q2,
        "gold_ca1": gold_ca1,
        "gold_ca2": gold_ca2,
        "gold_ch": gold_ch,
        "gold_co": gold_co,
        "gold_v": gold_v,
        "gold_dec": gold_dec,
    }


def _pad_to_device(pad: dict, device: torch.device) -> dict:
    out = {}
    for k, val in pad.items():
        if isinstance(val, np.ndarray):
            if val.dtype == bool:
                out[k] = torch.as_tensor(val, dtype=torch.bool, device=device)
            elif val.dtype == np.int64:
                out[k] = torch.as_tensor(val, dtype=torch.long, device=device)
            elif val.dtype == np.float16:
                out[k] = torch.as_tensor(val, device=device).float()
            else:
                out[k] = torch.as_tensor(val, dtype=torch.float32, device=device)
        elif isinstance(val, torch.Tensor):
            out[k] = val.to(device)
    return out


# ==============================================================================
# Iter 2: Dual-Depth DirectRole (32,836 params)
# ==============================================================================

class DualDepthCoordArbiter(nn.Module):
    def __init__(self, d2: int = 4096, max_span_words: int = 4):
        super().__init__()
        self.c_p1 = SpanPointerHead(d2, max_span_words)
        self.c_p2 = SpanPointerHead(d2, max_span_words)
        self.q_p1 = SpanPointerHead(d2, max_span_words)
        self.q_p2 = SpanPointerHead(d2, max_span_words)
        self.s_sup = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))
        self.s_cmp = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))

    def forward_batch(self, bt: dict, sym_q: float = 0.0, hard_eval: bool = False) -> dict:
        lq1, pq1 = _span_logits_batched(self.q_p1, bt["q_dual"], bt["q_pos"], bt["sp_qs"], bt["sp_qe"], bt["sp_qlen"], bt["q_smask"], sym_offset=-sym_q, temp=0.35)
        lq2, pq2 = _span_logits_batched(self.q_p2, bt["q_dual"], bt["q_pos"], bt["sp_qs"], bt["sp_qe"], bt["sp_qlen"], bt["q_smask"], sym_offset=sym_q, temp=0.35)
        q_ov = ((pq1 @ bt["wq_inc"]) * (pq2 @ bt["wq_inc"])).sum(dim=-1)

        q1_idx, q2_idx = pq1.argmax(dim=-1), pq2.argmax(dim=-1)
        if hard_eval:
            q1_u = F.one_hot(q1_idx, num_classes=pq1.shape[1]).float()
            q2_u = F.one_hot(q2_idx, num_classes=pq2.shape[1]).float()
        else:
            q1_u, q2_u = pq1, pq2

        m1 = (q1_u * bt["inv_grid"]).sum(dim=-1)
        m2 = (q2_u * bt["inv_grid"]).sum(dim=-1)
        cmp_logit = self.s_cmp[0] * m1 + self.s_cmp[1] * m2 + self.s_cmp[2] * m1 * m2 + self.s_cmp[3]

        lc1, pa1 = _span_logits_batched(self.c_p1, bt["c_dual"], bt["c_pos"], bt["sp_cs"], bt["sp_ce"], bt["sp_clen"], bt["c_smask"], temp=0.35)
        lc2, pa2 = _span_logits_batched(self.c_p2, bt["c_dual"], bt["c_pos"], bt["sp_cs"], bt["sp_ce"], bt["sp_clen"], bt["c_smask"], temp=0.35)
        c_ov = (((pa1 @ bt["wc_inc"]) * (pa2 @ bt["wc_inc"])).sum(dim=-1) * bt["c_cmask"].float()).sum(dim=-1)

        a1_idx, a2_idx = pa1.argmax(dim=-1), pa2.argmax(dim=-1)
        if hard_eval:
            ph_u = F.one_hot(a1_idx, num_classes=pa1.shape[-1]).float()
            po_u = F.one_hot(a2_idx, num_classes=pa2.shape[-1]).float()
        else:
            ph_u, po_u = pa1, pa2

        s1 = torch.einsum("bkc,bkcq,bq->bk", ph_u, bt["eq_grid"], q1_u)
        s2 = torch.einsum("bkc,bkcq,bq->bk", po_u, bt["eq_grid"], q2_u)
        cl = (self.s_sup[0] * s1 + self.s_sup[1] * s2 + self.s_sup[2] * s1 * s2 + self.s_sup[3]).masked_fill(~bt["c_cmask"], -1e9)
        return {
            "cand_logits": cl, "cmp_logit": cmp_logit, "q_ov": q_ov, "c_ov": c_ov,
            "q1_idx": q1_idx, "q2_idx": q2_idx, "h_idx": a1_idx, "o_idx": a2_idx,
            "pq1": pq1, "pq2": pq2, "pc1": pa1, "pc2": pa2,
            "lq1": lq1, "lq2": lq2, "lc1": lc1, "lc2": lc2, "s1": s1, "s2": s2,
        }


# ==============================================================================
# Iter 3: Query-Anchored Antisymmetric Pairwise Role Arbiter
# ==============================================================================

class QueryAnchoredAntisymArbiter(nn.Module):
    """
    1. Locate query arguments (S, O) on compiler-normalized question q_norm using dual-depth pointers.
    2. Anchor into each candidate c_j strictly via exact canonical token-ID matches of S and O.
    3. If both S and O exist cleanly as disjoint spans inside c_j, extract [h_S, h_O, h_mid, h_left]:
       - Argumenthood gate g_arg distinguishes true relational arguments from modifier bystanders.
       - Antisymmetric direction head delta(S, O) = psi(S, O, mid, ord) - psi(O, S, mid, -ord)
         guarantees delta(S, O) = -delta(O, S), blocking reversed pairs identically.
    """

    def __init__(self, d2: int = 4096, rank: int = 32, max_span_words: int = 4):
        super().__init__()
        self.q_p1 = SpanPointerHead(d2, max_span_words)
        self.q_p2 = SpanPointerHead(d2, max_span_words)
        self.s_cmp = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))

        # Compress high-dim dual features before bilinear / MLP argument & direction checks
        self.proj_ent = nn.Linear(d2, rank)
        self.proj_ctx = nn.Linear(d2, rank)
        self.arg_head = nn.Sequential(nn.Linear(4 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.dir_head = nn.Sequential(nn.Linear(3 * rank + 1, 32), nn.GELU(), nn.Linear(32, 1))

    def _pool_relative(self, bt: dict, c_pS: torch.Tensor, c_pO: torch.Tensor, hard_eval: bool) -> dict:
        c_span_vecs = torch.einsum("cw,bkwd->bkcd", bt["wc_norm"], bt["c_dual"])  # (B, K, S_c, d2)
        h_S = torch.einsum("bkc,bkcd->bkd", c_pS, c_span_vecs)
        h_O = torch.einsum("bkc,bkcd->bkd", c_pO, c_span_vecs)

        # Span word boundaries [i..j]
        sp_s, sp_e = bt["sp_cs_idx"], bt["sp_ce_idx"]  # (S_c,)
        s_S = (c_pS * sp_s).sum(dim=-1)  # (B, K)
        e_S = (c_pS * sp_e).sum(dim=-1)
        s_O = (c_pO * sp_s).sum(dim=-1)
        e_O = (c_pO * sp_e).sum(dim=-1)

        s_first_is_S = (s_S < s_O)
        end_left_ent = torch.where(s_first_is_S, e_S, e_O).unsqueeze(-1)     # (B, K, 1)
        start_right_ent = torch.where(s_first_is_S, s_O, s_S).unsqueeze(-1)
        start_left_ent = torch.where(s_first_is_S, s_S, s_O).unsqueeze(-1)

        w_idx = bt["c_widx"]  # (B, K, M)
        wmask = bt["c_wmask"].float()
        if hard_eval:
            mid_w = ((w_idx > end_left_ent + 0.1) & (w_idx < start_right_ent - 0.1)).float() * wmask
            left_w = (w_idx < start_left_ent - 0.1).float() * wmask
        else:
            mid_w = torch.sigmoid(8.0 * (w_idx - end_left_ent - 0.5)) * torch.sigmoid(8.0 * (start_right_ent - w_idx - 0.5)) * wmask
            left_w = torch.sigmoid(8.0 * (start_left_ent - w_idx - 0.5)) * wmask

        h_mid = torch.einsum("bkm,bkmd->bkd", mid_w / mid_w.sum(dim=-1, keepdim=True).clamp(min=1.0), bt["c_dual"])
        h_left = torch.einsum("bkm,bkmd->bkd", left_w / left_w.sum(dim=-1, keepdim=True).clamp(min=1.0), bt["c_dual"])
        ord_sign = torch.where(s_first_is_S, torch.ones_like(s_S), -torch.ones_like(s_S))

        h_left_arg = torch.where(s_first_is_S.unsqueeze(-1), h_S, h_O)
        h_right_arg = torch.where(s_first_is_S.unsqueeze(-1), h_O, h_S)
        return {
            "h_S": h_S, "h_O": h_O, "h_mid": h_mid, "h_left": h_left,
            "h_left_arg": h_left_arg, "h_right_arg": h_right_arg, "ord_sign": ord_sign,
        }

    def forward_batch(self, bt: dict, sym_q: float = 0.0, hard_eval: bool = False) -> dict:
        lq1, pq1 = _span_logits_batched(self.q_p1, bt["q_dual"], bt["q_pos"], bt["sp_qs"], bt["sp_qe"], bt["sp_qlen"], bt["q_smask"], sym_offset=-sym_q, temp=0.35)
        lq2, pq2 = _span_logits_batched(self.q_p2, bt["q_dual"], bt["q_pos"], bt["sp_qs"], bt["sp_qe"], bt["sp_qlen"], bt["q_smask"], sym_offset=sym_q, temp=0.35)
        q_ov = ((pq1 @ bt["wq_inc"]) * (pq2 @ bt["wq_inc"])).sum(dim=-1)

        q1_idx, q2_idx = pq1.argmax(dim=-1), pq2.argmax(dim=-1)
        if hard_eval:
            q1_u = F.one_hot(q1_idx, num_classes=pq1.shape[1]).float()
            q2_u = F.one_hot(q2_idx, num_classes=pq2.shape[1]).float()
        else:
            q1_u, q2_u = pq1, pq2

        m1 = (q1_u * bt["inv_grid"]).sum(dim=-1)
        m2 = (q2_u * bt["inv_grid"]).sum(dim=-1)
        cmp_logit = self.s_cmp[0] * m1 + self.s_cmp[1] * m2 + self.s_cmp[2] * m1 * m2 + self.s_cmp[3]

        # Exact canonical lookup of query S & O spans inside each candidate c_j
        mS = torch.einsum("bkcq,bq->bkc", bt["eq_grid"], q1_u)
        mO = torch.einsum("bkcq,bq->bkc", bt["eq_grid"], q2_u)

        sumS = mS.sum(dim=-1, keepdim=True)
        sumO = mO.sum(dim=-1, keepdim=True)
        c_pS = mS / (sumS + 1e-8)
        c_pO = mO / (sumO + 1e-8)
        if hard_eval:
            # Disallow overlapping identical candidate words
            spS_idx = mS.argmax(dim=-1)
            spO_idx = mO.argmax(dim=-1)
            c_pS = F.one_hot(spS_idx, num_classes=mS.shape[-1]).float() * (sumS > 0.5).float()
            c_pO = F.one_hot(spO_idx, num_classes=mO.shape[-1]).float() * (sumO > 0.5).float()
        else:
            spS_idx = mS.argmax(dim=-1)
            spO_idx = mO.argmax(dim=-1)

        occ_SO = ((c_pS @ bt["wc_inc"]) * (c_pO @ bt["wc_inc"])).sum(dim=-1)
        has_both = (mS.max(dim=-1).values > 0.5).float() * (mO.max(dim=-1).values > 0.5).float() * (occ_SO < 0.25).float() * bt["c_cmask"].float()

        pooled = self._pool_relative(bt, c_pS, c_pO, hard_eval=hard_eval)
        z_S = self.proj_ent(pooled["h_S"])
        z_O = self.proj_ent(pooled["h_O"])
        z_la = self.proj_ent(pooled["h_left_arg"])
        z_ra = self.proj_ent(pooled["h_right_arg"])
        z_mid = self.proj_ctx(pooled["h_mid"])
        z_left = self.proj_ctx(pooled["h_left"])

        # 1. Argumenthood gate: symmetric wrt S<->O via (left_arg, right_arg)
        arg_logit = self.arg_head(torch.cat([z_la, z_ra, z_mid, z_left], dim=-1)).squeeze(-1)

        # 2. Antisymmetric direction score: delta(S, O) = -delta(O, S) guaranteed
        f_fwd = torch.cat([z_S, z_O, z_mid, pooled["ord_sign"].unsqueeze(-1)], dim=-1)
        f_rev = torch.cat([z_O, z_S, z_mid, -pooled["ord_sign"].unsqueeze(-1)], dim=-1)
        dir_logit = self.dir_head(f_fwd).squeeze(-1) - self.dir_head(f_rev).squeeze(-1)

        # Combined candidate support probability -> logit
        p_sup_c = has_both * torch.sigmoid(arg_logit) * torch.sigmoid(dir_logit)
        # Keep logit bounded smoothly in [-12, 12] for stable BCE
        p_clamped = p_sup_c.clamp(min=1e-5, max=1.0 - 1e-5)
        cand_logits = torch.log(p_clamped / (1.0 - p_clamped))
        cand_logits = torch.where(has_both > 0.5, cand_logits, torch.full_like(cand_logits, -20.0))
        cand_logits = cand_logits.masked_fill(~bt["c_cmask"], -1e9)

        return {
            "cand_logits": cand_logits, "cmp_logit": cmp_logit, "q_ov": q_ov,
            "q1_idx": q1_idx, "q2_idx": q2_idx, "h_idx": spS_idx, "o_idx": spO_idx,
            "pq1": pq1, "pq2": pq2, "lq1": lq1, "lq2": lq2,
            "has_both": has_both, "arg_logit": arg_logit, "dir_logit": dir_logit,
        }

    def forward_gold_cands(self, bt: dict) -> dict:
        """Supervise arg_head & dir_head over gold (holder, held) spans on all valid candidates."""
        n_sc = bt["c_smask"].shape[-1]
        g_ch = F.one_hot(bt["gold_ch"].clamp(min=0), num_classes=n_sc).float()
        g_co = F.one_hot(bt["gold_co"].clamp(min=0), num_classes=n_sc).float()
        pooled = self._pool_relative(bt, g_ch, g_co, hard_eval=True)
        z_S = self.proj_ent(pooled["h_S"])
        z_O = self.proj_ent(pooled["h_O"])
        z_la = self.proj_ent(pooled["h_left_arg"])
        z_ra = self.proj_ent(pooled["h_right_arg"])
        z_mid = self.proj_ctx(pooled["h_mid"])
        z_left = self.proj_ctx(pooled["h_left"])

        arg_logit = self.arg_head(torch.cat([z_la, z_ra, z_mid, z_left], dim=-1)).squeeze(-1)
        f_fwd = torch.cat([z_S, z_O, z_mid, pooled["ord_sign"].unsqueeze(-1)], dim=-1)
        f_rev = torch.cat([z_O, z_S, z_mid, -pooled["ord_sign"].unsqueeze(-1)], dim=-1)
        dir_logit = self.dir_head(f_fwd).squeeze(-1) - self.dir_head(f_rev).squeeze(-1)
        return {"arg_logit": arg_logit, "dir_logit": dir_logit}


# ==============================================================================
# Iter 4 Complementary Observer: OrderedArgs + Intervening-Predicate Voice
# ==============================================================================

class OrderedPredVoiceArbiter(nn.Module):
    """
    Upgraded FF07 D1 architecture solving multi-word pooling dilution:
      - Unconditioned candidate ordered-argument span pointers c_p1 (left arg), c_p2 (right arg)
      - Intervening-predicate voice router w_v([h_left_arg ; h_right_arg ; h_mid])
      - Dual-depth query span pointers q_p1, q_p2 + exact canonical token-ID match
    """

    def __init__(self, d2: int = 4096, rank: int = 32, max_span_words: int = 4):
        super().__init__()
        self.c_p1 = SpanPointerHead(d2, max_span_words)
        self.c_p2 = SpanPointerHead(d2, max_span_words)
        self.q_p1 = SpanPointerHead(d2, max_span_words)
        self.q_p2 = SpanPointerHead(d2, max_span_words)
        self.proj_v = nn.Linear(d2, rank)
        self.voice_mlp = nn.Sequential(nn.Linear(3 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.s_sup = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))
        self.s_cmp = nn.Parameter(torch.tensor([3.0, 3.0, 4.0, -3.5], dtype=torch.float32))

    def forward_batch(self, bt: dict, sym_q: float = 0.0, sym_c: float = 0.0, hard_eval: bool = False) -> dict:
        lq1, pq1 = _span_logits_batched(self.q_p1, bt["q_dual"], bt["q_pos"], bt["sp_qs"], bt["sp_qe"], bt["sp_qlen"], bt["q_smask"], sym_offset=-sym_q, temp=0.35)
        lq2, pq2 = _span_logits_batched(self.q_p2, bt["q_dual"], bt["q_pos"], bt["sp_qs"], bt["sp_qe"], bt["sp_qlen"], bt["q_smask"], sym_offset=sym_q, temp=0.35)
        q_ov = ((pq1 @ bt["wq_inc"]) * (pq2 @ bt["wq_inc"])).sum(dim=-1)

        q1_idx, q2_idx = pq1.argmax(dim=-1), pq2.argmax(dim=-1)
        if hard_eval:
            q1_u = F.one_hot(q1_idx, num_classes=pq1.shape[1]).float()
            q2_u = F.one_hot(q2_idx, num_classes=pq2.shape[1]).float()
        else:
            q1_u, q2_u = pq1, pq2

        m1 = (q1_u * bt["inv_grid"]).sum(dim=-1)
        m2 = (q2_u * bt["inv_grid"]).sum(dim=-1)
        cmp_logit = self.s_cmp[0] * m1 + self.s_cmp[1] * m2 + self.s_cmp[2] * m1 * m2 + self.s_cmp[3]

        lc1, pa1 = _span_logits_batched(self.c_p1, bt["c_dual"], bt["c_pos"], bt["sp_cs"], bt["sp_ce"], bt["sp_clen"], bt["c_smask"], sym_offset=-sym_c, temp=0.35)
        lc2, pa2 = _span_logits_batched(self.c_p2, bt["c_dual"], bt["c_pos"], bt["sp_cs"], bt["sp_ce"], bt["sp_clen"], bt["c_smask"], sym_offset=sym_c, temp=0.35)
        c_ov = (((pa1 @ bt["wc_inc"]) * (pa2 @ bt["wc_inc"])).sum(dim=-1) * bt["c_cmask"].float()).sum(dim=-1)

        a1_idx, a2_idx = pa1.argmax(dim=-1), pa2.argmax(dim=-1)
        pa1_u = F.one_hot(a1_idx, num_classes=pa1.shape[-1]).float() if hard_eval else pa1
        pa2_u = F.one_hot(a2_idx, num_classes=pa2.shape[-1]).float() if hard_eval else pa2

        # Pool intervening predicate span between arg1 and arg2 cleanly
        c_span_vecs = torch.einsum("cw,bkwd->bkcd", bt["wc_norm"], bt["c_dual"])
        h_a1 = torch.einsum("bkc,bkcd->bkd", pa1_u, c_span_vecs)
        h_a2 = torch.einsum("bkc,bkcd->bkd", pa2_u, c_span_vecs)
        e1 = (pa1_u * bt["sp_ce_idx"]).sum(dim=-1).unsqueeze(-1)
        s2_p = (pa2_u * bt["sp_cs_idx"]).sum(dim=-1).unsqueeze(-1)
        lo_p = torch.minimum(e1, s2_p)
        hi_p = torch.maximum((pa1_u * bt["sp_cs_idx"]).sum(dim=-1).unsqueeze(-1), s2_p)
        w_idx = bt["c_widx"]
        wmask = bt["c_wmask"].float()
        if hard_eval:
            mid_w = ((w_idx > lo_p + 0.1) & (w_idx < hi_p - 0.1)).float() * wmask
        else:
            mid_w = torch.sigmoid(8.0 * (w_idx - lo_p - 0.5)) * torch.sigmoid(8.0 * (hi_p - w_idx - 0.5)) * wmask
        h_mid = torch.einsum("bkm,bkmd->bkd", mid_w / mid_w.sum(dim=-1, keepdim=True).clamp(min=1.0), bt["c_dual"])

        v = torch.sigmoid(self.voice_mlp(torch.cat([self.proj_v(h_a1), self.proj_v(h_a2), self.proj_v(h_mid)], dim=-1)).squeeze(-1))
        if hard_eval:
            is_pas = (v >= 0.5).float().unsqueeze(-1)
            ph_u = (1.0 - is_pas) * pa1_u + is_pas * pa2_u
            po_u = is_pas * pa1_u + (1.0 - is_pas) * pa2_u
            h_idx = torch.where(v >= 0.5, a2_idx, a1_idx)
            o_idx = torch.where(v >= 0.5, a1_idx, a2_idx)
        else:
            vu = v.unsqueeze(-1)
            ph_u = (1.0 - vu) * pa1_u + vu * pa2_u
            po_u = vu * pa1_u + (1.0 - vu) * pa2_u
            h_idx = torch.where(v >= 0.5, a2_idx, a1_idx)
            o_idx = torch.where(v >= 0.5, a1_idx, a2_idx)

        s1 = torch.einsum("bkc,bkcq,bq->bk", ph_u, bt["eq_grid"], q1_u)
        s2 = torch.einsum("bkc,bkcq,bq->bk", po_u, bt["eq_grid"], q2_u)
        cl = (self.s_sup[0] * s1 + self.s_sup[1] * s2 + self.s_sup[2] * s1 * s2 + self.s_sup[3]).masked_fill(~bt["c_cmask"], -1e9)
        return {
            "cand_logits": cl, "cmp_logit": cmp_logit, "q_ov": q_ov, "c_ov": c_ov,
            "q1_idx": q1_idx, "q2_idx": q2_idx, "h_idx": h_idx, "o_idx": o_idx,
            "pq1": pq1, "pq2": pq2, "pc1": pa1, "pc2": pa2,
            "lq1": lq1, "lq2": lq2, "lc1": lc1, "lc2": lc2, "v": v, "s1": s1, "s2": s2,
        }


# ==============================================================================
# Shared Chunked Training & Inference Engine
# ==============================================================================

def fit_dual_model(
    model_kind: str,
    feat: dict,
    u_tr: np.ndarray,
    rows_tr: list[dict],
    anns_tr: list[dict],
    epochs: int = 240,
    seed: int = 20261117,
    device_str: str = "cuda",
) -> dict:
    """Train DualDepthCoordArbiter, QueryAnchoredAntisymArbiter, or OrderedPredVoiceArbiter chunked in CUDA."""
    t0 = time.perf_counter()
    torch.manual_seed(seed)
    device = torch.device(device_str if (device_str == "cuda" and torch.cuda.is_available()) else "cpu")
    stats = _build_dual_stats(feat, u_tr)

    # Note: model trains on BASE un-negated label (pre-NOT!) while compile_negation_and_modality extracted q_norm!
    y_base = np.asarray([r["base_label"] for r in rows_tr], dtype=np.int64)
    n = len(u_tr)
    chunk_sz = 260
    chunks = []
    for st in range(0, n, chunk_sz):
        en = min(n, st + chunk_sz)
        pad = _pack_dual_chunk(feat, u_tr[st:en], stats, max_span_words=4, annotations=anns_tr[st:en])
        # Keep chunk on CPU float16/bool/long or move on-the-fly cleanly; on 12GB VRAM 8 chunks easily fit on CPU and transfer <1ms
        chunks.append((pad, torch.as_tensor(y_base[st:en], dtype=torch.long)))

    d2 = 2 * int(feat["hidden"])
    if model_kind == "dual_d2":
        model = DualDepthCoordArbiter(d2=d2, max_span_words=4).to(device)
    elif model_kind == "query_anchored":
        model = QueryAnchoredAntisymArbiter(d2=d2, rank=32, max_span_words=4).to(device)
    elif model_kind == "ordered_voice":
        model = OrderedPredVoiceArbiter(d2=d2, rank=32, max_span_words=4).to(device)
    else:
        raise ValueError(model_kind)

    pg_main, pg_gate = [], []
    for pname, p in model.named_parameters():
        if any(tok in pname for tok in ("s_sup", "s_cmp", "len_bias", "pos_scale")):
            pg_gate.append(p)
        else:
            pg_main.append(p)
    opt = torch.optim.AdamW(
        [
            {"params": pg_main, "weight_decay": 0.04, "lr": 1.5e-2},
            {"params": pg_gate, "weight_decay": 0.0, "lr": 4e-2},
        ]
    )

    for ep in range(epochs):
        sym_q = max(0.0, 0.35 * (1.0 - ep / 50.0))
        sym_c = max(0.0, 0.35 * (1.0 - ep / 50.0))
        opt.zero_grad()

        for pad, ys_cpu in chunks:
            bt = _pad_to_device(pad, device)
            ys = ys_cpu.to(device)
            if model_kind == "ordered_voice":
                out = model.forward_batch(bt, sym_q=sym_q, sym_c=sym_c, hard_eval=False)
            else:
                out = model.forward_batch(bt, sym_q=sym_q, hard_eval=False)

            cmask = bt["c_cmask"]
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
                mean_c = (bce_all * cm_neg.float()).sum(dim=1) / cm_neg.sum(dim=1).clamp(min=1).float()
                loss = loss + (0.55 * F.binary_cross_entropy_with_logits(mx_n, torch.zeros_like(mx_n)) + 0.45 * mean_c).sum()

            ns_r = (ys == 1) | (ys == 2)
            if ns_r.any():
                loss = loss + F.binary_cross_entropy_with_logits(out["cmp_logit"][ns_r], (ys[ns_r] == 1).float()) * ns_r.sum()

            loss = loss + 0.5 * out["q_ov"].sum()
            if "c_ov" in out:
                loss = loss + 0.5 * out["c_ov"].sum()

            # Auxiliary training-only span supervision
            loss = loss + 0.30 * (F.cross_entropy(out["lq1"], bt["gold_q1"], reduction="sum") + F.cross_entropy(out["lq2"], bt["gold_q2"], reduction="sum"))
            if model_kind == "dual_d2":
                loss = loss + 0.30 * (F.cross_entropy(out["lc1"][cmask], bt["gold_ch"][cmask], reduction="sum") + F.cross_entropy(out["lc2"][cmask], bt["gold_co"][cmask], reduction="sum"))
            elif model_kind == "ordered_voice":
                loss = loss + 0.30 * (F.cross_entropy(out["lc1"][cmask], bt["gold_ca1"][cmask], reduction="sum") + F.cross_entropy(out["lc2"][cmask], bt["gold_ca2"][cmask], reduction="sum"))
                loss = loss + 0.35 * F.binary_cross_entropy(out["v"][cmask], bt["gold_v"][cmask], reduction="sum")
            elif model_kind == "query_anchored":
                # 1. Explicit supervision across ALL valid candidate sentences via gold argument spans (holder, held)
                if cmask.any():
                    gold_out = model.forward_gold_cands(bt)
                    loss = loss + 0.35 * F.binary_cross_entropy_with_logits(gold_out["arg_logit"][cmask], torch.ones_like(gold_out["arg_logit"][cmask]), reduction="sum")
                    loss = loss + 0.45 * F.binary_cross_entropy_with_logits(gold_out["dir_logit"][cmask], torch.ones_like(gold_out["dir_logit"][cmask]), reduction="sum")
                # 2. Explicit Argumenthood Gate supervision when both S and O appear in c_j (decisive OR reversed = 1; bystander = 0!)
                hb = out["has_both"] > 0.5
                if hb.any():
                    match_fwd = (out["h_idx"] == bt["gold_ch"]) & (out["o_idx"] == bt["gold_co"])
                    match_rev = (out["h_idx"] == bt["gold_co"]) & (out["o_idx"] == bt["gold_ch"])
                    y_arg = (match_fwd | match_rev).float()
                    loss = loss + 0.40 * F.binary_cross_entropy_with_logits(out["arg_logit"][hb], y_arg[hb], reduction="sum")
                    y_dir_mask = hb & (match_fwd | match_rev)
                    if y_dir_mask.any():
                        loss = loss + 0.50 * F.binary_cross_entropy_with_logits(out["dir_logit"][y_dir_mask], match_fwd[y_dir_mask].float(), reduction="sum")

            (loss / float(n)).backward()
            del bt, out, ys, loss
        opt.step()

    model.eval()
    return {
        "model": model.cpu(),
        "model_kind": model_kind,
        "stats": stats,
        "parameters": int(sum(p.numel() for p in model.parameters())),
        "fit_seconds": time.perf_counter() - t0,
    }


def run_dual_inference(
    bundle: dict,
    feat: dict,
    unique_items: list[dict],
    prem_metas: list[dict],
    u_idxs: np.ndarray,
    chunk_size: int = 256,
    device_str: str = "cuda",
) -> dict:
    """Chunked pure-inference evaluation returning PremiseReceipts & per-premise diagnostic scalars."""
    t0 = time.perf_counter()
    device = torch.device(device_str if (device_str == "cuda" and torch.cuda.is_available()) else "cpu")
    model = bundle["model"].to(device).eval()
    stats = bundle["stats"]
    kind = bundle["model_kind"]
    n = len(u_idxs)

    receipts: list[PremiseReceipt] = []
    extra = {
        "p_raw": np.zeros((n, 3), dtype=np.float64),
        "p_adj": np.zeros((n, 3), dtype=np.float64),
        "arg_gate_max": np.zeros(n, dtype=np.float64),
        "dir_margin_min": np.full(n, 99.0, dtype=np.float64),
        "has_both_any": np.zeros(n, dtype=bool),
    }

    with torch.inference_mode():
        for st in range(0, n, chunk_sz := chunk_size):
            en = min(n, st + chunk_sz)
            u_sub = u_idxs[st:en]
            pad = _pack_dual_chunk(feat, u_sub, stats, max_span_words=4, annotations=None)
            bt = _pad_to_device(pad, device)
            out = model.forward_batch(bt, sym_q=0.0, hard_eval=True)

            cmask_np = pad["c_cmask"]
            p_closed = torch.sigmoid(out["cmp_logit"]).cpu().numpy().astype(np.float64)
            cl_np = out["cand_logits"].cpu().numpy().astype(np.float64)
            q1_np = out["q1_idx"].cpu().numpy()
            q2_np = out["q2_idx"].cpu().numpy()
            h_np = out["h_idx"].cpu().numpy()
            o_np = out["o_idx"].cpu().numpy()
            pq1_np = out["pq1"].cpu()
            pq2_np = out["pq2"].cpu()
            qm_np = bt["q_smask"].cpu()

            hb_np = out["has_both"].cpu().numpy() if "has_both" in out else None
            ag_np = torch.sigmoid(out["arg_logit"]).cpu().numpy() if "arg_logit" in out else None
            dl_np = out["dir_logit"].cpu().numpy() if "dir_logit" in out else None
            s1_np = out["s1"].cpu().numpy() if "s1" in out else None
            s2_np = out["s2"].cpu().numpy() if "s2" in out else None

            sp_qs = pad["sp_qs"].tolist()
            sp_qe = pad["sp_qe"].tolist()
            sp_cs = pad["sp_cs"].tolist()
            sp_ce = pad["sp_ce"].tolist()

            for loc_i in range(en - st):
                g_i = st + loc_i
                u = int(u_sub[loc_i])
                it = unique_items[u]
                txt = it["text"]
                meta = prem_metas[g_i]
                op = meta.get("operator_id", "IDENTITY")

                if cmask_np[loc_i].any():
                    mx = float(np.max(cl_np[loc_i, cmask_np[loc_i]]))
                    ps = 1.0 / (1.0 + np.exp(-mx))
                else:
                    ps = 0.0
                pc = p_closed[loc_i]
                p_raw = np.array([ps, (1.0 - ps) * pc, (1.0 - ps) * (1.0 - pc)], dtype=np.float64)
                p_adj = w03.apply_operator(p_raw, "NOT") if op == "NOT" else p_raw
                st_id = int(np.argmax(p_adj))
                margin = float(np.sort(p_adj)[-1] - np.sort(p_adj)[-2])

                q1_g, q2_g = int(q1_np[loc_i]), int(q2_np[loc_i])
                q1_str = " ".join(txt[feat["q_w_spans"][u][w][0] : feat["q_w_spans"][u][w][1]] for w in range(sp_qs[q1_g], sp_qe[q1_g] + 1))
                q2_str = " ".join(txt[feat["q_w_spans"][u][w][0] : feat["q_w_spans"][u][w][1]] for w in range(sp_qs[q2_g], sp_qe[q2_g] + 1))
                in_inv = {"subj": bool(pad["inv_grid"][loc_i, q1_g] > 0.5), "obj": bool(pad["inv_grid"][loc_i, q2_g] > 0.5)}
                q_ent = 0.5 * (_norm_entropy(pq1_np[loc_i], qm_np[loc_i]) + _norm_entropy(pq2_np[loc_i], qm_np[loc_i]))

                matched_ev = []
                nc = int(cmask_np[loc_i].sum())
                for j in range(nc):
                    is_match = (cl_np[loc_i, j] > 0.0) if kind == "query_anchored" else (s1_np[loc_i, j] > 0.5 and s2_np[loc_i, j] > 0.5)
                    if is_match:
                        hg, og = int(h_np[loc_i, j]), int(o_np[loc_i, j])
                        h_str = " ".join(txt[feat["c_w_spans"][u][j][w][0] : feat["c_w_spans"][u][j][w][1]] for w in range(sp_cs[hg], sp_ce[hg] + 1))
                        o_str = " ".join(txt[feat["c_w_spans"][u][j][w][0] : feat["c_w_spans"][u][j][w][1]] for w in range(sp_cs[og], sp_ce[og] + 1))
                        matched_ev.append({"cand_idx": j, "sentence": it["cand_sentences"][j], "holder_span": h_str, "held_span": o_str, "exact_id_match": True})

                extra["p_raw"][g_i] = p_raw
                extra["p_adj"][g_i] = p_adj
                if hb_np is not None and nc > 0:
                    hb_row = hb_np[loc_i, :nc] > 0.5
                    if hb_row.any():
                        extra["has_both_any"][g_i] = True
                        extra["arg_gate_max"][g_i] = float(np.max(ag_np[loc_i, :nc][hb_row]))
                        extra["dir_margin_min"][g_i] = float(np.min(np.abs(dl_np[loc_i, :nc][hb_row])))

                receipts.append(
                    PremiseReceipt(
                        premise_idx=int(meta.get("premise_idx", g_i)),
                        question_text=meta["raw_question"],
                        operator_id=op,
                        state=PREMISE_LABELS[st_id],
                        state_id=st_id,
                        probs=[float(x) for x in p_adj],
                        margin=margin,
                        q_ptr_entropy=q_ent,
                        c_ptr_entropy_max=0.0,
                        selected_q_subj=q1_str,
                        selected_q_obj=q2_str,
                        in_inventory=in_inv,
                        matched_evidence=matched_ev,
                        envelope_warnings=[],
                    )
                )
            del bt, out

    model.cpu()
    return {"receipts": receipts, "extra": extra, "inference_seconds": time.perf_counter() - t0}


# ==============================================================================
# Iter 4 Hybrid Composition + Verified Selective Evidence Qualification
# ==============================================================================

def combine_iter4_hybrid(
    res_iter3: dict,
    res_voice: dict,
    prem_metas: list[dict],
    selective_verify: bool = False,
    tau_dir: float = 1.25,
    tau_q_ent: float = 0.45,
) -> dict:
    """
    Combine QueryAnchoredAntisymArbiter (Iter3) and OrderedPredVoiceArbiter log-odds.
    When `selective_verify=True`, routes ambiguous/disagreed candidate pairs or degenerate/uncertain
    query extractions to UNKNOWN instead of asserting high-confidence CONTRADICTED/SUPPORTED.
    """
    t0 = time.perf_counter()
    p3 = np.clip(res_iter3["extra"]["p_adj"], 1e-6, 1.0 - 1e-6)
    pv = np.clip(res_voice["extra"]["p_adj"], 1e-6, 1.0 - 1e-6)
    p_mix = np.exp(0.30 * np.log(p3) + 0.70 * np.log(pv))
    p_mix /= p_mix.sum(axis=1, keepdims=True)

    r3_list = res_iter3["receipts"]
    rv_list = res_voice["receipts"]
    hb = res_iter3["extra"]["has_both_any"]
    ag = res_iter3["extra"]["arg_gate_max"]
    dm = res_iter3["extra"]["dir_margin_min"]

    out_receipts: list[PremiseReceipt] = []
    deferred_count = 0
    for i, (r3, rv, meta) in enumerate(zip(r3_list, rv_list, prem_metas)):
        pr = p_mix[i]
        st_id = int(np.argmax(pr))
        margin = float(np.sort(pr)[-1] - np.sort(pr)[-2])
        warnings = []

        if selective_verify:
            # Verify Span Consistency & Direction Agreement
            if r3.selected_q_subj == r3.selected_q_obj:
                warnings.append("degenerate_same_arg")
            if r3.q_ptr_entropy > tau_q_ent or rv.q_ptr_entropy > tau_q_ent:
                warnings.append("high_query_entropy")
            if r3.selected_q_subj != rv.selected_q_subj or r3.selected_q_obj != rv.selected_q_obj:
                warnings.append("query_span_disagreement")
            # Ambiguous argument-pair direction: both S & O co-occur as arguments, yet observers disagree or low dir margin
            if hb[i] and ag[i] > 0.5 and st_id != 2:
                if (r3.state_id != rv.state_id and r3.state_id != 2 and rv.state_id != 2) or dm[i] < tau_dir:
                    warnings.append("unresolved_direction_conflict")

            if warnings:
                st_id = 2  # Explicitly qualify as UNKNOWN rather than risking False-BLOCKED or False-APPLICABLE!
                deferred_count += 1

        out_receipts.append(
            PremiseReceipt(
                premise_idx=r3.premise_idx,
                question_text=meta["raw_question"],
                operator_id=r3.operator_id,
                state=PREMISE_LABELS[st_id],
                state_id=st_id,
                probs=[float(x) for x in pr],
                margin=margin,
                q_ptr_entropy=r3.q_ptr_entropy,
                c_ptr_entropy_max=rv.q_ptr_entropy,
                selected_q_subj=r3.selected_q_subj,
                selected_q_obj=r3.selected_q_obj,
                in_inventory=r3.in_inventory,
                matched_evidence=rv.matched_evidence if rv.matched_evidence else r3.matched_evidence,
                envelope_warnings=warnings,
            )
        )
    return {
        "receipts": out_receipts,
        "deferred_count": deferred_count,
        "inference_seconds": time.perf_counter() - t0,
    }


# ==============================================================================
# Deterministic Symbolic Bounded & Upgraded Lexical Hybrid Controls
# ==============================================================================

class SymbolicBoundedGrounder:
    """
    Bounded symbolic comparator covering ONLY TRAIN_07/FF08 'known' core syntax
    (X holds Y / Y is held by X / Does X hold Y / Is X holding Y / Does X not hold Y).
    Fails explicitly to UNKNOWN on unseen verbs, modifiers, or unmodeled questions — cleanly
    reporting exact supported grammar scope.
    """

    def __init__(self):
        import re
        nr = w09.NAME_RE
        self.q_pats = [
            (re.compile(rf"^Does ({nr}) hold ({nr})\?$"), False),
            (re.compile(rf"^Is ({nr}) holding ({nr})\?$"), False),
            (re.compile(rf"^Does ({nr}) not hold ({nr})\?$"), True),
        ]
        self.s_pats = [
            (re.compile(rf"^({nr}) holds ({nr})\.$"), lambda m: (m.group(1), m.group(2))),
            (re.compile(rf"^({nr}) is held by ({nr})\.$"), lambda m: (m.group(2), m.group(1))),
        ]
        self.inv_prefs = ("Sealed docket inventories cover: ", "Statutory annex lists: ")

    def ground_premises(self, observations: list[str], prem_metas: list[dict]) -> tuple[list[PremiseReceipt], float]:
        t0 = time.perf_counter()
        receipts = []
        for idx, (obs, meta) in enumerate(zip(observations, prem_metas)):
            q = meta["raw_question"]
            subj = item = None
            is_neg = False
            for pat, neg in self.q_pats:
                m = pat.fullmatch(q)
                if m:
                    subj, item, is_neg = m.group(1), m.group(2), neg
                    break
            if subj is None:
                receipts.append(
                    PremiseReceipt(
                        premise_idx=int(meta.get("premise_idx", idx)),
                        question_text=q, operator_id="IDENTITY", state="UNKNOWN", state_id=2,
                        probs=[0.0, 0.0, 1.0], margin=1.0, q_ptr_entropy=0.0, c_ptr_entropy_max=0.0,
                        selected_q_subj="", selected_q_obj="", in_inventory={"subj": False, "obj": False},
                        matched_evidence=[], envelope_warnings=["unsupported_question_grammar"],
                    )
                )
                continue

            holds = set()
            inv = set()
            unparsed = False
            for sent in w05.split_sentences(obs):
                if any(sent.startswith(p) for p in self.inv_prefs):
                    for p in self.inv_prefs:
                        if sent.startswith(p):
                            body = sent[len(p) : -1]
                            if body != "none":
                                inv.update(body.split(", "))
                    continue
                if sent.startswith("Items ") or "borders" in sent or "Log marks" in sent:
                    continue
                matched = False
                for pat, fn in self.s_pats:
                    m = pat.fullmatch(sent)
                    if m:
                        holds.add(fn(m))
                        matched = True
                        break
                if not matched:
                    unparsed = True

            # Strict: if (subj, item) directly parsed, SUPPORTED; if all sentences parsed & both in inv, CONTRADICTED; else UNKNOWN!
            if (subj, item) in holds:
                base = 0
            elif (not unparsed) and (subj in inv) and (item in inv):
                base = 1
            else:
                base = 2
            st_id = (1 if base == 0 else (0 if base == 1 else 2)) if is_neg else base
            pr = [0.0, 0.0, 0.0]
            pr[st_id] = 1.0
            receipts.append(
                PremiseReceipt(
                    premise_idx=int(meta.get("premise_idx", idx)),
                    question_text=q, operator_id="NOT" if is_neg else "IDENTITY",
                    state=PREMISE_LABELS[st_id], state_id=st_id, probs=pr, margin=1.0,
                    q_ptr_entropy=0.0, c_ptr_entropy_max=0.0, selected_q_subj=subj, selected_q_obj=item,
                    in_inventory={"subj": subj in inv, "obj": item in inv}, matched_evidence=[],
                    envelope_warnings=["unparsed_statement_fallback"] if unparsed else [],
                )
            )
        return receipts, time.perf_counter() - t0


def _fit_fast_torch_probe(
    X: np.ndarray,
    y: np.ndarray,
    dim: int,
    seed: int = 20261117,
    epochs: int = 25,
    batch_size: int = 8192,
    lr: float = 0.05,
    weight_decay: float = 1e-4,
    device_str: str = "cuda",
) -> tuple[np.ndarray, np.ndarray]:
    dev = torch.device(device_str if (device_str == "cuda" and torch.cuda.is_available()) else "cpu")
    gen = torch.Generator(device="cpu").manual_seed(seed)
    torch.manual_seed(seed)
    X_t = torch.from_numpy(np.ascontiguousarray(X, dtype=np.float32))
    y_t = torch.from_numpy(np.ascontiguousarray(y, dtype=np.int64))
    head = nn.Linear(dim, 3).to(dev)
    opt = torch.optim.AdamW(head.parameters(), lr=lr, weight_decay=weight_decay)
    n = X_t.shape[0]
    for ep in range(epochs):
        perm = torch.randperm(n, generator=gen)
        for st in range(0, n, batch_size):
            idx = perm[st : st + batch_size]
            xb = X_t[idx].to(dev)
            yb = y_t[idx].to(dev)
            opt.zero_grad(set_to_none=True)
            loss = F.cross_entropy(head(xb), yb)
            loss.backward()
            opt.step()
    w = head.weight.detach().cpu().numpy().astype(np.float32)
    b = head.bias.detach().cpu().numpy().astype(np.float32)
    return w, b


def _eval_fast_probe(probe: tuple[np.ndarray, np.ndarray], X: np.ndarray) -> np.ndarray:
    w, b = probe
    logits = np.asarray(X, dtype=np.float32) @ w.T + b
    logits -= logits.max(axis=-1, keepdims=True)
    ex = np.exp(logits)
    return ex / np.maximum(ex.sum(axis=-1, keepdims=True), 1e-12)


class LexicalHybridGrounder:
    """Upgraded cheap lexical control (char-ngram span boundary probes fit on TRAIN_09 + NegCompiler)."""

    def __init__(self, dim: int = 1024):
        self.dim = dim
        self.q_probe = None
        self.c_probe = None
        self.fit_seconds = 0.0
        self.parameters = 0

    def fit_on_train09(self, rows_tr: list[dict], max_span_words: int = 4, device_str: str = "cuda"):
        t0 = time.perf_counter()
        qx, qy, cx, cy = [], [], [], []
        for r in rows_tr:
            cm = compile_negation_and_modality(r["question"])
            qn = cm["normalized_question"]
            sel = w09.select_item_conditioned_09(r["observation_text"], r["question"])
            built = w05.build_prompt_with_sentence_spans(sel, qn)
            ann = w09.annotate_gold_spans_09(built, r["question"], max_span_words=max_span_words)
            txt, spans = built["text"], built["spans"]

            qws = word_spans(txt, *spans["q"])
            qwords = [txt[s:e] for s, e in qws]
            qpairs = contiguous_span_indices(len(qwords), max_span_words=max_span_words)
            qx.append(_span_ctx_feats(qwords, qpairs, self.dim))
            yl = np.zeros(len(qpairs), dtype=np.int64)
            yl[ann["q_subj_idx"]] = 1
            yl[ann["q_obj_idx"]] = 2
            qy.append(yl)

            for j in range(built["n_candidates"]):
                cws = word_spans(txt, *spans[f"c{j}"])
                cwords = [txt[s:e] for s, e in cws]
                cpairs = contiguous_span_indices(len(cwords), max_span_words=max_span_words)
                cx.append(_span_ctx_feats(cwords, cpairs, self.dim))
                yc = np.zeros(len(cpairs), dtype=np.int64)
                yc[ann["cands"][j]["holder_idx"]] = 1
                yc[ann["cands"][j]["held_idx"]] = 2
                cy.append(yc)

        self.q_probe = _fit_fast_torch_probe(np.concatenate(qx, axis=0), np.concatenate(qy), self.dim, seed=20261117, device_str=device_str)
        self.c_probe = _fit_fast_torch_probe(np.concatenate(cx, axis=0), np.concatenate(cy), self.dim, seed=20261118, device_str=device_str)
        self.fit_seconds = time.perf_counter() - t0
        self.parameters = int(2 * 3 * (self.dim + 1))

    def ground_premises(self, built_norm_items: list[dict], prem_metas: list[dict], max_span_words: int = 4) -> tuple[list[PremiseReceipt], float]:
        t0 = time.perf_counter()
        receipts = []
        for idx, (it, meta) in enumerate(zip(built_norm_items, prem_metas)):
            txt, spans = it["text"], it["spans"]
            op = meta.get("operator_id", "IDENTITY")
            qws = word_spans(txt, *spans["q"])
            qwords = [txt[s:e] for s, e in qws]
            qp = contiguous_span_indices(len(qwords), max_span_words=max_span_words)
            qprobs = _eval_fast_probe(self.q_probe, _span_ctx_feats(qwords, qp, self.dim))
            q1_i, q2_i = int(np.argmax(qprobs[:, 1])), int(np.argmax(qprobs[:, 2]))
            q1_str = " ".join(qwords[qp[q1_i][0] : qp[q1_i][1] + 1]).strip(" ,.:;?").lower()
            q2_str = " ".join(qwords[qp[q2_i][0] : qp[q2_i][1] + 1]).strip(" ,.:;?").lower()

            iws = word_spans(txt, *spans["inv"])
            iwords = [txt[s:e] for s, e in iws]
            ip = contiguous_span_indices(len(iwords), max_span_words=max_span_words)
            inv_set = {" ".join(iwords[a : b + 1]).strip(" ,.:;?").lower() for a, b in ip}

            matched_ev = []
            for j in range(it["n_candidates"]):
                cws = word_spans(txt, *spans[f"c{j}"])
                cwords = [txt[s:e] for s, e in cws]
                cp = contiguous_span_indices(len(cwords), max_span_words=max_span_words)
                cprobs = _eval_fast_probe(self.c_probe, _span_ctx_feats(cwords, cp, self.dim))
                h_i, o_i = int(np.argmax(cprobs[:, 1])), int(np.argmax(cprobs[:, 2]))
                h_str = " ".join(cwords[cp[h_i][0] : cp[h_i][1] + 1]).strip(" ,.:;?").lower()
                o_str = " ".join(cwords[cp[o_i][0] : cp[o_i][1] + 1]).strip(" ,.:;?").lower()
                if h_str == q1_str and o_str == q2_str:
                    matched_ev.append({"cand_idx": j, "sentence": it["cand_sentences"][j], "holder_span": h_str, "held_span": o_str, "exact_id_match": True})

            sup = len(matched_ev) > 0
            closed = (q1_str in inv_set) and (q2_str in inv_set)
            pr_raw = np.array([1.0, 0.0, 0.0]) if sup else (np.array([0.0, 1.0, 0.0]) if closed else np.array([0.0, 0.0, 1.0]))
            pr_adj = w03.apply_operator(pr_raw, "NOT") if op == "NOT" else pr_raw
            st_id = int(np.argmax(pr_adj))
            receipts.append(
                PremiseReceipt(
                    premise_idx=int(meta.get("premise_idx", idx)),
                    question_text=meta["raw_question"], operator_id=op,
                    state=PREMISE_LABELS[st_id], state_id=st_id, probs=[float(x) for x in pr_adj],
                    margin=1.0, q_ptr_entropy=0.0, c_ptr_entropy_max=0.0,
                    selected_q_subj=q1_str, selected_q_obj=q2_str,
                    in_inventory={"subj": q1_str in inv_set, "obj": q2_str in inv_set},
                    matched_evidence=matched_ev, envelope_warnings=[],
                )
            )
        return receipts, time.perf_counter() - t0
