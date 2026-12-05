r"""Standalone Extracted Computational Organs for CLAUDIA-GF-A01 (Expedition 05).

Implements explicit typed ABI boundaries decomposing E1_TPToRGCN and TPv3 into
independently loadable, stateless callable organs with zero parent-class inheritance
or shared global mutable state:

  - ORG-01: ExtractedTPTransitiveOrgan   (public world, ids) -> TPSeamOutput(tp_node, tp_edge)
  - ORG-02: ExtractedRGCNReasoningOrgan  (g, tp_node, tp_edge) -> ReasoningState(h, E, E_gate)
  - ORG-03: ExtractedReadoutHeadsOrgan   (b, g, reasoning_state) -> PredictionDict
  - ORG-04: ExtractedTP3AlgebraicOrgan   (public world, ids) -> AlgebraicWorldState(w, T_reach, T_cont, M1_up)

Every organ loads ONLY its own parameter key namespace from serialized weights.
"""
from __future__ import annotations

import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Optional, Tuple

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from common import resource_guard as rg  # noqa: E402

import torch  # noqa: E402
import torch.nn as nn  # noqa: E402
import torch.nn.functional as F  # noqa: E402

GF_SRC = rg.GF_ROOT / "src"
if str(GF_SRC) not in sys.path:
    sys.path.insert(0, str(GF_SRC))

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_oracle as oracle  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import tp_lineage as tl  # noqa: E402
from models import hybrid_lineage as hl  # noqa: E402


@dataclass(frozen=True)
class TPSeamOutput:
    """Typed boundary emitted by ORG-01 (ExtractedTPTransitiveOrgan)."""
    tp_node: torch.Tensor  # [B, N, 67]
    tp_edge: torch.Tensor  # [B, N, N, 26]
    schema_version: str = "a01.org01.tp_seam.v1"


@dataclass(frozen=True)
class ReasoningState:
    """Typed boundary emitted by ORG-02 (ExtractedRGCNReasoningOrgan)."""
    h: torch.Tensor       # [B, N + G_MAX, d]
    E: torch.Tensor       # [B, N, N, d_e]
    E_gate: torch.Tensor  # [B, N, N, d_e]
    n_rounds: int
    schema_version: str = "a01.org02.reasoning_state.v1"


class ExtractedTPTransitiveOrgan(nn.Module):
    """ORG-01: Extracted TP role-composition & unbinding organ from E1_TPToRGCN."""

    NODE_DIM = 67
    EDGE_DIM = 26

    def __init__(self, tp_rounds: int = 2):
        super().__init__()
        self.tp_rounds = int(tp_rounds)
        self.tp_core = hl._TPCore()

    @classmethod
    def from_e1_state_dict(cls, e1_sd: Dict[str, torch.Tensor], tp_rounds: int = 2) -> "ExtractedTPTransitiveOrgan":
        organ = cls(tp_rounds=tp_rounds).eval()
        sub = {k[len("tp_core."):]: v.detach().clone() for k, v in e1_sd.items() if k.startswith("tp_core.")}
        organ.tp_core.load_state_dict(sub, strict=True)
        return organ

    def forward(self, b: dict, ids: torch.Tensor, g: Optional[dict] = None) -> TPSeamOutput:
        if g is None:
            g = rl.build_epistemic_graph(b)
        w = self.tp_core.prepare_world(b, ids)
        T_reach, T_cont, M1_up = self.tp_core.compose_rounds(w, self.tp_rounds)

        N = g["n_cur"]
        U = w["U"][:, :N]
        ent_mask = g["ent_mask"]
        pair_mask = g["pair_mask"]
        dtype = U.dtype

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

        s_r = torch.einsum("bid,bcde,bje->bijc", U, T_reach, U)
        s_c = torch.einsum("bid,bcde,bje->bijc", U, T_cont, U)
        s_r_sat = (s_r / (0.25 + s_r.abs())).max(dim=-1, keepdim=True).values
        s_c_sat = (s_c / (0.25 + s_c.abs())).max(dim=-1, keepdim=True).values
        ux = U[:, :, None, :].expand(-1, -1, N, -1)
        uy = U[:, None, :, :].expand(-1, N, -1, -1)
        or_tot, _, or_unblk = self.tp_core._open_frontier_pair(ux, uy, T_reach, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
        oc_tot, _, oc_unblk = self.tp_core._open_frontier_pair(ux, uy, T_cont, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])

        pm = pair_mask[..., None].to(dtype)
        r_max_out = (s_r * pm).max(dim=2).values
        c_max_out = (s_c * pm).max(dim=2).values

        tp_node = torch.cat([
            u_pos, u_neg, u_slot, u_goal, u_conf, u_comp_abs, u_up,
            up_dir, up_opp, up_pnc, r_max_out, c_max_out,
        ], dim=-1) * ent_mask[..., None].to(dtype)
        tp_edge = torch.cat([
            s_r, s_c, or_tot, or_unblk, oc_tot, oc_unblk, s_r_sat, s_c_sat,
        ], dim=-1) * pm
        return TPSeamOutput(tp_node=tp_node, tp_edge=tp_edge)


