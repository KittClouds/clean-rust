"""Tensor-Product Role-Binding (TP) Architecture Lineage for CLAUDIA-GF (Stage 2+).

Models strictly conforming to the public-input ABI in curriculum.gf_abi:
  model(batch, ids, rounds=None) -> {
      'clause': [B, C, N_CLAUSE, 4],
      'perm': [B, C, 2],
      'fq': [B, Q, 3],
      'q_conflict': [B, Q, 2],
      'c_conflict': [B, C, 2],
  }

Lineage:
- TPv0 (SOURCE_RECONSTRUCTION): Faithful port of historical Claudia/source/tp.py
  (d=128, heads=8, hidden=256, gate_hop=True, N_BIN=10, N_UN=11, N_READ_FEAT=49)
  adapted to gf_abi.py (MAX_ENT=64, D_ID=64, TOK_DIM=9, dynamic gates).
  Intentionally preserves historical channel semantics (signed facts without
  separated M2_pos/M2_neg/M2_slot/M1_slot or OUT_*/PAIR_AT/HOLDS/CONTAINS or
  multi-hop composition) to measure exact historical failure modes on B1/B2/B3.
- TPv0Wide (CAPACITY_CONTROL): Wider TPv0 scaled to match TPv2's parameter count
  within ~10% so gains from TPv1/TPv2 are proven architectural rather than capacity.
- TPv1 (EPISTEMIC_SEPARATED_ROLE_AWARE): Separates M2_pos, M2_neg, M2_slot, M2_goal,
  M1_pos, M1_neg, M1_slot (including OUT_*), M1_goal, adds explicit conflict
  overlap (pos * neg & opposite STATE) and completeness-absence features, plus
  per-role presence and unary/slot readout at candidate unbinding.
- TPv2 (ITERATIVE_MULTI_HOP_COMPOSER): Preserves exact orthonormal entity-ID
  equivariance (U = ids / sqrt(D_ID)), adds R configurable rounds of Frobenius-
  normalized transitive bilinear tensor composition in D_ID x D_ID space for
  REACHABLE and CONTAINS_TRANS, open-frontier (~OUT_*) detection, and dynamic
  GATE_EDGE / GATE_UPSTREAM_REACH / GATE_UPSTREAM_CONTAINS unbinding.
"""
from __future__ import annotations

import sys
from pathlib import Path
from typing import Dict, Optional, Tuple

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import torch  # noqa: E402
import torch.nn as nn  # noqa: E402
import torch.nn.functional as F  # noqa: E402

from curriculum import gf_abi as abi  # noqa: E402

# Binary predicate channel ordering matching historical Claudia (AT, CONNECTED, HOLDS, CONTAINS, BLOCKED)
BIN_PREDS = ("AT", "CONNECTED", "HOLDS", "CONTAINS", "BLOCKED")
CH_AT, CH_CONNECTED, CH_HOLDS, CH_CONTAINS, CH_BLOCKED = 0, 1, 2, 3, 4
SLOT_OUT_AT, SLOT_OUT_CONNECTED, SLOT_OUT_HOLDS, SLOT_OUT_CONTAINS, SLOT_OUT_BLOCKED = 3, 4, 5, 6, 7
BIN_PRED_TO_CH = {abi.PRED_INDEX[p]: i for i, p in enumerate(BIN_PREDS)}
BIN_SLOT_TO_CH = {abi.SLOT_LABEL[f"PAIR_{p}"]: i for i, p in enumerate(BIN_PREDS)}
OUT_SLOT_TO_CH = {abi.SLOT_LABEL[f"OUT_{p}"]: 3 + i for i, p in enumerate(BIN_PREDS)}

N_ROLES = len(abi.ROLES)
N_ACTIONS = len(abi.ACTION_TYPES)
N_V0_BIN = 10
N_V0_UN = 11
N_V0_READ_FEAT = N_V0_BIN * 2 + N_V0_UN * 2 + 1 + 1 + 4 + 1  # 49


class TPEmbedder(nn.Module):
    """Minimal symbol-only embedder (never projects raw entity IDs, preserving exact O(D_ID) draw invariance)."""

    def __init__(self, d: int):
        super().__init__()
        self.ctype = nn.Embedding(N_ACTIONS, d)
        self.qpred = nn.Embedding(len(abi.PREDS), d)
        self.qaux = nn.Embedding(abi.N_AUX, d)


def _extract_policy(b: dict, B: int, device: torch.device, dtype: torch.dtype) -> torch.Tensor:
    """Extract [B, N_ACTIONS, 2] public policy matrix (cost/3, perm) cleanly from POLICY tokens."""
    pol = torch.zeros(B, N_ACTIONS, 2, device=device, dtype=dtype)
    mask = b["tok_mask"] & (b["tok_kind"] == abi.KIND_INDEX["POLICY"])
    if mask.any():
        bi = torch.arange(B, device=device)[:, None].expand_as(mask)
        act_idx = (b["tok_label"][mask] - abi.POLICY_LABEL_OFFSET).clamp(0, N_ACTIONS - 1)
        pol[bi[mask], act_idx] = b["tok_num"][mask].to(dtype)
    return pol


def _build_role_tensors(U: torch.Tensor, b: dict) -> Tuple[torch.Tensor, torch.Tensor]:
    """Build separately addressable per-role entity vectors Uc [B, C, R, D] and presence mask [B, C, R]."""
    B, C, J = b["c_ent"].shape
    D = U.shape[-1]
    ent, role = b["c_ent"], b["c_role"]
    valid = ent >= 0
    uj = torch.gather(
        U, 1, ent.clamp_min(0).reshape(B, -1)[..., None].expand(-1, -1, D)
    ).reshape(B, C, J, D) * valid[..., None].to(U.dtype)
    onehot = F.one_hot(role.clamp_min(0), N_ROLES).to(U.dtype) * valid[..., None].to(U.dtype)
    Uc = torch.einsum("bcjr,bcjd->bcrd", onehot, uj)
    present = onehot.sum(2) > 0
    return Uc, present


def _frobenius_cap(x: torch.Tensor, ref: torch.Tensor, cap_mult: torch.Tensor, eps: float = 1e-6) -> torch.Tensor:
    """Smoothly cap tensor Frobenius norm at cap_mult * ||ref||_F via p=4 rational damping."""
    norm_x_sq = (x * x).sum(dim=(-2, -1), keepdim=True)
    norm_r_sq = (ref * ref).sum(dim=(-2, -1), keepdim=True)
    limit_sq = (cap_mult * cap_mult) * (norm_r_sq + eps)
    ratio_sq = norm_x_sq / limit_sq
    scale = torch.rsqrt(torch.sqrt(1.0 + ratio_sq * ratio_sq))
    has_ref = norm_r_sq > 1e-12
    return torch.where(has_ref, x * scale, torch.zeros_like(x))


