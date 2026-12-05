"""R-GCN and Recurrent Relational World-State Lineage for CLAUDIA-GF.

Models implemented under the unified public-input ABI (curriculum.gf_abi):
  - RGCNv0           (SOURCE_RECONSTRUCTION): faithful port of historical GraphWorld
                     (3 unshared RGCNLayers, dense rel [B, M, M, T], reified gate nodes, GraphReadout).
  - RecurrentGraphv0 (SOURCE_RECONSTRUCTION): shared RGCNLayer iterated R ~ U{1..4} in training,
                     arbitrary R = 1..8 in evaluation.
  - RecurrentCondv0  (SOURCE_RECONSTRUCTION + duplicate-index bug repair): port of RecurrentCond
                     fixing historical archs2.py:186 GPU duplicate-index scatter nondeterminism via
                     deterministic per-role index_add accumulation across candidate role slots.
  - RGCNv1           (Epistemic Edge/Node State + Basis-Decomposed Directed/Inverse Gated MP):
                     separates POS / NEG / PAIR_SLOT / OUT_SLOT / CONFLICT / GATE_* epistemic channels,
                     uses B_basis=8 basis-decomposed directed + inverse transforms, GRU node updates,
                     and explicit pairwise edge-state residual + 2-hop normalized composition updates.
  - RGCNv2           (Depth-Adaptive Recurrent R-GCN + Encode-Once Cross-Role Attention Readout):
                     weight-shared RGCNv1 recurrent layer with step-conditioned gating trained over
                     R ~ U{1..6} (evaluated R = 1..8), paired with encode-once world state (h, E)
                     and lightweight candidate cross-role attention readout.
"""
from __future__ import annotations

import sys
from pathlib import Path
from typing import Dict, Optional, Tuple

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import torch
import torch.nn as nn

from curriculum import gf_abi as abi

G_MAX = 4
M_NODES_V0 = abi.MAX_ENT + G_MAX  # 64 + 4 = 68

BINARY_PRED_START = 2  # AT=2, CONNECTED=3, BLOCKED=4, HOLDS=5, CONTAINS=6
N_BINARY_PREDS = 5

# ---------------------------------------------------------------------------
# V0 Relation & Node Schema (SOURCE_RECONSTRUCTION adapted to gf_abi.py)
# ---------------------------------------------------------------------------
CH_V0 = {
    "AT": 0, "CONNECTED": 1, "BLOCKED": 2, "HOLDS": 3, "CONTAINS": 4,
    "NEG_AT": 5, "NEG_CONNECTED": 6, "NEG_BLOCKED": 7, "NEG_HOLDS": 8, "NEG_CONTAINS": 9,
    "S_AT": 10, "S_CONNECTED": 11, "S_BLOCKED": 12, "S_HOLDS": 13, "S_CONTAINS": 14,
    "G_AT": 15, "G_CONNECTED": 16, "G_BLOCKED": 17, "G_HOLDS": 18, "G_CONTAINS": 19,
    "GS": 20, "GD": 21, "GC": 22, "GE": 23,
    "US": 24, "UD": 25, "UT": 26,
}
T_REL_V0 = 27
F_NODE_V0 = 31


def _scatter_common_graph_tokens(
    b: dict,
    rel: torch.Tensor,
    nf: torch.Tensor,
    max_ent: int,
    ch: Dict[str, int],
    *,
    has_conflict_rel: bool = False,
) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """Scatter public typed tokens into dense adjacency `rel`, unary `nf`, `node_mask`, and `pol`."""
    kind = b["tok_kind"]
    label = b["tok_label"]
    aux = b["tok_aux"]
    tpol = b["tok_polarity"]
    ptr = b["tok_ptr"]
    num = b["tok_num"]
    mask = b["tok_mask"]

    B, T = kind.shape
    dev = kind.device
    p0, p1, p2 = ptr[..., 0], ptr[..., 1], ptr[..., 2]
    bi = torch.arange(B, device=dev)[:, None].expand(B, T)

    def put_rel(sel: torch.Tensor, chan, r: torch.Tensor, c: torch.Tensor) -> None:
        if sel.any():
            ch_val = chan[sel] if torch.is_tensor(chan) else chan
            rel[bi[sel], r[sel], c[sel], ch_val] = 1.0

    def put_nf(sel: torch.Tensor, col, rows: torch.Tensor) -> None:
        if sel.any():
            col_val = col[sel] if torch.is_tensor(col) else col
            nf[bi[sel], rows[sel], col_val] = 1.0

    k_fact = abi.KIND_INDEX["FACT"]
    k_slot = abi.KIND_INDEX["SLOT"]
    k_gate = abi.KIND_INDEX["GATE"]
    k_goal = abi.KIND_INDEX["GOAL"]
    k_policy = abi.KIND_INDEX["POLICY"]

    # Binary edges: FACT (pos / neg), SLOT PAIR_*, GOAL
    is_bin_label = (label >= BINARY_PRED_START) & (label < BINARY_PRED_START + N_BINARY_PREDS)
    bin_idx = (label - BINARY_PRED_START).clamp(0, N_BINARY_PREDS - 1)

    pc = torch.full_like(label, -1)
    pc = torch.where((kind == k_fact) & is_bin_label & (tpol == abi.POL_POS), bin_idx, pc)
    pc = torch.where((kind == k_fact) & is_bin_label & (tpol == abi.POL_NEG), 5 + bin_idx, pc)
    is_pair_slot = (kind == k_slot) & (label >= abi.SLOT_LABEL["PAIR_AT"]) & (label <= abi.SLOT_LABEL["PAIR_CONTAINS"])
    pc = torch.where(is_pair_slot, 10 + (label - abi.SLOT_LABEL["PAIR_AT"]).clamp(0, N_BINARY_PREDS - 1), pc)
    goal_offset = ch["G_AT"]
    pc = torch.where((kind == k_goal) & is_bin_label, goal_offset + bin_idx, pc)

    sel_bin = mask & (pc >= 0) & (p0 >= 0) & (p1 >= 0)
    put_rel(sel_bin, pc, p0, p1)

    if has_conflict_rel:
        rel[:, :max_ent, :max_ent, 15:20] = rel[:, :max_ent, :max_ent, 0:5] * rel[:, :max_ent, :max_ent, 5:10]

    # Reified gate nodes: rows [max_ent .. max_ent + G_MAX - 1]
    is_g = mask & (kind == k_gate)
    grow = max_ent + (is_g.long().cumsum(1) - 1).clamp(0, G_MAX - 1)

    is_ge = is_g & (label == abi.GATE_LABEL["GATE_EDGE"]) & (p0 >= 0) & (p1 >= 0) & (p2 >= 0)
    put_rel(is_ge, ch["GS"], grow, p0)
    put_rel(is_ge, ch["GD"], grow, p1)
    put_rel(is_ge, ch["GC"], grow, p2)
    put_rel(is_ge, ch["GE"], p0, p1)

    is_gu = is_g & (
        (label == abi.GATE_LABEL["GATE_UPSTREAM_REACH"])
        | (label == abi.GATE_LABEL["GATE_UPSTREAM_CONTAINS"])
    ) & (p0 >= 0) & (p1 >= 0) & (p2 >= 0)
    put_rel(is_gu, ch["US"], grow, p1)
    put_rel(is_gu, ch["UD"], grow, p2)
    put_rel(is_gu, ch["UT"], grow, p0)

    # Gate node features
    gate_base = 26 if has_conflict_rel else 23
    put_nf(is_g, gate_base, grow)
    gate_kind_idx = (label - abi.GATE_LABEL_OFFSET).clamp(0, 2)
    put_nf(is_g, gate_base + 1 + gate_kind_idx, grow)
    put_nf(is_g & (aux >= 1) & (aux <= 4), gate_base + 4 + (aux - 1).clamp(0, 3), grow)

    # Unary entity node features
    is_state = mask & (kind == k_fact) & (label == abi.PRED_INDEX["STATE"]) & (aux >= 1) & (aux <= 4) & (p0 >= 0)
    put_nf(is_state & (tpol == abi.POL_POS), (aux - 1).clamp(0, 3), p0)
    put_nf(is_state & (tpol == abi.POL_NEG), 4 + (aux - 1).clamp(0, 3), p0)

    is_atloc = mask & (kind == k_fact) & (label == abi.PRED_INDEX["AT_LOC"]) & (p0 >= 0)
    put_nf(is_atloc & (tpol == abi.POL_POS), 8, p0)
    put_nf(is_atloc & (tpol == abi.POL_NEG), 9, p0)

    is_sl_state = mask & (kind == k_slot) & (label == abi.SLOT_LABEL["STATE"]) & (p0 >= 0)
    put_nf(is_sl_state & (aux == abi.AUX["slot-openness"]), 10, p0)
    put_nf(is_sl_state & (aux == abi.AUX["slot-activation"]), 11, p0)
    put_nf(mask & (kind == k_slot) & (label == abi.SLOT_LABEL["AT_LOC"]) & (p0 >= 0), 12, p0)

    is_out_slot = mask & (kind == k_slot) & (label >= abi.SLOT_LABEL["OUT_AT"]) & (label <= abi.SLOT_LABEL["OUT_CONTAINS"]) & (p0 >= 0)
    put_nf(is_out_slot, 13 + (label - abi.SLOT_LABEL["OUT_AT"]).clamp(0, N_BINARY_PREDS - 1), p0)

    is_goal_state = mask & (kind == k_goal) & (label == abi.PRED_INDEX["STATE"]) & (aux >= 1) & (aux <= 4) & (p0 >= 0)
    put_nf(is_goal_state, 18 + (aux - 1).clamp(0, 3), p0)
    put_nf(mask & (kind == k_goal) & (label == abi.PRED_INDEX["AT_LOC"]) & (p0 >= 0), 22, p0)

    if has_conflict_rel:
        # Direct unary conflict indicators computed strictly from public observations
        open_conf = ((nf[:, :max_ent, 0] > 0) & (nf[:, :max_ent, 4] > 0)) | (
            (nf[:, :max_ent, 1] > 0) & (nf[:, :max_ent, 5] > 0)
        ) | ((nf[:, :max_ent, 0] > 0) & (nf[:, :max_ent, 1] > 0))
        act_conf = ((nf[:, :max_ent, 2] > 0) & (nf[:, :max_ent, 6] > 0)) | (
            (nf[:, :max_ent, 3] > 0) & (nf[:, :max_ent, 7] > 0)
        ) | ((nf[:, :max_ent, 2] > 0) & (nf[:, :max_ent, 3] > 0))
        atloc_conf = (nf[:, :max_ent, 8] > 0) & (nf[:, :max_ent, 9] > 0)
        nf[:, :max_ent, 23] = open_conf.float()
        nf[:, :max_ent, 24] = act_conf.float()
        nf[:, :max_ent, 25] = atloc_conf.float()

    node_mask = torch.zeros(B, max_ent + G_MAX, dtype=torch.bool, device=dev)
    ar = torch.arange(max_ent, device=dev)[None]
    node_mask[:, :max_ent] = ar < b["n_ent"][:, None]
    g_cnt = is_g.long().sum(1)
    for g in range(G_MAX):
        node_mask[:, max_ent + g] = g_cnt > g

    pol = torch.zeros(B, len(abi.ACTION_TYPES), 2, device=dev)
    pk = mask & (kind == k_policy)
    if pk.any():
        p_idx = (label[pk] - abi.POLICY_LABEL_OFFSET).clamp(0, len(abi.ACTION_TYPES) - 1)
        pol[bi[pk], p_idx, :] = num[pk]

    return node_mask, pol, is_g


