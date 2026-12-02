r"""Expedition 04: Recurrent Trajectory Anatomy, Horizon Extrapolation, & Operational Integrity.

Covers:
  1. Single-pass step-by-step R=1..12 recurrent unroll across 8 architectures
     (tp_v2, tp_v3, rgcn_v2, rgcn_v3, e1, e2, e3, e4) on balanced DEV_IN (256 roots),
     DEV_EXTRAP_DEPTH (256), and DEV_EXTRAP_SIZE (256), logging:
       - Per-step fq_acc, cand_exact, root_exact_all, d5/d6 accuracy
       - Per-root first-correct round, first-stable-to-12 round, regressions/oscillations, censored
       - Relative latent change norms ||h_r - h_{r-1}|| / ||h_r||, ||T_r - T_{r-1}|| / ||T_r||
  2. Event-local shadow (R=2) vs cumulative unroll (R=6) on E1_TPToRGCN and E4_CoupledRecurrent
     over B4_REVISION DEV_IN counterfactual pairs.
  3. Semantic No-Op & Branch Integrity checks across e1, e4, rgcn_v3, tp_v3:
       - Repeated query append, candidate reordering, token permutation + duplicate fact insertion,
         unrelated disconnected entity + observation injection, and independent branch state isolation.

Outputs:
  - D:\codex-runs\claudia-gf-a01-computational-anatomy-v01\trajectories\trajectories_results.json
  - COMPUTATIONAL-TRAJECTORY-ATLAS.md
"""
from __future__ import annotations

import copy
import datetime as dt
import gc
import json
import sys
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Tuple

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from common import resource_guard as rg  # noqa: E402

import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn.functional as F  # noqa: E402

GF_SRC = rg.GF_ROOT / "src"
if str(GF_SRC) not in sys.path:
    sys.path.insert(0, str(GF_SRC))

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import tp_lineage as tl  # noqa: E402
import train_utils as tu  # noqa: E402

from exp00_lab_setup import safe_load_checkpoint, _build_gf_model  # noqa: E402
from exp03_internal_cartography import _get_b4_counterfactual_pairs, _eval_e1_from_hE  # noqa: E402