# ---------------------------------------------------------------------------
# TPv0 & TPv0Wide: Faithful Historical Source Reconstruction
# ---------------------------------------------------------------------------
class TPv0(nn.Module):
    """Faithful port of historical TensorProduct (tp.py) adapted to gf_abi.py."""

    def __init__(self, d: int = 128, heads: int = 8, hidden: int = 256, gate_hop: bool = True):
        super().__init__()
        self.H, self.d, self.gate_hop = heads, d, gate_hop
        self.emb = TPEmbedder(d)
        self.sel = nn.Parameter(torch.randn(N_ACTIONS, heads, 2, N_ROLES + 1) * 0.5)
        feat = heads * N_V0_READ_FEAT
        self.cmlp = nn.Sequential(
            nn.Linear(feat + d + 2, hidden),
            nn.GELU(),
            nn.Linear(hidden, hidden),
            nn.GELU(),
            nn.Linear(hidden, d),
        )
        self.qmlp = nn.Sequential(
            nn.Linear(N_V0_READ_FEAT + 2 * d, hidden),
            nn.GELU(),
            nn.Linear(hidden, hidden),
            nn.GELU(),
            nn.Linear(hidden, d),
        )
        self.pol = nn.Linear(2, 2)
        self.norm_c = nn.LayerNorm(d)
        self.norm_q = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def write(self, b: dict, ids: torch.Tensor) -> Tuple[torch.Tensor, ...]:
        U = ids / (ids.shape[-1] ** 0.5)
        B, E, _ = U.shape
        dev = ids.device
        dtype = U.dtype

        kind = b["tok_kind"]
        label = b["tok_label"]
        aux = b["tok_aux"]
        pol_tok = b["tok_polarity"]
        ptr = b["tok_ptr"]
        mask = b["tok_mask"]
        p0, p1 = ptr[..., 0], ptr[..., 1]
        bi = torch.arange(B, device=dev)[:, None].expand_as(kind)

        # Separate pos/neg scatter buffers before subtracting so token permutation is exact
        rel_pos = torch.zeros(B, E, E, N_V0_BIN, device=dev, dtype=dtype)
        rel_neg = torch.zeros(B, E, E, N_V0_BIN, device=dev, dtype=dtype)
        nf_pos = torch.zeros(B, E, N_V0_UN, device=dev, dtype=dtype)
        nf_neg = torch.zeros(B, E, N_V0_UN, device=dev, dtype=dtype)

        k_fact = abi.KIND_INDEX["FACT"]
        k_slot = abi.KIND_INDEX["SLOT"]
        k_goal = abi.KIND_INDEX["GOAL"]

        # Binary facts (AT, CONNECTED, HOLDS, CONTAINS, BLOCKED) -> channels 0..4
        bin_ch = torch.full_like(label, -1)
        for p_lbl, ch in BIN_PRED_TO_CH.items():
            bin_ch = torch.where((kind == k_fact) & (label == p_lbl), torch.full_like(bin_ch, ch), bin_ch)
        sel_bp = mask & (bin_ch >= 0) & (p0 >= 0) & (p1 >= 0) & (pol_tok == abi.POL_POS)
        sel_bn = mask & (bin_ch >= 0) & (p0 >= 0) & (p1 >= 0) & (pol_tok == abi.POL_NEG)
        rel_pos[bi[sel_bp], p0[sel_bp], p1[sel_bp], bin_ch[sel_bp]] = 1.0
        rel_neg[bi[sel_bn], p0[sel_bn], p1[sel_bn], bin_ch[sel_bn]] = 1.0

        # Historical binary slots: S_BLOCKED -> 5, S_CONNECTED -> 6 (omits PAIR_AT/HOLDS/CONTAINS & OUT_*)
        slot_b = mask & (kind == k_slot) & (p0 >= 0) & (p1 >= 0)
        sel_sb = slot_b & (label == abi.SLOT_LABEL["PAIR_BLOCKED"])
        sel_sc = slot_b & (label == abi.SLOT_LABEL["PAIR_CONNECTED"])
        rel_pos[bi[sel_sb], p0[sel_sb], p1[sel_sb], 5] = 1.0
        rel_pos[bi[sel_sc], p0[sel_sc], p1[sel_sc], 6] = 1.0

        # Binary goals (AT -> 7, HOLDS -> 8, CONTAINS -> 9)
        g_ch = torch.full_like(label, -1)
        g_ch = torch.where((kind == k_goal) & (label == abi.PRED_INDEX["AT"]), torch.full_like(g_ch, 7), g_ch)
        g_ch = torch.where((kind == k_goal) & (label == abi.PRED_INDEX["HOLDS"]), torch.full_like(g_ch, 8), g_ch)
        g_ch = torch.where((kind == k_goal) & (label == abi.PRED_INDEX["CONTAINS"]), torch.full_like(g_ch, 9), g_ch)
        sel_bg = mask & (g_ch >= 0) & (p0 >= 0) & (p1 >= 0)
        rel_pos[bi[sel_bg], p0[sel_bg], p1[sel_bg], g_ch[sel_bg]] = 1.0

        rel = rel_pos - rel_neg

        # Unary STATE facts (aux 1..4 -> 0..3; omits AT_LOC fact channel as in historical tp.py)
        st = mask & (kind == k_fact) & (label == abi.PRED_INDEX["STATE"]) & (aux >= 1) & (aux <= 4) & (p0 >= 0)
        st_p = st & (pol_tok == abi.POL_POS)
        st_n = st & (pol_tok == abi.POL_NEG)
        nf_pos[bi[st_p], p0[st_p], aux[st_p] - 1] = 1.0
        nf_neg[bi[st_n], p0[st_n], aux[st_n] - 1] = 1.0

        # Historical unary slots (AT_LOC -> 4, state openness/activation -> 5, 6)
        sl_atloc = mask & (kind == k_slot) & (label == abi.SLOT_LABEL["AT_LOC"]) & (p0 >= 0)
        nf_pos[bi[sl_atloc], p0[sl_atloc], 4] = 1.0
        sl_st = mask & (kind == k_slot) & (label == abi.SLOT_LABEL["STATE"]) & (p0 >= 0)
        sl_open = sl_st & (aux == 5)
        sl_act = sl_st & (aux == 6)
        nf_pos[bi[sl_open], p0[sl_open], 5] = 1.0
        nf_pos[bi[sl_act], p0[sl_act], 6] = 1.0

        # Unary STATE goals (aux 1..4 -> 7..10)
        gst = mask & (kind == k_goal) & (label == abi.PRED_INDEX["STATE"]) & (aux >= 1) & (aux <= 4) & (p0 >= 0)
        nf_pos[bi[gst], p0[gst], 7 + aux[gst] - 1] = 1.0

        nf = nf_pos - nf_neg

        M2 = torch.einsum("bie,bijt,bjf->btef", U, rel, U)
        M1 = torch.einsum("bie,bik->bke", U, nf)

        # Direct GATE_EDGE tokens only (dynamic G so padding never overflows or drops gates)
        is_g = mask & (kind == abi.KIND_INDEX["GATE"]) & (label == abi.GATE_LABEL["GATE_EDGE"])
        g_max = max(1, int(is_g.sum(1).max().item()))
        order = (is_g.long().cumsum(1) - 1).clamp(0, g_max - 1)
        gate_u = torch.zeros(B, g_max, 3, U.shape[-1], device=dev, dtype=dtype)
        gate_a = torch.zeros(B, g_max, 4, device=dev, dtype=dtype)
        if is_g.any():
            for j in range(3):
                v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, U.shape[-1]))
                v = v * (ptr[..., j] >= 0)[..., None].to(dtype)
                gate_u[bi[is_g], order[is_g], j] = v[is_g]
            gate_a[bi[is_g], order[is_g], (aux[is_g] - 1).clamp(0, 3)] = 1.0

        pol = _extract_policy(b, B, dev, dtype)
        return U, M2, M1, gate_u, gate_a, pol

    def read(self, x: torch.Tensor, y: torch.Tensor, M2: torch.Tensor, M1: torch.Tensor, gate_u: torch.Tensor, gate_a: torch.Tensor) -> torch.Tensor:
        s2 = torch.einsum("bnhd,btde,bnhe->bnht", x, M2, y)
        s2r = torch.einsum("bnhd,btde,bnhe->bnht", y, M2, x)
        s1x = torch.einsum("bnhd,bkd->bnhk", x, M1)
        s1y = torch.einsum("bnhd,bkd->bnhk", y, M1)
        eq = (x * y).sum(-1, keepdim=True)
        mx = torch.einsum("bnhd,bgd->bnhg", x, gate_u[:, :, 0])
        my = torch.einsum("bnhd,bgd->bnhg", y, gate_u[:, :, 1])
        m = mx * my
        exist = m.sum(-1, keepdim=True)
        if self.gate_hop:
            condvec = torch.einsum("bnhg,bgd->bnhd", m, gate_u[:, :, 2])
            condattr = torch.einsum("bnhg,bga->bnha", m, gate_a)
            st = torch.einsum("bnhd,bad->bnha", condvec, M1[:, :4])
            hop = condattr * st
        else:
            hop = torch.zeros(*x.shape[:3], 4, device=x.device, dtype=x.dtype)
        sat = hop.sum(-1, keepdim=True)
        return torch.cat([s2, s2r, s1x, s1y, eq, exist, hop, sat], dim=-1)

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        U, M2, M1, gate_u, gate_a, pol_tbl = self.write(b, ids)
        Uc, present = _build_role_tensors(U, b)
        logit = self.sel[b["c_type"]]  # [B, C, H, 2, R+1]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        feats = self.read(x, y, M2, M1, gate_u, gate_a).flatten(2)
        pol = self.pol(torch.gather(pol_tbl, 1, b["c_type"][..., None].expand(-1, -1, 2)))
        cand = self.norm_c(self.cmlp(torch.cat([feats, self.emb.ctype(b["c_type"]), pol], dim=-1)) * b["c_mask"][..., None])

        q = b["q"]
        D = U.shape[-1]
        qx = torch.gather(U, 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(U, 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = self.read(qx[:, :, None], qy[:, :, None], M2, M1, gate_u, gate_a)[:, :, 0]
        qrep = self.norm_q(
            self.qmlp(torch.cat([qf, self.emb.qpred(q[..., 0].clamp_min(0)), self.emb.qaux(q[..., 1].clamp_min(0))], dim=-1))
            * b["q_mask"][..., None]
        )
        return self.heads(cand, qrep)

    def role_selection(self) -> torch.Tensor:
        return torch.softmax(self.sel, dim=-1).detach().cpu()


class TPv0Wide(TPv0):
    """Capacity-matched wide control for TPv0 (same historical channels, matched to TPv2 param count)."""

    def __init__(self, d: int = 208, heads: int = 12, hidden: int = 416, gate_hop: bool = True):
        super().__init__(d=d, heads=heads, hidden=hidden, gate_hop=gate_hop)


# ---------------------------------------------------------------------------
# TPv1: Epistemic-Separated & Role-Aware Binding
# ---------------------------------------------------------------------------
N_UN_POS = 5       # STATE(0..3), AT_LOC(4)
N_UN_SLOT = 8      # slot-open(0), slot-act(1), slot-atloc(2), OUT_AT..OUT_CONTAINS(3..7)
N_GATE_FEAT = 21   # exist(1), sat(1), vio(1), unk(1), conf(1), pos(4), opp(4), neg(4), slot(4)
N_V1_READ_FEAT = (
    5 * 12         # s2/s2r for pos, neg, slot, goal, conf, comp_abs (5*2*6 = 60)
    + (5 * 2 + 5 * 2 + 8 * 2 + 5 * 2)  # s1x/s1y for pos, neg, slot, goal (46)
    + 7 * 2        # s1x/s1y explicit conflicts (5 same-val + 2 opp-state) (14)
    + 5 * 2        # s1x/s1y completeness-absent indicators (4 state vals + at_loc) (10)
    + 1            # eq (1)
    + N_GATE_FEAT  # 21
)  # 152
N_V1_ROLE_FEAT = 5 + 5 + 8 + 5 + 7 + 5 + 1  # 36 per role


def _extract_epistemic_world(b: dict, ids: torch.Tensor) -> dict:
    """Write strictly separated epistemic world tensors (M2_pos/neg/slot/goal, M1_pos/neg/slot/goal, gates, policy)."""
    U = ids / (ids.shape[-1] ** 0.5)
    B, E, D = U.shape
    dev = ids.device
    dtype = U.dtype

    kind = b["tok_kind"]
    label = b["tok_label"]
    aux = b["tok_aux"]
    pol_tok = b["tok_polarity"]
    ptr = b["tok_ptr"]
    mask = b["tok_mask"]
    p0, p1 = ptr[..., 0], ptr[..., 1]
    bi = torch.arange(B, device=dev)[:, None].expand_as(kind)

    rel_pos = torch.zeros(B, E, E, 5, device=dev, dtype=dtype)
    rel_neg = torch.zeros(B, E, E, 5, device=dev, dtype=dtype)
    rel_slot = torch.zeros(B, E, E, 5, device=dev, dtype=dtype)
    rel_goal = torch.zeros(B, E, E, 5, device=dev, dtype=dtype)

    nf_pos = torch.zeros(B, E, N_UN_POS, device=dev, dtype=dtype)
    nf_neg = torch.zeros(B, E, N_UN_POS, device=dev, dtype=dtype)
    nf_slot = torch.zeros(B, E, N_UN_SLOT, device=dev, dtype=dtype)
    nf_goal = torch.zeros(B, E, N_UN_POS, device=dev, dtype=dtype)

    k_fact = abi.KIND_INDEX["FACT"]
    k_slot = abi.KIND_INDEX["SLOT"]
    k_goal = abi.KIND_INDEX["GOAL"]

    # Binary facts & goals
    bin_ch = torch.full_like(label, -1)
    for p_lbl, ch in BIN_PRED_TO_CH.items():
        bin_ch = torch.where(label == p_lbl, torch.full_like(bin_ch, ch), bin_ch)

    sel_f_pos = mask & (kind == k_fact) & (bin_ch >= 0) & (p0 >= 0) & (p1 >= 0) & (pol_tok == abi.POL_POS)
    sel_f_neg = mask & (kind == k_fact) & (bin_ch >= 0) & (p0 >= 0) & (p1 >= 0) & (pol_tok == abi.POL_NEG)
    sel_g_bin = mask & (kind == k_goal) & (bin_ch >= 0) & (p0 >= 0) & (p1 >= 0)
    rel_pos[bi[sel_f_pos], p0[sel_f_pos], p1[sel_f_pos], bin_ch[sel_f_pos]] = 1.0
    rel_neg[bi[sel_f_neg], p0[sel_f_neg], p1[sel_f_neg], bin_ch[sel_f_neg]] = 1.0
    rel_goal[bi[sel_g_bin], p0[sel_g_bin], p1[sel_g_bin], bin_ch[sel_g_bin]] = 1.0

    # PAIR_* slots -> rel_slot
    pair_ch = torch.full_like(label, -1)
    for s_lbl, ch in BIN_SLOT_TO_CH.items():
        pair_ch = torch.where(label == s_lbl, torch.full_like(pair_ch, ch), pair_ch)
    sel_pair = mask & (kind == k_slot) & (pair_ch >= 0) & (p0 >= 0) & (p1 >= 0)
    rel_slot[bi[sel_pair], p0[sel_pair], p1[sel_pair], pair_ch[sel_pair]] = 1.0

    # Unary STATE & AT_LOC facts & goals
    st = mask & (kind == k_fact) & (label == abi.PRED_INDEX["STATE"]) & (aux >= 1) & (aux <= 4) & (p0 >= 0)
    st_p = st & (pol_tok == abi.POL_POS)
    st_n = st & (pol_tok == abi.POL_NEG)
    nf_pos[bi[st_p], p0[st_p], aux[st_p] - 1] = 1.0
    nf_neg[bi[st_n], p0[st_n], aux[st_n] - 1] = 1.0

    al = mask & (kind == k_fact) & (label == abi.PRED_INDEX["AT_LOC"]) & (p0 >= 0)
    al_p = al & (pol_tok == abi.POL_POS)
    al_n = al & (pol_tok == abi.POL_NEG)
    nf_pos[bi[al_p], p0[al_p], 4] = 1.0
    nf_neg[bi[al_n], p0[al_n], 4] = 1.0

    gst = mask & (kind == k_goal) & (label == abi.PRED_INDEX["STATE"]) & (aux >= 1) & (aux <= 4) & (p0 >= 0)
    gal = mask & (kind == k_goal) & (label == abi.PRED_INDEX["AT_LOC"]) & (p0 >= 0)
    nf_goal[bi[gst], p0[gst], aux[gst] - 1] = 1.0
    nf_goal[bi[gal], p0[gal], 4] = 1.0

    # Unary STATE / AT_LOC / OUT_* slots -> nf_slot
    sl_st = mask & (kind == k_slot) & (label == abi.SLOT_LABEL["STATE"]) & (p0 >= 0)
    sl_open = sl_st & (aux == 5)
    sl_act = sl_st & (aux == 6)
    sl_atloc = mask & (kind == k_slot) & (label == abi.SLOT_LABEL["AT_LOC"]) & (p0 >= 0)
    nf_slot[bi[sl_open], p0[sl_open], 0] = 1.0
    nf_slot[bi[sl_act], p0[sl_act], 1] = 1.0
    nf_slot[bi[sl_atloc], p0[sl_atloc], 2] = 1.0

    out_ch = torch.full_like(label, -1)
    for o_lbl, ch in OUT_SLOT_TO_CH.items():
        out_ch = torch.where(label == o_lbl, torch.full_like(out_ch, ch), out_ch)
    sel_out = mask & (kind == k_slot) & (out_ch >= 0) & (p0 >= 0)
    nf_slot[bi[sel_out], p0[sel_out], out_ch[sel_out]] = 1.0

    # Contract into entity-ID world binding tensors
    M2_pos = torch.einsum("bie,bijt,bjf->btef", U, rel_pos, U)
    M2_neg = torch.einsum("bie,bijt,bjf->btef", U, rel_neg, U)
    M2_slot = torch.einsum("bie,bijt,bjf->btef", U, rel_slot, U)
    M2_goal = torch.einsum("bie,bijt,bjf->btef", U, rel_goal, U)

    M1_pos = torch.einsum("bie,bik->bke", U, nf_pos)
    M1_neg = torch.einsum("bie,bik->bke", U, nf_neg)
    M1_slot = torch.einsum("bie,bik->bke", U, nf_slot)
    M1_goal = torch.einsum("bie,bik->bke", U, nf_goal)

    # Factored GATE_EDGE tensors [B, G_e, ...]
    is_ge = mask & (kind == abi.KIND_INDEX["GATE"]) & (label == abi.GATE_LABEL["GATE_EDGE"])
    ge_max = max(1, int(is_ge.sum(1).max().item()))
    ge_order = (is_ge.long().cumsum(1) - 1).clamp(0, ge_max - 1)
    ge_u = torch.zeros(B, ge_max, 3, D, device=dev, dtype=dtype)
    ge_a = torch.zeros(B, ge_max, 4, device=dev, dtype=dtype)
    ge_mask = torch.zeros(B, ge_max, device=dev, dtype=torch.bool)
    if is_ge.any():
        for j in range(3):
            v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, D))
            v = v * (ptr[..., j] >= 0)[..., None].to(dtype)
            ge_u[bi[is_ge], ge_order[is_ge], j] = v[is_ge]
        ge_a[bi[is_ge], ge_order[is_ge], (aux[is_ge] - 1).clamp(0, 3)] = 1.0
        ge_mask[bi[is_ge], ge_order[is_ge]] = True

    return {
        "U": U,
        "rel_pos": rel_pos,
        "rel_neg": rel_neg,
        "rel_slot": rel_slot,
        "nf_pos": nf_pos,
        "nf_neg": nf_neg,
        "nf_slot": nf_slot,
        "M2_pos": M2_pos,
        "M2_neg": M2_neg,
        "M2_slot": M2_slot,
        "M2_goal": M2_goal,
        "M1_pos": M1_pos,
        "M1_neg": M1_neg,
        "M1_slot": M1_slot,
        "M1_goal": M1_goal,
        "ge_u": ge_u,
        "ge_a": ge_a,
        "ge_mask": ge_mask,
        "pol": _extract_policy(b, B, dev, dtype),
    }


