"""Expedition E Hybrid TP + R-GCN Architectures (E1-E4) & Unified BANK Adapter Hooks.

Implements 4 genuinely distinct Tensor-Product + R-GCN integrations under gf_abi.py:
  - E1_TPToRGCN        : TP epistemic write + bilinear transitive composition -> size-invariant R-GCN core
  - E2_RGCNToTP        : Size-invariant R-GCN propagation -> U-lifted TP memories -> TP role-binding & unbinding
  - E3_ParallelFusion  : Parallel TP branch + R-GCN branch -> residual gated fusion at candidate & query level
  - E4_CoupledRecurrent: Per-step bidirectionally coupled TP bilinear composition & R-GCN message passing

All models preserve:
  - Exact gf_abi.py forward signature: model(b, ids, rounds=None) -> {clause, perm, fq, q_conflict, c_conflict}
  - Separated encode_world(b, ids, rounds=None) / query_candidates(b, ws) / query_fact_queries(b, ws)
  - Exact O(D_ID) ID-redraw invariance (ids enter ONLY via U = ids / sqrt(D_ID) write/unbind)
  - Permutation equivariance (candidates, tokens, roles, entities) and padding/batch invariance
  - Fair parameter budgets calibrated cleanly (~0.95M-1.35M params) against TPv2 (1.08M) & RGCNv1-v3 (0.95M-1.32M)

Also provides BankUnifiedModel adapting TypedMLP, RulerBaseline, TPv1/TPv2, RGCNv2/RGCNv3, and E1-E4
to claudia-gf.bank_abi.v1 (BANK-v4 & BANK-v5).
"""
from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Dict, Optional, Tuple

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import torch  # noqa: E402
import torch.nn as nn  # noqa: E402
import torch.nn.functional as F  # noqa: E402

from bank_adapters import bank_abi as babi  # noqa: E402
from curriculum import gf_abi as abi  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import tp_lineage as tl  # noqa: E402


# ---------------------------------------------------------------------------
# Reusable TP Composition Core (reusing tp_lineage epistemic extraction/readout)
# ---------------------------------------------------------------------------
class _TPCore(nn.Module):
    """Lightweight reusable TP world-prep, bilinear transitive step, and v2 readout."""

    def __init__(self, c_trans: int = tl.C_TRANS):
        super().__init__()
        self.c_trans = c_trans
        self.reach_edge_net = nn.Sequential(nn.Linear(18, 48), nn.GELU(), nn.Linear(48, c_trans))
        self.cont_edge_net = nn.Sequential(nn.Linear(18, 48), nn.GELU(), nn.Linear(48, c_trans))
        nn.init.constant_(self.reach_edge_net[-1].bias, 0.5)
        nn.init.constant_(self.cont_edge_net[-1].bias, 0.5)

        self.gate_edge_net = nn.Sequential(nn.Linear(10, 32), nn.GELU(), nn.Linear(32, c_trans))
        nn.init.constant_(self.gate_edge_net[-1].bias, 0.5)

        self.gate_summary_net = nn.Sequential(nn.Linear(10, 24), nn.GELU(), nn.Linear(24, 4))
        self.upstream_net = nn.Sequential(nn.Linear(c_trans * 8 + 2, 48), nn.GELU(), nn.Linear(48, 3))
        nn.init.constant_(self.upstream_net[-1].bias, 0.5)

        self.raw_gamma_r = nn.Parameter(torch.full((1, c_trans, 1, 1), 1.4))
        self.raw_gamma_c = nn.Parameter(torch.full((1, c_trans, 1, 1), 1.4))
        self.raw_cap_step = nn.Parameter(torch.tensor(0.5))
        self.raw_cap_total = nn.Parameter(torch.tensor(1.5))

    def prepare_world(self, b: dict, ids: torch.Tensor) -> dict:
        return tl.TPv2._prepare_world(self, b, ids)

    def _gate_edge_features(self, w: dict, M1_up: torch.Tensor) -> torch.Tensor:
        return tl.TPv2._gate_edge_features(self, w, M1_up)

    def _open_frontier_pair(self, x, y, T, I_ent, D_open, M2_blk, v_ent):
        return tl.TPv2._open_frontier_pair(self, x, y, T, I_ent, D_open, M2_blk, v_ent)

    def step_compose(
        self,
        w: dict,
        T_reach: torch.Tensor,
        T_cont: torch.Tensor,
        M1_up: torch.Tensor,
        E_reach_override: Optional[torch.Tensor] = None,
        E_cont_override: Optional[torch.Tensor] = None,
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        B, _, D = w["U"].shape
        dtype = w["U"].dtype
        gamma_r = torch.sigmoid(self.raw_gamma_r)
        gamma_c = torch.sigmoid(self.raw_gamma_c)
        cap_step = 0.5 + F.softplus(self.raw_cap_step)
        cap_total = 1.0 + F.softplus(self.raw_cap_total)

        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        same_ge, same_ge_cnt = w["same_ge"], w["same_ge_cnt"]
        gu_u, gu_a, gu_kind, gu_mask = w["gu_u"], w["gu_a"], w["gu_kind"], w["gu_mask"]

        E_r_base = w["E_reach_base"] if E_reach_override is None else E_reach_override
        E_c_base = w["E_cont"] if E_cont_override is None else E_cont_override

        if ge_mask.any():
            gf = self._gate_edge_features(w, M1_up)
            g_mult = torch.sigmoid(self.gate_edge_net(gf))
            g_m_mat = torch.where(same_ge[..., None], g_mult[:, None, :, :], torch.ones_like(g_mult[:, None, :, :]))
            prod_mult = g_m_mat.prod(dim=2)
            sub_w = ((1.0 - prod_mult) / same_ge_cnt) * w["ge_base_w"] * ge_mask[..., None].to(dtype)
            E_reach_k = E_r_base - torch.einsum("bgc,bgd,bge->bcde", sub_w, ge_u[:, :, 0], ge_u[:, :, 1])
        else:
            E_reach_k = E_r_base

        d_reach = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T_reach, E_reach_k), E_reach_k, cap_step)
        T_reach = tl._frobenius_cap(E_reach_k + gamma_r * d_reach, E_reach_k, cap_total)

        d_cont = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T_cont, E_c_base), E_c_base, cap_step)
        T_cont = tl._frobenius_cap(E_c_base + gamma_c * d_cont, E_c_base, cap_total)

        if gu_mask.any():
            ux_u, uy_u = gu_u[:, :, 1], gu_u[:, :, 2]
            sr_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_reach, uy_u)
            sc_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_cont, uy_u)
            _, _, open_r = self._open_frontier_pair(ux_u, uy_u, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
            _, _, open_c = self._open_frontier_pair(ux_u, uy_u, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])
            kr, kc = gu_kind[:, :, 0:1], gu_kind[:, :, 1:2]
            u_in = torch.cat([
                sr_u * kr, (sr_u / (0.25 + sr_u.abs())) * kr,
                open_r * kr, (open_r / (0.25 + open_r.abs())) * kr,
                sc_u * kc, (sc_u / (0.25 + sc_u.abs())) * kc,
                open_c * kc, (open_c / (0.25 + open_c.abs())) * kc,
                gu_kind,
            ], dim=-1)
            up_scores = torch.sigmoid(self.upstream_net(u_in)) * gu_mask[..., None].to(dtype)
            M1_up = torch.einsum("bga,bgk,bgd->bkad", gu_a, up_scores, gu_u[:, :, 0]).reshape(B, 12, D)

        return T_reach, T_cont, M1_up

    def compose_rounds(self, w: dict, n_rounds: int) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        B, _, D = w["U"].shape
        dev, dtype = w["U"].device, w["U"].dtype
        T_reach = torch.zeros(B, self.c_trans, D, D, device=dev, dtype=dtype)
        T_cont = torch.zeros(B, self.c_trans, D, D, device=dev, dtype=dtype)
        M1_up = torch.zeros(B, 12, D, device=dev, dtype=dtype)
        for _ in range(n_rounds):
            T_reach, T_cont, M1_up = self.step_compose(w, T_reach, T_cont, M1_up)
        return T_reach, T_cont, M1_up

    def read_v2(self, x, y, w, T_reach, T_cont, M1_up) -> torch.Tensor:
        return tl.TPv2._read_v2(self, x, y, w, T_reach, T_cont, M1_up)

    def read_role_v2(self, Uc, present, w, M1_up) -> torch.Tensor:
        return tl.TPv2._read_role_v2(self, Uc, present, w, M1_up)


def _resolve_rounds(training: bool, rounds: Optional[int], train_rounds: Tuple[int, int], eval_rounds: int) -> int:
    if rounds is not None:
        return int(rounds)
    if training:
        lo, hi = train_rounds
        return int(torch.randint(lo, hi + 1, (1,)).item())
    return int(eval_rounds)


# ---------------------------------------------------------------------------
# E1: TP -> R-GCN (TP role-bound + transitive world -> R-GCN relational core)
# ---------------------------------------------------------------------------
_N_E1_NODE = 5 + 5 + 8 + 5 + 7 + 5 + 16 + 8 + 2 * tl.C_TRANS  # 67
_N_E1_EDGE = 6 * tl.C_TRANS + 2  # T_reach(4), T_cont(4), or_tot(4), or_unblk(4), oc_tot(4), oc_unblk(4), sat_r/c(2) -> 26