class ExtractedRGCNReasoningOrgan(nn.Module):
    """ORG-02: Extracted recurrent relational reasoning organ from E1_TPToRGCN."""

    OWN_PREFIXES = ("node_in.", "edge_in.", "e_gate_out.", "layer.")
    OWN_PARAMS = ("ent_bias", "gate_bias")

    def __init__(self, d: int = 128, d_e: int = 48, eval_rounds: int = 6, b_basis: int = 8, r_comp: int = 16, r_att: int = 8):
        super().__init__()
        self.d = d
        self.d_e = d_e
        self.eval_rounds = eval_rounds
        self.node_in = nn.Linear(rl.F_NODE_EP + ExtractedTPTransitiveOrgan.NODE_DIM, d)
        self.ent_bias = nn.Parameter(torch.zeros(1, d))
        self.gate_bias = nn.Parameter(torch.zeros(1, d))
        self.edge_in = nn.Linear(rl.D_EDGE_EP + ExtractedTPTransitiveOrgan.EDGE_DIM, d_e)
        self.e_gate_out = nn.Linear(d, d_e)
        self.layer = rl.EpistemicRGCNLayerV3(
            d=d, d_e=d_e, t_rel=rl.T_REL_EP, b_basis=b_basis, r_comp=r_comp, r_att=r_att, step_cond=True
        )

    @classmethod
    def from_e1_state_dict(cls, e1_sd: Dict[str, torch.Tensor], **kw) -> "ExtractedRGCNReasoningOrgan":
        organ = cls(**kw).eval()
        sub = {
            k: v.detach().clone()
            for k, v in e1_sd.items()
            if k in cls.OWN_PARAMS or k.startswith(cls.OWN_PREFIXES)
        }
        organ.load_state_dict(sub, strict=True)
        return organ

    def forward(self, g: dict, tp_seam: TPSeamOutput, rounds: Optional[int] = None) -> ReasoningState:
        assert tp_seam.tp_node.shape[-1] == ExtractedTPTransitiveOrgan.NODE_DIM
        assert tp_seam.tp_edge.shape[-1] == ExtractedTPTransitiveOrgan.EDGE_DIM
        B, N = g["nf"].shape[0], g["n_cur"]
        tp_node_pad = torch.cat([tp_seam.tp_node, tp_seam.tp_node.new_zeros(B, rl.G_MAX, ExtractedTPTransitiveOrgan.NODE_DIM)], dim=1)
        base = torch.cat([self.ent_bias[None].expand(B, N, -1), self.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
        h0 = (base + self.node_in(torch.cat([g["nf"], tp_node_pad], dim=-1))) * g["node_mask"][..., None]
        E = self.edge_in(torch.cat([g["e_ep"], tp_seam.tp_edge], dim=-1)) * g["pair_mask"][..., None]
        n_r = self.eval_rounds if rounds is None else int(rounds)
        h = h0
        for step_idx in range(n_r):
            h, E = self.layer(h, E, g, h0=h0, step_idx=step_idx)
        E_gate = torch.einsum(
            "bgs,bgd,bge->bsde",
            g["rel"][:, N:, :N, rl.CH_EP["GS"]],
            g["rel"][:, N:, :N, rl.CH_EP["GD"]],
            self.e_gate_out(h[:, N:]),
        )
        return ReasoningState(h=h, E=E, E_gate=E_gate, n_rounds=n_r)


class ExtractedReadoutHeadsOrgan(nn.Module):
    """ORG-03: Extracted candidate/query readout & typed decision heads organ."""

    OWN_PREFIXES = ("c_readout.", "q_readout.", "heads.")

    def __init__(self, d: int = 128, d_e: int = 48, heads: int = 4):
        super().__init__()
        self.c_readout = rl.CrossRoleAttentionReadout(d=d, d_e=d_e, heads=heads)
        self.q_readout = rl.EpistemicQueryReadout(d=d, d_e=d_e)
        self.heads = abi.GFHeads(d)

    @classmethod
    def from_e1_state_dict(cls, e1_sd: Dict[str, torch.Tensor], **kw) -> "ExtractedReadoutHeadsOrgan":
        organ = cls(**kw).eval()
        sub = {k: v.detach().clone() for k, v in e1_sd.items() if k.startswith(cls.OWN_PREFIXES)}
        organ.load_state_dict(sub, strict=True)
        return organ

    def forward(self, b: dict, g: dict, rs: ReasoningState) -> dict:
        cand = self.c_readout(b, rs.h, rs.E, rs.E_gate, g)
        qrep = self.q_readout(b, rs.h, rs.E, rs.E_gate, g)
        return self.heads(cand, qrep)


class ComposedExtractedE1System(nn.Module):
    """Round-trip native composition strictly through typed ABI boundaries (ORG-01 -> ORG-02 -> ORG-03)."""

    def __init__(self, org1: ExtractedTPTransitiveOrgan, org2: ExtractedRGCNReasoningOrgan, org3: ExtractedReadoutHeadsOrgan):
        super().__init__()
        self.org1 = org1
        self.org2 = org2
        self.org3 = org3

    def forward(self, b: dict, ids: torch.Tensor, rounds: Optional[int] = None) -> dict:
        g = rl.build_epistemic_graph(b)
        seam = self.org1(b, ids, g=g)
        rs = self.org2(g, seam, rounds=rounds)
        return self.org3(b, g, rs)


class DeterministicPublicOracleAdapter:
    """Explicit public deterministic symbolic semantic adapter comparator (honors §2.1 Owner Amendment)."""

    @staticmethod
    def forward_batch(b: dict) -> dict:
        return oracle.evaluate_batch_tensors(b)