RECURRENT_MODELS = [
    ("tp_v2", rg.GF_RUNS / "runs/tp_lineage/tp_v2/tp_v2_model.pt"),
    ("tp_v3", rg.GF_RUNS / "runs/tp_lineage/tp_v3/tp_v3_model.pt"),
    ("rgcn_v2", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v2/rgcn_v2_model.pt"),
    ("rgcn_v3", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3/rgcn_v3_model.pt"),
    ("e1_tp_to_rgcn", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt"),
    ("e2_rgcn_to_tp", rg.GF_RUNS / "runs/hybrid_lineage/e2_rgcn_to_tp/full/e2_rgcn_to_tp_model.pt"),
    ("e3_parallel_fusion", rg.GF_RUNS / "runs/hybrid_lineage/e3_parallel_fusion/full/e3_parallel_fusion_model.pt"),
    ("e4_coupled_recurrent", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt"),
]

MAX_R = 12


@torch.no_grad()
def unroll_batch_steps(name: str, model: torch.nn.Module, b: dict, ids: torch.Tensor, max_r: int = MAX_R) -> Tuple[List[dict], List[float]]:
    """Run one batched unroll for r=1..max_r, returning per-step output dicts and latent rel-change norms."""
    model.eval()
    outs = []
    rel_deltas = []

    if name in ("rgcn_v2", "rgcn_v3"):
        g = rl.build_epistemic_graph(b)
        h0, E = model.init_state(g)
        h = h0
        for step_idx in range(max_r):
            h_prev, E_prev = h, E
            h, E = model.layer(h, E, g, h0=h0, step_idx=step_idx)
            rel_deltas.append(float(((h - h_prev).norm() / h.norm().clamp_min(1e-8)).item()))
            E_gate = model.gate_edge_tensor(h, g)
            cand = model.c_readout(b, h, E, E_gate, g)
            qrep = model.q_readout(b, h, E, E_gate, g)
            outs.append(model.heads(cand, qrep))

    elif name == "e1_tp_to_rgcn":
        w = model.tp_core.prepare_world(b, ids)
        T_r, T_c, M1_u = model.tp_core.compose_rounds(w, model.tp_rounds)
        g = rl.build_epistemic_graph(b)
        tp_node, tp_edge = model._unbind_tp_onto_graph(w, T_r, T_c, M1_u, g)
        B, N = g["nf"].shape[0], g["n_cur"]
        tp_pad = torch.cat([tp_node, tp_node.new_zeros(B, rl.G_MAX, 67)], dim=1)
        base = torch.cat([model.ent_bias[None].expand(B, N, -1), model.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
        h0 = (base + model.node_in(torch.cat([g["nf"], tp_pad], dim=-1))) * g["node_mask"][..., None]
        E = model.edge_in(torch.cat([g["e_ep"], tp_edge], dim=-1)) * g["pair_mask"][..., None]
        h = h0
        for step_idx in range(max_r):
            h_prev = h
            h, E = model.layer(h, E, g, h0=h0, step_idx=step_idx)
            rel_deltas.append(float(((h - h_prev).norm() / h.norm().clamp_min(1e-8)).item()))
            outs.append(_eval_e1_from_hE(model, b, g, h, E))

    elif name == "e2_rgcn_to_tp":
        g = rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        base = torch.cat([model.ent_bias[None].expand(B, N, -1), model.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
        h0 = (base + model.node_in(g["nf"])) * g["node_mask"][..., None]
        E = model.edge_in(g["e_ep"]) * g["pair_mask"][..., None]
        w = tl._extract_epistemic_world(b, ids)
        U = w["U"][:, :N]
        em = g["ent_mask"][..., None].to(U.dtype)
        pm = g["pair_mask"][..., None].to(U.dtype)
        h = h0
        for step_idx in range(max_r):
            h_prev = h
            h, E = model.layer(h, E, g, h0=h0, step_idx=step_idx)
            rel_deltas.append(float(((h - h_prev).norm() / h.norm().clamp_min(1e-8)).item()))
            E_gate = torch.einsum("bgs,bgd,bge->bsde", g["rel"][:, N:, :N, rl.CH_EP["GS"]], g["rel"][:, N:, :N, rl.CH_EP["GD"]], model.e_gate_out(h[:, N:]))
            m1_r = torch.einsum("bnd,bnk->bkd", U, model.lift_node(h[:, :N]) * em)
            m2_r = torch.einsum("bid,bijk,bje->bkde", U, model.lift_edge(torch.cat([E, E_gate], dim=-1)) * pm, U)
            ws = {"w": w, "M1_rgcn": m1_r, "M2_rgcn": m2_r}
            outs.append(model.heads(model.query_candidates(b, ws), model.query_fact_queries(b, ws)))

    elif name == "e3_parallel_fusion":
        w = model.tp_core.prepare_world(b, ids)
        B, _, D = w["U"].shape
        dev, dtype = w["U"].device, w["U"].dtype
        T_r = torch.zeros(B, model.tp_core.c_trans, D, D, device=dev, dtype=dtype)
        T_c = torch.zeros(B, model.tp_core.c_trans, D, D, device=dev, dtype=dtype)
        M1_u = torch.zeros(B, 12, D, device=dev, dtype=dtype)
        g = rl.build_epistemic_graph(b)
        N = g["n_cur"]
        base = torch.cat([model.ent_bias[None].expand(B, N, -1), model.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
        h0 = (base + model.node_in(g["nf"])) * g["node_mask"][..., None]
        E = model.edge_in(g["e_ep"]) * g["pair_mask"][..., None]
        h = h0
        for step_idx in range(max_r):
            h_prev, Tr_prev = h, T_r
            T_r, T_c, M1_u = model.tp_core.step_compose(w, T_r, T_c, M1_u)
            h, E = model.layer(h, E, g, h0=h0, step_idx=step_idx)
            rel_deltas.append(float((((h - h_prev).norm() / h.norm().clamp_min(1e-8)) + ((T_r - Tr_prev).norm() / T_r.norm().clamp_min(1e-8))).item() * 0.5))
            E_gate = torch.einsum("bgs,bgd,bge->bsde", g["rel"][:, N:, :N, rl.CH_EP["GS"]], g["rel"][:, N:, :N, rl.CH_EP["GD"]], model.e_gate_out(h[:, N:]))
            ws = {"w": w, "T_reach": T_r, "T_cont": T_c, "M1_up": M1_u, "h": h, "E": E, "E_gate": E_gate, "g": g}
            outs.append(model.heads(model.query_candidates(b, ws), model.query_fact_queries(b, ws)))

    elif name == "e4_coupled_recurrent":
        w = model.tp_core.prepare_world(b, ids)
        g = rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        D = w["U"].shape[-1]
        U = w["U"][:, :N]
        dtype = U.dtype
        em = g["ent_mask"][..., None].to(dtype)
        pm = g["pair_mask"][..., None].to(dtype)
        rc_mask = ((w["rel_pos"][:, :N, :N, tl.CH_CONNECTED] > 0.5).to(dtype) * g["pair_mask"].to(dtype))[..., None]
        ct_mask = ((w["rel_pos"][:, :N, :N, tl.CH_CONTAINS] > 0.5).to(dtype) * g["pair_mask"].to(dtype))[..., None]
        base = torch.cat([model.ent_bias[None].expand(B, N, -1), model.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
        h0 = (base + model.node_in(g["nf"])) * g["node_mask"][..., None]
        E = model.edge_in(g["e_ep"]) * pm
        T_r = torch.zeros(B, tl.C_TRANS, D, D, device=U.device, dtype=dtype)
        T_c = torch.zeros(B, tl.C_TRANS, D, D, device=U.device, dtype=dtype)
        M1_u = torch.zeros(B, 12, D, device=U.device, dtype=dtype)
        h = h0
        for step_idx in range(max_r):
            h_prev, Tr_prev = h, T_r
            mod_r = 0.5 * torch.tanh(model.rgcn_to_tp_reach(E)) * rc_mask
            mod_c = 0.5 * torch.tanh(model.rgcn_to_tp_cont(E)) * ct_mask
            E_reach_step = w["E_reach_base"] + torch.einsum("bid,bijc,bje->bcde", U, mod_r, U)
            E_cont_step = w["E_cont"] + torch.einsum("bid,bijc,bje->bcde", U, mod_c, U)
            T_r, T_c, M1_u = model.tp_core.step_compose(w, T_r, T_c, M1_u, E_reach_override=E_reach_step, E_cont_override=E_cont_step)
            s_r = torch.einsum("bid,bcde,bje->bijc", U, T_r, U) * pm
            s_c = torch.einsum("bid,bcde,bje->bijc", U, T_c, U) * pm
            M1_up_full = torch.cat([w["M1_up_has_rule"], M1_u], dim=1)
            u_up = torch.einsum("bnd,bkd->bnk", U, M1_up_full)
            tp_h = model.tp_to_h(torch.cat([u_up, s_r.max(dim=2).values, s_c.max(dim=2).values], dim=-1)) * em
            tp_e = model.tp_to_e(torch.cat([s_r, s_c], dim=-1)) * pm
            gh = torch.sigmoid(model.h_couple_gate(torch.cat([h[:, :N], tp_h], dim=-1)))
            h = torch.cat([h[:, :N] + gh * tp_h, h[:, N:]], dim=1) * g["node_mask"][..., None]
            ge = torch.sigmoid(model.e_couple_gate(torch.cat([E, tp_e], dim=-1)))
            E = (E + ge * tp_e) * pm
            h, E = model.layer(h, E, g, h0=h0, step_idx=step_idx)
            rel_deltas.append(float((((h - h_prev).norm() / h.norm().clamp_min(1e-8)) + ((T_r - Tr_prev).norm() / T_r.norm().clamp_min(1e-8))).item() * 0.5))
            E_gate = torch.einsum("bgs,bgd,bge->bsde", g["rel"][:, N:, :N, rl.CH_EP["GS"]], g["rel"][:, N:, :N, rl.CH_EP["GD"]], model.e_gate_out(h[:, N:]))
            ws = {"w": w, "T_reach": T_r, "T_cont": T_c, "M1_up": M1_u, "h": h, "E": E, "E_gate": E_gate, "g": g}
            outs.append(model.heads(model.query_candidates(b, ws), model.query_fact_queries(b, ws)))

    elif name in ("tp_v2", "tp_v3"):
        # For TP models reuse _prepare_world and step manually matching exact _compose_rounds
        w = model._prepare_world(b, ids)
        B, _, D = w["U"].shape
        dev, dtype = w["U"].device, w["U"].dtype
        T_r = torch.zeros(B, tl.C_TRANS, D, D, device=dev, dtype=dtype)
        T_c = torch.zeros(B, tl.C_TRANS, D, D, device=dev, dtype=dtype)
        M1_u = torch.zeros(B, 12, D, device=dev, dtype=dtype)
        gamma_r = torch.sigmoid(model.raw_gamma_r)
        gamma_c = torch.sigmoid(model.raw_gamma_c)
        cap_step = (1.5 if name == "tp_v3" else 0.5) + F.softplus(model.raw_cap_step)
        cap_total = (4.0 if name == "tp_v3" else 1.0) + F.softplus(model.raw_cap_total)
        ge_u, ge_mask = w["ge_u"], w["ge_mask"]
        same_ge, same_ge_cnt = w["same_ge"], w["same_ge_cnt"]
        gu_u, gu_a, gu_kind, gu_mask = w["gu_u"], w["gu_a"], w["gu_kind"], w["gu_mask"]
        has_gu, has_ge = gu_mask.any(), ge_mask.any()

        # Precompute static candidate & query addressing outside loop
        Uc, present = tl._build_role_tensors(w["U"], b)
        logit = model.sel[b["c_type"]] / (model.sel_temp if name == "tp_v3" else 1.0)
        pres = torch.cat([present, torch.ones_like(present[..., :1])], dim=-1)[:, :, None, None, :]
        alpha = logit.masked_fill(~pres, -1e9).softmax(-1)[..., :tl.N_ROLES]
        x_sel = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 0], Uc)
        y_sel = torch.einsum("bchr,bcrd->bchd", alpha[:, :, :, 1], Uc)
        q = b["q"]
        qx = torch.gather(w["U"], 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
        qy = torch.gather(w["U"], 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]

        for step_idx in range(max_r):
            Tr_prev = T_r
            if has_ge:
                gf = model._gate_edge_features(w, M1_u)
                g_mult = torch.sigmoid((2.0 if name == "tp_v3" else 1.0) * model.gate_edge_net(gf))
                g_m_mat = torch.where(same_ge[..., None], g_mult[:, None, :, :], torch.ones_like(g_mult[:, None, :, :]))
                sub_w = ((1.0 - g_m_mat.prod(dim=2)) / same_ge_cnt) * w["ge_base_w"] * ge_mask[..., None].to(dtype)
                E_reach_k = w["E_reach_base"] - torch.einsum("bgc,bgd,bge->bcde", sub_w, ge_u[:, :, 0], ge_u[:, :, 1])
            else:
                E_reach_k = w["E_reach_base"]
            d_reach = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T_r, E_reach_k), E_reach_k, cap_step)
            T_r = tl._frobenius_cap(E_reach_k + gamma_r * d_reach, E_reach_k, cap_total)
            d_cont = tl._frobenius_cap(torch.einsum("bcde,bcef->bcdf", T_c, w["E_cont"]), w["E_cont"], cap_step)
            T_c = tl._frobenius_cap(w["E_cont"] + gamma_c * d_cont, w["E_cont"], cap_total)
            if has_gu:
                ux_u, uy_u = gu_u[:, :, 1], gu_u[:, :, 2]
                sr_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_r, uy_u)
                sc_u = torch.einsum("bgd,bcde,bge->bgc", ux_u, T_c, uy_u)
                _, _, open_r = model._open_frontier_pair(ux_u, uy_u, T_r, w["I_ent"], w["D_open_conn"], w["M2_conn_blk"], w["v_ent"])
                _, _, open_c = model._open_frontier_pair(ux_u, uy_u, T_c, w["I_ent"], w["D_open_cont"], w["M2_cont_blk"], w["v_ent"])
                kr, kc = gu_kind[:, :, 0:1], gu_kind[:, :, 1:2]
                u_in = torch.cat([
                    sr_u * kr, (sr_u / (0.25 + sr_u.abs())) * kr,
                    open_r * kr, (open_r / (0.25 + open_r.abs())) * kr,
                    sc_u * kc, (sc_u / (0.25 + sc_u.abs())) * kc,
                    open_c * kc, (open_c / (0.25 + open_c.abs())) * kc,
                    gu_kind,
                ], dim=-1)
                up_scores = torch.sigmoid((2.0 if name == "tp_v3" else 1.0) * model.upstream_net(u_in)) * gu_mask[..., None].to(dtype)
                M1_u = torch.einsum("bga,bgk,bgd->bkad", gu_a, up_scores, gu_u[:, :, 0]).reshape(B, 12, D)
            rel_deltas.append(float(((T_r - Tr_prev).norm() / T_r.norm().clamp_min(1e-8)).item()))

            if name == "tp_v2":
                pair_feats = model._read_v2(x_sel, y_sel, w, T_r, T_c, M1_u).flatten(2)
                role_feats = model._read_role_v2(Uc, present, w, M1_u)
                pol = model.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
                cand = model.norm_c(model.cmlp(torch.cat([pair_feats, role_feats, model.emb.ctype(b["c_type"]), pol], dim=-1)) * b["c_mask"][..., None])
                qf = model._read_v2(qx[:, :, None], qy[:, :, None], w, T_r, T_c, M1_u)[:, :, 0]
                qrep = model.norm_q(model.qmlp(torch.cat([qf, model.emb.qpred(q[..., 0].clamp_min(0)), model.emb.qaux(q[..., 1].clamp_min(0))], dim=-1)) * b["q_mask"][..., None])
                outs.append(model.heads(cand, qrep))
            else:
                U = w["U"]
                ent, role = b["c_ent"], b["c_role"]
                uj = torch.gather(U, 1, ent.clamp_min(0).reshape(B, -1)[..., None].expand(-1, -1, D)).reshape(B, b["c_type"].shape[1], 4, D)
                uj = uj * (ent >= 0)[..., None].to(U.dtype)
                px_l, py_l, prj_l, prk_l, pv_l = [], [], [], [], []
                for j in range(4):
                    for k in range(j + 1, 4):
                        px_l.append(uj[:, :, j])
                        py_l.append(uj[:, :, k])
                        prj_l.append(role[:, :, j].clamp_min(0))
                        prk_l.append(role[:, :, k].clamp_min(0))
                        pv_l.append(((ent[:, :, j] >= 0) & (ent[:, :, k] >= 0)).to(U.dtype))
                px, py = torch.stack(px_l, dim=2), torch.stack(py_l, dim=2)
                prj, prk, pv = torch.stack(prj_l, dim=2), torch.stack(prk_l, dim=2), torch.stack(pv_l, dim=2)[..., None]
                all_read = model._read_v3(torch.cat([x_sel, px], dim=2), torch.cat([y_sel, py], dim=2), w, T_r, T_c, M1_u)
                sel_feats, pair_read = all_read[:, :, :model.H].flatten(2), all_read[:, :, model.H:]
                c_ctx = model.emb.ctype(b["c_type"])
                pair_agg = (model.pair_proj(torch.cat([pair_read, model.pair_role_emb(prj), model.pair_role_emb(prk), c_ctx[:, :, None, :].expand(-1, -1, pair_read.shape[2], -1)], dim=-1)) * pv).sum(dim=2)
                role_feats = model._read_role_v2(Uc, present, w, M1_u)
                gated_c = torch.cat([sel_feats, role_feats], dim=-1) * torch.sigmoid(model.c_feat_gate(c_ctx))
                pol = model.pol(torch.gather(w["pol"], 1, b["c_type"][..., None].expand(-1, -1, 2)))
                ch = F.gelu(model.c_in(torch.cat([gated_c, pair_agg, c_ctx, pol], dim=-1)))
                cg, cb = model.c_film(c_ctx).chunk(2, dim=-1)
                cand = model.norm_c(model.c_out(F.gelu(model.c_mid(ch * (1.0 + cg) + cb))) * b["c_mask"][..., None])
                qf = model._read_v3(qx[:, :, None], qy[:, :, None], w, T_r, T_c, M1_u)[:, :, 0]
                q_pe, q_ae = model.emb.qpred(q[..., 0].clamp_min(0)), model.emb.qaux(q[..., 1].clamp_min(0))
                q_ctx = q_pe + q_ae
                qh = F.gelu(model.q_in(torch.cat([qf * torch.sigmoid(model.q_feat_gate(q_ctx)), q_pe, q_ae], dim=-1)))
                qg, qb = model.q_film(q_ctx).chunk(2, dim=-1)
                qrep = model.norm_q(model.q_out(F.gelu(model.q_mid(qh * (1.0 + qg) + qb))) * b["q_mask"][..., None])
                outs.append(model.heads(cand, qrep))
    return outs, rel_deltas


def verify_step_equivalence(models_map: dict, sample_items: List[dict]) -> None:
    """Assert our incremental R=1..12 unroller matches forward(b, ids, rounds=r) to <1e-5."""
    b = abi.collate(sample_items[:4], device="cpu", include_targets=False)
    gen = torch.Generator().manual_seed(1234)
    ids = abi.make_ids(b, gen, device="cpu")
    for name, m in models_map.items():
        outs, _ = unroll_batch_steps(name, m, b, ids, max_r=MAX_R)
        with torch.no_grad():
            for r in (1, 6, 12):
                ref = m(b, ids, rounds=r)
                diff = max(float((outs[r - 1][k] - ref[k]).abs().max().item()) for k in ("fq", "clause", "perm"))
                assert diff < 1e-5, f"Unroll mismatch {name} R={r}: diff={diff}"
    print("[Exp04 Verify] All 8 incremental step loops match forward(rounds=r) < 1e-5.", flush=True)


def compute_split_trajectories(name: str, model: torch.nn.Module, items: List[dict], batch_size: int = 32) -> dict:
    gen = torch.Generator().manual_seed(tu.EVAL_SEED)
    ct_dev = tu.CLAUSE_TYPE_T
    N = len(items)

    root_ok_mat = np.zeros((N, MAX_R), dtype=bool)
    fq_corr_step = np.zeros(MAX_R, dtype=np.int64)
    fq_tot = 0
    cand_corr_step = np.zeros(MAX_R, dtype=np.int64)
    cand_tot = 0
    d6_corr_step = np.zeros(MAX_R, dtype=np.int64)
    d6_tot = 0
    rel_norms = np.zeros(MAX_R, dtype=np.float64)
    n_batches = 0

    for s in range(0, N, batch_size):
        sub = items[s : s + batch_size]
        b = abi.collate(sub, device="cpu", include_targets=False)
        ids = abi.make_ids(b, gen, device="cpu")
        outs, rd = unroll_batch_steps(name, model, b, ids, max_r=MAX_R)
        rel_norms += np.array(rd)
        n_batches += 1

        for r_idx, out in enumerate(outs):
            cl = out["clause"].argmax(-1)
            cl = torch.where(ct_dev[None, None, :] == b["c_type"][..., None], cl, torch.full_like(cl, -1)).numpy()
            pm = out["perm"].argmax(-1).numpy()
            fq = out["fq"].argmax(-1).numpy()

            for loc, it in enumerate(sub):
                gi = s + loc
                C, Q = len(it["c_type"]), len(it["q"])
                yc = it["y_clause"]
                vm = yc >= 0
                cand_ok = ((cl[loc, :C] == yc) | ~vm).all(axis=1)
                fq_ok_vec = (fq[loc, :Q] == it["y_q"])
                pm_ok_vec = (pm[loc, :C] == it["y_perm"])
                root_ok_mat[gi, r_idx] = bool(cand_ok.all() and fq_ok_vec.all() and pm_ok_vec.all())
                fq_corr_step[r_idx] += int(fq_ok_vec.sum())
                cand_corr_step[r_idx] += int(cand_ok.sum())
                if r_idx == 0:
                    fq_tot += Q
                    cand_tot += C
                for k, qm in enumerate(it["q_meta"]):
                    if it["module"] == "B3_DEPTH" and it["query_ids"][k] == "q_target" and int(qm.get("required_depth", 1)) == 6:
                        d6_corr_step[r_idx] += int(fq_ok_vec[k])
                        if r_idx == 0:
                            d6_tot += 1

    # Trajectory dynamics across R=1..12
    ever_ok = root_ok_mat.any(axis=1)
    first_corr = np.where(ever_ok, np.argmax(root_ok_mat, axis=1) + 1, -1)
    # First stable round through horizon R=12
    first_stable = np.full(N, -1, dtype=np.int16)
    regressed_after_first = 0
    for i in range(N):
        if ever_ok[i]:
            fc = first_corr[i] - 1
            if not root_ok_mat[i, fc:].all():
                regressed_after_first += 1
        for r0 in range(MAX_R):
            if root_ok_mat[i, r0:].all():
                first_stable[i] = r0 + 1
                break

    return {
        "n_roots": N,
        "fq_acc_by_r": [round(float(fq_corr_step[r] / fq_tot), 4) for r in range(MAX_R)],
        "cand_exact_by_r": [round(float(cand_corr_step[r] / cand_tot), 4) for r in range(MAX_R)],
        "root_exact_by_r": [round(float(root_ok_mat[:, r].mean()), 4) for r in range(MAX_R)],
        "d6_tgt_by_r": [round(float(d6_corr_step[r] / d6_tot), 4) for r in range(MAX_R)] if d6_tot > 0 else None,
        "rel_latent_delta_by_r": [round(float(x / n_batches), 5) for x in rel_norms],
        "mean_first_correct_r": round(float(first_corr[ever_ok].mean()), 3) if ever_ok.any() else None,
        "mean_first_stable_r": round(float(first_stable[first_stable > 0].mean()), 3) if (first_stable > 0).any() else None,
        "settled_to_r12_frac": round(float((first_stable > 0).mean()), 4),
        "oscillated_or_regressed_frac": round(float(regressed_after_first / N), 4),
        "censored_never_correct_frac": round(float((~ever_ok).mean()), 4),
    }


@torch.no_grad()
def run_shadow_r2_vs_cumulative_r6(models_map: dict, dev_in: List[dict]) -> dict:
    """Compare R=2 immediate seam swap vs cumulative unroll through R=6 on E1 and E4."""
    pairs = _get_b4_counterfactual_pairs(dev_in)
    m_e1 = models_map["e1_tp_to_rgcn"].eval()
    m_e4 = models_map["e4_coupled_recurrent"].eval()
    gen = torch.Generator().manual_seed(tu.EVAL_SEED)

    stats = defaultdict(lambda: [0, 0])
    for rec in pairs:
        it0, it1 = rec["it0"], rec["it1"]
        b0 = abi.collate([it0], device="cpu", include_targets=False)
        b1 = abi.collate([it1], device="cpu", include_targets=False)
        ids = abi.make_ids(b0, gen, device="cpu")
        q_ch_idx = [i0 for i0, _ in rec["q_ch"]]
        q_ch_y1 = [int(it1["y_q"][i1]) for _, i1 in rec["q_ch"]]
        q_un_idx = [i0 for i0, _ in rec["q_un"]]
        tgt_ents = set()
        tgt_pairs = set()
        for i0 in q_ch_idx:
            u = max(0, int(it0["q"][i0, 2]))
            v = int(it0["q"][i0, 3]) if int(it0["q"][i0, 3]) >= 0 else u
            tgt_ents.update([u, v])
            tgt_pairs.update([(u, v), (v, u)])

        # --- E1: intervene at step_idx=1 (R=2) on (h, E) then unroll steps 2..5 (R=3..6) ---
        def _e1_r2(b_c, g_c):
            w_c = m_e1.tp_core.prepare_world(b_c, ids)
            T_r, T_c, M1_u = m_e1.tp_core.compose_rounds(w_c, m_e1.tp_rounds)
            tp_n, tp_e = m_e1._unbind_tp_onto_graph(w_c, T_r, T_c, M1_u, g_c)
            N_c = g_c["n_cur"]
            tp_pad = torch.cat([tp_n, tp_n.new_zeros(1, rl.G_MAX, 67)], dim=1)
            base = torch.cat([m_e1.ent_bias[None].expand(1, N_c, -1), m_e1.gate_bias[None].expand(1, rl.G_MAX, -1)], dim=1)
            h0_c = (base + m_e1.node_in(torch.cat([g_c["nf"], tp_pad], dim=-1))) * g_c["node_mask"][..., None]
            E_c = m_e1.edge_in(torch.cat([g_c["e_ep"], tp_e], dim=-1)) * g_c["pair_mask"][..., None]
            h_c = h0_c
            for si in range(2):
                h_c, E_c = m_e1.layer(h_c, E_c, g_c, h0=h0_c, step_idx=si)
            return h0_c, h_c, E_c

        g0 = rl.build_epistemic_graph(b0)
        g1 = rl.build_epistemic_graph(b1)
        h0_0, h2_0, E2_0 = _e1_r2(b0, g0)
        _, h2_1, E2_1 = _e1_r2(b1, g1)
        h_s, E_s = h2_0.clone(), E2_0.clone()
        for e in tgt_ents:
            h_s[0, e] = h2_1[0, e]
        for u, v in tgt_pairs:
            E_s[0, u, v] = E2_1[0, u, v]
        out_e1_r2 = _eval_e1_from_hE(m_e1, b0, g0, h_s, E_s)["fq"][0].argmax(-1).numpy()
        hc, Ec = h_s, E_s
        for si in range(2, 6):
            hc, Ec = m_e1.layer(hc, Ec, g0, h0=h0_0, step_idx=si)
        out_e1_r6 = _eval_e1_from_hE(m_e1, b0, g0, hc, Ec)["fq"][0].argmax(-1).numpy()

        # --- E4: intervene at R=2 (a) (h, E) only, (b) (T_r, T_c, M1_u) only, (c) BOTH, then unroll steps 2..5 ---
        def _e4_init_and_2(b_c):
            w_c = m_e4.tp_core.prepare_world(b_c, ids)
            g_c = rl.build_epistemic_graph(b_c)
            N_c = g_c["n_cur"]
            D_c = w_c["U"].shape[-1]
            U_c = w_c["U"][:, :N_c]
            dt_c = U_c.dtype
            em_c, pm_c = g_c["ent_mask"][..., None].to(dt_c), g_c["pair_mask"][..., None].to(dt_c)
            rc_m = ((w_c["rel_pos"][:, :N_c, :N_c, tl.CH_CONNECTED] > 0.5).to(dt_c) * g_c["pair_mask"].to(dt_c))[..., None]
            ct_m = ((w_c["rel_pos"][:, :N_c, :N_c, tl.CH_CONTAINS] > 0.5).to(dt_c) * g_c["pair_mask"].to(dt_c))[..., None]
            base = torch.cat([m_e4.ent_bias[None].expand(1, N_c, -1), m_e4.gate_bias[None].expand(1, rl.G_MAX, -1)], dim=1)
            h0_c = (base + m_e4.node_in(g_c["nf"])) * g_c["node_mask"][..., None]
            E_c = m_e4.edge_in(g_c["e_ep"]) * pm_c
            T_r = torch.zeros(1, tl.C_TRANS, D_c, D_c, device=U_c.device, dtype=dt_c)
            T_c = torch.zeros(1, tl.C_TRANS, D_c, D_c, device=U_c.device, dtype=dt_c)
            M1_u = torch.zeros(1, 12, D_c, device=U_c.device, dtype=dt_c)
            h_c = h0_c
            for si in range(2):
                mod_r = 0.5 * torch.tanh(m_e4.rgcn_to_tp_reach(E_c)) * rc_m
                mod_c = 0.5 * torch.tanh(m_e4.rgcn_to_tp_cont(E_c)) * ct_m
                E_rs = w_c["E_reach_base"] + torch.einsum("bid,bijc,bje->bcde", U_c, mod_r, U_c)
                E_cs = w_c["E_cont"] + torch.einsum("bid,bijc,bje->bcde", U_c, mod_c, U_c)
                T_r, T_c, M1_u = m_e4.tp_core.step_compose(w_c, T_r, T_c, M1_u, E_reach_override=E_rs, E_cont_override=E_cs)
                s_r = torch.einsum("bid,bcde,bje->bijc", U_c, T_r, U_c) * pm_c
                s_c = torch.einsum("bid,bcde,bje->bijc", U_c, T_c, U_c) * pm_c
                u_up = torch.einsum("bnd,bkd->bnk", U_c, torch.cat([w_c["M1_up_has_rule"], M1_u], dim=1))
                tp_h = m_e4.tp_to_h(torch.cat([u_up, s_r.max(dim=2).values, s_c.max(dim=2).values], dim=-1)) * em_c
                tp_e = m_e4.tp_to_e(torch.cat([s_r, s_c], dim=-1)) * pm_c
                gh = torch.sigmoid(m_e4.h_couple_gate(torch.cat([h_c[:, :N_c], tp_h], dim=-1)))
                h_c = torch.cat([h_c[:, :N_c] + gh * tp_h, h_c[:, N_c:]], dim=1) * g_c["node_mask"][..., None]
                ge = torch.sigmoid(m_e4.e_couple_gate(torch.cat([E_c, tp_e], dim=-1)))
                E_c = (E_c + ge * tp_e) * pm_c
                h_c, E_c = m_e4.layer(h_c, E_c, g_c, h0=h0_c, step_idx=si)
            return w_c, g_c, h0_c, h_c, E_c, T_r, T_c, M1_u, U_c, em_c, pm_c, rc_m, ct_m

        w0, g0_4, h0_4, h2_4, E2_4, Tr0, Tc0, M1_0, U_c, em_c, pm_c, rc_m, ct_m = _e4_init_and_2(b0)
        _, _, _, h2_4_1, E2_4_1, Tr1, Tc1, M1_1, *_ = _e4_init_and_2(b1)
        N_c = g0_4["n_cur"]

        def _e4_eval_from_state(h_cur, E_cur, Tr_cur, Tc_cur, M1_cur):
            Eg = torch.einsum("bgs,bgd,bge->bsde", g0_4["rel"][:, N_c:, :N_c, rl.CH_EP["GS"]], g0_4["rel"][:, N_c:, :N_c, rl.CH_EP["GD"]], m_e4.e_gate_out(h_cur[:, N_c:]))
            ws = {"w": w0, "T_reach": Tr_cur, "T_cont": Tc_cur, "M1_up": M1_cur, "h": h_cur, "E": E_cur, "E_gate": Eg, "g": g0_4}
            return m_e4.heads(m_e4.query_candidates(b0, ws), m_e4.query_fact_queries(b0, ws))["fq"][0].argmax(-1).numpy()

        def _e4_unroll_from_2(h_cur, E_cur, Tr_cur, Tc_cur, M1_cur):
            for si in range(2, 6):
                mod_r = 0.5 * torch.tanh(m_e4.rgcn_to_tp_reach(E_cur)) * rc_m
                mod_c = 0.5 * torch.tanh(m_e4.rgcn_to_tp_cont(E_cur)) * ct_m
                E_rs = w0["E_reach_base"] + torch.einsum("bid,bijc,bje->bcde", U_c, mod_r, U_c)
                E_cs = w0["E_cont"] + torch.einsum("bid,bijc,bje->bcde", U_c, mod_c, U_c)
                Tr_cur, Tc_cur, M1_cur = m_e4.tp_core.step_compose(w0, Tr_cur, Tc_cur, M1_cur, E_reach_override=E_rs, E_cont_override=E_cs)
                s_r = torch.einsum("bid,bcde,bje->bijc", U_c, Tr_cur, U_c) * pm_c
                s_c = torch.einsum("bid,bcde,bje->bijc", U_c, Tc_cur, U_c) * pm_c
                u_up = torch.einsum("bnd,bkd->bnk", U_c, torch.cat([w0["M1_up_has_rule"], M1_cur], dim=1))
                tp_h = m_e4.tp_to_h(torch.cat([u_up, s_r.max(dim=2).values, s_c.max(dim=2).values], dim=-1)) * em_c
                tp_e = m_e4.tp_to_e(torch.cat([s_r, s_c], dim=-1)) * pm_c
                gh = torch.sigmoid(m_e4.h_couple_gate(torch.cat([h_cur[:, :N_c], tp_h], dim=-1)))
                h_cur = torch.cat([h_cur[:, :N_c] + gh * tp_h, h_cur[:, N_c:]], dim=1) * g0_4["node_mask"][..., None]
                ge = torch.sigmoid(m_e4.e_couple_gate(torch.cat([E_cur, tp_e], dim=-1)))
                E_cur = (E_cur + ge * tp_e) * pm_c
                h_cur, E_cur = m_e4.layer(h_cur, E_cur, g0_4, h0=h0_4, step_idx=si)
            return h_cur, E_cur, Tr_cur, Tc_cur, M1_cur

        # (a) E4 (h,E) only swap at R=2
        h_a, E_a = h2_4.clone(), E2_4.clone()
        for e in tgt_ents:
            h_a[0, e] = h2_4_1[0, e]
        for u, v in tgt_pairs:
            E_a[0, u, v] = E2_4_1[0, u, v]
        out_e4_hE_r2 = _e4_eval_from_state(h_a, E_a, Tr0, Tc0, M1_0)
        ha6, Ea6, Tra6, Tca6, M1a6 = _e4_unroll_from_2(h_a, E_a, Tr0.clone(), Tc0.clone(), M1_0.clone())
        out_e4_hE_r6 = _e4_eval_from_state(ha6, Ea6, Tra6, Tca6, M1a6)

        # (b) E4 (h,E) + (T_reach, T_cont, M1_up) BOTH swapped at R=2
        out_e4_both_r2 = _e4_eval_from_state(h_a, E_a, Tr1, Tc1, M1_1)
        hb6, Eb6, Trb6, Tcb6, M1b6 = _e4_unroll_from_2(h_a.clone(), E_a.clone(), Tr1.clone(), Tc1.clone(), M1_1.clone())
        out_e4_both_r6 = _e4_eval_from_state(hb6, Eb6, Trb6, Tcb6, M1b6)

        for key, pred in [
            ("e1_r2_local", out_e1_r2),
            ("e1_r6_after_r2_patch", out_e1_r6),
            ("e4_hE_r2_local", out_e4_hE_r2),
            ("e4_hE_r6_after_r2_patch", out_e4_hE_r6),
            ("e4_both_r2_local", out_e4_both_r2),
            ("e4_both_r6_after_r2_patch", out_e4_both_r6),
        ]:
            for qi, y1 in zip(q_ch_idx, q_ch_y1):
                stats[f"{key}__tgt_y1"][0] += int(pred[qi] == y1)
                stats[f"{key}__tgt_y1"][1] += 1
            for qi in q_un_idx:
                stats[f"{key}__prot_q"][0] += int(pred[qi] == int(it0["y_q"][qi]))
                stats[f"{key}__prot_q"][1] += 1

    out = {k: round(v[0] / v[1], 4) for k, v in sorted(stats.items())}
    print(f"[Exp04 Shadow R2->R6] {out}", flush=True)
    return out


@torch.no_grad()
def run_semantic_noop_checks(models_map: dict, dev_in: List[dict]) -> dict:
    """Verify operational & branch integrity under 5 semantic no-op perturbations on DEV_IN[:64]."""
    sub = dev_in[:64]
    gen_seed = tu.EVAL_SEED
    targets = ("e1_tp_to_rgcn", "e4_coupled_recurrent", "rgcn_v3", "tp_v3")
    rng = np.random.default_rng(2026)

    out = {}
    for m_name in targets:
        m = models_map[m_name].eval()
        # 1. Repeated query append [q, q[0:1]]
        diffs_rep_q = []
        diffs_cand_perm = []
        diffs_tok_dup = []
        diffs_irrel_ent = []
        for it in sub:
            b0 = abi.collate([it], device="cpu", include_targets=False)
            ids0 = abi.make_ids(b0, torch.Generator().manual_seed(gen_seed + len(diffs_rep_q)), device="cpu")
            o0 = m(b0, ids0)
            Q = len(it["q"])
            C = len(it["c_type"])

            # 1) Repeated query
            it_rq = copy.deepcopy(it)
            it_rq["q"] = np.concatenate([it["q"], it["q"][:1]], axis=0)
            b_rq = abi.collate([it_rq], device="cpu", include_targets=False)
            o_rq = m(b_rq, ids0)
            diffs_rep_q.append(float((o_rq["fq"][0, :Q] - o0["fq"][0, :Q]).abs().max().item()))

            # 2) Candidate permutation
            perm_c = rng.permutation(C)
            it_cp = copy.deepcopy(it)
            it_cp["c_type"] = it["c_type"][perm_c]
            it_cp["c_role"] = it["c_role"][perm_c]
            it_cp["c_ent"] = it["c_ent"][perm_c]
            b_cp = abi.collate([it_cp], device="cpu", include_targets=False)
            o_cp = m(b_cp, ids0)
            inv_c = np.argsort(perm_c)
            diffs_cand_perm.append(max(
                float((o_cp["fq"] - o0["fq"]).abs().max().item()),
                float((o_cp["clause"][0, inv_c] - o0["clause"][0]).abs().max().item()),
            ))

            # 3) Token permutation + duplicate FACT token re-insertion
            facts_idx = np.where(it["tok"][:, 0] == abi.KIND_INDEX["FACT"])[0]
            it_td = copy.deepcopy(it)
            tok_new = np.concatenate([it["tok"], it["tok"][facts_idx[:1]]], axis=0) if len(facts_idx) else it["tok"]
            tok_new = tok_new[rng.permutation(len(tok_new))]
            it_td["tok"] = tok_new
            b_td = abi.collate([it_td], device="cpu", include_targets=False)
            o_td = m(b_td, ids0)
            diffs_tok_dup.append(float((o_td["fq"] - o0["fq"]).abs().max().item()))

            # 4) Unrelated isolated entity + FACT observation injected
            if it["n_ent"] < abi.MAX_ENT:
                new_e = it["n_ent"]
                it_ie = copy.deepcopy(it)
                it_ie["n_ent"] = new_e + 1
                extra_tok = np.array([[abi.KIND_INDEX["FACT"], abi.PRED_INDEX["AT_LOC"], 0, abi.POL_POS, new_e, -1, -1, 0.0, 0.0]], dtype=np.float32)
                it_ie["tok"] = np.concatenate([it["tok"], extra_tok], axis=0)
                b_ie = abi.collate([it_ie], device="cpu", include_targets=False)
                o_ie = m(b_ie, ids0)
                diffs_irrel_ent.append(float((o_ie["fq"] - o0["fq"]).abs().max().item()))

        # 5) Independent branch execution isolation check
        b_a = abi.collate([sub[0]], device="cpu", include_targets=False)
        b_b = abi.collate([sub[1]], device="cpu", include_targets=False)
        id_a = abi.make_ids(b_a, torch.Generator().manual_seed(9001), device="cpu")
        id_b = abi.make_ids(b_b, torch.Generator().manual_seed(9002), device="cpu")
        o_b1 = m(b_b, id_b)["fq"].clone()
        _ = m(b_a, id_a)
        o_b2 = m(b_b, id_b)["fq"].clone()
        branch_diff = float((o_b2 - o_b1).abs().max().item())

        out[m_name] = {
            "repeated_query_max_diff": round(max(diffs_rep_q), 6),
            "cand_perm_equiv_max_diff": round(max(diffs_cand_perm), 6),
            "tok_perm_dup_fact_max_diff": round(max(diffs_tok_dup), 6),
            "unrelated_entity_max_diff": round(max(diffs_irrel_ent), 6) if diffs_irrel_ent else None,
            "branch_isolation_max_diff": round(branch_diff, 8),
        }
        print(f"[Exp04 NoOp] {m_name:22s} {out[m_name]}", flush=True)
    return out


def write_trajectory_atlas_md(data: dict) -> str:
    lines = [
        "# COMPUTATIONAL-TRAJECTORY-ATLAS · `CLAUDIA-GF-A01`",
        "",
        f"**Generated UTC:** {data['generated_utc']}  ",
        "**Horizon Studied:** `R = 1..12` incremental unroll (`R=1..6` trained band -> `R=7..12` stress extrapolation) across `DEV_IN` (balanced `256` roots), `DEV_EXTRAP_DEPTH` (`256`), and `DEV_EXTRAP_SIZE` (`256`).",
        "",
        "---",
        "",
        "## 1. Recurrent Unroll Convergence & Settling (`DEV_EXTRAP_DEPTH`, `d=1..6`)",
        "",
        "| Model | `R=1 root` | `R=2 root` | `R=4 root` | `R=6 root` | `R=8 root` | `R=12 root` | `d6 R=4->6->12` | `Mean 1stCorr` | `Mean 1stStable` | `Settled@12` | `Osc/Regress` |",
        "|---|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|---:|",
    ]
    for m_name, sp_d in data["trajectories"].items():
        d = sp_d["DEV_EXTRAP_DEPTH"]
        rb = d["root_exact_by_r"]
        d6 = d["d6_tgt_by_r"]
        fc = "—" if d["mean_first_correct_r"] is None else f"{d['mean_first_correct_r']:.2f}"
        fs = "—" if d["mean_first_stable_r"] is None else f"{d['mean_first_stable_r']:.2f}"
        lines.append(
            f"| `{m_name}` | {rb[0]:.4f} | {rb[1]:.4f} | {rb[3]:.4f} | {rb[5]:.4f} | {rb[7]:.4f} | {rb[11]:.4f} | "
            f"`{d6[3]:.3f}->{d6[5]:.3f}->{d6[11]:.3f}` | {fc} | {fs} | {d['settled_to_r12_frac']:.4f} | {d['oscillated_or_regressed_frac']:.4f} |"
        )

    lines += [
        "",
        "## 2. `DEV_IN` (`256`) & `DEV_EXTRAP_SIZE` (`256`) Trajectory Stability (`R=2 -> R=6 -> R=12`)",
        "",
        "| Model | `DEV_IN R2->R6->R12` | `DEV_IN Osc/Reg` | `DEV_IN RelΔ (R2->R6->R12)` | `SIZE R2->R6->R12` | `SIZE Osc/Reg` | `SIZE Settled@12` |",
        "|---|---|---:|---|---|---:|---:|",
    ]
    for m_name, sp_d in data["trajectories"].items():
        di = sp_d["DEV_IN"]
        si = sp_d["DEV_EXTRAP_SIZE"]
        di_d = di["rel_latent_delta_by_r"]
        lines.append(
            f"| `{m_name}` | `{di['root_exact_by_r'][1]:.3f}->{di['root_exact_by_r'][5]:.3f}->{di['root_exact_by_r'][11]:.3f}` | {di['oscillated_or_regressed_frac']:.4f} | "
            f"`{di_d[1]:.4f}->{di_d[5]:.4f}->{di_d[11]:.4f}` | "
            f"`{si['root_exact_by_r'][1]:.3f}->{si['root_exact_by_r'][5]:.3f}->{si['root_exact_by_r'][11]:.3f}` | "
            f"{si['oscillated_or_regressed_frac']:.4f} | {si['settled_to_r12_frac']:.4f} |"
        )

    lines += [
        "",
        "---",
        "",
        "## 3. Event-Local Shadow (`R=2`) vs Cumulative Unroll (`R=6`) on `B4_REVISION` Counterfactuals",
        "",
        "| Trajectory Arm | Target Match Counterfactual `y1` | Protected Query Acc |",
        "|---|---:|---:|",
    ]
    sh = data["shadow_r2_vs_r6"]
    for prefix in ("e1_r2_local", "e1_r6_after_r2_patch", "e4_hE_r2_local", "e4_hE_r6_after_r2_patch", "e4_both_r2_local", "e4_both_r6_after_r2_patch"):
        lines.append(f"| `{prefix}` | {sh[f'{prefix}__tgt_y1']:.4f} | {sh[f'{prefix}__prot_q']:.4f} |")

    lines += [
        "",
        "---",
        "",
        "## 4. Semantic No-Op & Branch Integrity (`DEV_IN[:64]` Max Logit Diff)",
        "",
        "| Model | Repeated Query | Cand Perm Equiv | Tok Perm + Dup Fact | Unrelated Entity Injected | Branch Isolation |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for m_name, nv in data["semantic_noops"].items():
        lines.append(
            f"| `{m_name}` | {nv['repeated_query_max_diff']:.6f} | {nv['cand_perm_equiv_max_diff']:.6f} | "
            f"{nv['tok_perm_dup_fact_max_diff']:.6f} | {nv['unrelated_entity_max_diff']:.6f} | {nv['branch_isolation_max_diff']:.8f} |"
        )
    lines.append("")
    return "\n".join(lines)


def main():
    with rg.ResourceTelemetry(stage="Expedition_04", task="exp04_trajectories") as tel:
        dev_in = curr.load_split("DEV_IN")
        dev_depth = curr.load_split("DEV_EXTRAP_DEPTH")
        dev_size = curr.load_split("DEV_EXTRAP_SIZE")

        # Balanced 256 roots from DEV_IN (64 per module B1..B4)
        by_mod = defaultdict(list)
        for it in dev_in:
            by_mod[it["module"]].append(it)
        dev_in_256 = []
        for mod in sorted(by_mod):
            dev_in_256.extend(by_mod[mod][:64])

        models_map = {}
        for name, p in RECURRENT_MODELS:
            ck = safe_load_checkpoint(p)
            m = _build_gf_model(name).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            models_map[name] = m

        verify_step_equivalence(models_map, dev_in_256)

        trajectories = {}
        for name, _ in RECURRENT_MODELS:
            m = models_map[name]
            trajectories[name] = {
                "DEV_IN": compute_split_trajectories(name, m, dev_in_256, batch_size=32),
                "DEV_EXTRAP_DEPTH": compute_split_trajectories(name, m, dev_depth, batch_size=32),
                "DEV_EXTRAP_SIZE": compute_split_trajectories(name, m, dev_size, batch_size=32),
            }
            d = trajectories[name]["DEV_EXTRAP_DEPTH"]
            print(f"[Exp04 Traj {name:20s}] DEPTH root R1={d['root_exact_by_r'][0]:.3f} R6={d['root_exact_by_r'][5]:.3f} R12={d['root_exact_by_r'][11]:.3f} osc={d['oscillated_or_regressed_frac']:.4f}", flush=True)

        shadow_res = run_shadow_r2_vs_cumulative_r6(models_map, dev_in)
        noop_res = run_semantic_noop_checks(models_map, dev_in)

        gen_utc = dt.datetime.now(dt.timezone.utc).isoformat()
        payload = {
            "schema": "claudia_gf_a01.trajectories.v1",
            "generated_utc": gen_utc,
            "max_r": MAX_R,
            "trajectories": trajectories,
            "shadow_r2_vs_r6": shadow_res,
            "semantic_noops": noop_res,
        }
        traj_dir = rg.A01_RUNS / "trajectories"
        traj_dir.mkdir(parents=True, exist_ok=True)
        (traj_dir / "trajectories_results.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
        (rg.A01_ROOT / "COMPUTATIONAL-TRAJECTORY-ATLAS.md").write_text(write_trajectory_atlas_md(payload), encoding="utf-8")

        rg.append_jsonl(
            rg.A01_ROOT / "EXPOSURE-LEDGER.jsonl",
            {
                "timestamp_utc": gen_utc,
                "stage": "Expedition_04",
                "task": "recurrent_trajectories_shadow_and_noops",
                "splits_accessed": ["gf_curriculum:DEV_IN (256 balanced + B4 pairs)", "gf_curriculum:DEV_EXTRAP_DEPTH (256)", "gf_curriculum:DEV_EXTRAP_SIZE (256)"],
                "models_evaluated": [n for n, _ in RECURRENT_MODELS],
                "mode": "READ_ONLY_UNROLL_INTERVENTION_CHECK",
            },
        )
        rg.append_jsonl(
            rg.A01_ROOT / "DEVELOPMENT-ITERATIONS.jsonl",
            {
                "iteration": 4,
                "stage": "Expedition_04",
                "event": "trajectories_complete",
                "timestamp_utc": gen_utc,
                "details": "Verified R=1..12 trajectories across 8 recurrent models, E1/E4 R=2 shadow vs R=6 cumulative unroll, and 5 semantic no-op integrity checks.",
            },
        )


if __name__ == "__main__":
    main()