def _unary_conflict_and_comp_abs(
    pos: torch.Tensor, neg: torch.Tensor, slot: torch.Tensor
) -> Tuple[torch.Tensor, torch.Tensor]:
    """Compute unary conflict indicators [..., 7] and completeness-absent indicators [..., 5]."""
    same_conf = pos * neg  # [..., 5]
    open_conf = pos[..., 0:1] * pos[..., 1:2]
    act_conf = pos[..., 2:3] * pos[..., 3:4]
    conf = torch.cat([same_conf, open_conf, act_conf], dim=-1)  # [..., 7]

    opp_pos = pos[..., [1, 0, 3, 2]]
    state_slot = slot[..., [0, 0, 1, 1]]
    st_comp_abs = (1.0 - pos[..., :4]).clamp(0.0, 1.0) * (1.0 - opp_pos).clamp(0.0, 1.0) * (1.0 - neg[..., :4]).clamp(0.0, 1.0) * state_slot
    al_comp_abs = (1.0 - pos[..., 4:5]).clamp(0.0, 1.0) * (1.0 - neg[..., 4:5]).clamp(0.0, 1.0) * slot[..., 2:3]
    comp_abs = torch.cat([st_comp_abs, al_comp_abs], dim=-1)  # [..., 5]
    return conf, comp_abs


def _read_epistemic_base(x: torch.Tensor, y: torch.Tensor, w: dict) -> torch.Tensor:
    """Shared epistemic bilinear unbinding for TPv1 and TPv2 [B, N, H, 152]."""
    s2_pos = torch.einsum("bnhd,btde,bnhe->bnht", x, w["M2_pos"], y)
    s2r_pos = torch.einsum("bnhd,btde,bnhe->bnht", y, w["M2_pos"], x)
    s2_neg = torch.einsum("bnhd,btde,bnhe->bnht", x, w["M2_neg"], y)
    s2r_neg = torch.einsum("bnhd,btde,bnhe->bnht", y, w["M2_neg"], x)
    s2_slot = torch.einsum("bnhd,btde,bnhe->bnht", x, w["M2_slot"], y)
    s2r_slot = torch.einsum("bnhd,btde,bnhe->bnht", y, w["M2_slot"], x)
    s2_goal = torch.einsum("bnhd,btde,bnhe->bnht", x, w["M2_goal"], y)
    s2r_goal = torch.einsum("bnhd,btde,bnhe->bnht", y, w["M2_goal"], x)

    s1x_pos = torch.einsum("bnhd,bkd->bnhk", x, w["M1_pos"])
    s1y_pos = torch.einsum("bnhd,bkd->bnhk", y, w["M1_pos"])
    s1x_neg = torch.einsum("bnhd,bkd->bnhk", x, w["M1_neg"])
    s1y_neg = torch.einsum("bnhd,bkd->bnhk", y, w["M1_neg"])
    s1x_slot = torch.einsum("bnhd,bkd->bnhk", x, w["M1_slot"])
    s1y_slot = torch.einsum("bnhd,bkd->bnhk", y, w["M1_slot"])
    s1x_goal = torch.einsum("bnhd,bkd->bnhk", x, w["M1_goal"])
    s1y_goal = torch.einsum("bnhd,bkd->bnhk", y, w["M1_goal"])

    # Binary conflict & completeness-absent features (using both PAIR_* and OUT_*)
    s2_conf = s2_pos * s2_neg
    s2r_conf = s2r_pos * s2r_neg
    slot_fwd = torch.maximum(s2_slot, s1x_slot[..., 3:8])
    slot_rev = torch.maximum(s2r_slot, s1y_slot[..., 3:8])
    s2_comp_abs = (1.0 - s2_pos).clamp(0.0, 1.0) * (1.0 - s2_neg).clamp(0.0, 1.0) * slot_fwd
    s2r_comp_abs = (1.0 - s2r_pos).clamp(0.0, 1.0) * (1.0 - s2r_neg).clamp(0.0, 1.0) * slot_rev

    s1x_conf, s1x_comp_abs = _unary_conflict_and_comp_abs(s1x_pos, s1x_neg, s1x_slot)
    s1y_conf, s1y_comp_abs = _unary_conflict_and_comp_abs(s1y_pos, s1y_neg, s1y_slot)
    eq = (x * y).sum(-1, keepdim=True)

    # GATE_EDGE epistemic unbinding
    ge_u, ge_a, ge_mask = w["ge_u"], w["ge_a"], w["ge_mask"]
    mx = torch.einsum("bnhd,bgd->bnhg", x, ge_u[:, :, 0])
    my = torch.einsum("bnhd,bgd->bnhg", y, ge_u[:, :, 1])
    m = mx * my * ge_mask[:, None, None, :].to(x.dtype)
    gate_exist = m.sum(-1, keepdim=True)

    cond_pos_g = torch.einsum("bgd,bad->bga", ge_u[:, :, 2], w["M1_pos"][:, :4])
    cond_neg_g = torch.einsum("bgd,bad->bga", ge_u[:, :, 2], w["M1_neg"][:, :4])
    cond_slot_g = torch.einsum("bgd,bad->bga", ge_u[:, :, 2], w["M1_slot"][:, [0, 0, 1, 1]])
    cond_opp_g = cond_pos_g[..., [1, 0, 3, 2]]

    g_pos = (cond_pos_g * ge_a).sum(-1)
    g_opp = (cond_opp_g * ge_a).sum(-1)
    g_neg = (cond_neg_g * ge_a).sum(-1)
    g_slot = (cond_slot_g * ge_a).sum(-1)

    g_conf_flag = ((g_pos * g_neg > 0.5) | (g_pos * g_opp > 0.5)).to(x.dtype) * ge_mask.to(x.dtype)
    g_sat_flag = ((g_pos > 0.5) & (g_neg < 0.5) & (g_opp < 0.5) & (g_conf_flag < 0.5)).to(x.dtype) * ge_mask.to(x.dtype)
    g_vio_flag = (((g_neg > 0.5) | (g_opp > 0.5) | (g_slot > 0.5)) & (g_pos < 0.5) & (g_conf_flag < 0.5)).to(x.dtype) * ge_mask.to(x.dtype)
    g_unk_flag = ((g_conf_flag < 0.5) & (g_sat_flag < 0.5) & (g_vio_flag < 0.5)).to(x.dtype) * ge_mask.to(x.dtype)

    gate_sat = (m * g_sat_flag[:, None, None, :]).sum(-1, keepdim=True)
    gate_vio = (m * g_vio_flag[:, None, None, :]).sum(-1, keepdim=True)
    gate_unk = (m * g_unk_flag[:, None, None, :]).sum(-1, keepdim=True)
    gate_conf = (m * g_conf_flag[:, None, None, :]).sum(-1, keepdim=True)

    gate_pos_4 = torch.einsum("bnhg,bga->bnha", m, cond_pos_g * ge_a)
    gate_opp_4 = torch.einsum("bnhg,bga->bnha", m, cond_opp_g * ge_a)
    gate_neg_4 = torch.einsum("bnhg,bga->bnha", m, cond_neg_g * ge_a)
    gate_slot_4 = torch.einsum("bnhg,bga->bnha", m, cond_slot_g * ge_a)

    return torch.cat(
        [
            s2_pos, s2r_pos,
            s2_neg, s2r_neg,
            s2_slot, s2r_slot,
            s2_goal, s2r_goal,
            s2_conf, s2r_conf,
            s2_comp_abs, s2r_comp_abs,
            s1x_pos, s1y_pos,
            s1x_neg, s1y_neg,
            s1x_slot, s1y_slot,
            s1x_goal, s1y_goal,
            s1x_conf, s1y_conf,
            s1x_comp_abs, s1y_comp_abs,
            eq,
            gate_exist, gate_sat, gate_vio, gate_unk, gate_conf,
            gate_pos_4, gate_opp_4, gate_neg_4, gate_slot_4,
        ],
        dim=-1,
    )


def _read_role_unary_features(Uc: torch.Tensor, present: torch.Tensor, w: dict) -> torch.Tensor:
    """Read per-role unary truth/completeness/presence directly from Uc [B, C, R, D] -> [B, C, R*36]."""
    r_pos = torch.einsum("bcrd,bkd->bcrk", Uc, w["M1_pos"])
    r_neg = torch.einsum("bcrd,bkd->bcrk", Uc, w["M1_neg"])
    r_slot = torch.einsum("bcrd,bkd->bcrk", Uc, w["M1_slot"])
    r_goal = torch.einsum("bcrd,bkd->bcrk", Uc, w["M1_goal"])
    r_conf, r_comp_abs = _unary_conflict_and_comp_abs(r_pos, r_neg, r_slot)
    pres_f = present[..., None].to(Uc.dtype)
    r_feats = torch.cat([r_pos, r_neg, r_slot, r_goal, r_conf, r_comp_abs, pres_f], dim=-1) * pres_f
    return r_feats.flatten(2)