class E1_TPToRGCN(nn.Module):
    """E1: TP epistemic & transitive tensor composition unbound onto R-GCN nodes/edges."""

    def __init__(
        self,
        d: int = 136,
        d_e: int = 48,
        tp_rounds: int = 2,
        train_rounds: Tuple[int, int] = (4, 6),
        eval_rounds: int = 6,
        b_basis: int = 8,
        r_comp: int = 16,
        r_att: int = 8,
        heads: int = 4,
    ):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.tp_rounds = tp_rounds
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds

        self.tp_core = _TPCore()
        self.node_in = nn.Linear(rl.F_NODE_EP + _N_E1_NODE, d)
        self.ent_bias = nn.Parameter(torch.randn(1, d) * 0.02)
        self.gate_bias = nn.Parameter(torch.randn(1, d) * 0.02)
        self.edge_in = nn.Linear(rl.D_EDGE_EP + _N_E1_EDGE, d_e)
        self.e_gate_out = nn.Linear(d, d_e)

        self.layer = rl.EpistemicRGCNLayerV3(
            d=d, d_e=d_e, t_rel=rl.T_REL_EP, b_basis=b_basis, r_comp=r_comp, r_att=r_att, step_cond=True
        )
        self.c_readout = rl.CrossRoleAttentionReadout(d=d, d_e=d_e, heads=heads)
        self.q_readout = rl.EpistemicQueryReadout(d=d, d_e=d_e)
        self.heads = abi.GFHeads(d)

    def _unbind_tp_onto_graph(self, w: dict, T_reach: torch.Tensor, T_cont: torch.Tensor, M1_up: torch.Tensor, g: dict) -> Tuple[torch.Tensor, torch.Tensor]:
        N = g["n_cur"]
        U = w["U"][:, :N]
        B, _, D = U.shape
        dtype = U.dtype
        ent_mask = g["ent_mask"]
        pair_mask = g["pair_mask"]

        # Unary TP unbind onto entities
        u_pos = torch.einsum("bnd,bkd->bnk", U, w["M1_pos"])
        u_neg = torch.einsum("bnd,bkd->bnk", U, w["M1_neg"])
        u_slot = torch.einsum("bnd,bkd->bnk", U, w["M1_slot"])
        u_goal = torch.einsum("bnd,bkd->bnk", U, w["M1_goal"])
        u_conf, u_comp_abs = tl._unary_conflict_and_comp_abs(u_pos, u_neg, u_slot)
        M1_up_full = torch.cat([w["M1_up_has_rule"], M1_up], dim=1)
        u_up = torch.einsum("bnd,bkd->bnk", U, M1_up_full)
        has_r, up_S, up_P, up_Pnc = u_up[..., 0:4], u_up[..., 4:8], u_up[..., 8:12], u_up[..., 12:16]
        up_dir = (u_neg[..., :4] * up_S) + (u_pos[..., :4] * has_r * (1.0 - up_P).clamp(0.0, 1.0))
        up_opp = torch.cat([up_S[..., 0:1] * up_S[..., 1:2], up_S[..., 2:3] * up_S[..., 3:4]], dim=-1)
        up_pnc = torch.cat([
            (up_P[..., :2] * (1.0 - up_Pnc[..., :2]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
            (up_P[..., 2:4] * (1.0 - up_Pnc[..., 2:4]).clamp(0.0, 1.0)).max(-1, keepdim=True).values,
        ], dim=-1)

        # Pairwise TP unbind onto [B, N, N, ...]
        s_r = torch.einsum("bid,bcde,bje->bijc", U, T_reach, U)
        s_c = torch.einsum("bid,bcde,bje->bijc", U, T_cont, U)
        s_r_sat = (s_r / (0.25 + s_r.abs())).max(dim=-1, keepdim=True).values
        s_c_sat = (s_c / (0.25 + s_c.abs())).max(dim=-1, keepdim=True).values
        ux = U[:, :, None, :].expand(-1, -1, N, -1)
        uy = U[:, None, :, :].expand(-1, N, -1, -1)
        or_tot, _, or_unblk = self.tp_core._open_frontier_pair(ux, uy, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
        oc_tot, _, oc_unblk = self.tp_core._open_frontier_pair(ux, uy, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])

        pm = pair_mask[..., None].to(dtype)
        # Size-invariant max summary of outgoing transitive reachability per entity
        r_max_out = (s_r * pm).max(dim=2).values
        c_max_out = (s_c * pm).max(dim=2).values

        tp_node = torch.cat([
            u_pos, u_neg, u_slot, u_goal, u_conf, u_comp_abs, u_up,
            up_dir, up_opp, up_pnc, r_max_out, c_max_out,
        ], dim=-1) * ent_mask[..., None].to(dtype)
        tp_edge = torch.cat([
            s_r, s_c, or_tot, or_unblk, oc_tot, oc_unblk, s_r_sat, s_c_sat,
        ], dim=-1) * pm
        return tp_node, tp_edge

    def encode_world(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        w = self.tp_core.prepare_world(b, ids)
        T_reach, T_cont, M1_up = self.tp_core.compose_rounds(w, self.tp_rounds)
        g = rl.build_epistemic_graph(b)
        tp_node, tp_edge = self._unbind_tp_onto_graph(w, T_reach, T_cont, M1_up, g)

        B, N = g["nf"].shape[0], g["n_cur"]
        tp_node_pad = torch.cat([tp_node, tp_node.new_zeros(B, rl.G_MAX, _N_E1_NODE)], dim=1)
        base = torch.cat([
            self.ent_bias[None].expand(B, N, -1),
            self.gate_bias[None].expand(B, rl.G_MAX, -1),
        ], dim=1)
        h0 = (base + self.node_in(torch.cat([g["nf"], tp_node_pad], dim=-1))) * g["node_mask"][..., None]
        E = self.edge_in(torch.cat([g["e_ep"], tp_edge], dim=-1)) * g["pair_mask"][..., None]

        n_rounds = _resolve_rounds(self.training, rounds, self.train_rounds, self.eval_rounds)
        h = h0
        for step_idx in range(n_rounds):
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)
        E_gate = torch.einsum(
            "bgs,bgd,bge->bsde",
            g["rel"][:, N:, :N, rl.CH_EP["GS"]],
            g["rel"][:, N:, :N, rl.CH_EP["GD"]],
            self.e_gate_out(h[:, N:]),
        )
        return {"h": h, "E": E, "E_gate": E_gate, "g": g}

    def query_candidates(self, b: dict, ws: dict) -> torch.Tensor:
        return self.c_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"])

    def query_fact_queries(self, b: dict, ws: dict) -> torch.Tensor:
        return self.q_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"])

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        ws = self.encode_world(b, ids, rounds=rounds)
        return self.heads(self.query_candidates(b, ws), self.query_fact_queries(b, ws))


# ---------------------------------------------------------------------------
# E2: R-GCN -> TP (R-GCN propagation -> U-lifted TP memories -> TP readout)
# ---------------------------------------------------------------------------
class E2_RGCNToTP(nn.Module):
    """E2: Size-invariant R-GCN propagation lifted via orthonormal U into TP role-binding readout."""

    def __init__(
        self,
        d: int = 128,
        d_rgcn: int = 112,
        d_e: int = 40,
        heads: int = 8,
        hidden: int = 256,
        k_r1: int = 16,
        k_r2: int = 16,
        train_rounds: Tuple[int, int] = (4, 6),
        eval_rounds: int = 6,
        b_basis: int = 8,
        r_comp: int = 16,
        r_att: int = 8,
    ):
        super().__init__()
        self.d = d
        self.d_rgcn = d_rgcn
        self.d_e = d_e
        self.H = heads
        self.k_r1 = k_r1
        self.k_r2 = k_r2
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds

        # R-GCN frontend
        self.node_in = nn.Linear(rl.F_NODE_EP, d_rgcn)
        self.ent_bias = nn.Parameter(torch.randn(1, d_rgcn) * 0.02)
        self.gate_bias = nn.Parameter(torch.randn(1, d_rgcn) * 0.02)
        self.edge_in = nn.Linear(rl.D_EDGE_EP, d_e)
        self.e_gate_out = nn.Linear(d_rgcn, d_e)
        self.layer = rl.EpistemicRGCNLayerV3(
            d=d_rgcn, d_e=d_e, t_rel=rl.T_REL_EP, b_basis=b_basis, r_comp=r_comp, r_att=r_att, step_cond=True
        )

        # Orthonormal tensor lifting from R-GCN state -> TP memory space
        self.lift_node = nn.Linear(d_rgcn, k_r1)
        self.lift_edge = nn.Linear(2 * d_e, k_r2)

        # TP role-binding selector & readout
        self.emb = tl.TPEmbedder(d)
        self.sel = nn.Parameter(torch.randn(tl.N_ACTIONS, heads, 2, tl.N_ROLES + 1) * 0.5)
        n_read = tl.N_V1_READ_FEAT + 2 * k_r2 + 2 * k_r1
        n_role = tl.N_V1_ROLE_FEAT + k_r1
        cand_in = heads * n_read + tl.N_ROLES * n_role + d + 2
        q_in = n_read + 2 * d
        self.cmlp = nn.Sequential(nn.Linear(cand_in, hidden), nn.GELU(), nn.Linear(hidden, hidden), nn.GELU(), nn.Linear(hidden, d))
        self.qmlp = nn.Sequential(nn.Linear(q_in, hidden), nn.GELU(), nn.Linear(hidden, hidden), nn.GELU(), nn.Linear(hidden, d))
        self.pol = nn.Linear(2, 2)
        self.norm_c = nn.LayerNorm(d)
        self.norm_q = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def encode_world(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        g = rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        base = torch.cat([
            self.ent_bias[None].expand(B, N, -1),
            self.gate_bias[None].expand(B, rl.G_MAX, -1),
        ], dim=1)
        h0 = (base + self.node_in(g["nf"])) * g["node_mask"][..., None]
        E = self.edge_in(g["e_ep"]) * g["pair_mask"][..., None]

        n_rounds = _resolve_rounds(self.training, rounds, self.train_rounds, self.eval_rounds)
        h = h0
        for step_idx in range(n_rounds):
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)
        E_gate = torch.einsum(
            "bgs,bgd,bge->bsde",
            g["rel"][:, N:, :N, rl.CH_EP["GS"]],
            g["rel"][:, N:, :N, rl.CH_EP["GD"]],
            self.e_gate_out(h[:, N:]),
        )

        w = tl._extract_epistemic_world(b, ids)
        U = w["U"][:, :N]
        em = g["ent_mask"][..., None].to(U.dtype)
        pm = g["pair_mask"][..., None].to(U.dtype)
        m1_r = torch.einsum("bnd,bnk->bkd", U, self.lift_node(h[:, :N]) * em)
        m2_r = torch.einsum("bid,bijk,bje->bkde", U, self.lift_edge(torch.cat([E, E_gate], dim=-1)) * pm, U)
        return {"w": w, "M1_rgcn": m1_r, "M2_rgcn": m2_r}

    def _read_lifted(self, x: torch.Tensor, y: torch.Tensor, ws: dict) -> torch.Tensor:
        base = tl._read_epistemic_base(x, y, ws["w"])
        s2_f = torch.einsum("bnhd,bkde,bnhe->bnhk", x, ws["M2_rgcn"], y)
        s2_r = torch.einsum("bnhd,bkde,bnhe->bnhk", y, ws["M2_rgcn"], x)
        s1_x = torch.einsum("bnhd,bkd->bnhk", x, ws["M1_rgcn"])
        s1_y = torch.einsum("bnhd,bkd->bnhk", y, ws["M1_rgcn"])
        return torch.cat([base, s2_f, s2_r, s1_x, s1_y], dim=-1)

    def query_candidates(self, b: dict, ws: dict) -> torch.Tensor:
        w = ws["w"]
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = self.sel[b["c_type"]]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)

        pair_feats = self._read_lifted(x, y, ws).flatten(2)
        base_r = tl._read_role_unary_features(Uc, present, w)
        r_rgcn = (torch.einsum("bcrd,bkd->bcrk", Uc, ws["M1_rgcn"]) * present[..., None].to(Uc.dtype)).flatten(2)
        pol = self.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        return self.norm_c(
            self.cmlp(torch.cat([pair_feats, base_r, r_rgcn, self.emb.ctype(b["c_type"]), pol], dim=-1))
            * b["c_mask"][..., None]
        )

    def query_fact_queries(self, b: dict, ws: dict) -> torch.Tensor:
        w = ws["w"]
        q = b["q"]
        D = w["U"].shape[-1]
        qx = torch.gather(w["U"], 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(w["U"], 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = self._read_lifted(qx[:, :, None], qy[:, :, None], ws)[:, :, 0]
        return self.norm_q(
            self.qmlp(torch.cat([qf, self.emb.qpred(q[..., 0].clamp_min(0)), self.emb.qaux(q[..., 1].clamp_min(0))], dim=-1))
            * b["q_mask"][..., None]
        )

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        ws = self.encode_world(b, ids, rounds=rounds)
        return self.heads(self.query_candidates(b, ws), self.query_fact_queries(b, ws))


# ---------------------------------------------------------------------------
# E3: Parallel Fusion (Parallel TPv2 + RGCNv3 branches -> residual gated fusion)
# ---------------------------------------------------------------------------
class E3_ParallelFusion(nn.Module):
    """E3: Parallel TPv2 + RGCNv3 world branches with residual gated candidate/query fusion."""

    def __init__(
        self,
        d: int = 128,
        d_tp: int = 80,
        heads_tp: int = 6,
        hidden_tp: int = 160,
        d_rgcn: int = 96,
        d_e: int = 36,
        heads_rgcn: int = 4,
        train_rounds: Tuple[int, int] = (4, 6),
        eval_rounds: int = 6,
        b_basis: int = 8,
        r_comp: int = 16,
        r_att: int = 8,
    ):
        super().__init__()
        self.d = d
        self.d_tp = d_tp
        self.d_rgcn = d_rgcn
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds

        # TP branch
        self.tp_core = _TPCore()
        self.tp_emb = tl.TPEmbedder(d_tp)
        self.tp_sel = nn.Parameter(torch.randn(tl.N_ACTIONS, heads_tp, 2, tl.N_ROLES + 1) * 0.5)
        tp_c_in = heads_tp * tl.N_V2_READ_FEAT + tl.N_ROLES * tl.N_V2_ROLE_FEAT + d_tp + 2
        tp_q_in = tl.N_V2_READ_FEAT + 2 * d_tp
        self.tp_cmlp = nn.Sequential(nn.Linear(tp_c_in, hidden_tp), nn.GELU(), nn.Linear(hidden_tp, hidden_tp), nn.GELU(), nn.Linear(hidden_tp, d))
        self.tp_qmlp = nn.Sequential(nn.Linear(tp_q_in, hidden_tp), nn.GELU(), nn.Linear(hidden_tp, hidden_tp), nn.GELU(), nn.Linear(hidden_tp, d))
        self.tp_pol = nn.Linear(2, 2)

        # R-GCN branch
        self.node_in = nn.Linear(rl.F_NODE_EP, d_rgcn)
        self.ent_bias = nn.Parameter(torch.randn(1, d_rgcn) * 0.02)
        self.gate_bias = nn.Parameter(torch.randn(1, d_rgcn) * 0.02)
        self.edge_in = nn.Linear(rl.D_EDGE_EP, d_e)
        self.e_gate_out = nn.Linear(d_rgcn, d_e)
        self.layer = rl.EpistemicRGCNLayerV3(
            d=d_rgcn, d_e=d_e, t_rel=rl.T_REL_EP, b_basis=b_basis, r_comp=r_comp, r_att=r_att, step_cond=True
        )
        self.rgcn_c_readout = rl.CrossRoleAttentionReadout(d=d_rgcn, d_e=d_e, heads=heads_rgcn)
        self.rgcn_q_readout = rl.EpistemicQueryReadout(d=d_rgcn, d_e=d_e)
        self.rgcn_c_proj = nn.Linear(d_rgcn, d)
        self.rgcn_q_proj = nn.Linear(d_rgcn, d)

        # Residual gated fusion
        self.cand_gate = nn.Linear(3 * d, d)
        self.cand_fuse = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))
        self.cand_norm = nn.LayerNorm(d)

        self.q_gate = nn.Linear(3 * d, d)
        self.q_fuse = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))
        self.q_norm = nn.LayerNorm(d)

        self.heads = abi.GFHeads(d)

    def encode_world(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        n_rounds = _resolve_rounds(self.training, rounds, self.train_rounds, self.eval_rounds)
        w = self.tp_core.prepare_world(b, ids)
        T_reach, T_cont, M1_up = self.tp_core.compose_rounds(w, n_rounds)

        g = rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        base = torch.cat([
            self.ent_bias[None].expand(B, N, -1),
            self.gate_bias[None].expand(B, rl.G_MAX, -1),
        ], dim=1)
        h0 = (base + self.node_in(g["nf"])) * g["node_mask"][..., None]
        E = self.edge_in(g["e_ep"]) * g["pair_mask"][..., None]
        h = h0
        for step_idx in range(n_rounds):
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)
        E_gate = torch.einsum(
            "bgs,bgd,bge->bsde",
            g["rel"][:, N:, :N, rl.CH_EP["GS"]],
            g["rel"][:, N:, :N, rl.CH_EP["GD"]],
            self.e_gate_out(h[:, N:]),
        )
        return {"w": w, "T_reach": T_reach, "T_cont": T_cont, "M1_up": M1_up, "h": h, "E": E, "E_gate": E_gate, "g": g}

    def query_candidates(self, b: dict, ws: dict) -> torch.Tensor:
        w = ws["w"]
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = self.tp_sel[b["c_type"]]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        pf = self.tp_core.read_v2(x, y, w, ws["T_reach"], ws["T_cont"], ws["M1_up"]).flatten(2)
        rf = self.tp_core.read_role_v2(Uc, present, w, ws["M1_up"])
        pol = self.tp_pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        c_tp = self.tp_cmlp(torch.cat([pf, rf, self.tp_emb.ctype(b["c_type"]), pol], dim=-1))

        c_rg = self.rgcn_c_proj(self.rgcn_c_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"]))
        g_c = torch.sigmoid(self.cand_gate(torch.cat([c_tp, c_rg, c_tp * c_rg], dim=-1)))
        fused = self.cand_fuse(torch.cat([c_tp, c_rg], dim=-1)) + g_c * c_tp + (1.0 - g_c) * c_rg
        return self.cand_norm(fused) * b["c_mask"][..., None]

    def query_fact_queries(self, b: dict, ws: dict) -> torch.Tensor:
        w = ws["w"]
        q = b["q"]
        D = w["U"].shape[-1]
        qx = torch.gather(w["U"], 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(w["U"], 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = self.tp_core.read_v2(qx[:, :, None], qy[:, :, None], w, ws["T_reach"], ws["T_cont"], ws["M1_up"])[:, :, 0]
        q_tp = self.tp_qmlp(torch.cat([qf, self.tp_emb.qpred(q[..., 0].clamp_min(0)), self.tp_emb.qaux(q[..., 1].clamp_min(0))], dim=-1))

        q_rg = self.rgcn_q_proj(self.rgcn_q_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"]))
        g_q = torch.sigmoid(self.q_gate(torch.cat([q_tp, q_rg, q_tp * q_rg], dim=-1)))
        fused = self.q_fuse(torch.cat([q_tp, q_rg], dim=-1)) + g_q * q_tp + (1.0 - g_q) * q_rg
        return self.q_norm(fused) * b["q_mask"][..., None]

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        ws = self.encode_world(b, ids, rounds=rounds)
        return self.heads(self.query_candidates(b, ws), self.query_fact_queries(b, ws))


# ---------------------------------------------------------------------------
# E4: Coupled Recurrent (step-by-step bidirectional TP <-> R-GCN co-evolution)
# ---------------------------------------------------------------------------
class E4_CoupledRecurrent(nn.Module):
    """E4: Iterative recurrent core coupling R-GCN propagation with TP bilinear composition at every step."""

    def __init__(
        self,
        d: int = 128,
        d_tp: int = 80,
        heads_tp: int = 6,
        hidden_tp: int = 160,
        d_rgcn: int = 96,
        d_e: int = 36,
        heads_rgcn: int = 4,
        train_rounds: Tuple[int, int] = (4, 6),
        eval_rounds: int = 6,
        b_basis: int = 8,
        r_comp: int = 16,
        r_att: int = 8,
    ):
        super().__init__()
        self.d = d
        self.d_rgcn = d_rgcn
        self.d_e = d_e
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds

        self.tp_core = _TPCore()
        self.node_in = nn.Linear(rl.F_NODE_EP, d_rgcn)
        self.ent_bias = nn.Parameter(torch.randn(1, d_rgcn) * 0.02)
        self.gate_bias = nn.Parameter(torch.randn(1, d_rgcn) * 0.02)
        self.edge_in = nn.Linear(rl.D_EDGE_EP, d_e)
        self.e_gate_out = nn.Linear(d_rgcn, d_e)
        self.layer = rl.EpistemicRGCNLayerV3(
            d=d_rgcn, d_e=d_e, t_rel=rl.T_REL_EP, b_basis=b_basis, r_comp=r_comp, r_att=r_att, step_cond=True
        )

        # Bidirectional per-step coupling maps
        self.rgcn_to_tp_reach = nn.Linear(d_e, tl.C_TRANS)
        self.rgcn_to_tp_cont = nn.Linear(d_e, tl.C_TRANS)
        self.tp_to_h = nn.Linear(16 + 2 * tl.C_TRANS, d_rgcn)
        self.tp_to_e = nn.Linear(2 * tl.C_TRANS, d_e)
        self.h_couple_gate = nn.Linear(2 * d_rgcn, d_rgcn)
        self.e_couple_gate = nn.Linear(2 * d_e, d_e)

        # Coupled readout (R-GCN CrossRoleAttention + TP bilinear unbind)
        self.rgcn_c_readout = rl.CrossRoleAttentionReadout(d=d_rgcn, d_e=d_e, heads=heads_rgcn)
        self.rgcn_q_readout = rl.EpistemicQueryReadout(d=d_rgcn, d_e=d_e)
        self.rgcn_c_proj = nn.Linear(d_rgcn, d)
        self.rgcn_q_proj = nn.Linear(d_rgcn, d)

        self.tp_emb = tl.TPEmbedder(d_tp)
        self.tp_sel = nn.Parameter(torch.randn(tl.N_ACTIONS, heads_tp, 2, tl.N_ROLES + 1) * 0.5)
        tp_c_in = heads_tp * tl.N_V2_READ_FEAT + tl.N_ROLES * tl.N_V2_ROLE_FEAT + d_tp + 2
        tp_q_in = tl.N_V2_READ_FEAT + 2 * d_tp
        self.tp_cmlp = nn.Sequential(nn.Linear(tp_c_in, hidden_tp), nn.GELU(), nn.Linear(hidden_tp, d))
        self.tp_qmlp = nn.Sequential(nn.Linear(tp_q_in, hidden_tp), nn.GELU(), nn.Linear(hidden_tp, d))
        self.tp_pol = nn.Linear(2, 2)

        self.cand_gate = nn.Linear(3 * d, d)
        self.cand_norm = nn.LayerNorm(d)
        self.q_gate = nn.Linear(3 * d, d)
        self.q_norm = nn.LayerNorm(d)
        self.heads = abi.GFHeads(d)

    def encode_world(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        n_rounds = _resolve_rounds(self.training, rounds, self.train_rounds, self.eval_rounds)
        w = self.tp_core.prepare_world(b, ids)
        g = rl.build_epistemic_graph(b)

        B, N = g["nf"].shape[0], g["n_cur"]
        D = w["U"].shape[-1]
        U = w["U"][:, :N]
        dtype = U.dtype
        em = g["ent_mask"][..., None].to(dtype)
        pm = g["pair_mask"][..., None].to(dtype)

        # Positive connected/contains edge masks for bounded R-GCN -> TP modulation
        rc_mask = ((w["rel_pos"][:, :N, :N, tl.CH_CONNECTED] > 0.5).to(dtype) * g["pair_mask"].to(dtype))[..., None]
        ct_mask = ((w["rel_pos"][:, :N, :N, tl.CH_CONTAINS] > 0.5).to(dtype) * g["pair_mask"].to(dtype))[..., None]

        base = torch.cat([
            self.ent_bias[None].expand(B, N, -1),
            self.gate_bias[None].expand(B, rl.G_MAX, -1),
        ], dim=1)
        h0 = (base + self.node_in(g["nf"])) * g["node_mask"][..., None]
        E = self.edge_in(g["e_ep"]) * pm

        T_reach = torch.zeros(B, tl.C_TRANS, D, D, device=U.device, dtype=dtype)
        T_cont = torch.zeros(B, tl.C_TRANS, D, D, device=U.device, dtype=dtype)
        M1_up = torch.zeros(B, 12, D, device=U.device, dtype=dtype)
        h = h0

        for step_idx in range(n_rounds):
            # 1. R-GCN -> TP edge weight modulation along existing base edges
            mod_r = 0.5 * torch.tanh(self.rgcn_to_tp_reach(E)) * rc_mask
            mod_c = 0.5 * torch.tanh(self.rgcn_to_tp_cont(E)) * ct_mask
            E_reach_step = w["E_reach_base"] + torch.einsum("bid,bijc,bje->bcde", U, mod_r, U)
            E_cont_step = w["E_cont"] + torch.einsum("bid,bijc,bje->bcde", U, mod_c, U)

            # 2. One TP bilinear composition step
            T_reach, T_cont, M1_up = self.tp_core.step_compose(
                w, T_reach, T_cont, M1_up, E_reach_override=E_reach_step, E_cont_override=E_cont_step
            )

            # 3. TP -> R-GCN node/edge state injection
            s_r = torch.einsum("bid,bcde,bje->bijc", U, T_reach, U) * pm
            s_c = torch.einsum("bid,bcde,bje->bijc", U, T_cont, U) * pm
            M1_up_full = torch.cat([w["M1_up_has_rule"], M1_up], dim=1)
            u_up = torch.einsum("bnd,bkd->bnk", U, M1_up_full)
            tp_h = self.tp_to_h(torch.cat([u_up, s_r.max(dim=2).values, s_c.max(dim=2).values], dim=-1)) * em
            tp_e = self.tp_to_e(torch.cat([s_r, s_c], dim=-1)) * pm

            h_ent = h[:, :N]
            gh = torch.sigmoid(self.h_couple_gate(torch.cat([h_ent, tp_h], dim=-1)))
            h_ent_new = h_ent + gh * tp_h
            h = torch.cat([h_ent_new, h[:, N:]], dim=1) * g["node_mask"][..., None]

            ge = torch.sigmoid(self.e_couple_gate(torch.cat([E, tp_e], dim=-1)))
            E = (E + ge * tp_e) * pm

            # 4. R-GCN step-conditioned propagation step
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)

        E_gate = torch.einsum(
            "bgs,bgd,bge->bsde",
            g["rel"][:, N:, :N, rl.CH_EP["GS"]],
            g["rel"][:, N:, :N, rl.CH_EP["GD"]],
            self.e_gate_out(h[:, N:]),
        )
        return {"w": w, "T_reach": T_reach, "T_cont": T_cont, "M1_up": M1_up, "h": h, "E": E, "E_gate": E_gate, "g": g}

    def query_candidates(self, b: dict, ws: dict) -> torch.Tensor:
        w = ws["w"]
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = self.tp_sel[b["c_type"]]
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        pf = self.tp_core.read_v2(x, y, w, ws["T_reach"], ws["T_cont"], ws["M1_up"]).flatten(2)
        rf = self.tp_core.read_role_v2(Uc, present, w, ws["M1_up"])
        pol = self.tp_pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        c_tp = self.tp_cmlp(torch.cat([pf, rf, self.tp_emb.ctype(b["c_type"]), pol], dim=-1))

        c_rg = self.rgcn_c_proj(self.rgcn_c_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"]))
        g_c = torch.sigmoid(self.cand_gate(torch.cat([c_tp, c_rg, c_tp * c_rg], dim=-1)))
        return self.cand_norm(g_c * c_tp + (1.0 - g_c) * c_rg) * b["c_mask"][..., None]

    def query_fact_queries(self, b: dict, ws: dict) -> torch.Tensor:
        w = ws["w"]
        q = b["q"]
        D = w["U"].shape[-1]
        qx = torch.gather(w["U"], 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(w["U"], 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
        qf = self.tp_core.read_v2(qx[:, :, None], qy[:, :, None], w, ws["T_reach"], ws["T_cont"], ws["M1_up"])[:, :, 0]
        q_tp = self.tp_qmlp(torch.cat([qf, self.tp_emb.qpred(q[..., 0].clamp_min(0)), self.tp_emb.qaux(q[..., 1].clamp_min(0))], dim=-1))

        q_rg = self.rgcn_q_proj(self.rgcn_q_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"]))
        g_q = torch.sigmoid(self.q_gate(torch.cat([q_tp, q_rg, q_tp * q_rg], dim=-1)))
        return self.q_norm(g_q * q_tp + (1.0 - g_q) * q_rg) * b["q_mask"][..., None]

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        ws = self.encode_world(b, ids, rounds=rounds)
        return self.heads(self.query_candidates(b, ws), self.query_fact_queries(b, ws))


HYBRID_LINEAGE_MODELS: Dict[str, type] = {
    "e1_tp_to_rgcn": E1_TPToRGCN,
    "e2_rgcn_to_tp": E2_RGCNToTP,
    "e3_parallel_fusion": E3_ParallelFusion,
    "e4_coupled_recurrent": E4_CoupledRecurrent,
}


def build_hybrid_model(name: str, **cfg) -> nn.Module:
    if name not in HYBRID_LINEAGE_MODELS:
        raise KeyError(f"Unknown hybrid lineage architecture: {name}")
    return HYBRID_LINEAGE_MODELS[name](**cfg)


# ---------------------------------------------------------------------------
# Unified Encode-Once Dispatch Helper (for bench_scaling.py across all models)
# ---------------------------------------------------------------------------
def supports_encode_once(model: nn.Module) -> bool:
    return not isinstance(model, rl.RecurrentCondv0)


def encode_world_dispatch(model: nn.Module, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
    """Encode world state once (independent of candidates) for TP, R-GCN, Baselines, and E1-E4."""
    if hasattr(model, "encode_world"):
        return model.encode_world(b, ids, rounds=rounds)
    if isinstance(model, tl.TPv3):
        w = model._prepare_world(b, ids)
        n_r = _resolve_rounds(model.training, rounds, model.train_rounds, model.eval_rounds)
        T_r, T_c, M1_u = model._compose_rounds(w, n_r)
        return {"w": w, "T_reach": T_r, "T_cont": T_c, "M1_up": M1_u}
    if isinstance(model, tl.TPv2):
        w = model._prepare_world(b, ids)
        n_r = _resolve_rounds(model.training, rounds, model.train_rounds, model.eval_rounds)
        T_r, T_c, M1_u = model._compose_rounds(w, n_r)
        return {"w": w, "T_reach": T_r, "T_cont": T_c, "M1_up": M1_u}
    if isinstance(model, tl.TPv1):
        return {"w": tl._extract_epistemic_world(b, ids)}
    if isinstance(model, tl.TPv0):
        U, M2, M1, gate_u, gate_a, pol = model.write(b, ids)
        return {"U": U, "M2": M2, "M1": M1, "gate_u": gate_u, "gate_a": gate_a, "pol": pol}
    if isinstance(model, (rl.RGCNv2, rl.RGCNv3)):
        g = rl.build_epistemic_graph(b)
        h0, E = model.init_state(g)
        n_r = int(rounds) if rounds is not None else (int(torch.randint(1, model.train_max + 1, (1,)).item()) if model.training else model.eval_rounds)
        h = h0
        for s_i in range(n_r):
            h, E = model.layer(h, E, g, h0=h0, step_idx=s_i)
        return {"h": h, "E": E, "E_gate": model.gate_edge_tensor(h, g), "g": g}
    if isinstance(model, rl.RGCNv1):
        g = rl.build_epistemic_graph(b)
        h, E = model.init_state(g)
        for lyr in model.layers:
            h, E = lyr(h, E, g)
        return {"h": h, "E": E, "E_gate": model.gate_edge_tensor(h, g), "g": g}
    if isinstance(model, rl.RGCNv0):
        g = rl.build_graph_v0(b)
        h = model.init_state(b, ids, g)
        for lyr in model.layers:
            h = lyr(h, g["rel"], g["node_mask"])
        return {"h": h, "g": g, "ids": ids}
    if isinstance(model, rl.RecurrentGraphv0):
        g = rl.build_graph_v0(b)
        h = model.init_state(b, ids, g)
        n_r = int(rounds) if rounds is not None else (int(torch.randint(1, model.train_max + 1, (1,)).item()) if model.training else model.eval_rounds)
        for _ in range(n_r):
            h = model.layer(h, g["rel"], g["node_mask"])
        return {"h": h, "g": g, "ids": ids}
    if hasattr(model, "world_mlp"):  # TypedMLP
        mem = model.emb.tokens(b, ids)
        mask = b["tok_mask"]
        mean_p = mem.sum(1) / mask.sum(1, keepdim=True).clamp_min(1).to(mem.dtype)
        m_max = mem.masked_fill(~mask[..., None], -1e9)
        max_p = torch.where(mask.sum(1, keepdim=True) > 0, m_max.max(1).values, torch.zeros_like(mean_p))
        return {"w_vec": model.world_mlp(torch.cat([mean_p, max_p], dim=-1)), "ids": ids}
    if hasattr(model, "blocks"):  # RulerBaseline
        mem = model.emb.tokens(b, ids)
        if model.enc is not None:
            mem = model.enc(mem, src_key_padding_mask=~b["tok_mask"])
        return {"mem": mem, "tok_mask": b["tok_mask"], "ids": ids}
    raise TypeError(f"Model {type(model).__name__} requires candidate-conditioned forward (encode_world unsupported)")


def query_candidates_dispatch(model: nn.Module, b: dict, ws: dict) -> torch.Tensor:
    """Query candidate representations [B, C, d] from pre-encoded world_state ws."""
    if hasattr(model, "query_candidates"):
        return model.query_candidates(b, ws)
    if isinstance(model, tl.TPv3):
        w = ws["w"]
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = model.sel[b["c_type"]] / model.sel_temp
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        logit = logit.masked_fill(~pres, -1e9)
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x_sel = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y_sel = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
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
        px = torch.stack(pair_x, dim=2)
        py = torch.stack(pair_y, dim=2)
        prj = torch.stack(pair_rj, dim=2)
        prk = torch.stack(pair_rk, dim=2)
        pv = torch.stack(pair_v, dim=2)[..., None]
        all_read = model._read_v3(torch.cat([x_sel, px], dim=2), torch.cat([y_sel, py], dim=2), w, ws["T_reach"], ws["T_cont"], ws["M1_up"])
        sel_feats = all_read[:, :, :model.H].flatten(2)
        pair_read = all_read[:, :, model.H:]
        c_ctx = model.emb.ctype(b["c_type"])
        pair_in = torch.cat([
            pair_read,
            model.pair_role_emb(prj),
            model.pair_role_emb(prk),
            c_ctx[:, :, None, :].expand(-1, -1, pair_read.shape[2], -1),
        ], dim=-1)
        pair_agg = (model.pair_proj(pair_in) * pv).sum(dim=2)
        role_feats = model._read_role_v2(Uc, present, w, ws["M1_up"])
        raw_c_feats = torch.cat([sel_feats, role_feats], dim=-1)
        gated_c_feats = raw_c_feats * torch.sigmoid(model.c_feat_gate(c_ctx))
        pol = model.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        ch = torch.nn.functional.gelu(model.c_in(torch.cat([gated_c_feats, pair_agg, c_ctx, pol], dim=-1)))
        c_g, c_b = model.c_film(c_ctx).chunk(2, dim=-1)
        ch = ch * (1.0 + c_g) + c_b
        ch = torch.nn.functional.gelu(model.c_mid(ch))
        return model.norm_c(model.c_out(ch) * b["c_mask"][..., None])
    if isinstance(model, tl.TPv2):
        w = ws["w"]
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = model.sel[b["c_type"]].masked_fill(
            ~torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :], -1e9
        )
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        pf = model._read_v2(x, y, w, ws["T_reach"], ws["T_cont"], ws["M1_up"]).flatten(2)
        rf = model._read_role_v2(Uc, present, w, ws["M1_up"])
        pol = model.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        return model.norm_c(model.cmlp(torch.cat([pf, rf, model.emb.ctype(b["c_type"]), pol], dim=-1)) * b["c_mask"][..., None])
    if isinstance(model, tl.TPv1):
        w = ws["w"]
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = model.sel[b["c_type"]].masked_fill(
            ~torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :], -1e9
        )
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        pf = tl._read_epistemic_base(x, y, w).flatten(2)
        rf = tl._read_role_unary_features(Uc, present, w)
        pol = model.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        return model.norm_c(model.cmlp(torch.cat([pf, rf, model.emb.ctype(b["c_type"]), pol], dim=-1)) * b["c_mask"][..., None])
    if isinstance(model, tl.TPv0):
        Uc, present = tl._build_role_tensors(ws["U"], b)
        logit = model.sel[b["c_type"]].masked_fill(
            ~torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :], -1e9
        )
        alpha = logit.softmax(-1)[..., :tl.N_ROLES]
        x = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        feats = model.read(x, y, ws["M2"], ws["M1"], ws["gate_u"], ws["gate_a"]).flatten(2)
        pol = model.pol(torch.gather(ws["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
        return model.norm_c(model.cmlp(torch.cat([feats, model.emb.ctype(b["c_type"]), pol], dim=-1)) * b["c_mask"][..., None])
    if isinstance(model, (rl.RGCNv1, rl.RGCNv2, rl.RGCNv3)):
        return model.c_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"])
    if isinstance(model, (rl.RGCNv0, rl.RecurrentGraphv0)):
        cand, _ = model.readout(b, model.emb, ws["h"], ws["g"], ws["ids"])
        return cand
    if hasattr(model, "world_mlp"):  # TypedMLP
        c = model.emb.candidates(b, ws["ids"])
        w_c = ws["w_vec"][:, None, :].expand(-1, c.shape[1], -1)
        return c + model.cand_mlp(torch.cat([c, w_c], dim=-1))
    if hasattr(model, "blocks"):  # RulerBaseline
        c = model.emb.candidates(b, ws["ids"])
        for blk in model.blocks:
            c = blk(c, ws["mem"], ws["tok_mask"])
        return model.out_norm(c)
    raise TypeError(f"Unsupported model for query_candidates_dispatch: {type(model).__name__}")


# ---------------------------------------------------------------------------
# Unified BANK-v4 / BANK-v5 Model Wrapper (claudia-gf.bank_abi.v1)
# ---------------------------------------------------------------------------
BANK_BACKBONES = (
    "typed_mlp",
    "ruler_baseline",
    "tp_v1",
    "tp_v2",
    "rgcn_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e2_rgcn_to_tp",
    "e3_parallel_fusion",
    "e4_coupled_recurrent",
)


class _BankRGCNLayer(nn.Module):
    """Size-invariant basis-decomposed R-GCN layer for BANK-v4/v5 entities & actions."""

    def __init__(self, d: int, d_e: int, t_rel: int, b_basis: int = 8, r_comp: int = 16, enable_edge_comp: bool = True):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.r_comp = r_comp
        self.enable_edge_comp = enable_edge_comp
        self.basis = nn.Parameter(torch.randn(b_basis, d, d) * (d ** -0.5) * 0.5)
        self.coeff_out = nn.Parameter(torch.randn(t_rel, b_basis) * (b_basis ** -0.5))
        self.coeff_in = nn.Parameter(torch.randn(t_rel, b_basis) * (b_basis ** -0.5))

        half_de = d_e // 2
        self.e_node_max = nn.Linear(d_e, half_de)
        self.e_node_val = nn.Linear(d_e, half_de)
        self.e_node_gate = nn.Linear(d_e, 1)

        self.act_tup_mlp = nn.Sequential(nn.Linear(4 * d + d_e + 3, d), nn.GELU(), nn.Linear(d, d))
        self.act_upd = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))
        self.act_to_ent = nn.Linear(d, d)
        self.op_emb = nn.Embedding(3, d)
        self.api_rt_emb = nn.Embedding(5, d)
        self.api_val_proj = nn.Linear(1, d)

        self.msg_proj = nn.Linear(3 * d + 2 * d_e + d + 1, d)
        self.gru_h = nn.GRUCell(d, d)
        self.norm_h = nn.LayerNorm(d)

        self.e_anchor = nn.Linear(t_rel, d_e)
        self.u_proj = nn.Linear(d, d_e)
        self.v_proj = nn.Linear(d, d_e)
        if enable_edge_comp:
            self.comp_a = nn.Linear(d_e, r_comp)
            self.comp_b = nn.Linear(d_e, r_comp)
            self.comp_ga = nn.Linear(d_e, r_comp)
            self.comp_gb = nn.Linear(d_e, r_comp)
        comp_dim = (2 * r_comp) if enable_edge_comp else 0
        self.e_msg_proj = nn.Linear(2 * d_e + comp_dim + 1, d_e)
        self.e_gru = nn.GRUCell(d_e, d_e)
        self.norm_e = nn.LayerNorm(d_e)

    def forward(self, h_ent: torch.Tensor, E: torch.Tensor, h_act: torch.Tensor, g: dict, h0: torch.Tensor, step_idx: int) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        B, N, d = h_ent.shape
        A = h_act.shape[1]
        dtype = h_ent.dtype
        dev = h_ent.device
        bi = torch.arange(B, device=dev)
        rel = g["rel_ent"]
        em = g["ent_mask"]
        pm = g["pair_mask"]

        # 1. Basis-decomposed directed + inverse message passing over entities
        hb = torch.einsum("bjd,kde->bjke", h_ent, self.basis)
        out = torch.einsum("bijk,bjke->bie", torch.einsum("bijt,tk->bijk", rel, self.coeff_out), hb) / (1.0 + rel.sum((2, 3))[..., None]).sqrt()
        inn = torch.einsum("bijk,bjke->bie", torch.einsum("bjit,tk->bijk", rel, self.coeff_in), hb) / (1.0 + rel.sum((1, 3))[..., None]).sqrt()

        # 2. Size-invariant edge-to-node aggregation
        pm_1 = pm[..., None]
        ev_m = self.e_node_max(E).masked_fill(~pm_1, -1e9)
        has_row = pm_1.any(dim=2)
        has_col = pm_1.any(dim=1)
        zeros_half = torch.zeros(B, N, self.d_e // 2, device=dev, dtype=dtype)
        ev_max_out = torch.where(has_row, ev_m.max(2).values, zeros_half)
        ev_max_in = torch.where(has_col, ev_m.max(1).values, zeros_half)
        g_e = torch.relu(self.e_node_gate(E)).clamp_max(1.0) * pm_1.to(dtype)
        ev_s = self.e_node_val(E) * g_e
        e_out = torch.cat([ev_max_out, ev_s.sum(2) / g_e.sum(2).clamp_min(1.0)], dim=-1)
        e_in = torch.cat([ev_max_in, ev_s.sum(1) / g_e.sum(1).clamp_min(1.0)], dim=-1)

        # 3. Deterministic action tuple aggregation & effect propagation
        ac, acm = g["ac"], g["acm"]
        ac_a, ac_s, ac_v, ac_k_oh, ac_op_eff, ac_valid = g["ac_a"], g["ac_s"], g["ac_v"], g["ac_k_oh"], g["ac_op_eff"], g["ac_valid"]
        act_agg = torch.zeros_like(h_act)
        if acm.any():
            hs = torch.gather(h_ent, 1, ac_s[..., None].expand(-1, -1, d))
            hv = torch.gather(h_ent, 1, ac_v[..., None].expand(-1, -1, d))
            ha = torch.gather(h_act, 1, ac_a[..., None].expand(-1, -1, d))
            esv = E[bi[:, None], ac_s, ac_v]
            tmsg = self.act_tup_mlp(torch.cat([ha, hs, hv, self.op_emb(ac_op_eff), esv, ac_k_oh], dim=-1)) * ac_valid[..., None]
            act_agg.view(B * A, d).index_add_(0, (bi[:, None] * A + ac_a).reshape(-1), tmsg.reshape(-1, d))
        if g["abmm"].any():
            abm = g["abm"]
            hm = torch.gather(h_ent, 1, abm[..., 1].clamp(0, N - 1)[..., None].expand(-1, -1, d)) * g["abmm"][..., None].to(dtype)
            act_agg.view(B * A, d).index_add_(0, (bi[:, None] * A + abm[..., 0].clamp(0, A - 1)).reshape(-1), hm.reshape(-1, d))
        if g["abam"].any():
            aba = g["aba"]
            hk = torch.gather(h_ent, 1, aba[..., 1].long().clamp(0, N - 1)[..., None].expand(-1, -1, d))
            hv_b = torch.gather(h_ent, 1, aba[..., 2].long().clamp(0, N - 1)[..., None].expand(-1, -1, d)) * (aba[..., 2] >= 0)[..., None].to(dtype)
            bm = (hk + hv_b + self.api_rt_emb(aba[..., 3].long().clamp(0, 4)) + self.api_val_proj(aba[..., 4:5].to(dtype))) * g["abam"][..., None].to(dtype)
            act_agg.view(B * A, d).index_add_(0, (bi[:, None] * A + aba[..., 0].long().clamp(0, A - 1)).reshape(-1), bm.reshape(-1, d))
        h_act = (h_act + self.act_upd(torch.cat([h_act, act_agg], dim=-1))) * g["act_mask"][..., None].to(dtype)

        eff_mask = (ac_valid > 0) & (g["ac_k"] == babi.ACT_CLAUSE_EFFECT)
        ent_from_act = torch.zeros_like(h_ent)
        if eff_mask.any():
            ha_eff = self.act_to_ent(torch.gather(h_act, 1, ac_a[..., None].expand(-1, -1, d))) * eff_mask[..., None].to(dtype)
            ent_from_act.view(B * N, d).index_add_(0, (bi[:, None] * N + ac_s).reshape(-1), ha_eff.reshape(-1, d))

        inv_step = torch.full((B, N, 1), 1.0 / (1.0 + float(step_idx)), device=dev, dtype=dtype)
        msg_h = self.msg_proj(torch.cat([out, inn, ent_from_act, e_out, e_in, h0, inv_step], dim=-1))
        h_ent = self.norm_h(self.gru_h(msg_h.reshape(-1, d), h_ent.reshape(-1, d)).reshape(B, N, d)) * em[..., None].to(dtype)

        # 4. Pairwise edge update with optional sparse 2-hop composition
        e_parts = [
            self.e_anchor(rel),
            self.u_proj(h_ent)[:, :, None, :] + self.v_proj(h_ent)[:, None, :, :],
        ]
        if self.enable_edge_comp:
            a_v, b_v = self.comp_a(E), self.comp_b(E)
            ga = torch.relu(self.comp_ga(E)).clamp_max(1.0) * pm_1.to(dtype)
            gb = torch.relu(self.comp_gb(E)).clamp_max(1.0) * pm_1.to(dtype)
            w_ab = torch.matmul(ga.permute(0, 3, 1, 2), gb.permute(0, 3, 1, 2))
            v_ab = torch.matmul((a_v * ga).permute(0, 3, 1, 2), (b_v * gb).permute(0, 3, 1, 2))
            e_parts.append((v_ab / w_ab.clamp_min(1.0)).permute(0, 2, 3, 1))
            e_parts.append(torch.tanh(w_ab).permute(0, 2, 3, 1))
        e_parts.append(torch.full((B, N, N, 1), 1.0 / (1.0 + float(step_idx)), device=dev, dtype=dtype))
        e_in_cat = torch.cat(e_parts, dim=-1)
        E = self.norm_e(self.e_gru(self.e_msg_proj(e_in_cat).reshape(-1, self.d_e), E.reshape(-1, self.d_e)).reshape(B, N, N, self.d_e)) * pm_1.to(dtype)
        return h_ent, E, h_act


class BankUnifiedModel(nn.Module):
    """Unified claudia-gf.bank_abi.v1 wrapper allowing TypedMLP, Ruler, TP, RGCN, and E1-E4 on BANK-v4/v5.

    Exposes encode_world(b, bank_ids, rounds=None), query_candidates(b, ws), and forward(b, bank_ids, rounds=None)
    producing all 26 BankReadoutHeads outputs with exact make_bank_ids redraw invariance & zero target leakage.
    """

    def __init__(
        self,
        backbone: str = "e4_coupled_recurrent",
        d: int = 96,
        d_e: int = 32,
        train_rounds: Tuple[int, int] = (2, 4),
        eval_rounds: int = 3,
        c_trans: int = 4,
    ):
        super().__init__()
        if backbone not in BANK_BACKBONES:
            raise KeyError(f"Unknown BANK backbone '{backbone}'. Valid: {BANK_BACKBONES}")
        self.backbone = backbone
        self.d = d
        self.d_e = d_e
        self.train_rounds = train_rounds
        self.eval_rounds = eval_rounds
        self.c_trans = c_trans

        # Shared world-context & entity/action/request encoders
        self.bank_emb = nn.Embedding(len(babi.BANKS), d)
        self.profile_emb = nn.Embedding(len(babi.SCHEMA_PROFILES), d)
        self.lane_emb = nn.Embedding(len(babi.LANES), d)
        self.ctx_proj = nn.Linear(4, d)

        self.ent_in = nn.Linear(babi._N_M1_CH, d)
        self.edge_in = nn.Linear(babi._N_M2_CH, d_e)
        self.act_type_emb = nn.Embedding(len(babi.ACTION_TYPES), d)
        self.act_num_proj = nn.Linear(6, d)
        self.op_emb = nn.Embedding(3, d)
        self.req_kind_emb = nn.Embedding(len(babi.REQ_KIND_MAP), d)
        self.req_num_proj = nn.Linear(5, d)
        self.req_tup_kind_emb = nn.Embedding(6, d)
        self.req_tup_mlp = nn.Sequential(nn.Linear(4 * d + d_e, d), nn.GELU(), nn.Linear(d, d))
        self.req_upd = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))

        # Backbone-specific core layers
        if backbone == "typed_mlp":
            self.tok_kind_emb = nn.Embedding(len(babi.TOK_KINDS), d)
            self.tok_sub_emb = nn.Embedding(len(babi.TOK_SUBKINDS), d)
            self.tok_num_proj = nn.Linear(babi.TOK_NUM_DIM, d)
            self.world_mlp = nn.Sequential(nn.Linear(3 * d, 2 * d), nn.GELU(), nn.Linear(2 * d, d), nn.LayerNorm(d))
            self.ent_mlp = nn.Sequential(nn.Linear(2 * d, d), nn.GELU(), nn.Linear(d, d))
        elif backbone == "ruler_baseline":
            self.tok_kind_emb = nn.Embedding(len(babi.TOK_KINDS), d)
            self.tok_sub_emb = nn.Embedding(len(babi.TOK_SUBKINDS), d)
            self.tok_num_proj = nn.Linear(babi.TOK_NUM_DIM, d)
            self.tok_ent_proj = nn.Linear(2 * babi._N_M1_CH + babi._N_M2_CH, d)
            self.ruler_nq = nn.LayerNorm(d)
            self.ruler_nm = nn.LayerNorm(d)
            self.ruler_attn = nn.MultiheadAttention(d, num_heads=4, batch_first=True)
            self.ruler_nf = nn.LayerNorm(d)
            self.ruler_ffn = nn.Sequential(nn.Linear(d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        if backbone in ("tp_v1", "tp_v2", "e1_tp_to_rgcn", "e2_rgcn_to_tp", "e3_parallel_fusion", "e4_coupled_recurrent"):
            self.tp_edge_net = nn.Sequential(nn.Linear(babi._N_M2_CH, 32), nn.GELU(), nn.Linear(32, c_trans))
            self.tp_gamma = nn.Parameter(torch.full((1, c_trans, 1, 1), 1.4))
            self.tp_cap = nn.Parameter(torch.tensor(1.2))
            self.tp_edge_proj = nn.Linear(c_trans, d_e)
            self.tp_node_proj = nn.Linear(2 * c_trans + babi._N_M1_CH, d)
        if backbone in ("rgcn_v2", "rgcn_v3", "e1_tp_to_rgcn", "e2_rgcn_to_tp", "e3_parallel_fusion", "e4_coupled_recurrent"):
            self.rgcn_layer = _BankRGCNLayer(
                d=d, d_e=d_e, t_rel=babi._N_M2_CH, b_basis=8, r_comp=16,
                enable_edge_comp=(backbone != "rgcn_v2"),
            )
        if backbone in ("e2_rgcn_to_tp",):
            self.lift_h = nn.Linear(d, 12)
            self.lift_e = nn.Linear(d_e, 12)
            self.tp_read_ent = nn.Linear(12 + babi._N_M1_CH, d)
            self.tp_read_edge = nn.Linear(24 + babi._N_M2_CH, d_e)
        if backbone in ("e3_parallel_fusion", "e4_coupled_recurrent"):
            self.gate_h = nn.Linear(3 * d, d)
            self.gate_e = nn.Linear(3 * d_e, d_e)
            self.norm_h_f = nn.LayerNorm(d)
            self.norm_e_f = nn.LayerNorm(d_e)
        if backbone == "e4_coupled_recurrent":
            self.rgcn_to_tp = nn.Linear(d_e, c_trans)

        # Shared world & candidate readouts -> BankReadoutHeads(d)
        self.world_pool = nn.Sequential(nn.Linear(4 * d, d), nn.GELU(), nn.Linear(d, d))
        self.goal_mlp = nn.Sequential(nn.Linear(4 * d + d_e, d), nn.GELU(), nn.Linear(d, d))
        self.clause_mlp = nn.Sequential(nn.Linear(4 * d + d_e, d), nn.GELU(), nn.Linear(d, d))
        self.cand_attn = nn.MultiheadAttention(d, num_heads=4, batch_first=True)
        self.cand_upd = nn.Sequential(nn.Linear(4 * d, 2 * d), nn.GELU(), nn.Linear(2 * d, d))
        self.cand_norm = nn.LayerNorm(d)
        self.pair_mlp = nn.Sequential(nn.Linear(3 * d, d), nn.GELU(), nn.Linear(d, d))
        self.diag_ground_proj = nn.Linear(4, d)
        self.diag_conseq_proj = nn.Linear(8, d)
        self.heads = babi.BankReadoutHeads(d)

    def _build_base(self, b: dict, bank_ids: Dict[str, torch.Tensor]) -> dict:
        U_ent = bank_ids["ent_ids"] / math.sqrt(babi.D_ID)
        B, E, _ = U_ent.shape
        dtype = U_ent.dtype
        F_ent, R_pair = babi.BankEncoder._build_world_tensors(self, b, U_ent)
        ctx = (
            self.bank_emb(b["bank_id"])
            + self.profile_emb(b["schema_profile_id"])
            + self.lane_emb(b["domain_lane_id"])
            + self.ctx_proj(b["inquiry_ctx"].to(dtype))
        )
        ac = b["act_clauses"]
        acm = b["act_clauses_mask"]
        A = b["act_type"].shape[1]
        ac_a = ac[..., 0].clamp(0, A - 1)
        ac_k = ac[..., 1].clamp(0, 2)
        ac_op = ac[..., 2].clamp(0, 1)
        ac_s = ac[..., 3].clamp(0, E - 1)
        ac_v = ac[..., 4].clamp(0, E - 1)
        ac_valid = (acm & (ac[..., 0] >= 0) & (ac[..., 3] >= 0) & (ac[..., 4] >= 0)).to(dtype)
        ac_k_oh = F.one_hot(ac_k, 3).to(dtype)
        ac_op_eff = torch.where(ac_k == babi.ACT_CLAUSE_EFFECT, torch.full_like(ac_op, 2), ac_op)

        return {
            "U_ent": U_ent,
            "F_ent": F_ent,
            "R_pair": R_pair,
            "rel_ent": R_pair,
            "ent_mask": b["ent_mask"],
            "pair_mask": b["ent_mask"][:, :, None] & b["ent_mask"][:, None, :],
            "act_mask": b["act_mask"],
            "ctx": ctx,
            "ac": ac, "acm": acm, "ac_a": ac_a, "ac_k": ac_k, "ac_s": ac_s, "ac_v": ac_v,
            "ac_valid": ac_valid, "ac_k_oh": ac_k_oh, "ac_op_eff": ac_op_eff,
            "abm": b["act_bind_method"], "abmm": b["act_bind_method_mask"],
            "aba": b["act_bind_args"], "abam": b["act_bind_args_mask"],
        }

    def _tp_compose(self, g: dict, n_rounds: int, edge_mod: Optional[torch.Tensor] = None) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        U = g["U_ent"]
        dtype = U.dtype
        pm = g["pair_mask"][..., None].to(dtype)
        E_w = torch.sigmoid(self.tp_edge_net(g["R_pair"])) * pm
        if edge_mod is not None:
            E_w = E_w * (1.0 + 0.5 * torch.tanh(edge_mod))
        E_base = torch.einsum("bid,bijc,bje->bcde", U, E_w, U)
        T = E_base.clone()
        gamma = torch.sigmoid(self.tp_gamma)
        cap = 0.5 + F.softplus(self.tp_cap)
        for _ in range(max(1, n_rounds)):
            if n_rounds == 0:
                break
            dT = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T, E_base), E_base, cap)
            T = tl._frobenius_cap(E_base + gamma * dT, E_base, cap)
        T_pair = torch.einsum("bid,bcde,bje->bijc", U, T, U) * pm
        T_node = torch.cat([T_pair.max(2).values, T_pair.max(1).values, g["F_ent"]], dim=-1) * g["ent_mask"][..., None].to(dtype)
        return T, T_pair, T_node

    def encode_world(self, b: dict, bank_ids: Dict[str, torch.Tensor], rounds: Optional[int] = None) -> dict:
        g = self._build_base(b, bank_ids)
        B, E, _ = g["U_ent"].shape
        dtype = g["U_ent"].dtype
        em = g["ent_mask"][..., None].to(dtype)
        pm = g["pair_mask"][..., None].to(dtype)
        ctx = g["ctx"]
        h0 = (self.ent_in(g["F_ent"]) + ctx[:, None, :]) * em
        E0 = self.edge_in(g["R_pair"]) * pm
        h_act0 = (self.act_type_emb(b["act_type"]) + self.act_num_proj(b["act_num"].to(dtype))) * b["act_mask"][..., None].to(dtype)

        n_rounds = _resolve_rounds(self.training, rounds, self.train_rounds, self.eval_rounds)
        h_ent, E_ent, h_act = h0, E0, h_act0

        if self.backbone == "typed_mlp":
            tk = b["tok_kind"].clamp(0, len(babi.TOK_KINDS) - 1)
            ts = b["tok_subkind"].clamp(0, len(babi.TOK_SUBKINDS) - 1)
            mem = (self.tok_kind_emb(tk) + self.tok_sub_emb(ts) + self.tok_num_proj(b["tok_num"].to(dtype))) * b["tok_mask"][..., None].to(dtype)
            tmean = mem.sum(1) / b["tok_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
            tmax = torch.where(b["tok_mask"].sum(1, keepdim=True) > 0, mem.masked_fill(~b["tok_mask"][..., None], -1e9).max(1).values, torch.zeros_like(tmean))
            w_ctx = self.world_mlp(torch.cat([ctx, tmean, tmax], dim=-1))
            h_ent = (h0 + self.ent_mlp(torch.cat([h0, w_ctx[:, None, :].expand(-1, E, -1)], dim=-1))) * em
        elif self.backbone == "ruler_baseline":
            tk = b["tok_kind"].clamp(0, len(babi.TOK_KINDS) - 1)
            ts = b["tok_subkind"].clamp(0, len(babi.TOK_SUBKINDS) - 1)
            p0 = b["tok_ptr"][..., 0].clamp(0, E - 1)
            p1 = b["tok_ptr"][..., 1].clamp(0, E - 1)
            bi = torch.arange(B, device=h0.device)[:, None]
            f0 = torch.gather(g["F_ent"], 1, p0[..., None].expand(-1, -1, babi._N_M1_CH)) * (b["tok_ptr"][..., 0] >= 0)[..., None].to(dtype)
            f1 = torch.gather(g["F_ent"], 1, p1[..., None].expand(-1, -1, babi._N_M1_CH)) * (b["tok_ptr"][..., 1] >= 0)[..., None].to(dtype)
            r01 = g["R_pair"][bi, p0, p1] * ((b["tok_ptr"][..., 0] >= 0) & (b["tok_ptr"][..., 1] >= 0))[..., None].to(dtype)
            mem = (self.tok_kind_emb(tk) + self.tok_sub_emb(ts) + self.tok_num_proj(b["tok_num"].to(dtype)) + self.tok_ent_proj(torch.cat([f0, f1, r01], dim=-1))) * b["tok_mask"][..., None].to(dtype)
            qn = self.ruler_nq(h0)
            mn = self.ruler_nm(mem)
            attn_out, _ = self.ruler_attn(qn, mn, mn, key_padding_mask=~b["tok_mask"], need_weights=False)
            h_r = h0 + attn_out
            h_ent = (h_r + self.ruler_ffn(self.ruler_nf(h_r))) * em
        elif self.backbone in ("tp_v1", "tp_v2"):
            tp_r = 0 if self.backbone == "tp_v1" else n_rounds
            _, T_pair, T_node = self._tp_compose(g, tp_r)
            h_ent = (h0 + self.tp_node_proj(T_node)) * em
            E_ent = (E0 + self.tp_edge_proj(T_pair)) * pm
        elif self.backbone in ("rgcn_v2", "rgcn_v3"):
            for s_i in range(n_rounds):
                h_ent, E_ent, h_act = self.rgcn_layer(h_ent, E_ent, h_act, g, h0, s_i)
        elif self.backbone == "e1_tp_to_rgcn":
            _, T_pair, T_node = self._tp_compose(g, 2)
            h_start = (h0 + self.tp_node_proj(T_node)) * em
            E_ent = (E0 + self.tp_edge_proj(T_pair)) * pm
            h_ent = h_start
            for s_i in range(n_rounds):
                h_ent, E_ent, h_act = self.rgcn_layer(h_ent, E_ent, h_act, g, h_start, s_i)
        elif self.backbone == "e2_rgcn_to_tp":
            for s_i in range(n_rounds):
                h_ent, E_ent, h_act = self.rgcn_layer(h_ent, E_ent, h_act, g, h0, s_i)
            U = g["U_ent"]
            M1_r = torch.einsum("bid,bik->bkd", U, self.lift_h(h_ent) * em)
            M2_r = torch.einsum("bid,bijk,bje->bkde", U, self.lift_e(E_ent) * pm, U)
            u_r = torch.einsum("bid,bkd->bik", U, M1_r)
            e_rf = torch.einsum("bid,bkde,bje->bijk", U, M2_r, U)
            e_rr = e_rf.transpose(1, 2)
            h_ent = (h_ent + self.tp_read_ent(torch.cat([u_r, g["F_ent"]], dim=-1))) * em
            E_ent = (E_ent + self.tp_read_edge(torch.cat([e_rf, e_rr, g["R_pair"]], dim=-1))) * pm
        elif self.backbone == "e3_parallel_fusion":
            _, T_pair, T_node = self._tp_compose(g, n_rounds)
            h_tp = (h0 + self.tp_node_proj(T_node)) * em
            E_tp = (E0 + self.tp_edge_proj(T_pair)) * pm
            h_rg, E_rg = h0, E0
            for s_i in range(n_rounds):
                h_rg, E_rg, h_act = self.rgcn_layer(h_rg, E_rg, h_act, g, h0, s_i)
            gh = torch.sigmoid(self.gate_h(torch.cat([h_tp, h_rg, h_tp * h_rg], dim=-1)))
            ge = torch.sigmoid(self.gate_e(torch.cat([E_tp, E_rg, E_tp * E_rg], dim=-1)))
            h_ent = self.norm_h_f(gh * h_tp + (1.0 - gh) * h_rg) * em
            E_ent = self.norm_e_f(ge * E_tp + (1.0 - ge) * E_rg) * pm
        elif self.backbone == "e4_coupled_recurrent":
            U = g["U_ent"]
            E_w0 = torch.sigmoid(self.tp_edge_net(g["R_pair"])) * pm
            T = torch.zeros(B, self.c_trans, babi.D_ID, babi.D_ID, device=U.device, dtype=dtype)
            gamma = torch.sigmoid(self.tp_gamma)
            cap = 0.5 + F.softplus(self.tp_cap)
            for s_i in range(n_rounds):
                E_w = E_w0 * (1.0 + 0.5 * torch.tanh(self.rgcn_to_tp(E_ent))) * pm
                E_step = torch.einsum("bid,bijc,bje->bcde", U, E_w, U)
                dT = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T, E_step), E_step, cap)
                T = tl._frobenius_cap(E_step + gamma * dT, E_step, cap)
                T_pair = torch.einsum("bid,bcde,bje->bijc", U, T, U) * pm
                T_node = torch.cat([T_pair.max(2).values, T_pair.max(1).values, g["F_ent"]], dim=-1) * em
                h_tp = self.tp_node_proj(T_node)
                E_tp = self.tp_edge_proj(T_pair)
                gh = torch.sigmoid(self.gate_h(torch.cat([h_ent, h_tp, h_ent * h_tp], dim=-1)))
                ge = torch.sigmoid(self.gate_e(torch.cat([E_ent, E_tp, E_ent * E_tp], dim=-1)))
                h_ent = self.norm_h_f(h_ent + gh * h_tp) * em
                E_ent = self.norm_e_f(E_ent + ge * E_tp) * pm
                h_ent, E_ent, h_act = self.rgcn_layer(h_ent, E_ent, h_act, g, h0, s_i)

        # Request nodes & world pooling
        R = b["req_kind"].shape[1]
        h_req = (self.req_kind_emb(b["req_kind"]) + self.req_num_proj(b["req_num"].to(dtype))) * b["req_mask"][..., None].to(dtype)
        rt, rtm = b["req_tuples"], b["req_tuples_mask"]
        bi = torch.arange(B, device=h_ent.device)
        if rtm.any():
            r_i = rt[..., 0].clamp(0, R - 1)
            r_tk = rt[..., 1].clamp(0, 5)
            r_s = rt[..., 3].clamp(0, E - 1)
            r_iv = rt[..., 4].clamp(0, E - 1)
            r_rv = rt[..., 5].clamp(0, E - 1)
            hr = torch.gather(h_req, 1, r_i[..., None].expand(-1, -1, self.d))
            hs_r = torch.gather(h_ent, 1, r_s[..., None].expand(-1, -1, self.d)) * (rt[..., 3] >= 0)[..., None].to(dtype)
            hiv_r = torch.gather(h_ent, 1, r_iv[..., None].expand(-1, -1, self.d)) * (rt[..., 4] >= 0)[..., None].to(dtype)
            hrv_r = torch.gather(h_ent, 1, r_rv[..., None].expand(-1, -1, self.d)) * (rt[..., 5] >= 0)[..., None].to(dtype)
            esv_r = E_ent[bi[:, None], r_s, r_iv] * ((rt[..., 3] >= 0) & (rt[..., 4] >= 0))[..., None].to(dtype)
            rt_msg = self.req_tup_mlp(torch.cat([hr + self.req_tup_kind_emb(r_tk), hs_r, hiv_r, hrv_r, esv_r], dim=-1)) * rtm[..., None].to(dtype)
            req_agg = torch.zeros_like(h_req)
            req_agg.view(B * R, self.d).index_add_(0, (bi[:, None] * R + r_i).reshape(-1), rt_msg.reshape(-1, self.d))
            h_req = (h_req + self.req_upd(torch.cat([h_req, req_agg], dim=-1))) * b["req_mask"][..., None].to(dtype)

        ent_mean = h_ent.sum(1) / b["ent_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
        act_mean = h_act.sum(1) / b["act_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
        req_mean = h_req.sum(1) / b["req_mask"].sum(1, keepdim=True).clamp_min(1).to(dtype)
        h_world = self.world_pool(torch.cat([ctx, ent_mean, act_mean, req_mean], dim=-1))

        h_slots = torch.gather(h_ent, 1, b["slot_ent_idx"].clamp_min(0)[..., None].expand(-1, -1, self.d)) * b["slot_mask"][..., None].to(dtype)
        h_vals = torch.gather(h_ent, 1, b["val_ent_idx"].clamp_min(0)[..., None].expand(-1, -1, self.d)) * b["val_mask"][..., None].to(dtype)

        gs, gv, gop = b["goal_slot"].clamp(0, E - 1), b["goal_val"].clamp(0, E - 1), b["goal_op"].clamp(0, 1)
        h_goal = self.goal_mlp(torch.cat([
            torch.gather(h_ent, 1, gs[..., None].expand(-1, -1, self.d)),
            torch.gather(h_ent, 1, gv[..., None].expand(-1, -1, self.d)),
            E_ent[bi[:, None], gs, gv],
            self.op_emb(gop),
            h_world[:, None, :].expand(-1, gs.shape[1], -1),
        ], dim=-1)) * b["goal_mask"][..., None].to(dtype)

        return {
            "h_world": h_world, "h_ent": h_ent, "E_ent": E_ent, "h_act": h_act,
            "h_slots": h_slots, "h_vals": h_vals, "h_goal": h_goal, "h_req": h_req,
        }

    def query_candidates(self, b: dict, ws: dict) -> dict:
        h_ent, E_ent, h_act, h_world = ws["h_ent"], ws["E_ent"], ws["h_act"], ws["h_world"]
        B, E, _ = h_ent.shape
        A = h_act.shape[1]
        dtype = h_ent.dtype
        bi = torch.arange(B, device=h_ent.device)

        c_idx = b["cand_act_idx"].clamp(0, A - 1)
        h_cand_base = torch.gather(h_act, 1, c_idx[..., None].expand(-1, -1, self.d)) * b["cand_mask"][..., None].to(dtype)
        if "has_diag_ground_inputs" in b:
            h_cand_base = h_cand_base + self.diag_ground_proj(b["cand_diag_ground"].to(dtype)) * b["has_diag_ground_inputs"][:, None, None].to(dtype)
        if "has_diag_conseq_inputs" in b:
            h_cand_base = h_cand_base + self.diag_conseq_proj(b["cand_diag_conseq"].to(dtype)) * b["has_diag_conseq_inputs"][:, None, None].to(dtype)

        def encode_clauses(slot_t, op_t, val_t, mask_t):
            C_dim, K_dim = slot_t.shape[1], slot_t.shape[2]
            s_i, v_i = slot_t.clamp(0, E - 1), val_t.clamp(0, E - 1)
            hs_c = torch.gather(h_ent, 1, s_i.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C_dim, K_dim, self.d)
            hv_c = torch.gather(h_ent, 1, v_i.reshape(B, -1)[..., None].expand(-1, -1, self.d)).reshape(B, C_dim, K_dim, self.d)
            esv_c = E_ent[bi[:, None, None], s_i, v_i]
            hc_exp = h_cand_base[:, :, None, :].expand(-1, -1, K_dim, -1)
            return self.clause_mlp(torch.cat([hc_exp, hs_c, hv_c, self.op_emb(op_t.clamp(0, 1)), esv_c], dim=-1)) * mask_t[..., None].to(dtype)

        h_cand_pre = encode_clauses(b["cand_pre_slot"], b["cand_pre_op"], b["cand_pre_val"], b["cand_pre_mask"])
        h_cand_perm = encode_clauses(b["cand_perm_slot"], b["cand_perm_op"], b["cand_perm_val"], b["cand_perm_mask"])
        pre_pool = h_cand_pre.sum(2) / b["cand_pre_mask"].sum(2, keepdim=True).clamp_min(1).to(dtype)
        perm_pool = h_cand_perm.sum(2) / b["cand_perm_mask"].sum(2, keepdim=True).clamp_min(1).to(dtype)

        C_pad = h_cand_base.shape[1]
        attn_out, _ = self.cand_attn(h_cand_base, h_cand_base, h_cand_base, key_padding_mask=~b["cand_mask"], need_weights=False)
        h_cand = self.cand_norm(h_cand_base + self.cand_upd(torch.cat([h_cand_base, attn_out, pre_pool, perm_pool], dim=-1))) * b["cand_mask"][..., None].to(dtype)
        hw_p = h_world[:, None, None, :].expand(-1, C_pad, C_pad, -1)
        h_pair = self.pair_mlp(torch.cat([
            h_cand[:, :, None, :].expand(-1, -1, C_pad, -1),
            h_cand[:, None, :, :].expand(-1, C_pad, -1, -1),
            hw_p,
        ], dim=-1))

        return {
            "h_world": h_world,
            "h_slots": ws["h_slots"],
            "h_vals": ws["h_vals"],
            "h_goal": ws["h_goal"],
            "h_cand": h_cand,
            "h_cand_pre": h_cand_pre,
            "h_cand_perm": h_cand_perm,
            "h_pair": h_pair,
            "h_req": ws["h_req"],
        }

    def forward(self, b: dict, bank_ids: Dict[str, torch.Tensor], rounds: Optional[int] = None) -> Dict[str, torch.Tensor]:
        ws = self.encode_world(b, bank_ids, rounds=rounds)
        rep = self.query_candidates(b, ws)
        return self.heads(rep, b)