def build_graph_v0(b: dict) -> dict:
    """Build dense V0 graph tensors over M_NODES_V0 = MAX_ENT + G_MAX."""
    B = b["tok_kind"].shape[0]
    dev = b["tok_kind"].device
    rel = torch.zeros(B, M_NODES_V0, M_NODES_V0, T_REL_V0, device=dev)
    nf = torch.zeros(B, M_NODES_V0, F_NODE_V0, device=dev)
    node_mask, pol, _ = _scatter_common_graph_tokens(b, rel, nf, abi.MAX_ENT, CH_V0, has_conflict_rel=False)
    return {"rel": rel, "nf": nf, "node_mask": node_mask, "pol": pol}


class RGCNLayerV0(nn.Module):
    """Historical unshared/shared directed+inverse R-GCN layer ported from Claudia/source/graph.py."""

    def __init__(self, d: int, t_rel: int = T_REL_V0):
        super().__init__()
        self.w_out = nn.Parameter(torch.randn(t_rel, d, d) * (d ** -0.5) * 0.5)
        self.w_in = nn.Parameter(torch.randn(t_rel, d, d) * (d ** -0.5) * 0.5)
        self.upd = nn.Sequential(nn.Linear(3 * d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.norm = nn.LayerNorm(d)

    def forward(self, h: torch.Tensor, rel: torch.Tensor, node_mask: torch.Tensor) -> torch.Tensor:
        ho = torch.einsum("bjd,tde->bjte", h, self.w_out)
        hi = torch.einsum("bjd,tde->bjte", h, self.w_in)
        out = torch.einsum("bijt,bjte->bie", rel, ho) / (1.0 + rel.sum((2, 3))[..., None]).sqrt()
        inn = torch.einsum("bjit,bjte->bie", rel, hi) / (1.0 + rel.sum((1, 3))[..., None]).sqrt()
        h = self.norm(h + self.upd(torch.cat([h, out, inn], dim=-1)))
        return h * node_mask[..., None]


class GraphReadoutV0(nn.Module):
    """Pointer readout faithfully adapted from Claudia/source/graph.py to gf_abi.py."""

    def __init__(self, d: int, t_rel: int = T_REL_V0):
        super().__init__()
        self.d = d
        self.role_lin = nn.Parameter(torch.randn(len(abi.ROLES), d, d) * (d ** -0.5))
        self.role_emb = nn.Embedding(len(abi.ROLES), d)
        self.pair = nn.Sequential(
            nn.Linear(2 * d + 2 * t_rel + d + 2 * d, 2 * d),
            nn.GELU(),
            nn.Linear(2 * d, d),
        )
        self.edge_gate = nn.Linear(d, d)
        self.qlin = nn.ModuleList([nn.Linear(d, d) for _ in range(3)])
        self.qpair = nn.Sequential(
            nn.Linear(2 * d + 2 * t_rel + d, 2 * d),
            nn.GELU(),
            nn.Linear(2 * d, d),
        )
        self.pol = nn.Linear(2, d)
        self.out_c = nn.LayerNorm(d)
        self.out_q = nn.LayerNorm(d)

    def edge_state(self, h: torch.Tensor, rel: torch.Tensor) -> torch.Tensor:
        gs = rel[:, abi.MAX_ENT:, :abi.MAX_ENT, CH_V0["GS"]]
        gd = rel[:, abi.MAX_ENT:, :abi.MAX_ENT, CH_V0["GD"]]
        return torch.einsum("bgs,bgd,bge->bsde", gs, gd, h[:, abi.MAX_ENT:])

    def forward(self, b: dict, emb: abi.GFEmbedder, h: torch.Tensor, g: dict, ids: torch.Tensor):
        rel = g["rel"]
        E = self.edge_state(h, rel)
        B, C, J = b["c_ent"].shape
        ent = b["c_ent"]
        idx = ent.clamp_min(0)
        hv = (
            torch.gather(h, 1, idx.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d)
            * (ent >= 0)[..., None]
        )
        role = b["c_role"].clamp_min(0)
        proj = torch.einsum("bmd,rde->bmre", h, self.role_lin).reshape(B, -1, self.d)
        flat_idx = (idx * len(abi.ROLES) + role).reshape(B, C * J)
        arg = (
            torch.gather(proj, 1, flat_idx[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d)
            * (ent >= 0)[..., None]
        )
        arg = arg + self.role_emb(role) * (ent >= 0)[..., None]
        pol_c = torch.gather(g["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2))
        x = emb.ctype(b["c_type"]) + arg.sum(2) + self.pol(pol_c)

        bi = torch.arange(B, device=h.device)[:, None]
        pair_sum = 0
        for j in range(J):
            for k in range(j + 1, J):
                ej, ek = ent[..., j].clamp_min(0), ent[..., k].clamp_min(0)
                valid = ((ent[..., j] >= 0) & (ent[..., k] >= 0))[..., None]
                rf = rel[bi, ej, ek]
                rb = rel[bi, ek, ej]
                es = E[bi, ej, ek]
                inp = torch.cat(
                    [hv[:, :, j], hv[:, :, k], rf, rb, es, self.role_emb(role[..., j]), self.role_emb(role[..., k])],
                    dim=-1,
                )
                pair_sum = pair_sum + self.pair(inp) * valid
        cand = self.out_c((x + pair_sum) * b["c_mask"][..., None])

        q = b["q"]
        has_e0 = (q[..., 2] >= 0)[..., None]
        has_e1 = (q[..., 3] >= 0)[..., None]
        qe0 = q[..., 2].clamp_min(0)
        qe1 = q[..., 3].clamp_min(0)
        hq0 = torch.gather(h, 1, qe0[..., None].expand(-1, -1, self.d)) * has_e0
        hq1 = torch.gather(h, 1, qe1[..., None].expand(-1, -1, self.d)) * has_e1
        # Mask pairwise terms by has_e1 so unary queries stay strictly entity-relabelling equivariant
        rf_q = rel[bi, qe0, qe1] * has_e1
        rb_q = rel[bi, qe1, qe0] * has_e1
        es_q = E[bi, qe0, qe1] * has_e1
        qx = (
            emb.qpred(q[..., 0].clamp_min(0))
            + emb.qaux(q[..., 1].clamp_min(0))
            + self.qlin[0](hq0)
            + self.qlin[1](hq1)
        )
        qx = qx + self.qpair(torch.cat([hq0, hq1, rf_q, rb_q, es_q], dim=-1)) * has_e1
        return cand, self.out_q(qx * b["q_mask"][..., None])


class GraphBaseV0(nn.Module):
    """Shared base for V0 R-GCN reconstructions."""

    def __init__(self, d: int = 128):
        super().__init__()
        self.d = d
        self.emb = abi.GFEmbedder(d)
        self.node_in = nn.Linear(F_NODE_V0, d)
        self.gate_emb = nn.Parameter(torch.randn(1, d) * 0.02)
        self.readout = GraphReadoutV0(d, T_REL_V0)
        self.heads = abi.GFHeads(d)

    def init_state(self, b: dict, ids: torch.Tensor, g: dict) -> torch.Tensor:
        ent, _ = self.emb.entities(ids, b["n_ent"])
        h = torch.cat([ent, self.gate_emb[None].expand(ent.shape[0], G_MAX, -1)], dim=1) + self.node_in(g["nf"])
        return h * g["node_mask"][..., None]


class RGCNv0(GraphBaseV0):
    """SOURCE_RECONSTRUCTION: 3 unshared RGCNLayers ported from Claudia GraphWorld."""

    def __init__(self, d: int = 128, rounds: int = 3):
        super().__init__(d)
        self.layers = nn.ModuleList([RGCNLayerV0(d, T_REL_V0) for _ in range(rounds)])
        self.rounds = rounds

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        g = build_graph_v0(b)
        h = self.init_state(b, ids, g)
        for lyr in self.layers:
            h = lyr(h, g["rel"], g["node_mask"])
        cand, qrep = self.readout(b, self.emb, h, g, ids)
        return self.heads(cand, qrep)


class RecurrentGraphv0(GraphBaseV0):
    """SOURCE_RECONSTRUCTION: shared RGCNLayer iterated R ~ U{1..4} in train, R=1..8 in eval."""

    def __init__(self, d: int = 128, train_max: int = 4, eval_rounds: int = 4):
        super().__init__(d)
        self.layer = RGCNLayerV0(d, T_REL_V0)
        self.train_max = train_max
        self.eval_rounds = eval_rounds

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        g = build_graph_v0(b)
        h = self.init_state(b, ids, g)
        if rounds is None:
            rounds = int(torch.randint(1, self.train_max + 1, (1,)).item()) if self.training else self.eval_rounds
        for _ in range(int(rounds)):
            h = self.layer(h, g["rel"], g["node_mask"])
        cand, qrep = self.readout(b, self.emb, h, g, ids)
        return self.heads(cand, qrep)


class RecurrentCondv0(GraphBaseV0):
    """SOURCE_RECONSTRUCTION + duplicate-index bug repair of RecurrentCond.

    Replaces historical `mk[bi[valid], ent[valid]] = self.mark(role[valid])` (archs2.py:186)
    with deterministic per-role `index_add` accumulation over candidate argument positions,
    eliminating both GPU atomic write races and role overwrite on repeated_entity candidates.
    """

    def __init__(self, d: int = 128, train_max: int = 4, eval_rounds: int = 4, chunk_size: int = 64):
        super().__init__(d)
        self.layer = RGCNLayerV0(d, T_REL_V0)
        self.train_max = train_max
        self.eval_rounds = eval_rounds
        self.chunk_size = chunk_size
        self.mark = nn.Embedding(len(abi.ROLES) + 1, d)
        self.ctype_in = nn.Embedding(len(abi.ACTION_TYPES), d)

    def _accumulate_role_marks(self, ent: torch.Tensor, role: torch.Tensor, dtype: torch.dtype) -> torch.Tensor:
        """Deterministic additive scatter of role embeddings into [n, M_NODES_V0, d]."""
        n, J = ent.shape
        d = self.d
        flat_mk = torch.zeros(n * M_NODES_V0, d, device=ent.device, dtype=dtype)
        row = torch.arange(n, device=ent.device)
        for j in range(J):
            v = ent[:, j] >= 0
            if v.any():
                # Each step j has at most one index per row -> zero duplicate indices per call
                flat_idx = row[v] * M_NODES_V0 + ent[v, j]
                flat_mk = flat_mk.index_add(0, flat_idx, self.mark(role[v, j]).to(dtype))
        return flat_mk.view(n, M_NODES_V0, d)

    def _cand_chunk(
        self,
        ent: torch.Tensor,
        role: torch.Tensor,
        ctype: torch.Tensor,
        ridx: torch.Tensor,
        h0: torch.Tensor,
        rel_all: torch.Tensor,
        nmask_all: torch.Tensor,
        pol_all: torch.Tensor,
        ids: torch.Tensor,
        rounds: int,
    ) -> torch.Tensor:
        n = ent.shape[0]
        mk = self._accumulate_role_marks(ent, role, h0.dtype)
        h = (h0[ridx] + mk + self.ctype_in(ctype)[:, None]) * nmask_all[ridx][..., None]
        rel, nmask = rel_all[ridx], nmask_all[ridx]
        for _ in range(int(rounds)):
            h = self.layer(h, rel, nmask)
        bc = {
            "c_ent": ent[:, None],
            "c_role": role[:, None],
            "c_type": ctype[:, None],
            "c_mask": torch.ones(n, 1, dtype=torch.bool, device=h0.device),
            "q": torch.zeros(n, 0, 5, dtype=torch.long, device=h0.device),
            "q_mask": torch.zeros(n, 0, dtype=torch.bool, device=h0.device),
        }
        cand, _ = self.readout(bc, self.emb, h, {"rel": rel, "pol": pol_all[ridx]}, ids[ridx])
        return cand[:, 0]

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        g = build_graph_v0(b)
        h0 = self.init_state(b, ids, g)
        if rounds is None:
            rounds = int(torch.randint(1, self.train_max + 1, (1,)).item()) if self.training else self.eval_rounds
        r_int = int(rounds)

        hq = h0
        for _ in range(r_int):
            hq = self.layer(hq, g["rel"], g["node_mask"])

        B, C, _ = b["c_ent"].shape
        flat = b["c_mask"].reshape(-1)
        ridx = torch.arange(B, device=h0.device)[:, None].expand(B, C).reshape(-1)[flat]
        cidx = torch.arange(C, device=h0.device)[None].expand(B, C).reshape(-1)[flat]

        parts = []
        for s0 in range(0, ridx.shape[0], self.chunk_size):
            r_ = ridx[s0 : s0 + self.chunk_size]
            c_ = cidx[s0 : s0 + self.chunk_size]
            args = (
                b["c_ent"][r_, c_],
                b["c_role"][r_, c_],
                b["c_type"][r_, c_],
                r_,
                h0,
                g["rel"],
                g["node_mask"],
                g["pol"],
                ids,
                r_int,
            )
            if self.training and torch.is_grad_enabled():
                parts.append(torch.utils.checkpoint.checkpoint(self._cand_chunk, *args, use_reentrant=False))
            else:
                parts.append(self._cand_chunk(*args))

        cand_flat = torch.cat(parts, dim=0) if parts else h0.new_zeros(0, self.d)
        cand = torch.zeros(B, C, self.d, device=h0.device, dtype=cand_flat.dtype)
        if ridx.numel() > 0:
            cand[ridx, cidx] = cand_flat

        q_only_b = {
            **b,
            "c_ent": b["c_ent"][:, :0],
            "c_role": b["c_role"][:, :0],
            "c_type": b["c_type"][:, :0],
            "c_mask": b["c_mask"][:, :0],
        }
        _, qrep = self.readout(q_only_b, self.emb, hq, g, ids)
        return self.heads(cand, qrep)


# ---------------------------------------------------------------------------
# Epistemic Graph Builder & Basis-Decomposed Relational Layers (RGCNv1 / RGCNv2)
# ---------------------------------------------------------------------------
CH_EP = {
    "AT": 0, "CONNECTED": 1, "BLOCKED": 2, "HOLDS": 3, "CONTAINS": 4,
    "NEG_AT": 5, "NEG_CONNECTED": 6, "NEG_BLOCKED": 7, "NEG_HOLDS": 8, "NEG_CONTAINS": 9,
    "S_AT": 10, "S_CONNECTED": 11, "S_BLOCKED": 12, "S_HOLDS": 13, "S_CONTAINS": 14,
    "C_AT": 15, "C_CONNECTED": 16, "C_BLOCKED": 17, "C_HOLDS": 18, "C_CONTAINS": 19,
    "G_AT": 20, "G_CONNECTED": 21, "G_BLOCKED": 22, "G_HOLDS": 23, "G_CONTAINS": 24,
    "GS": 25, "GD": 26, "GC": 27, "GE": 28,
    "US": 29, "UD": 30, "UT": 31,
}
T_REL_EP = 32
F_ENT_EP = 26
F_GATE_EP = 8
F_NODE_EP = F_ENT_EP + F_GATE_EP  # 34
D_EDGE_EP = 39


def build_epistemic_graph(b: dict) -> dict:
    """Build epistemic node, edge, and gate-hypergraph tensors dynamically sized to max(n_ent)."""
    B = b["tok_kind"].shape[0]
    dev = b["tok_kind"].device
    n_cur = max(int(b["n_ent"].max().item()), 1)
    m_cur = n_cur + G_MAX

    rel = torch.zeros(B, m_cur, m_cur, T_REL_EP, device=dev)
    nf = torch.zeros(B, m_cur, F_NODE_EP, device=dev)
    node_mask, pol, is_g = _scatter_common_graph_tokens(b, rel, nf, n_cur, CH_EP, has_conflict_rel=True)

    ent_mask = node_mask[:, :n_cur]
    pair_mask = ent_mask[:, :, None] & ent_mask[:, None, :]

    # Construct explicit pairwise epistemic skip tensor E_ep [B, n_cur, n_cur, D_EDGE_EP]
    rel_ent = rel[:, :n_cur, :n_cur, :25]
    out_slot = nf[:, :n_cur, 13:18][:, :, None, :].expand(-1, -1, n_cur, -1) * pair_mask[..., None]
    slot_any = (rel_ent[..., 10:15] + out_slot).clamp_max(1.0)
    ge_edge = rel[:, :n_cur, :n_cur, CH_EP["GE"] : CH_EP["GE"] + 1]

    # Separate GATE_UPSTREAM_REACH vs GATE_UPSTREAM_CONTAINS pairwise markers
    us = rel[:, n_cur:, :n_cur, CH_EP["US"]]
    ud = rel[:, n_cur:, :n_cur, CH_EP["UD"]]
    is_gur = nf[:, n_cur:, 28:29]  # gate_kind==1 (GATE_UPSTREAM_REACH)
    is_guc = nf[:, n_cur:, 29:30]  # gate_kind==2 (GATE_UPSTREAM_CONTAINS)
    gur_pair = torch.einsum("bgs,bgd->bsd", us * is_gur, ud).clamp_max(1.0)[..., None]
    guc_pair = torch.einsum("bgs,bgd->bsd", us * is_guc, ud).clamp_max(1.0)[..., None]

    eye = torch.eye(n_cur, device=dev)[None, :, :, None] * ent_mask[:, :, None, None]
    e_ep = torch.cat([rel_ent, out_slot, slot_any, ge_edge, gur_pair, guc_pair, eye], dim=-1) * pair_mask[..., None]

    return {
        "n_cur": n_cur,
        "rel": rel,
        "nf": nf,
        "nf_ent": nf[:, :n_cur, :F_ENT_EP],
        "e_ep": e_ep,
        "node_mask": node_mask,
        "ent_mask": ent_mask,
        "pair_mask": pair_mask,
        "pol": pol,
    }


class EpistemicRGCNLayer(nn.Module):
    """Basis-decomposed directed + inverse R-GCN with GRU node & edge residual updates."""

    def __init__(
        self,
        d: int = 128,
        d_e: int = 64,
        t_rel: int = T_REL_EP,
        b_basis: int = 8,
        r_comp: int = 16,
        step_cond: bool = False,
    ):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.step_cond = step_cond

        # Shared basis matrices with independent directed/inverse coefficients
        self.basis = nn.Parameter(torch.randn(b_basis, d, d) * (d ** -0.5) * 0.5)
        self.coeff_out = nn.Parameter(torch.randn(t_rel, b_basis) * (b_basis ** -0.5))
        self.coeff_in = nn.Parameter(torch.randn(t_rel, b_basis) * (b_basis ** -0.5))

        self.e_node_gate = nn.Linear(d_e, 1)
        self.e_node_val = nn.Linear(d_e, d_e)
        self.gate_pair_proj = nn.Linear(d_e, d_e)

        node_in_dim = 2 * d + 2 * d_e + (d + 1 if step_cond else 0)
        self.msg_proj = nn.Linear(node_in_dim, d)
        self.gru_h = nn.GRUCell(d, d)
        self.norm_h = nn.LayerNorm(d)

        # Pairwise edge-state update components
        self.e_anchor = nn.Linear(D_EDGE_EP, d_e)
        self.u_proj = nn.Linear(d, d_e)
        self.v_proj = nn.Linear(d, d_e)
        self.gate_to_edge = nn.Linear(d, d_e)

        self.comp_a = nn.Linear(d_e, r_comp)
        self.comp_b = nn.Linear(d_e, r_comp)
        self.comp_ga = nn.Linear(d_e, r_comp)
        self.comp_gb = nn.Linear(d_e, r_comp)
        nn.init.constant_(self.comp_ga.bias, -1.5)
        nn.init.constant_(self.comp_gb.bias, -1.5)

        edge_in_dim = 3 * d_e + 2 * r_comp + (1 if step_cond else 0)
        self.e_msg_proj = nn.Linear(edge_in_dim, d_e)
        self.e_gru = nn.GRUCell(d_e, d_e)
        self.norm_e = nn.LayerNorm(d_e)

    def forward(
        self,
        h: torch.Tensor,
        E: torch.Tensor,
        g: dict,
        h0: Optional[torch.Tensor] = None,
        step_idx: int = 0,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        B, M, d = h.shape
        N = g["n_cur"]
        rel = g["rel"]
        node_mask = g["node_mask"]
        pair_mask = g["pair_mask"]

        # 1. Basis-decomposed directed + inverse message passing
        hb = torch.einsum("bjd,kde->bjke", h, self.basis)  # [B, M, B_basis, d]
        rel_out_b = torch.einsum("bijt,tk->bijk", rel, self.coeff_out)
        rel_in_b = torch.einsum("bjit,tk->bijk", rel, self.coeff_in)
        out = torch.einsum("bijk,bjke->bie", rel_out_b, hb) / (1.0 + rel.sum((2, 3))[..., None]).sqrt()
        inn = torch.einsum("bijk,bjke->bie", rel_in_b, hb) / (1.0 + rel.sum((1, 3))[..., None]).sqrt()

        # 2. Edge-to-node aggregation + gate-node direct pairwise E lookup
        g_e = torch.sigmoid(self.e_node_gate(E)) * pair_mask[..., None]
        e_val = self.e_node_val(E) * g_e
        e_out_ent = e_val.sum(dim=2) / (1.0 + g_e.sum(dim=2)).sqrt()
        e_in_ent = e_val.sum(dim=1) / (1.0 + g_e.sum(dim=1)).sqrt()

        gs_all = rel[:, N:, :N, CH_EP["GS"]] + rel[:, N:, :N, CH_EP["US"]]
        gd_all = rel[:, N:, :N, CH_EP["GD"]] + rel[:, N:, :N, CH_EP["UD"]]
        gate_pair = self.gate_pair_proj(torch.einsum("bgs,bgd,bsde->bge", gs_all, gd_all, E)) * node_mask[:, N:, None]
        e_out = torch.cat([e_out_ent, gate_pair], dim=1)
        e_in = torch.cat([e_in_ent, h.new_zeros(B, G_MAX, self.d_e)], dim=1)

        # 3. Node GRU update
        h_feats = [out, inn, e_out, e_in]
        if self.step_cond:
            assert h0 is not None
            inv_step = torch.full((B, M, 1), 1.0 / (1.0 + float(step_idx)), device=h.device, dtype=h.dtype)
            h_feats.extend([h0, inv_step])
        msg_h = self.msg_proj(torch.cat(h_feats, dim=-1))
        h_next = self.norm_h(self.gru_h(msg_h.reshape(-1, d), h.reshape(-1, d)).reshape(B, M, d))
        h_next = h_next * node_mask[..., None]

        # 4. Pairwise edge-state update (with normalized 2-hop composition)
        h_ent = h_next[:, :N]
        node_pair = self.u_proj(h_ent)[:, :, None, :] + self.v_proj(h_ent)[:, None, :, :]
        gs = rel[:, N:, :N, CH_EP["GS"]]
        gd = rel[:, N:, :N, CH_EP["GD"]]
        e_gate = torch.einsum("bgs,bgd,bge->bsde", gs, gd, self.gate_to_edge(h_next[:, N:]))

        a_val = self.comp_a(E)
        b_val = self.comp_b(E)
        g_a = torch.sigmoid(self.comp_ga(E)) * pair_mask[..., None]
        g_b = torch.sigmoid(self.comp_gb(E)) * pair_mask[..., None]
        w_ab = torch.matmul(g_a.permute(0, 3, 1, 2), g_b.permute(0, 3, 1, 2))
        v_ab = torch.matmul((a_val * g_a).permute(0, 3, 1, 2), (b_val * g_b).permute(0, 3, 1, 2))
        comp_mean = (v_ab / w_ab.clamp_min(1.0)).permute(0, 2, 3, 1)
        comp_mass = torch.tanh(w_ab).permute(0, 2, 3, 1)

        e_feats = [self.e_anchor(g["e_ep"]), node_pair, e_gate, comp_mean, comp_mass]
        if self.step_cond:
            e_feats.append(torch.full((B, N, N, 1), 1.0 / (1.0 + float(step_idx)), device=h.device, dtype=h.dtype))
        msg_e = self.e_msg_proj(torch.cat(e_feats, dim=-1))
        E_next = self.norm_e(self.e_gru(msg_e.reshape(-1, self.d_e), E.reshape(-1, self.d_e)).reshape(B, N, N, self.d_e))
        E_next = E_next * pair_mask[..., None]

        return h_next, E_next


class EpistemicRGCNLayerV3(nn.Module):
    """Size-invariant epistemic R-GCN layer for RGCNv3.

    Replaces leaky sigmoid normalization in edge-to-node and 2-hop composition with:
      1. Exact max-pooling + sparse ReLU-clamped normalized mean for edge-to-node aggregation,
      2. Sparse ReLU-clamped 2-hop path composition + bounded softmax-attention path composition,
    preventing background entity-count drift from N=16 (TRAIN) to N=48 (DEV_EXTRAP_SIZE).
    """

    def __init__(
        self,
        d: int = 128,
        d_e: int = 48,
        t_rel: int = T_REL_EP,
        b_basis: int = 8,
        r_comp: int = 16,
        r_att: int = 8,
        step_cond: bool = True,
    ):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.step_cond = step_cond
        half_de = d_e // 2

        self.basis = nn.Parameter(torch.randn(b_basis, d, d) * (d ** -0.5) * 0.5)
        self.coeff_out = nn.Parameter(torch.randn(t_rel, b_basis) * (b_basis ** -0.5))
        self.coeff_in = nn.Parameter(torch.randn(t_rel, b_basis) * (b_basis ** -0.5))

        # Size-invariant edge-to-node: exact max-pool + sparse ReLU-clamped sum
        self.e_node_max = nn.Linear(d_e, half_de)
        self.e_node_val = nn.Linear(d_e, half_de)
        self.e_node_gate = nn.Linear(d_e, 1)
        nn.init.constant_(self.e_node_gate.bias, 0.0)
        self.gate_pair_proj = nn.Linear(d_e, d_e)

        node_in_dim = 2 * d + 2 * d_e + (d + 1 if step_cond else 0)
        self.msg_proj = nn.Linear(node_in_dim, d)
        self.gru_h = nn.GRUCell(d, d)
        self.norm_h = nn.LayerNorm(d)

        # Pairwise edge-state update
        self.e_anchor = nn.Linear(D_EDGE_EP, d_e)
        self.u_proj = nn.Linear(d, d_e)
        self.v_proj = nn.Linear(d, d_e)
        self.gate_to_edge = nn.Linear(d, d_e)

        # Sparse ReLU-clamped 2-hop composition (zero floor on empty pairs)
        self.comp_a = nn.Linear(d_e, r_comp)
        self.comp_b = nn.Linear(d_e, r_comp)
        self.comp_ga = nn.Linear(d_e, r_comp)
        self.comp_gb = nn.Linear(d_e, r_comp)
        nn.init.constant_(self.comp_ga.bias, 0.0)
        nn.init.constant_(self.comp_gb.bias, 0.0)

        # Bounded softmax-attention 2-hop composition (strictly bounded in [-1, 1] for any N)
        self.comp_sa = nn.Linear(d_e, r_att)
        self.comp_sb = nn.Linear(d_e, r_att)
        self.comp_va = nn.Linear(d_e, r_att)
        self.comp_vb = nn.Linear(d_e, r_att)

        edge_in_dim = 3 * d_e + 2 * r_comp + r_att + (1 if step_cond else 0)
        self.e_msg_proj = nn.Linear(edge_in_dim, d_e)
        self.e_gru = nn.GRUCell(d_e, d_e)
        self.norm_e = nn.LayerNorm(d_e)

    def forward(
        self,
        h: torch.Tensor,
        E: torch.Tensor,
        g: dict,
        h0: Optional[torch.Tensor] = None,
        step_idx: int = 0,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        B, M, d = h.shape
        N = g["n_cur"]
        rel = g["rel"]
        node_mask = g["node_mask"]
        pair_mask = g["pair_mask"]

        # 1. Basis-decomposed directed + inverse message passing
        hb = torch.einsum("bjd,kde->bjke", h, self.basis)
        rel_out_b = torch.einsum("bijt,tk->bijk", rel, self.coeff_out)
        rel_in_b = torch.einsum("bjit,tk->bijk", rel, self.coeff_in)
        out = torch.einsum("bijk,bjke->bie", rel_out_b, hb) / (1.0 + rel.sum((2, 3))[..., None]).sqrt()
        inn = torch.einsum("bijk,bjke->bie", rel_in_b, hb) / (1.0 + rel.sum((1, 3))[..., None]).sqrt()

        # 2. Size-invariant edge-to-node aggregation (exact max + ReLU-clamped normalized mean)
        pm = pair_mask[..., None]
        ev_m = self.e_node_max(E).masked_fill(~pm, -1e9)
        e_max_out = ev_m.max(dim=2).values
        e_max_in = ev_m.max(dim=1).values

        g_e = torch.relu(self.e_node_gate(E)).clamp_max(1.0) * pm
        ev_s = self.e_node_val(E) * g_e
        e_sum_out = ev_s.sum(dim=2) / g_e.sum(dim=2).clamp_min(1.0)
        e_sum_in = ev_s.sum(dim=1) / g_e.sum(dim=1).clamp_min(1.0)

        e_out_ent = torch.cat([e_max_out, e_sum_out], dim=-1)
        e_in_ent = torch.cat([e_max_in, e_sum_in], dim=-1)

        gs_all = rel[:, N:, :N, CH_EP["GS"]] + rel[:, N:, :N, CH_EP["US"]]
        gd_all = rel[:, N:, :N, CH_EP["GD"]] + rel[:, N:, :N, CH_EP["UD"]]
        gate_pair = self.gate_pair_proj(torch.einsum("bgs,bgd,bsde->bge", gs_all, gd_all, E)) * node_mask[:, N:, None]
        e_out = torch.cat([e_out_ent, gate_pair], dim=1)
        e_in = torch.cat([e_in_ent, h.new_zeros(B, G_MAX, self.d_e)], dim=1)

        # 3. Step-conditioned node GRU update
        h_feats = [out, inn, e_out, e_in]
        if self.step_cond:
            assert h0 is not None
            inv_step = torch.full((B, M, 1), 1.0 / (1.0 + float(step_idx)), device=h.device, dtype=h.dtype)
            h_feats.extend([h0, inv_step])
        msg_h = self.msg_proj(torch.cat(h_feats, dim=-1))
        h_next = self.norm_h(self.gru_h(msg_h.reshape(-1, d), h.reshape(-1, d)).reshape(B, M, d))
        h_next = h_next * node_mask[..., None]

        # 4. Size-invariant pairwise edge-state update
        h_ent = h_next[:, :N]
        node_pair = self.u_proj(h_ent)[:, :, None, :] + self.v_proj(h_ent)[:, None, :, :]
        gs = rel[:, N:, :N, CH_EP["GS"]]
        gd = rel[:, N:, :N, CH_EP["GD"]]
        e_gate = torch.einsum("bgs,bgd,bge->bsde", gs, gd, self.gate_to_edge(h_next[:, N:]))

        # 4a. Sparse ReLU-clamped 2-hop composition
        a_val = self.comp_a(E)
        b_val = self.comp_b(E)
        g_a = torch.relu(self.comp_ga(E)).clamp_max(1.0) * pm
        g_b = torch.relu(self.comp_gb(E)).clamp_max(1.0) * pm
        w_ab = torch.matmul(g_a.permute(0, 3, 1, 2), g_b.permute(0, 3, 1, 2))
        v_ab = torch.matmul((a_val * g_a).permute(0, 3, 1, 2), (b_val * g_b).permute(0, 3, 1, 2))
        comp_mean = (v_ab / w_ab.clamp_min(1.0)).permute(0, 2, 3, 1)
        comp_mass = torch.tanh(w_ab).permute(0, 2, 3, 1)

        # 4b. Bounded softmax-attention 2-hop composition
        pm_c = pair_mask[:, None, :, :]
        sa = self.comp_sa(E).permute(0, 3, 1, 2).masked_fill(~pm_c, -1e9)
        sb = self.comp_sb(E).permute(0, 3, 1, 2).masked_fill(~pm_c, -1e9)
        att_a = torch.softmax(sa, dim=-1) * pm_c.float()
        att_b = torch.softmax(sb, dim=-2) * pm_c.float()
        va_att = torch.tanh(self.comp_va(E)).permute(0, 3, 1, 2)
        vb_att = torch.tanh(self.comp_vb(E)).permute(0, 3, 1, 2)
        comp_att = torch.matmul(att_a * va_att, att_b * vb_att).permute(0, 2, 3, 1)

        e_feats = [self.e_anchor(g["e_ep"]), node_pair, e_gate, comp_mean, comp_mass, comp_att]
        if self.step_cond:
            e_feats.append(torch.full((B, N, N, 1), 1.0 / (1.0 + float(step_idx)), device=h.device, dtype=h.dtype))
        msg_e = self.e_msg_proj(torch.cat(e_feats, dim=-1))
        E_next = self.norm_e(self.e_gru(msg_e.reshape(-1, self.d_e), E.reshape(-1, self.d_e)).reshape(B, N, N, self.d_e))
        E_next = E_next * pm

        return h_next, E_next


class EpistemicQueryReadout(nn.Module):
    """Shared epistemic query readout over node state, dynamic edge E, gate state, and epistemic skip features."""

    def __init__(self, d: int = 128, d_e: int = 48):
        super().__init__()
        self.d = d
        self.qpred = nn.Embedding(len(abi.PREDS), d)
        self.qaux = nn.Embedding(abi.N_AUX, d)
        self.unary = nn.Sequential(
            nn.Linear(d + d + F_ENT_EP, d),
            nn.GELU(),
            nn.Linear(d, d),
        )
        self.binary = nn.Sequential(
            nn.Linear(d + 2 * d + 2 * F_ENT_EP + 3 * d_e + 2 * D_EDGE_EP, d),
            nn.GELU(),
            nn.Linear(d, d),
        )
        self.out_q = nn.LayerNorm(d)

    def forward(self, b: dict, h: torch.Tensor, E: torch.Tensor, E_gate: torch.Tensor, g: dict) -> torch.Tensor:
        q = b["q"]
        B = q.shape[0]
        N = g["n_cur"]
        h_ent = h[:, :N]
        nf_ent = g["nf_ent"]
        e_ep = g["e_ep"]

        has_e0 = (q[..., 2] >= 0)[..., None].float()
        has_e1 = (q[..., 3] >= 0)[..., None].float()
        e0 = q[..., 2].clamp_min(0)
        e1 = q[..., 3].clamp_min(0)

        h0 = torch.gather(h_ent, 1, e0[..., None].expand(-1, -1, self.d)) * has_e0
        h1 = torch.gather(h_ent, 1, e1[..., None].expand(-1, -1, self.d)) * has_e1
        nf0 = torch.gather(nf_ent, 1, e0[..., None].expand(-1, -1, F_ENT_EP)) * has_e0
        nf1 = torch.gather(nf_ent, 1, e1[..., None].expand(-1, -1, F_ENT_EP)) * has_e1

        bi = torch.arange(B, device=h.device)[:, None]
        e_fwd = E[bi, e0, e1] * has_e1
        e_rev = E[bi, e1, e0] * has_e1
        eg_fwd = E_gate[bi, e0, e1] * has_e1
        ep_fwd = e_ep[bi, e0, e1] * has_e1
        ep_rev = e_ep[bi, e1, e0] * has_e1

        q_tok = self.qpred(q[..., 0].clamp_min(0)) + self.qaux(q[..., 1].clamp_min(0))
        qu = self.unary(torch.cat([q_tok, h0, nf0], dim=-1)) * has_e0
        qb = self.binary(torch.cat([q_tok, h0, h1, nf0, nf1, e_fwd, e_rev, eg_fwd, ep_fwd, ep_rev], dim=-1)) * has_e1
        return self.out_q((qu + qb) * b["q_mask"][..., None])


class EpistemicCandidateReadout(nn.Module):
    """Epistemic pointer + pairwise role-pair readout for RGCNv1."""

    def __init__(self, d: int = 128, d_e: int = 48):
        super().__init__()
        self.d = d
        self.ctype = nn.Embedding(len(abi.ACTION_TYPES), d)
        self.role_emb = nn.Embedding(len(abi.ROLES), d)
        self.role_mlp = nn.Sequential(nn.Linear(d + F_ENT_EP + d, d), nn.GELU(), nn.Linear(d, d))
        self.pair_mlp = nn.Sequential(
            nn.Linear(2 * d + 2 * d_e + D_EDGE_EP + 2 * d + 1, d),
            nn.GELU(),
            nn.Linear(d, d),
        )
        self.pol = nn.Linear(2, d)
        self.out_c = nn.LayerNorm(d)

    def forward(self, b: dict, h: torch.Tensor, E: torch.Tensor, E_gate: torch.Tensor, g: dict) -> torch.Tensor:
        B, C, J = b["c_ent"].shape
        N = g["n_cur"]
        h_ent = h[:, :N]
        nf_ent = g["nf_ent"]
        e_ep = g["e_ep"]

        ent = b["c_ent"]
        valid_j = ent >= 0
        idx = ent.clamp_min(0)
        role = b["c_role"].clamp_min(0)
        re = self.role_emb(role)

        hv = torch.gather(h_ent, 1, idx.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d)
        nfv = torch.gather(nf_ent, 1, idx.reshape(B, -1)[..., None].expand(-1, -1, F_ENT_EP)).reshape(B, C, J, F_ENT_EP)
        arg = self.role_mlp(torch.cat([hv, nfv, re], dim=-1)) * valid_j[..., None]

        # Vectorized gather over all J x J ordered argument pairs
        ei = idx[:, :, :, None].expand(-1, -1, -1, J)
        ej = idx[:, :, None, :].expand(-1, -1, J, -1)
        bi = torch.arange(B, device=h.device)[:, None, None, None]
        E_ij = E[bi, ei, ej]
        Eg_ij = E_gate[bi, ei, ej]
        ep_ij = e_ep[bi, ei, ej]
        hi = hv[:, :, :, None, :].expand(-1, -1, -1, J, -1)
        hj = hv[:, :, None, :, :].expand(-1, -1, J, -1, -1)
        ri = re[:, :, :, None, :].expand(-1, -1, -1, J, -1)
        rj = re[:, :, None, :, :].expand(-1, -1, J, -1, -1)
        same = ((ent[:, :, :, None] == ent[:, :, None, :]) & valid_j[:, :, :, None] & valid_j[:, :, None, :])[..., None].float()
        valid_ij = (valid_j[:, :, :, None] & valid_j[:, :, None, :])[..., None].float()

        pair_in = torch.cat([hi, hj, E_ij, Eg_ij, ep_ij, ri, rj, same], dim=-1)
        pair_sum = (self.pair_mlp(pair_in) * valid_ij).sum(dim=(2, 3))

        pol_c = torch.gather(g["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2))
        x = self.ctype(b["c_type"]) + arg.sum(dim=2) + pair_sum + self.pol(pol_c)
        return self.out_c(x * b["c_mask"][..., None])


class CrossRoleAttentionReadout(nn.Module):
    """Lightweight encode-once candidate cross-role attention readout for RGCNv2.

    For each candidate, builds J=4 role tokens and J*J=16 ordered role-pair tokens from the
    encode-once world state (h, E, E_gate, e_ep, nf_ent, pol), performs edge-biased cross-role
    self-attention over the 4 role slots, then cross-attends an action+policy query over the 20
    role/pair tokens. Completely invariant to n_ent (no B x C world re-encoding).
    """

    def __init__(self, d: int = 128, d_e: int = 64, heads: int = 4):
        super().__init__()
        assert d % heads == 0
        self.d = d
        self.h = heads
        self.dh = d // heads

        self.ctype = nn.Embedding(len(abi.ACTION_TYPES), d)
        self.role_emb = nn.Embedding(len(abi.ROLES), d)
        self.pol = nn.Linear(2, d)

        self.u_proj = nn.Sequential(nn.Linear(d + F_ENT_EP + 2 * d, d), nn.GELU(), nn.Linear(d, d))
        self.p_proj = nn.Sequential(
            nn.Linear(2 * d_e + D_EDGE_EP + 2 * d + 1, d),
            nn.GELU(),
            nn.Linear(d, d),
        )

        # Edge-biased cross-role self-attention across J=4 role tokens
        self.nu1 = nn.LayerNorm(d)
        self.q_u = nn.Linear(d, d)
        self.k_u = nn.Linear(d, d)
        self.v_u = nn.Linear(d, d)
        self.p_bias = nn.Linear(d, heads)
        self.p_val = nn.Linear(d, d)
        self.o_u = nn.Linear(d, d)
        self.nu2 = nn.LayerNorm(d)
        self.ffn_u = nn.Sequential(nn.Linear(d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))

        # Candidate query cross-attention over [4 role tokens + 16 pair tokens] = 20 tokens
        self.nq = nn.LayerNorm(d)
        self.nm = nn.LayerNorm(d)
        self.q_c = nn.Linear(d, d)
        self.k_m = nn.Linear(d, d)
        self.v_m = nn.Linear(d, d)
        self.o_c = nn.Linear(d, d)
        self.nc2 = nn.LayerNorm(d)
        self.ffn_c = nn.Sequential(nn.Linear(d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.out_c = nn.LayerNorm(d)

    def forward(self, b: dict, h: torch.Tensor, E: torch.Tensor, E_gate: torch.Tensor, g: dict) -> torch.Tensor:
        B, C, J = b["c_ent"].shape
        N = g["n_cur"]
        h_ent = h[:, :N]
        nf_ent = g["nf_ent"]
        e_ep = g["e_ep"]

        ent = b["c_ent"]
        valid_j = ent >= 0
        idx = ent.clamp_min(0)
        role = b["c_role"].clamp_min(0)
        re = self.role_emb(role)
        ct = self.ctype(b["c_type"])

        hv = torch.gather(h_ent, 1, idx.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C, J, self.d)
        nfv = torch.gather(nf_ent, 1, idx.reshape(B, -1)[..., None].expand(-1, -1, F_ENT_EP)).reshape(B, C, J, F_ENT_EP)
        ct_exp = ct[:, :, None, :].expand(-1, -1, J, -1)
        U = self.u_proj(torch.cat([hv, nfv, re, ct_exp], dim=-1)) * valid_j[..., None]  # [B, C, J, d]

        ei = idx[:, :, :, None].expand(-1, -1, -1, J)
        ej = idx[:, :, None, :].expand(-1, -1, J, -1)
        bi = torch.arange(B, device=h.device)[:, None, None, None]
        E_ij = E[bi, ei, ej]
        Eg_ij = E_gate[bi, ei, ej]
        ep_ij = e_ep[bi, ei, ej]
        ri = re[:, :, :, None, :].expand(-1, -1, -1, J, -1)
        rj = re[:, :, None, :, :].expand(-1, -1, J, -1, -1)
        same = ((ent[:, :, :, None] == ent[:, :, None, :]) & valid_j[:, :, :, None] & valid_j[:, :, None, :])[..., None].float()
        valid_ij = valid_j[:, :, :, None] & valid_j[:, :, None, :]
        P = self.p_proj(torch.cat([E_ij, Eg_ij, ep_ij, ri, rj, same], dim=-1)) * valid_ij[..., None]  # [B, C, J, J, d]

        # Flatten [B, C] -> BC for attention
        BC = B * C
        Uf = U.reshape(BC, J, self.d)
        Pf = P.reshape(BC, J, J, self.d)
        vj = valid_j.reshape(BC, J)
        vij = valid_ij.reshape(BC, J * J)

        Un = self.nu1(Uf)
        q = self.q_u(Un).view(BC, J, self.h, self.dh)
        k = self.k_u(Un).view(BC, J, self.h, self.dh)
        v = self.v_u(Un).view(BC, J, self.h, self.dh)
        logit = torch.einsum("bjhd,bkhd->bhjk", q, k) / (self.dh ** 0.5)
        logit = logit + self.p_bias(Pf).permute(0, 3, 1, 2)
        logit = logit.masked_fill(~vj[:, None, None, :], -1e9)
        att = logit.softmax(-1) * vj[:, None, None, :].float()
        pv = self.p_val(Pf).view(BC, J, J, self.h, self.dh)
        msg_u = torch.einsum("bhjk,bkhd->bjhd", att, v) + torch.einsum("bhjk,bjkhd->bjhd", att, pv)
        Uf = (Uf + self.o_u(msg_u.reshape(BC, J, self.d))) * vj[..., None]
        Uf = (Uf + self.ffn_u(self.nu2(Uf))) * vj[..., None]

        # Candidate query cross-attention over [Uf, Pf_flat]
        pol_c = torch.gather(g["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2))
        pol_vec = self.pol(pol_c).reshape(BC, self.d)
        qc_init = ct.reshape(BC, self.d) + pol_vec

        mem = torch.cat([Uf, Pf.reshape(BC, J * J, self.d)], dim=1)  # [BC, 20, d]
        mem_mask = torch.cat([vj, vij], dim=1)                        # [BC, 20]
        qn = self.nq(qc_init).view(BC, 1, self.h, self.dh)
        mn = self.nm(mem)
        km = self.k_m(mn).view(BC, -1, self.h, self.dh)
        vm = self.v_m(mn).view(BC, -1, self.h, self.dh)
        cl = torch.einsum("bqhd,bmhd->bhqm", qn, km) / (self.dh ** 0.5)
        cl = cl.masked_fill(~mem_mask[:, None, None, :], -1e9)
        ca = cl.softmax(-1) * mem_mask[:, None, None, :].float()
        c_msg = torch.einsum("bhqm,bmhd->bqhd", ca, vm).reshape(BC, self.d)

        cand = qc_init + self.o_c(c_msg)
        cand = cand + self.ffn_c(self.nc2(cand))
        cand = cand.reshape(B, C, self.d)
        return self.out_c(cand * b["c_mask"][..., None])


class EpistemicGraphBase(nn.Module):
    """Shared base for RGCNv1 and RGCNv2."""

    def __init__(self, d: int = 128, d_e: int = 48):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.node_in = nn.Linear(F_NODE_EP, d)
        self.ent_bias = nn.Parameter(torch.randn(1, d) * 0.02)
        self.gate_bias = nn.Parameter(torch.randn(1, d) * 0.02)
        self.edge_in = nn.Linear(D_EDGE_EP, d_e)
        self.e_gate_out = nn.Linear(d, d_e)
        self.q_readout = EpistemicQueryReadout(d, d_e)
        self.heads = abi.GFHeads(d)

    def init_state(self, g: dict) -> Tuple[torch.Tensor, torch.Tensor]:
        B = g["nf"].shape[0]
        N = g["n_cur"]
        base = torch.cat(
            [
                self.ent_bias[None].expand(B, N, -1),
                self.gate_bias[None].expand(B, G_MAX, -1),
            ],
            dim=1,
        )
        h = (base + self.node_in(g["nf"])) * g["node_mask"][..., None]
        E = self.edge_in(g["e_ep"]) * g["pair_mask"][..., None]
        return h, E

    def gate_edge_tensor(self, h: torch.Tensor, g: dict) -> torch.Tensor:
        N = g["n_cur"]
        gs = g["rel"][:, N:, :N, CH_EP["GS"]]
        gd = g["rel"][:, N:, :N, CH_EP["GD"]]
        return torch.einsum("bgs,bgd,bge->bsde", gs, gd, self.e_gate_out(h[:, N:]))


class RGCNv1(EpistemicGraphBase):
    """Epistemic Edge/Node State + Basis-Decomposed Directed/Inverse Gated Message Passing."""

    def __init__(self, d: int = 128, d_e: int = 48, layers: int = 3, b_basis: int = 8, r_comp: int = 16):
        super().__init__(d, d_e)
        self.layers = nn.ModuleList(
            [EpistemicRGCNLayer(d=d, d_e=d_e, t_rel=T_REL_EP, b_basis=b_basis, r_comp=r_comp, step_cond=False) for _ in range(layers)]
        )
        self.c_readout = EpistemicCandidateReadout(d, d_e)

    def forward(self, b: dict, ids=None, rounds: Optional[int] = None) -> dict:
        g = build_epistemic_graph(b)
        h, E = self.init_state(g)
        for lyr in self.layers:
            h, E = lyr(h, E, g)
        E_gate = self.gate_edge_tensor(h, g)
        cand = self.c_readout(b, h, E, E_gate, g)
        qrep = self.q_readout(b, h, E, E_gate, g)
        return self.heads(cand, qrep)


class RGCNv2(EpistemicGraphBase):
    """Depth-Adaptive Recurrent R-GCN + Encode-Once Fast Candidate Cross-Role Attention Readout."""

    def __init__(
        self,
        d: int = 128,
        d_e: int = 48,
        train_max: int = 6,
        eval_rounds: int = 6,
        b_basis: int = 8,
        r_comp: int = 16,
        heads: int = 4,
    ):
        super().__init__(d, d_e)
        self.train_max = train_max
        self.eval_rounds = eval_rounds
        self.layer = EpistemicRGCNLayer(
            d=d,
            d_e=d_e,
            t_rel=T_REL_EP,
            b_basis=b_basis,
            r_comp=r_comp,
            step_cond=True,
        )
        self.c_readout = CrossRoleAttentionReadout(d=d, d_e=d_e, heads=heads)

    def forward(self, b: dict, ids=None, rounds: Optional[int] = None) -> dict:
        g = build_epistemic_graph(b)
        h0, E = self.init_state(g)
        if rounds is None:
            rounds = int(torch.randint(1, self.train_max + 1, (1,)).item()) if self.training else self.eval_rounds
        h = h0
        for step_idx in range(int(rounds)):
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)
        E_gate = self.gate_edge_tensor(h, g)
        cand = self.c_readout(b, h, E, E_gate, g)
        qrep = self.q_readout(b, h, E, E_gate, g)
        return self.heads(cand, qrep)


class RGCNv3(EpistemicGraphBase):
    """Hillclimb over RGCNv2: size-invariant recurrent EpistemicRGCNLayerV3 + CrossRoleAttentionReadout."""

    def __init__(
        self,
        d: int = 128,
        d_e: int = 48,
        train_max: int = 6,
        eval_rounds: int = 6,
        b_basis: int = 8,
        r_comp: int = 16,
        r_att: int = 8,
        heads: int = 4,
    ):
        super().__init__(d, d_e)
        self.train_max = train_max
        self.eval_rounds = eval_rounds
        self.layer = EpistemicRGCNLayerV3(
            d=d,
            d_e=d_e,
            t_rel=T_REL_EP,
            b_basis=b_basis,
            r_comp=r_comp,
            r_att=r_att,
            step_cond=True,
        )
        self.c_readout = CrossRoleAttentionReadout(d=d, d_e=d_e, heads=heads)

    def forward(self, b: dict, ids=None, rounds: Optional[int] = None) -> dict:
        g = build_epistemic_graph(b)
        h0, E = self.init_state(g)
        if rounds is None:
            rounds = int(torch.randint(1, self.train_max + 1, (1,)).item()) if self.training else self.eval_rounds
        h = h0
        for step_idx in range(int(rounds)):
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)
        E_gate = self.gate_edge_tensor(h, g)
        cand = self.c_readout(b, h, E, E_gate, g)
        qrep = self.q_readout(b, h, E, E_gate, g)
        return self.heads(cand, qrep)


RGCN_LINEAGE_ARCHS = {
    "rgcn_v0": lambda **kw: RGCNv0(**kw),
    "recurrent_graph_v0": lambda **kw: RecurrentGraphv0(**kw),
    "recurrent_cond_v0": lambda **kw: RecurrentCondv0(**kw),
    "rgcn_v1": lambda **kw: RGCNv1(**kw),
    "rgcn_v2": lambda **kw: RGCNv2(**kw),
    "rgcn_v3": lambda **kw: RGCNv3(**kw),
}


def build_rgcn_model(name: str, **cfg) -> nn.Module:
    if name not in RGCN_LINEAGE_ARCHS:
        raise KeyError(f"Unknown RGCN lineage architecture: {name}")
    return RGCN_LINEAGE_ARCHS[name](**cfg)