class TPv1(nn.Module):
    """Epistemic-Separated & Role-Aware Tensor-Product architecture (solves B1 & B2 + 1-hop B4)."""

    def __init__(self, d: int = 128, heads: int = 8, hidden: int = 256):
        super().__init__()
        self.H, self.d = heads, d
        self.emb = TPEmbedder(d)
        self.sel = nn.Parameter(torch.randn(N_ACTIONS, heads, 2, N_ROLES + 1) * 0.5)
        cand_in = heads * N_V1_READ_FEAT + N_ROLES * N_V1_ROLE_FEAT + d + 2
        q_in = N_V1_READ_FEAT + 2 * d
        self.cmlp = nn.Sequential(
            nn.Linear(cand_in, hidden),
            nn.GELU(),
            nn.Linear(hidden, hidden),
            nn.GELU(),
            nn.Linear(hidden, d),
        )
        self.qmlp = nn.Sequential(
            nn.Linear(q_in, hidden),
            nn.GELU(),
            nn.Linear(hidden, hidden),
            nn.GELU(),
            nn.Linear(hidden, d),
        )
        self.pol = nn.Linear(2, 2)
        self.norm_c = nn.LayerNorm(d)
        self.norm_q = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        w = _extract_epistemic_world(b, ids)
        Uc, present = _build_role_tensors(w["U"], b)

        logit = self.sel[b["c_type"]]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)

        pair_feats = _read_epistemic_base(x, y, w).flatten(2)
        role_feats = _read_role_unary_features(Uc, present, w)
        pol = self.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        cand = self.norm_c(
            self.cmlp(torch.cat([pair_feats, role_feats, self.emb.ctype(b["c_type"]), pol], dim=-1))
            * b["c_mask"][..., None]
        )

        q = b["q"]
        D = w["U"].shape[-1]
        qx = torch.gather(w["U"], 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(w["U"], 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = _read_epistemic_base(qx[:, :, None], qy[:, :, None], w)[:, :, 0]
        qrep = self.norm_q(
            self.qmlp(torch.cat([qf, self.emb.qpred(q[..., 0].clamp_min(0)), self.emb.qaux(q[..., 1].clamp_min(0))], dim=-1))
            * b["q_mask"][..., None]
        )
        return self.heads(cand, qrep)

    def role_selection(self) -> torch.Tensor:
        return torch.softmax(self.sel, dim=-1).detach().cpu()


# ---------------------------------------------------------------------------
# TPv2: Iterative Multi-Hop Tensor Composition & Interference-Normalized Binding
# ---------------------------------------------------------------------------
C_TRANS = 4  # learnable multi-hop tensor channels per transitive relation (REACHABLE, CONTAINS_TRANS)
N_EDGE_BUNDLE = 12  # [pos, neg, slot, out, conf, comp_abs] x2 (for CONNECTED & BLOCKED, or CONTAINS x1 padded)
N_V2_EXTRA_READ = (
    C_TRANS * 4        # s_reach, s_reach_sat, sr_reach, sr_reach_sat
    + C_TRANS * 4      # s_cont, s_cont_sat, sr_cont, sr_cont_sat
    + C_TRANS * 4      # open_conn_tot, open_conn_blk, open_conn_unblk, open_conn_unblk_sat
    + C_TRANS * 4      # open_cont_tot, open_cont_blk, open_cont_unblk, open_cont_unblk_sat
    + 16 * 2           # s1x_up (has_rule[4], up_S[4], up_P[4], up_Pnc[4]), s1y_up
    + 8 * 2            # up_conf_x[8], up_conf_y[8] (conflict & direct/upstream contradiction)
    + 4                # dynamic gate summary from M1_up + M1 (gate_dyn_S, gate_dyn_P, gate_dyn_Pnc, gate_dyn_conf)
)  # 64 + 32 + 16 + 4 = 116
N_V2_READ_FEAT = N_V1_READ_FEAT + N_V2_EXTRA_READ  # 152 + 116 = 268
N_V2_ROLE_FEAT = N_V1_ROLE_FEAT + 16 + 8  # 36 + 24 = 60 per role


def _read_local_edge_bundle(ux: torch.Tensor, uy: torch.Tensor, w: dict) -> torch.Tensor:
    """Read local epistemic bundle for candidate directed edges (ux -> uy) [B, T, 18]."""
    bin_idx = (CH_CONNECTED, CH_BLOCKED, CH_CONTAINS)
    out_idx = (SLOT_OUT_CONNECTED, SLOT_OUT_BLOCKED, SLOT_OUT_CONTAINS)
    s2_pos = torch.einsum("btd,bcde,bte->btc", ux, w["M2_pos"][:, bin_idx], uy)
    s2_neg = torch.einsum("btd,bcde,bte->btc", ux, w["M2_neg"][:, bin_idx], uy)
    s2_slot = torch.einsum("btd,bcde,bte->btc", ux, w["M2_slot"][:, bin_idx], uy)
    s1_out = torch.einsum("btd,bkd->btk", ux, w["M1_slot"][:, out_idx])
    conf = s2_pos * s2_neg
    slot_any = torch.maximum(s2_slot, s1_out)
    comp_abs = (1.0 - s2_pos).clamp(0.0, 1.0) * (1.0 - s2_neg).clamp(0.0, 1.0) * slot_any
    return torch.cat([s2_pos, s2_neg, s2_slot, s1_out, conf, comp_abs], dim=-1)


class TPv2(nn.Module):
    """Iterative Multi-Hop Tensor Composition & Interference-Normalized Binding."""

    def __init__(
        self,
        d: int = 128,
        heads: int = 8,
        hidden: int = 256,
        train_rounds: Tuple[int, int] = (4, 6),
        eval_rounds: int = 6,
    ):
        super().__init__()
        self.H, self.d = heads, d
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds

        self.emb = TPEmbedder(d)
        self.sel = nn.Parameter(torch.randn(N_ACTIONS, heads, 2, N_ROLES + 1) * 0.5)

        # Edge-writer networks (map local epistemic bundle -> C_TRANS edge weights in (0, 1))
        self.reach_edge_net = nn.Sequential(
            nn.Linear(18, 48),
            nn.GELU(),
            nn.Linear(48, C_TRANS),
        )
        self.cont_edge_net = nn.Sequential(
            nn.Linear(18, 48),
            nn.GELU(),
            nn.Linear(48, C_TRANS),
        )
        # Initialize final biases slightly positive so multi-hop gradients flow strongly at step 0
        nn.init.constant_(self.reach_edge_net[-1].bias, 0.5)
        nn.init.constant_(self.cont_edge_net[-1].bias, 0.5)

        # Dynamic GATE_EDGE modulator (reads direct + upstream-derived state of g_ent -> [0, 1]^C_TRANS)
        # Features per gate: [g_pos, g_opp_pos, g_neg, g_slot, g_has_rule, g_up_S, g_up_P, g_up_Pnc, g_opp_up_S, g_opp_up_P] = 10
        self.gate_edge_net = nn.Sequential(
            nn.Linear(10, 32),
            nn.GELU(),
            nn.Linear(32, C_TRANS),
        )
        nn.init.constant_(self.gate_edge_net[-1].bias, 0.5)

        # Dynamic GATE_EDGE summary scalars [4] for read()
        self.gate_summary_net = nn.Sequential(
            nn.Linear(10, 24),
            nn.GELU(),
            nn.Linear(24, 4),
        )

        # Upstream GATE_UPSTREAM_REACH / GATE_UPSTREAM_CONTAINS evaluator -> [up_S, up_P, up_Pnc]
        # Inputs: reach (C_TRANS*2) + open_conn (C_TRANS*2) + cont (C_TRANS*2) + open_cont (C_TRANS*2) + is_reach/is_cont (2) = 34
        self.upstream_net = nn.Sequential(
            nn.Linear(C_TRANS * 8 + 2, 48),
            nn.GELU(),
            nn.Linear(48, 3),
        )
        nn.init.constant_(self.upstream_net[-1].bias, 0.5)

        # Learnable per-channel hop damping & Frobenius cap multipliers (purely positive via sigmoid/softplus)
        self.raw_gamma_r = nn.Parameter(torch.full((1, C_TRANS, 1, 1), 1.4))
        self.raw_gamma_c = nn.Parameter(torch.full((1, C_TRANS, 1, 1), 1.4))
        self.raw_cap_step = nn.Parameter(torch.tensor(0.5))    # softplus -> ~1.0 + 0.97
        self.raw_cap_total = nn.Parameter(torch.tensor(1.5))

        cand_in = heads * N_V2_READ_FEAT + N_ROLES * N_V2_ROLE_FEAT + d + 2
        q_in = N_V2_READ_FEAT + 2 * d
        self.cmlp = nn.Sequential(
            nn.Linear(cand_in, hidden),
            nn.GELU(),
            nn.Linear(hidden, hidden),
            nn.GELU(),
            nn.Linear(hidden, d),
        )
        self.qmlp = nn.Sequential(
            nn.Linear(q_in, hidden),
            nn.GELU(),
            nn.Linear(hidden, hidden),
            nn.GELU(),
            nn.Linear(hidden, d),
        )
        self.pol = nn.Linear(2, 2)
        self.norm_c = nn.LayerNorm(d)
        self.norm_q = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def _prepare_world(self, b: dict, ids: torch.Tensor) -> dict:
        w = _extract_epistemic_world(b, ids)
        U = w["U"]
        B, E, D = U.shape
        dev = ids.device
        dtype = U.dtype

        kind = b["tok_kind"]
        label = b["tok_label"]
        aux = b["tok_aux"]
        pol_tok = b["tok_polarity"]
        ptr = b["tok_ptr"]
        mask = b["tok_mask"]
        p0, p1 = ptr[..., 0], ptr[..., 1]
        bi = torch.arange(B, device=dev)[:, None].expand_as(kind)

        # Valid entity identity & open-frontier projection tensors in D_ID x D_ID space
        ent_mask = (torch.arange(E, device=dev)[None, :] < b["n_ent"][:, None]).to(dtype)
        I_ent = torch.einsum("bie,bi,bif->bef", U, ent_mask, U)
        v_ent = torch.einsum("bie,bi->be", U, ent_mask)

        out_conn_open = ent_mask * (1.0 - w["nf_slot"][:, :, SLOT_OUT_CONNECTED])
        out_cont_open = ent_mask * (1.0 - w["nf_slot"][:, :, SLOT_OUT_CONTAINS])
        D_open_conn = torch.einsum("bie,bi,bif->bef", U, out_conn_open, U)
        D_open_cont = torch.einsum("bie,bi,bif->bef", U, out_cont_open, U)

        # Pair-level explicit blockers against unobserved jump (zero diagonal so self==y handles eq)
        rel_pos, rel_neg, rel_slot = w["rel_pos"], w["rel_neg"], w["rel_slot"]
        conn_blk = (
            (rel_neg[..., CH_CONNECTED] > 0.5)
            | (rel_slot[..., CH_CONNECTED] > 0.5)
            | ((rel_pos[..., CH_BLOCKED] > 0.5) & (rel_neg[..., CH_BLOCKED] < 0.5))
        ).to(dtype)
        cont_blk = ((rel_neg[..., CH_CONTAINS] > 0.5) | (rel_slot[..., CH_CONTAINS] > 0.5)).to(dtype)
        diag_zero = 1.0 - torch.eye(E, device=dev, dtype=dtype)[None]
        M2_conn_blk = torch.einsum("bie,bij,bjf->bef", U, conn_blk * diag_zero, U)
        M2_cont_blk = torch.einsum("bie,bij,bjf->bef", U, cont_blk * diag_zero, U)

        # Build deduplicated active edge tensors E_reach_base and E_cont from O(T) positive edge tokens
        k_fact = abi.KIND_INDEX["FACT"]
        is_rc = mask & (kind == k_fact) & (label == abi.PRED_INDEX["CONNECTED"]) & (pol_tok == abi.POL_POS) & (p0 >= 0) & (p1 >= 0) & (p0 != p1)
        is_ct = mask & (kind == k_fact) & (label == abi.PRED_INDEX["CONTAINS"]) & (pol_tok == abi.POL_POS) & (p0 >= 0) & (p1 >= 0) & (p0 != p1)

        def _build_base_edges(sel_tok: torch.Tensor, edge_net: nn.Module) -> torch.Tensor:
            n_max = int(sel_tok.sum(1).max().item())
            if n_max == 0:
                return torch.zeros(B, C_TRANS, D, D, device=dev, dtype=dtype)
            cnt = torch.zeros(B, E, E, device=dev, dtype=dtype)
            cnt.index_put_((bi[sel_tok], p0[sel_tok], p1[sel_tok]), torch.ones_like(p0[sel_tok], dtype=dtype), accumulate=True)
            order = (sel_tok.long().cumsum(1) - 1).clamp(0, n_max - 1)
            ux = torch.zeros(B, n_max, D, device=dev, dtype=dtype)
            uy = torch.zeros(B, n_max, D, device=dev, dtype=dtype)
            inv_cnt = torch.zeros(B, n_max, device=dev, dtype=dtype)
            tmask = torch.zeros(B, n_max, device=dev, dtype=dtype)
            vx = torch.gather(U, 1, p0.clamp_min(0)[..., None].expand(-1, -1, D))
            vy = torch.gather(U, 1, p1.clamp_min(0)[..., None].expand(-1, -1, D))
            ux[bi[sel_tok], order[sel_tok]] = vx[sel_tok]
            uy[bi[sel_tok], order[sel_tok]] = vy[sel_tok]
            inv_cnt[bi[sel_tok], order[sel_tok]] = 1.0 / cnt[bi[sel_tok], p0[sel_tok], p1[sel_tok]].clamp_min(1.0)
            tmask[bi[sel_tok], order[sel_tok]] = 1.0

            bundle = _read_local_edge_bundle(ux, uy, w)
            weights = torch.sigmoid(edge_net(bundle)) * (tmask * inv_cnt)[..., None]
            return torch.einsum("btc,btd,bte->bcde", weights, ux, uy)

        E_reach_base = _build_base_edges(is_rc, self.reach_edge_net)
        E_cont = _build_base_edges(is_ct, self.cont_edge_net)

        # Upstream rules (GATE_UPSTREAM_REACH = 22, GATE_UPSTREAM_CONTAINS = 23)
        k_gate = abi.KIND_INDEX["GATE"]
        is_gu = mask & (kind == k_gate) & ((label == abi.GATE_LABEL["GATE_UPSTREAM_REACH"]) | (label == abi.GATE_LABEL["GATE_UPSTREAM_CONTAINS"]))
        gu_max = max(1, int(is_gu.sum(1).max().item()))
        gu_order = (is_gu.long().cumsum(1) - 1).clamp(0, gu_max - 1)
        gu_u = torch.zeros(B, gu_max, 3, D, device=dev, dtype=dtype)
        gu_a = torch.zeros(B, gu_max, 4, device=dev, dtype=dtype)
        gu_kind = torch.zeros(B, gu_max, 2, device=dev, dtype=dtype)  # [is_reach, is_contains]
        gu_mask = torch.zeros(B, gu_max, device=dev, dtype=torch.bool)
        if is_gu.any():
            for j in range(3):
                v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, D))
                v = v * (ptr[..., j] >= 0)[..., None].to(dtype)
                gu_u[bi[is_gu], gu_order[is_gu], j] = v[is_gu]
            gu_a[bi[is_gu], gu_order[is_gu], (aux[is_gu] - 1).clamp(0, 3)] = 1.0
            is_ur = (label[is_gu] == abi.GATE_LABEL["GATE_UPSTREAM_REACH"]).to(dtype)
            gu_kind[bi[is_gu], gu_order[is_gu], 0] = is_ur
            gu_kind[bi[is_gu], gu_order[is_gu], 1] = 1.0 - is_ur
            gu_mask[bi[is_gu], gu_order[is_gu]] = True

        M1_up_has_rule = torch.einsum("bga,bgd->bad", gu_a * gu_mask[..., None].to(dtype), gu_u[:, :, 0])

        # Precompute GATE_EDGE base weights and same-edge deduplication matrix
        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        ge_base_w = torch.einsum("bgd,bcde,bge->bgc", ge_u[:, :, 0], E_reach_base, ge_u[:, :, 1])
        same_0 = torch.einsum("bgd,bhd->bgh", ge_u[:, :, 0], ge_u[:, :, 0]) > 0.5
        same_1 = torch.einsum("bgd,bhd->bgh", ge_u[:, :, 1], ge_u[:, :, 1]) > 0.5
        ge_pair_valid = ge_mask[:, :, None] & ge_mask[:, None, :]
        same_ge = same_0 & same_1 & ge_pair_valid  # [B, G_e, G_e]
        same_ge_cnt = same_ge.to(dtype).sum(-1, keepdim=True).clamp_min(1.0)

        w.update({
            "I_ent": I_ent,
            "v_ent": v_ent,
            "D_open_conn": D_open_conn,
            "D_open_cont": D_open_cont,
            "M2_conn_blk": M2_conn_blk,
            "M2_cont_blk": M2_cont_blk,
            "E_reach_base": E_reach_base,
            "E_cont": E_cont,
            "gu_u": gu_u,
            "gu_a": gu_a,
            "gu_kind": gu_kind,
            "gu_mask": gu_mask,
            "M1_up_has_rule": M1_up_has_rule,
            "ge_base_w": ge_base_w,
            "same_ge": same_ge,
            "same_ge_cnt": same_ge_cnt,
        })
        return w

    def _gate_edge_features(self, w: dict, M1_up: torch.Tensor) -> torch.Tensor:
        """Build [B, G_e, 10] condition feature vector for every GATE_EDGE token."""
        ge_u, ge_a = w["ge_u"], w["ge_a"]
        g_ent = ge_u[:, :, 2]  # [B, G_e, D]

        c_pos = torch.einsum("bgd,bad->bga", g_ent, w["M1_pos"][:, :4])
        c_neg = torch.einsum("bgd,bad->bga", g_ent, w["M1_neg"][:, :4])
        c_slot = torch.einsum("bgd,bad->bga", g_ent, w["M1_slot"][:, [0, 0, 1, 1]])
        c_opp = c_pos[..., [1, 0, 3, 2]]

        c_has_rule = torch.einsum("bgd,bad->bga", g_ent, w["M1_up_has_rule"])
        c_up_S = torch.einsum("bgd,bad->bga", g_ent, M1_up[:, 0:4])
        c_up_P = torch.einsum("bgd,bad->bga", g_ent, M1_up[:, 4:8])
        c_up_Pnc = torch.einsum("bgd,bad->bga", g_ent, M1_up[:, 8:12])
        c_opp_up_S = c_up_S[..., [1, 0, 3, 2]]
        c_opp_up_P = c_up_P[..., [1, 0, 3, 2]]

        feats = torch.stack([
            (c_pos * ge_a).sum(-1),
            (c_opp * ge_a).sum(-1),
            (c_neg * ge_a).sum(-1),
            (c_slot * ge_a).sum(-1),
            (c_has_rule * ge_a).sum(-1),
            (c_up_S * ge_a).sum(-1),
            (c_up_P * ge_a).sum(-1),
            (c_up_Pnc * ge_a).sum(-1),
            (c_opp_up_S * ge_a).sum(-1),
            (c_opp_up_P * ge_a).sum(-1),
        ], dim=-1)
        return feats * w["ge_mask"][..., None].to(feats.dtype)

    def _open_frontier_pair(
        self, x: torch.Tensor, y: torch.Tensor, T: torch.Tensor, I_ent: torch.Tensor,
        D_open: torch.Tensor, M2_blk: torch.Tensor, v_ent: torch.Tensor
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Compute [B, ..., C_TRANS] open-frontier reach totals, blocked counts, and unblocked open signal."""
        # x, y shape: [B, ..., D] -> support arbitrary middle dims via einsum on flattened middle
        lead = x.shape[:-1]
        D = x.shape[-1]
        xf = x.reshape(x.shape[0], -1, D)
        yf = y.reshape(y.shape[0], -1, D)

        R_op = I_ent.unsqueeze(1) + T  # [B, C, D, D]
        r_from_x = torch.einsum("bnd,bcde->bnce", xf, R_op)
        v_open = torch.einsum("bnce,bef->bncf", r_from_x, D_open)
        open_tot = (v_open * v_ent[:, None, None, :]).sum(-1)
        blk_y = torch.einsum("bde,bne->bnd", M2_blk, yf) + yf
        open_blk = (v_open * blk_y[:, :, None, :]).sum(-1)

        y_pres = (yf * yf).sum(-1, keepdim=True).clamp(0.0, 1.0)
        open_tot = open_tot * y_pres
        open_blk = open_blk * y_pres
        open_unblk = F.relu(open_tot - open_blk)

        return (
            open_tot.reshape(*lead, C_TRANS),
            open_blk.reshape(*lead, C_TRANS),
            open_unblk.reshape(*lead, C_TRANS),
        )

    def _compose_rounds(self, w: dict, n_rounds: int) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        B = w["U"].shape[0]
        D = w["U"].shape[-1]
        dev = w["U"].device
        dtype = w["U"].dtype

        T_reach = torch.zeros(B, C_TRANS, D, D, device=dev, dtype=dtype)
        T_cont = torch.zeros(B, C_TRANS, D, D, device=dev, dtype=dtype)
        M1_up = torch.zeros(B, 12, D, device=dev, dtype=dtype)  # [S(4), P(4), Pnc(4)]

        gamma_r = torch.sigmoid(self.raw_gamma_r)
        gamma_c = torch.sigmoid(self.raw_gamma_c)
        cap_step = 0.5 + F.softplus(self.raw_cap_step)
        cap_total = 1.0 + F.softplus(self.raw_cap_total)

        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        same_ge, same_ge_cnt = w["same_ge"], w["same_ge_cnt"]
        gu_u, gu_a, gu_kind, gu_mask = w["gu_u"], w["gu_a"], w["gu_kind"], w["gu_mask"]
        has_gu = gu_mask.any()
        has_ge = ge_mask.any()

        for _ in range(n_rounds):
            # 1. Gate E_reach^{(k)} using current M1_up
            if has_ge:
                gf = self._gate_edge_features(w, M1_up)
                g_mult = torch.sigmoid(self.gate_edge_net(gf))  # [B, G_e, C]
                # Product across multiple gates sharing the same (u, v) edge
                g_m_mat = torch.where(same_ge[..., None], g_mult[:, None, :, :], torch.ones_like(g_mult[:, None, :, :]))
                prod_mult = g_m_mat.prod(dim=2)  # [B, G_e, C]
                sub_w = ((1.0 - prod_mult) / same_ge_cnt) * w["ge_base_w"] * ge_mask[..., None].to(dtype)
                E_reach_k = w["E_reach_base"] - torch.einsum("bgc,bgd,bge->bcde", sub_w, ge_u[:, :, 0], ge_u[:, :, 1])
            else:
                E_reach_k = w["E_reach_base"]

            # 2. One-hop right bilinear composition + bounded Frobenius normalization
            d_reach = torch.einsum("bcde,bcef->bcdf", T_reach, E_reach_k)
            d_reach = _frobenius_cap(d_reach, E_reach_k, cap_step)
            T_reach = _frobenius_cap(E_reach_k + gamma_r * d_reach, E_reach_k, cap_total)

            d_cont = torch.einsum("bcde,bcef->bcdf", T_cont, w["E_cont"])
            d_cont = _frobenius_cap(d_cont, w["E_cont"], cap_step)
            T_cont = _frobenius_cap(w["E_cont"] + gamma_c * d_cont, w["E_cont"], cap_total)

            # 3. Update upstream gate derivations M1_up from T_reach & T_cont
            if has_gu:
                ux_u, uy_u = gu_u[:, :, 1], gu_u[:, :, 2]
                sr_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_reach, uy_u)
                sc_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_cont, uy_u)
                _, _, open_r = self._open_frontier_pair(ux_u, uy_u, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
                _, _, open_c = self._open_frontier_pair(ux_u, uy_u, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])

                kr = gu_kind[:, :, 0:1]
                kc = gu_kind[:, :, 1:2]
                u_in = torch.cat([
                    sr_u * kr, (sr_u / (0.25 + sr_u.abs())) * kr,
                    open_r * kr, (open_r / (0.25 + open_r.abs())) * kr,
                    sc_u * kc, (sc_u / (0.25 + sc_u.abs())) * kc,
                    open_c * kc, (open_c / (0.25 + open_c.abs())) * kc,
                    gu_kind,
                ], dim=-1)
                up_scores = torch.sigmoid(self.upstream_net(u_in)) * gu_mask[..., None].to(dtype)  # [B, G_u, 3]
                M1_up = torch.einsum("bga,bgk,bgd->bkad", gu_a, up_scores, gu_u[:, :, 0]).reshape(B, 12, D)

        return T_reach, T_cont, M1_up

    def _read_v2(self, x: torch.Tensor, y: torch.Tensor, w: dict, T_reach: torch.Tensor, T_cont: torch.Tensor, M1_up: torch.Tensor) -> torch.Tensor:
        base = _read_epistemic_base(x, y, w)  # [B, N, H, 152]

        # Transitive reachability & containment bilinear reads (raw + soft-saturated)
        s_r = torch.einsum("bnhd,bcde,bnhe->bnhc", x, T_reach, y)
        sr_r = torch.einsum("bnhd,bcde,bnhe->bnhc", y, T_reach, x)
        s_c = torch.einsum("bnhd,bcde,bnhe->bnhc", x, T_cont, y)
        sr_c = torch.einsum("bnhd,bcde,bnhe->bnhc", y, T_cont, x)

        s_r_sat = s_r / (0.25 + s_r.abs())
        sr_r_sat = sr_r / (0.25 + sr_r.abs())
        s_c_sat = s_c / (0.25 + s_c.abs())
        sr_c_sat = sr_c / (0.25 + sr_c.abs())

        # Open-frontier reachability signals
        or_tot, or_blk, or_unblk = self._open_frontier_pair(x, y, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
        oc_tot, oc_blk, oc_unblk = self._open_frontier_pair(x, y, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])
        or_unblk_sat = or_unblk / (0.25 + or_unblk)
        oc_unblk_sat = oc_unblk / (0.25 + oc_unblk)

        # Upstream-derived unary STATE signals (for q_gate_state and direct STATE queries)
        M1_up_full = torch.cat([w["M1_up_has_rule"], M1_up], dim=1)  # [B, 16, D]
        s1x_up = torch.einsum("bnhd,bkd->bnhk", x, M1_up_full)
        s1y_up = torch.einsum("bnhd,bkd->bnhk", y, M1_up_full)

        def _up_conf(s1_pos: torch.Tensor, s1_neg: torch.Tensor, s1_up: torch.Tensor) -> torch.Tensor:
            has_r = s1_up[..., 0:4]
            up_S = s1_up[..., 4:8]
            up_P = s1_up[..., 8:12]
            up_Pnc = s1_up[..., 12:16]
            c_dir = (s1_neg[..., :4] * up_S) + (s1_pos[..., :4] * has_r * (1.0 - up_P).clamp(0.0, 1.0))  # [4]
            c_up_opp = torch.cat([up_S[..., 0:1] * up_S[..., 1:2], up_S[..., 2:3] * up_S[..., 3:4]], dim=-1)  # [2]
            c_p_nc = torch.cat([(up_P[..., :2] * (1.0 - up_Pnc[..., :2]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
                                (up_P[..., 2:4] * (1.0 - up_Pnc[..., 2:4]).clamp(0.0, 1.0)).max(-1, keepdim=True).values], dim=-1)  # [2]
            return torch.cat([c_dir, c_up_opp, c_p_nc], dim=-1)  # [8]

        s1x_p = torch.einsum("bnhd,bkd->bnhk", x, w["M1_pos"])
        s1x_n = torch.einsum("bnhd,bkd->bnhk", x, w["M1_neg"])
        s1y_p = torch.einsum("bnhd,bkd->bnhk", y, w["M1_pos"])
        s1y_n = torch.einsum("bnhd,bkd->bnhk", y, w["M1_neg"])
        up_conf_x = _up_conf(s1x_p, s1x_n, s1x_up)
        up_conf_y = _up_conf(s1y_p, s1y_n, s1y_up)

        # Dynamic GATE_EDGE summary incorporating M1_up
        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        mx = torch.einsum("bnhd,bgd->bnhg", x, ge_u[:, :, 0])
        my = torch.einsum("bnhd,bgd->bnhg", y, ge_u[:, :, 1])
        m = mx * my * ge_mask[:, None, None, :].to(x.dtype)
        gf = self._gate_edge_features(w, M1_up)  # [B, G_e, 10]
        g_dyn = torch.sigmoid(self.gate_summary_net(gf)) * ge_mask[..., None].to(x.dtype)
        gate_dyn = torch.einsum("bnhg,bgk->bnhk", m, g_dyn)  # [B, N, H, 4]

        return torch.cat(
            [
                base,
                s_r, s_r_sat, sr_r, sr_r_sat,
                s_c, s_c_sat, sr_c, sr_c_sat,
                or_tot, or_blk, or_unblk, or_unblk_sat,
                oc_tot, oc_blk, oc_unblk, oc_unblk_sat,
                s1x_up, s1y_up,
                up_conf_x, up_conf_y,
                gate_dyn,
            ],
            dim=-1,
        )

    def _read_role_v2(self, Uc: torch.Tensor, present: torch.Tensor, w: dict, M1_up: torch.Tensor) -> torch.Tensor:
        base_r = _read_role_unary_features(Uc, present, w)
        M1_up_full = torch.cat([w["M1_up_has_rule"], M1_up], dim=1)  # [B, 16, D]
        r_up = torch.einsum("bcrd,bkd->bcrk", Uc, M1_up_full)
        r_p = torch.einsum("bcrd,bkd->bcrk", Uc, w["M1_pos"])
        r_n = torch.einsum("bcrd,bkd->bcrk", Uc, w["M1_neg"])
        has_r = r_up[..., 0:4]
        up_S = r_up[..., 4:8]
        up_P = r_up[..., 8:12]
        up_Pnc = r_up[..., 12:16]
        c_dir = (r_n[..., :4] * up_S) + (r_p[..., :4] * has_r * (1.0 - up_P).clamp(0.0, 1.0))
        c_up_opp = torch.cat([up_S[..., 0:1] * up_S[..., 1:2], up_S[..., 2:3] * up_S[..., 3:4]], dim=-1)
        c_p_nc = torch.cat([(up_P[..., :2] * (1.0 - up_Pnc[..., :2]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
                            (up_P[..., 2:4] * (1.0 - up_Pnc[..., 2:4]).clamp(0.0, 1.0)).max(-1, keepdim=True).values], dim=-1)
        pres_f = present[..., None].to(Uc.dtype)
        extra = torch.cat([r_up, c_dir, c_up_opp, c_p_nc], dim=-1) * pres_f
        return torch.cat([base_r, extra.flatten(2)], dim=-1)

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        w = self._prepare_world(b, ids)
        if rounds is None:
            if self.training:
                lo, hi = self.train_rounds
                n_rounds = int(torch.randint(lo, hi + 1, (1,)).item())
            else:
                n_rounds = self.eval_rounds
        else:
            n_rounds = int(rounds)

        T_reach, T_cont, M1_up = self._compose_rounds(w, n_rounds)
        Uc, present = _build_role_tensors(w["U"], b)

        logit = self.sel[b["c_type"]]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)

        pair_feats = self._read_v2(x, y, w, T_reach, T_cont, M1_up).flatten(2)
        role_feats = self._read_role_v2(Uc, present, w, M1_up)
        pol = self.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        cand = self.norm_c(
            self.cmlp(torch.cat([pair_feats, role_feats, self.emb.ctype(b["c_type"]), pol], dim=-1))
            * b["c_mask"][..., None]
        )

        q = b["q"]
        D = w["U"].shape[-1]
        qx = torch.gather(w["U"], 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(w["U"], 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = self._read_v2(qx[:, :, None], qy[:, :, None], w, T_reach, T_cont, M1_up)[:, :, 0]
        qrep = self.norm_q(
            self.qmlp(torch.cat([qf, self.emb.qpred(q[..., 0].clamp_min(0)), self.emb.qaux(q[..., 1].clamp_min(0))], dim=-1))
            * b["q_mask"][..., None]
        )
        return self.heads(cand, qrep)

    def role_selection(self) -> torch.Tensor:
        return torch.softmax(self.sel, dim=-1).detach().cpu()


TP_LINEAGE_MODELS: Dict[str, type] = {
    "tp_v0": TPv0,
    "tp_v0_wide": TPv0Wide,
    "tp_v1": TPv1,
    "tp_v2": TPv2,
}


# ---------------------------------------------------------------------------
# TPv3: Sharp Multi-Scale Composer + Crisp Role-Pair & FiLM-Gated Readout
# ---------------------------------------------------------------------------
N_V3_EXTRA_READ = (
    C_TRANS * 6        # s_reach, s_reach_sat, s_reach_sharp, sr_reach, sr_reach_sat, sr_reach_sharp
    + C_TRANS * 6      # s_cont, s_cont_sat, s_cont_sharp, sr_cont, sr_cont_sat, sr_cont_sharp
    + C_TRANS * 5      # open_conn: tot, blk, unblk, unblk_sat, unblk_sharp
    + C_TRANS * 5      # open_cont: tot, blk, unblk, unblk_sat, unblk_sharp
    + 16 * 2           # s1x_up, s1y_up
    + 8 * 2            # up_conf_x, up_conf_y
    + 4                # dynamic gate summary
)  # 88 + 52 = 140
N_V3_READ_FEAT = N_V1_READ_FEAT + N_V3_EXTRA_READ  # 152 + 140 = 292


class TPv3(TPv2):
    """Targeted Wave-3B hillclimb over TPv2 (fixes B1 interference, closed-gate leakage, and d=6 / R=7..8 drift).

    Enhancements strictly preserving O(D_ID) orthogonal draw invariance and all equivariances:
    1. Sharp 2x-logit edge/gate/upstream nets (eliminates ~0.08 closed-gate leakage) + high-headroom
       smooth p=4 Frobenius caps (cap_step >= 1.5, cap_total >= 4.0) preventing d=5..6 and R=7..8 cycle shrinkage.
    2. Multi-scale saturation readout (raw, s/(0.25+|s|), s/(0.04+|s|)) for depth-invariant d=1..8 readout.
    3. Crisp role selectors (tau=0.30) + canonical J<=4 role-pair bilinear readout over bound candidate args.
    4. Learned FiLM + multiplicative feature gates on qmlp (by qpred+qaux) and cmlp (by ctype) to prevent
       cross-predicate / cross-attribute B1 leakage.
    """

    def __init__(
        self,
        d: int = 128,
        heads: int = 4,
        hidden: int = 256,
        role_dim: int = 32,
        sel_temp: float = 0.30,
        train_rounds: Tuple[int, int] = (4, 6),
        eval_rounds: int = 6,
    ):
        # Initialize nn.Module directly without TPv2's oversized cmlp/qmlp, reusing TPv2 methods
        nn.Module.__init__(self)
        self.H, self.d = heads, d
        self.sel_temp = float(sel_temp)
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds

        self.emb = TPEmbedder(d)
        self.sel = nn.Parameter(torch.randn(N_ACTIONS, heads, 2, N_ROLES + 1) * 0.5)

        self.reach_edge_net = nn.Sequential(nn.Linear(18, 48), nn.GELU(), nn.Linear(48, C_TRANS))
        self.cont_edge_net = nn.Sequential(nn.Linear(18, 48), nn.GELU(), nn.Linear(48, C_TRANS))
        nn.init.constant_(self.reach_edge_net[-1].bias, 0.5)
        nn.init.constant_(self.cont_edge_net[-1].bias, 0.5)

        self.gate_edge_net = nn.Sequential(nn.Linear(10, 32), nn.GELU(), nn.Linear(32, C_TRANS))
        nn.init.constant_(self.gate_edge_net[-1].bias, 0.5)
        self.gate_summary_net = nn.Sequential(nn.Linear(10, 24), nn.GELU(), nn.Linear(24, 4))

        self.upstream_net = nn.Sequential(nn.Linear(C_TRANS * 8 + 2, 48), nn.GELU(), nn.Linear(48, 3))
        nn.init.constant_(self.upstream_net[-1].bias, 0.5)

        # Higher gamma & higher Frobenius headroom so d=5..6 and R=7..8 cycles don't attenuate valid paths
        self.raw_gamma_r = nn.Parameter(torch.full((1, C_TRANS, 1, 1), 1.8))
        self.raw_gamma_c = nn.Parameter(torch.full((1, C_TRANS, 1, 1), 1.8))
        self.raw_cap_step = nn.Parameter(torch.tensor(1.0))     # 1.5 + softplus(1.0) ~= 2.81
        self.raw_cap_total = nn.Parameter(torch.tensor(2.0))    # 4.0 + softplus(2.0) ~= 6.13

        # Canonical role-pair bilinear aggregator over candidate's J<=4 bound arguments (6 pairs)
        self.pair_role_emb = nn.Embedding(N_ROLES, role_dim)
        self.pair_proj = nn.Sequential(
            nn.Linear(N_V3_READ_FEAT + 2 * role_dim + d, hidden // 2),
            nn.GELU(),
            nn.Linear(hidden // 2, d),
        )

        # Action-type & query predicate/aux multiplicative feature gates + FiLM hidden modulation
        cand_in = heads * N_V3_READ_FEAT + N_ROLES * N_V2_ROLE_FEAT + d + d + 2
        q_in = N_V3_READ_FEAT + 2 * d
        self.c_feat_gate = nn.Linear(d, heads * N_V3_READ_FEAT + N_ROLES * N_V2_ROLE_FEAT)
        self.q_feat_gate = nn.Linear(d, N_V3_READ_FEAT)

        self.c_in = nn.Linear(cand_in, hidden)
        self.c_film = nn.Linear(d, 2 * hidden)
        self.c_mid = nn.Linear(hidden, hidden)
        self.c_out = nn.Linear(hidden, d)

        self.q_in = nn.Linear(q_in, hidden)
        self.q_film = nn.Linear(d, 2 * hidden)
        self.q_mid = nn.Linear(hidden, hidden)
        self.q_out = nn.Linear(hidden, d)

        self.pol = nn.Linear(2, 2)
        self.norm_c = nn.LayerNorm(d)
        self.norm_q = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def _prepare_world(self, b: dict, ids: torch.Tensor) -> dict:
        w = _extract_epistemic_world(b, ids)
        U = w["U"]
        B, E, D = U.shape
        dev = ids.device
        dtype = U.dtype

        kind = b["tok_kind"]
        label = b["tok_label"]
        aux = b["tok_aux"]
        pol_tok = b["tok_polarity"]
        ptr = b["tok_ptr"]
        mask = b["tok_mask"]
        p0, p1 = ptr[..., 0], ptr[..., 1]
        bi = torch.arange(B, device=dev)[:, None].expand_as(kind)

        ent_mask = (torch.arange(E, device=dev)[None, :] < b["n_ent"][:, None]).to(dtype)
        I_ent = torch.einsum("bie,bi,bif->bef", U, ent_mask, U)
        v_ent = torch.einsum("bie,bi->be", U, ent_mask)

        out_conn_open = ent_mask * (1.0 - w["nf_slot"][:, :, SLOT_OUT_CONNECTED])
        out_cont_open = ent_mask * (1.0 - w["nf_slot"][:, :, SLOT_OUT_CONTAINS])
        D_open_conn = torch.einsum("bie,bi,bif->bef", U, out_conn_open, U)
        D_open_cont = torch.einsum("bie,bi,bif->bef", U, out_cont_open, U)

        rel_pos, rel_neg, rel_slot = w["rel_pos"], w["rel_neg"], w["rel_slot"]
        conn_blk = (
            (rel_neg[..., CH_CONNECTED] > 0.5)
            | (rel_slot[..., CH_CONNECTED] > 0.5)
            | ((rel_pos[..., CH_BLOCKED] > 0.5) & (rel_neg[..., CH_BLOCKED] < 0.5))
        ).to(dtype)
        cont_blk = ((rel_neg[..., CH_CONTAINS] > 0.5) | (rel_slot[..., CH_CONTAINS] > 0.5)).to(dtype)
        diag_zero = 1.0 - torch.eye(E, device=dev, dtype=dtype)[None]
        M2_conn_blk = torch.einsum("bie,bij,bjf->bef", U, conn_blk * diag_zero, U)
        M2_cont_blk = torch.einsum("bie,bij,bjf->bef", U, cont_blk * diag_zero, U)

        k_fact = abi.KIND_INDEX["FACT"]
        is_rc = mask & (kind == k_fact) & (label == abi.PRED_INDEX["CONNECTED"]) & (pol_tok == abi.POL_POS) & (p0 >= 0) & (p1 >= 0) & (p0 != p1)
        is_ct = mask & (kind == k_fact) & (label == abi.PRED_INDEX["CONTAINS"]) & (pol_tok == abi.POL_POS) & (p0 >= 0) & (p1 >= 0) & (p0 != p1)

        def _build_base_edges(sel_tok: torch.Tensor, edge_net: nn.Module) -> torch.Tensor:
            n_max = int(sel_tok.sum(1).max().item())
            if n_max == 0:
                return torch.zeros(B, C_TRANS, D, D, device=dev, dtype=dtype)
            cnt = torch.zeros(B, E, E, device=dev, dtype=dtype)
            cnt.index_put_((bi[sel_tok], p0[sel_tok], p1[sel_tok]), torch.ones_like(p0[sel_tok], dtype=dtype), accumulate=True)
            order = (sel_tok.long().cumsum(1) - 1).clamp(0, n_max - 1)
            ux = torch.zeros(B, n_max, D, device=dev, dtype=dtype)
            uy = torch.zeros(B, n_max, D, device=dev, dtype=dtype)
            inv_cnt = torch.zeros(B, n_max, device=dev, dtype=dtype)
            tmask = torch.zeros(B, n_max, device=dev, dtype=dtype)
            vx = torch.gather(U, 1, p0.clamp_min(0)[..., None].expand(-1, -1, D))
            vy = torch.gather(U, 1, p1.clamp_min(0)[..., None].expand(-1, -1, D))
            ux[bi[sel_tok], order[sel_tok]] = vx[sel_tok]
            uy[bi[sel_tok], order[sel_tok]] = vy[sel_tok]
            inv_cnt[bi[sel_tok], order[sel_tok]] = 1.0 / cnt[bi[sel_tok], p0[sel_tok], p1[sel_tok]].clamp_min(1.0)
            tmask[bi[sel_tok], order[sel_tok]] = 1.0

            bundle = _read_local_edge_bundle(ux, uy, w)
            weights = torch.sigmoid(2.0 * edge_net(bundle)) * (tmask * inv_cnt)[..., None]
            return torch.einsum("btc,btd,bte->bcde", weights, ux, uy)

        E_reach_base = _build_base_edges(is_rc, self.reach_edge_net)
        E_cont = _build_base_edges(is_ct, self.cont_edge_net)

        k_gate = abi.KIND_INDEX["GATE"]
        is_gu = mask & (kind == k_gate) & ((label == abi.GATE_LABEL["GATE_UPSTREAM_REACH"]) | (label == abi.GATE_LABEL["GATE_UPSTREAM_CONTAINS"]))
        gu_max = max(1, int(is_gu.sum(1).max().item()))
        gu_order = (is_gu.long().cumsum(1) - 1).clamp(0, gu_max - 1)
        gu_u = torch.zeros(B, gu_max, 3, D, device=dev, dtype=dtype)
        gu_a = torch.zeros(B, gu_max, 4, device=dev, dtype=dtype)
        gu_kind = torch.zeros(B, gu_max, 2, device=dev, dtype=dtype)
        gu_mask = torch.zeros(B, gu_max, device=dev, dtype=torch.bool)
        if is_gu.any():
            for j in range(3):
                v = torch.gather(U, 1, ptr[..., j].clamp_min(0)[..., None].expand(-1, -1, D))
                v = v * (ptr[..., j] >= 0)[..., None].to(dtype)
                gu_u[bi[is_gu], gu_order[is_gu], j] = v[is_gu]
            gu_a[bi[is_gu], gu_order[is_gu], (aux[is_gu] - 1).clamp(0, 3)] = 1.0
            is_ur = (label[is_gu] == abi.GATE_LABEL["GATE_UPSTREAM_REACH"]).to(dtype)
            gu_kind[bi[is_gu], gu_order[is_gu], 0] = is_ur
            gu_kind[bi[is_gu], gu_order[is_gu], 1] = 1.0 - is_ur
            gu_mask[bi[is_gu], gu_order[is_gu]] = True

        M1_up_has_rule = torch.einsum("bga,bgd->bad", gu_a * gu_mask[..., None].to(dtype), gu_u[:, :, 0])

        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        ge_base_w = torch.einsum("bgd,bcde,bge->bgc", ge_u[:, :, 0], E_reach_base, ge_u[:, :, 1])
        same_0 = torch.einsum("bgd,bhd->bgh", ge_u[:, :, 0], ge_u[:, :, 0]) > 0.5
        same_1 = torch.einsum("bgd,bhd->bgh", ge_u[:, :, 1], ge_u[:, :, 1]) > 0.5
        ge_pair_valid = ge_mask[:, :, None] & ge_mask[:, None, :]
        same_ge = same_0 & same_1 & ge_pair_valid
        same_ge_cnt = same_ge.to(dtype).sum(-1, keepdim=True).clamp_min(1.0)

        w.update({
            "I_ent": I_ent,
            "v_ent": v_ent,
            "D_open_conn": D_open_conn,
            "D_open_cont": D_open_cont,
            "M2_conn_blk": M2_conn_blk,
            "M2_cont_blk": M2_cont_blk,
            "E_reach_base": E_reach_base,
            "E_cont": E_cont,
            "gu_u": gu_u,
            "gu_a": gu_a,
            "gu_kind": gu_kind,
            "gu_mask": gu_mask,
            "M1_up_has_rule": M1_up_has_rule,
            "ge_base_w": ge_base_w,
            "same_ge": same_ge,
            "same_ge_cnt": same_ge_cnt,
        })
        return w

    def _compose_rounds(self, w: dict, n_rounds: int) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        B = w["U"].shape[0]
        D = w["U"].shape[-1]
        dev = w["U"].device
        dtype = w["U"].dtype

        T_reach = torch.zeros(B, C_TRANS, D, D, device=dev, dtype=dtype)
        T_cont = torch.zeros(B, C_TRANS, D, D, device=dev, dtype=dtype)
        M1_up = torch.zeros(B, 12, D, device=dev, dtype=dtype)

        gamma_r = torch.sigmoid(self.raw_gamma_r)
        gamma_c = torch.sigmoid(self.raw_gamma_c)
        cap_step = 1.5 + F.softplus(self.raw_cap_step)
        cap_total = 4.0 + F.softplus(self.raw_cap_total)

        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        same_ge, same_ge_cnt = w["same_ge"], w["same_ge_cnt"]
        gu_u, gu_a, gu_kind, gu_mask = w["gu_u"], w["gu_a"], w["gu_kind"], w["gu_mask"]
        has_gu = gu_mask.any()
        has_ge = ge_mask.any()

        for _ in range(n_rounds):
            if has_ge:
                gf = self._gate_edge_features(w, M1_up)
                g_mult = torch.sigmoid(2.0 * self.gate_edge_net(gf))
                g_m_mat = torch.where(same_ge[..., None], g_mult[:, None, :, :], torch.ones_like(g_mult[:, None, :, :]))
                prod_mult = g_m_mat.prod(dim=2)
                sub_w = ((1.0 - prod_mult) / same_ge_cnt) * w["ge_base_w"] * ge_mask[..., None].to(dtype)
                E_reach_k = w["E_reach_base"] - torch.einsum("bgc,bgd,bge->bcde", sub_w, ge_u[:, :, 0], ge_u[:, :, 1])
            else:
                E_reach_k = w["E_reach_base"]

            d_reach = torch.einsum("bcde,bcef->bcdf", T_reach, E_reach_k)
            d_reach = _frobenius_cap(d_reach, E_reach_k, cap_step)
            T_reach = _frobenius_cap(E_reach_k + gamma_r * d_reach, E_reach_k, cap_total)

            d_cont = torch.einsum("bcde,bcef->bcdf", T_cont, w["E_cont"])
            d_cont = _frobenius_cap(d_cont, w["E_cont"], cap_step)
            T_cont = _frobenius_cap(w["E_cont"] + gamma_c * d_cont, w["E_cont"], cap_total)

            if has_gu:
                ux_u, uy_u = gu_u[:, :, 1], gu_u[:, :, 2]
                sr_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_reach, uy_u)
                sc_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_cont, uy_u)
                _, _, open_r = self._open_frontier_pair(ux_u, uy_u, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
                _, _, open_c = self._open_frontier_pair(ux_u, uy_u, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])

                kr = gu_kind[:, :, 0:1]
                kc = gu_kind[:, :, 1:2]
                u_in = torch.cat([
                    sr_u * kr, (sr_u / (0.25 + sr_u.abs())) * kr,
                    open_r * kr, (open_r / (0.25 + open_r.abs())) * kr,
                    sc_u * kc, (sc_u / (0.25 + sc_u.abs())) * kc,
                    open_c * kc, (open_c / (0.25 + open_c.abs())) * kc,
                    gu_kind,
                ], dim=-1)
                up_scores = torch.sigmoid(2.0 * self.upstream_net(u_in)) * gu_mask[..., None].to(dtype)
                M1_up = torch.einsum("bga,bgk,bgd->bkad", gu_a, up_scores, gu_u[:, :, 0]).reshape(B, 12, D)

        return T_reach, T_cont, M1_up

    def _read_v3(self, x: torch.Tensor, y: torch.Tensor, w: dict, T_reach: torch.Tensor, T_cont: torch.Tensor, M1_up: torch.Tensor) -> torch.Tensor:
        base = _read_epistemic_base(x, y, w)

        s_r = torch.einsum("bnhd,bcde,bnhe->bnhc", x, T_reach, y)
        sr_r = torch.einsum("bnhd,bcde,bnhe->bnhc", y, T_reach, x)
        s_c = torch.einsum("bnhd,bcde,bnhe->bnhc", x, T_cont, y)
        sr_c = torch.einsum("bnhd,bcde,bnhe->bnhc", y, T_cont, x)

        s_r_sat = s_r / (0.25 + s_r.abs())
        sr_r_sat = sr_r / (0.25 + sr_r.abs())
        s_r_sharp = s_r / (0.04 + s_r.abs())
        sr_r_sharp = sr_r / (0.04 + sr_r.abs())

        s_c_sat = s_c / (0.25 + s_c.abs())
        sr_c_sat = sr_c / (0.25 + sr_c.abs())
        s_c_sharp = s_c / (0.04 + s_c.abs())
        sr_c_sharp = sr_c / (0.04 + sr_c.abs())

        or_tot, or_blk, or_unblk = self._open_frontier_pair(x, y, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
        oc_tot, oc_blk, oc_unblk = self._open_frontier_pair(x, y, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])
        or_unblk_sat = or_unblk / (0.25 + or_unblk)
        or_unblk_sharp = or_unblk / (0.04 + or_unblk)
        oc_unblk_sat = oc_unblk / (0.25 + oc_unblk)
        oc_unblk_sharp = oc_unblk / (0.04 + oc_unblk)

        M1_up_full = torch.cat([w["M1_up_has_rule"], M1_up], dim=1)
        s1x_up = torch.einsum("bnhd,bkd->bnhk", x, M1_up_full)
        s1y_up = torch.einsum("bnhd,bkd->bnhk", y, M1_up_full)

        def _up_conf(s1_pos: torch.Tensor, s1_neg: torch.Tensor, s1_up: torch.Tensor) -> torch.Tensor:
            has_r = s1_up[..., 0:4]
            up_S = s1_up[..., 4:8]
            up_P = s1_up[..., 8:12]
            up_Pnc = s1_up[..., 12:16]
            c_dir = (s1_neg[..., :4] * up_S) + (s1_pos[..., :4] * has_r * (1.0 - up_P).clamp(0.0, 1.0))
            c_up_opp = torch.cat([up_S[..., 0:1] * up_S[..., 1:2], up_S[..., 2:3] * up_S[..., 3:4]], dim=-1)
            c_p_nc = torch.cat([
                (up_P[..., :2] * (1.0 - up_Pnc[..., :2]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
                (up_P[..., 2:4] * (1.0 - up_Pnc[..., 2:4]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
            ], dim=-1)
            return torch.cat([c_dir, c_up_opp, c_p_nc], dim=-1)

        s1x_p = torch.einsum("bnhd,bkd->bnhk", x, w["M1_pos"])
        s1x_n = torch.einsum("bnhd,bkd->bnhk", x, w["M1_neg"])
        s1y_p = torch.einsum("bnhd,bkd->bnhk", y, w["M1_pos"])
        s1y_n = torch.einsum("bnhd,bkd->bnhk", y, w["M1_neg"])
        up_conf_x = _up_conf(s1x_p, s1x_n, s1x_up)
        up_conf_y = _up_conf(s1y_p, s1y_n, s1y_up)

        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        mx = torch.einsum("bnhd,bgd->bnhg", x, ge_u[:, :, 0])
        my = torch.einsum("bnhd,bgd->bnhg", y, ge_u[:, :, 1])
        m = mx * my * ge_mask[:, None, None, :].to(x.dtype)
        gf = self._gate_edge_features(w, M1_up)
        g_dyn = torch.sigmoid(2.0 * self.gate_summary_net(gf)) * ge_mask[..., None].to(x.dtype)
        gate_dyn = torch.einsum("bnhg,bgk->bnhk", m, g_dyn)

        return torch.cat(
            [
                base,
                s_r, s_r_sat, s_r_sharp, sr_r, sr_r_sat, sr_r_sharp,
                s_c, s_c_sat, s_c_sharp, sr_c, sr_c_sat, sr_c_sharp,
                or_tot, or_blk, or_unblk, or_unblk_sat, or_unblk_sharp,
                oc_tot, oc_blk, oc_unblk, oc_unblk_sat, oc_unblk_sharp,
                s1x_up, s1y_up,
                up_conf_x, up_conf_y,
                gate_dyn,
            ],
            dim=-1,
        )

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        w = self._prepare_world(b, ids)
        if rounds is None:
            if self.training:
                lo, hi = self.train_rounds
                n_rounds = int(torch.randint(lo, hi + 1, (1,)).item())
            else:
                n_rounds = self.eval_rounds
        else:
            n_rounds = int(rounds)

        T_reach, T_cont, M1_up = self._compose_rounds(w, n_rounds)
        Uc, present = _build_role_tensors(w["U"], b)

        # Sharp learned role selectors (H heads)
        logit = self.sel[b["c_type"]] / self.sel_temp
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :N_ROLES]
        x_sel = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y_sel = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)

        # Canonical bound argument pairs (6 pairs from J=4 candidate args -> crisp zero-blur addressing)
        U = w["U"]
        B, C, J = b["c_ent"].shape
        D = U.shape[-1]
        ent, role = b["c_ent"], b["c_role"]
        uj = torch.gather(U, 1, ent.clamp_min(0).reshape(B, -1)[..., None].expand(-1, -1, D)).reshape(B, C, J, D)
        uj = uj * (ent >= 0)[..., None].to(U.dtype)

        pair_x, pair_y, pair_rj, pair_rk, pair_v = [], [], [], [], []
        for j in range(J):
            for k in range(j + 1, J):
                pair_x.append(uj[:, :, j])
                pair_y.append(uj[:, :, k])
                pair_rj.append(role[:, :, j].clamp_min(0))
                pair_rk.append(role[:, :, k].clamp_min(0))
                pair_v.append(((ent[:, :, j] >= 0) & (ent[:, :, k] >= 0)).to(U.dtype))
        px = torch.stack(pair_x, dim=2)  # [B, C, 6, D]
        py = torch.stack(pair_y, dim=2)
        prj = torch.stack(pair_rj, dim=2)
        prk = torch.stack(pair_rk, dim=2)
        pv = torch.stack(pair_v, dim=2)[..., None]

        # Single batched read across H learned heads + 6 canonical argument pairs
        all_read = self._read_v3(torch.cat([x_sel, px], dim=2), torch.cat([y_sel, py], dim=2), w, T_reach, T_cont, M1_up)
        sel_feats = all_read[:, :, :self.H].flatten(2)
        pair_read = all_read[:, :, self.H:]

        c_ctx = self.emb.ctype(b["c_type"])  # [B, C, d]
        pair_in = torch.cat([
            pair_read,
            self.pair_role_emb(prj),
            self.pair_role_emb(prk),
            c_ctx[:, :, None, :].expand(-1, -1, pair_read.shape[2], -1),
        ], dim=-1)
        pair_agg = (self.pair_proj(pair_in) * pv).sum(dim=2)  # [B, C, d]

        role_feats = self._read_role_v2(Uc, present, w, M1_up)
        raw_c_feats = torch.cat([sel_feats, role_feats], dim=-1)
        gated_c_feats = raw_c_feats * torch.sigmoid(self.c_feat_gate(c_ctx))

        pol = self.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        ch = F.gelu(self.c_in(torch.cat([gated_c_feats, pair_agg, c_ctx, pol], dim=-1)))
        c_g, c_b = self.c_film(c_ctx).chunk(2, dim=-1)
        ch = ch * (1.0 + c_g) + c_b
        ch = F.gelu(self.c_mid(ch))
        cand = self.norm_c(self.c_out(ch) * b["c_mask"][..., None])

        q = b["q"]
        qx = torch.gather(U, 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(U, 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = self._read_v3(qx[:, :, None], qy[:, :, None], w, T_reach, T_cont, M1_up)[:, :, 0]
        q_pred_e = self.emb.qpred(q[..., 0].clamp_min(0))
        q_aux_e = self.emb.qaux(q[..., 1].clamp_min(0))
        q_ctx = q_pred_e + q_aux_e
        qf_gated = qf * torch.sigmoid(self.q_feat_gate(q_ctx))

        qh = F.gelu(self.q_in(torch.cat([qf_gated, q_pred_e, q_aux_e], dim=-1)))
        q_g, q_b = self.q_film(q_ctx).chunk(2, dim=-1)
        qh = qh * (1.0 + q_g) + q_b
        qh = F.gelu(self.q_mid(qh))
        qrep = self.norm_q(self.q_out(qh) * b["q_mask"][..., None])
        return self.heads(cand, qrep)

    def role_selection(self) -> torch.Tensor:
        return torch.softmax(self.sel / self.sel_temp, dim=-1).detach().cpu()


TP_LINEAGE_MODELS["tp_v3"] = TPv3


def build_tp_model(name: str, **cfg) -> nn.Module:
    if name not in TP_LINEAGE_MODELS:
        raise KeyError(f"Unknown TP lineage model: {name}")
    return TP_LINEAGE_MODELS[name](**cfg)
