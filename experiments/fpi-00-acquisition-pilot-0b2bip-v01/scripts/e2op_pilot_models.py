"""
FPI-00 Stage 0B.2B-I-P · Fresh E2-OP Matched Pilot Models (`P0` Matched Fixed-P &
`P1` PlasticCTM FastP T4 W64), Exact Stage 0B.1 Normalized Delta Update Law Preservation
(`ETA_0_DEFAULT = 0.35` verified from `fpi_0b1_models.py`), Single-Query Independent Forks,
Causal Interventions (`CI-A / CI-B / CI-C`), and Serial Strict Parity Wrapper.

STRICT BOUNDARIES:
- ZERO historical E2-T / Stage 0B.1 `.pt` weights loaded or modified!
- Preserves exact Stage 0B.1 update equations (`ETA_0_DEFAULT=0.35`, `LAMBDA_P=0.02`,
  `Z_MIN_RAW=0.25`, `Z_SKIP_TOL=1e-4`, `E_MAX=4.0`, `P_MAX=4.0`, `EPS=1e-4`).
- Support predictions locked BEFORE authoritative feedback delivery.
- ALL query steps strictly withhold feedback, bypass P updates, and bypass P decay.
- Only context block 0 is used initially (`ctx_id=0`); block 1 remains bit-identical 0.0!
"""
from __future__ import annotations

import hashlib
import math
import os
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_PILOT_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_PILOT_DIR.parent.parent
EXP_0B1_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts"
EXP_0B2A_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"

sys.path.insert(0, str(EXP_0B1_SCRIPTS))
sys.path.insert(0, str(EXP_0B2A_SCRIPTS))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0b1_models import PlasticCTMFastPW64, tensor_bytes_sha256  # noqa: E402
from fpi_0b1_full_models import UnifiedCMMCtrlW64  # noqa: E402
from fpi_0b2a_models import compute_spectrum_metrics_per_block, model_state_sha256  # noqa: E402
from e2op_pilot_env import (  # noqa: E402
    encode_e2op_event,
    encode_e2op_fb,
    public_addr_idx,
)


# Exact inherited hyperconstants check (no silent changes!)
INHERITED_UPDATE_CONSTANTS = {
    "Z_MIN_RAW": 0.25,
    "Z_SKIP_TOL": 1e-4,
    "LAMBDA_P": 0.02,
    "ETA_0_DEFAULT": 0.35,   # Verified from fpi_0b1_models.py line 104 (replaces erroneous 0.90 typo in 0B.2B-I markdown!)
    "E_MAX": 4.0,
    "P_MAX": 4.0,
    "EPS": 1e-4,
}


def verify_parent_constants_unchanged() -> Dict[str, Any]:
    diffs = {}
    for k, exp_val in INHERITED_UPDATE_CONSTANTS.items():
        actual = float(getattr(PlasticCTMFastPW64, k))
        diffs[k] = {"expected_0b1_code": exp_val, "actual": actual, "exact_match": (actual == exp_val)}
        assert actual == exp_val, f"Update constant mismatch on {k}: {actual} != {exp_val}"
    return diffs


def instantiate_fresh_e2op_model(arch: str, seed: int) -> nn.Module:
    """Instantiate fresh E2-OP W64 architecture from scratch (zero Stage 0B.1 weights!)."""
    if arch == "P0_MatchedFixedP_W64":
        return UnifiedCMMCtrlW64(width=64, T_within=4, use_M=True, use_fixed_P=True, seed=seed)
    if arch == "P1_PlasticCTM_FastP_T4_W64":
        return PlasticCTMFastPW64(width=64, T_within=4, seed=seed)
    raise ValueError(f"Unauthorized pilot architecture: {arch}")


def full_parameter_and_state_census(arch: str, mod: nn.Module) -> Dict[str, int]:
    fixed = sum(int(p.numel()) for p in mod.parameters())
    h_elems = 64
    m_payload = 64
    m_meta = 32
    if arch == "P1_PlasticCTM_FastP_T4_W64":
        alloc_p, active_p, inactive_p = 512, 256, 256
    else:
        alloc_p, active_p, inactive_p = 0, 0, 0
    return {
        "fixed_learnable_params": fixed,
        "fixed_learnable_bytes": fixed * 4,
        "mutable_h_floats": h_elems,
        "mutable_h_bytes": h_elems * 4,
        "allocated_M_floats": m_payload + m_meta,
        "allocated_M_bytes": (m_payload + m_meta) * 4,
        "allocated_P_floats": alloc_p,
        "active_P_floats_ctx0": active_p,
        "inactive_P_floats_ctx1": inactive_p,
        "allocated_P_bytes": alloc_p * 4,
        "total_runtime_state_floats": h_elems + m_payload + m_meta + alloc_p,
        "total_params_plus_state_floats": fixed + h_elems + m_payload + m_meta + alloc_p,
    }


def pack_e2op_batch(
    episodes: Sequence[Dict[str, Any]],
    *,
    withhold_support_labels: bool = False,
    no_support_query_only: bool = False,
    use_alt_support: bool = False,
) -> Dict[str, Any]:
    """
    Pack homogeneous-length E2-OP episodes [N, T_ep, ...] cleanly using ONLY public signals.
    No hidden rule indices or query targets enter forward inputs X / FB!
    """
    N = len(episodes)
    k_supp = 0 if no_support_query_only else int(episodes[0]["k_supp"])
    k_qry = int(episodes[0]["k_qry"] if "k_qry" in episodes[0] else len(episodes[0]["qry_pts"]))
    T = k_supp + k_qry

    X_obs = np.zeros((N, T, 32), dtype=np.float32)
    Addr_idx = np.zeros((N, T), dtype=np.int64)
    Ctx_idx = np.zeros((N, T), dtype=np.int64)  # All 0 initially
    Is_query = np.zeros((N, T), dtype=np.bool_)

    FB_mask = np.zeros((N, T), dtype=np.bool_)
    FB_vec = np.zeros((N, T, 20), dtype=np.float32)
    FB_y = np.zeros((N, T), dtype=np.int64)

    Y_qry = np.zeros((N, k_qry), dtype=np.int64)
    for bi, ep in enumerate(episodes):
        assert (0 if no_support_query_only else int(ep["k_supp"])) == k_supp
        if not no_support_query_only:
            supp_seq = ep["supp_alt"] if use_alt_support else ep.get("supp_xy", ep.get("supp_orig"))
            for t, (sx, sy) in enumerate(supp_seq):
                X_obs[bi, t] = encode_e2op_event(sx, is_query=False, ctx_id=0)
                Addr_idx[bi, t] = public_addr_idx(sx)
                if not withhold_support_labels:
                    FB_mask[bi, t] = True
                    FB_vec[bi, t] = encode_e2op_fb(sx, int(sy), ctx_id=0)
                    FB_y[bi, t] = int(sy)
        q_pts = ep["qry_pts"]
        q_tgts = ep["q_alt"] if use_alt_support else ep.get("qry_tgts", ep.get("q_orig"))
        for qi, qx in enumerate(q_pts):
            t = k_supp + qi
            X_obs[bi, t] = encode_e2op_event(qx, is_query=True, ctx_id=0)
            Addr_idx[bi, t] = public_addr_idx(qx)
            Is_query[bi, t] = True
            Y_qry[bi, qi] = int(q_tgts[qi])

    return {
        "N": N,
        "k_supp": k_supp,
        "k_qry": k_qry,
        "T": T,
        "X_obs": torch.from_numpy(X_obs),
        "Addr_idx": torch.from_numpy(Addr_idx),
        "Ctx_idx": torch.from_numpy(Ctx_idx),
        "Is_query": torch.from_numpy(Is_query),
        "FB_mask": torch.from_numpy(FB_mask),
        "FB_vec": torch.from_numpy(FB_vec),
        "FB_y": torch.from_numpy(FB_y),
        "Y_qry": torch.from_numpy(Y_qry),
    }


def forward_e2op_batch(
    arch: str,
    mod: nn.Module,
    batch: Dict[str, Any],
    *,
    eta_0: float = INHERITED_UPDATE_CONSTANTS["ETA_0_DEFAULT"],
    detach_P_grad: bool = False,
    post_support_zeroP: bool = False,
    zeroP_throughout: bool = False,
    independent_query_forks: bool = False,
    collect_telemetry: bool = False,
    record_span_world: Optional[int] = None,
) -> Dict[str, Any]:
    """
    Differentiable / Eval batched forward pass strictly implementing:
      - Exact Stage 0B.1 M + h + P dynamics on support steps (with synchronous immediate feedback AFTER predict)
      - P_blocks[:, 1] (ctx 1) strictly untouched 0.0
      - ALL P updates, P decay, and authoritative feedback STRICTLY DISABLED during query steps!
      - Clean support for `post_support_zeroP` (CI-B), `zeroP_throughout` (CI-C),
        `detach_P_grad` (Gate 04), and `independent_query_forks` (single-query forks from cloned support-end state).
    """
    N = int(batch["N"])
    k_supp = int(batch["k_supp"])
    k_qry = int(batch["k_qry"])
    T = int(batch["T"])
    X_obs = batch["X_obs"]
    Addr_idx = batch["Addr_idx"]
    Ctx_idx = batch["Ctx_idx"]
    FB_mask = batch["FB_mask"]
    FB_vec = batch["FB_vec"]
    FB_y = batch["FB_y"]

    b_arange = torch.arange(N, dtype=torch.long)
    w = mod.width
    h = torch.zeros(N, w, dtype=torch.float32)
    M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
    M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)

    is_plastic = (arch == "P1_PlasticCTM_FastP_T4_W64")
    P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)

    telem: Dict[str, Any] = {
        "updates": 0, "skipped_small_or_nonfinite": 0, "clip_hits": 0,
        "max_contraction_identity_err": 0.0, "z_norms": [], "e_norms": [],
        "delta_P_norms": [], "P_norms_after": [], "g_upd_vals": [],
        "cos_align": [],
    }
    prev_dP = torch.zeros(N, 2, 16, 16, dtype=torch.float32)
    has_prev = np.zeros(N, dtype=np.bool_)
    span_Z: List[np.ndarray] = []
    span_E: List[np.ndarray] = []

    def _step_infer(x_t: torch.Tensor, addr_t: torch.Tensor, ctx_t: torch.Tensor, h_in: torch.Tensor, Mp: torch.Tensor, Mm: torch.Tensor, Pb: torch.Tensor):
        if is_plastic:
            obs_v = mod.m_write_obs(torch.cat([h_in, x_t], dim=-1))
            Mp2, Mm2 = mod.write_M_slot(Mp, Mm, addr_t, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
            lg, h_out, z_t, z_n, _ = mod.infer_step(x_t, addr_t, ctx_t, h_in, Mp2, Pb)
            return lg, h_out, z_t, Mp2, Mm2
        else:
            # P0_MatchedFixedP_W64 exact UnifiedCMMCtrlW64 step logic
            obs_v = torch.tanh(mod.m_write_obs(torch.cat([h_in, x_t], dim=-1)))
            Mp2 = Mp.clone()
            Mp2[b_arange, addr_t] = 0.5 * Mp2[b_arange, addr_t] + 0.5 * obs_v
            m_q = Mp2[b_arange, addr_t]
            h_cur = h_in
            for _ in range(mod.T_within):
                z_raw = torch.tanh(mod.proj_z(torch.cat([h_cur, x_t, m_q], dim=-1)))
                z_norm = torch.sqrt(torch.sum(z_raw * z_raw, dim=-1, keepdim=True) + 1e-12)
                z_t = z_raw / torch.clamp(z_norm, min=0.25)
                u_p = torch.bmm(mod.fixed_P[ctx_t], z_t.unsqueeze(-1)).squeeze(-1)
                h_cur = mod.gru_obs(torch.cat([x_t, m_q, u_p], dim=-1), h_cur)
            lg = mod.out_head(torch.cat([h_cur, x_t, m_q], dim=-1))
            return lg, h_cur, z_t, Mp2, Mm

    supp_logits = []
    # Phase A: Support Steps (t = 0 .. k_supp - 1)
    eff_eta = 0.0 if zeroP_throughout else float(eta_0)
    for t in range(k_supp):
        x_t = X_obs[:, t, :]
        addr_t = Addr_idx[:, t]
        ctx_t = Ctx_idx[:, t]
        lg, h, z_src, M_payload, M_meta = _step_infer(x_t, addr_t, ctx_t, h, M_payload, M_meta, P_blocks)
        supp_logits.append(lg)
        p_src = torch.softmax(lg, dim=-1)

        fb_m = FB_mask[:, t]
        if bool(fb_m.any()):
            fbv = FB_vec[:, t, :]
            if is_plastic:
                fb_v = mod.m_write_fb(torch.cat([h, fbv], dim=-1))
                src_t = torch.full((N,), t, dtype=torch.long)
                M_payload, M_meta = mod.write_M_slot(M_payload, M_meta, addr_t, fb_m, fb_v, is_fb=True, src_tick=src_t)
                h = torch.where(fb_m.unsqueeze(-1), mod.gru_fb(fbv, h), h)
                if eff_eta != 0.0:
                    # Capture g_upd & Z/E span when collecting telemetry
                    if collect_telemetry:
                        with torch.no_grad():
                            oh = torch.zeros(N, 3, dtype=torch.float32)
                            oh.scatter_(1, FB_y[:, t].unsqueeze(-1), 1.0)
                            de = oh - p_src
                            conf = torch.max(p_src, dim=-1).values.unsqueeze(-1)
                            gi = torch.cat([torch.abs(de), conf, torch.ones(N, 1)], dim=-1)
                            gu = torch.sigmoid(mod.w_g(gi)).squeeze(-1)
                            telem["g_upd_vals"].extend(gu[fb_m].tolist())
                            if record_span_world is not None and bool(fb_m[record_span_world]):
                                wi = int(record_span_world)
                                span_Z.append(z_src[wi].detach().cpu().numpy().copy())
                                eraw = 2.0 * torch.tanh(mod.w_e(de[wi : wi + 1]))
                                enorm = torch.sqrt(torch.sum(eraw * eraw, dim=-1, keepdim=True) + 1e-12)
                                ep = (eraw / torch.clamp(enorm / mod.E_MAX, min=1.0)).squeeze(0).detach().cpu().numpy().copy()
                                span_E.append(ep)
                    P_next = mod.apply_P_delta_update(
                        P_blocks, ctx_t, fb_m, z_src, p_src, FB_y[:, t],
                        torch.ones(N, dtype=torch.float32),
                        eta_0=eff_eta,
                        frozen_P=False,
                        detach_P_grad=detach_P_grad,
                        telemetry_out=(telem if collect_telemetry else None),
                    )
                    if collect_telemetry:
                        with torch.no_grad():
                            dP = P_next - P_blocks
                            for bi in range(N):
                                cur = dP[bi, 0]
                                nc = float(torch.linalg.norm(cur).item())
                                if has_prev[bi] and nc > 1e-8:
                                    npv = float(torch.linalg.norm(prev_dP[bi, 0]).item())
                                    if npv > 1e-8:
                                        telem["cos_align"].append(float((cur * prev_dP[bi, 0]).sum().item() / (nc * npv)))
                                prev_dP[bi, 0] = cur
                                has_prev[bi] = True
                    P_blocks = P_next
            else:
                # P0 exact M + h feedback write
                fb_v = torch.tanh(mod.m_write_fb(torch.cat([h, fbv], dim=-1)))
                new_M = M_payload.clone()
                idx_fb = torch.nonzero(fb_m, as_tuple=False).squeeze(-1)
                new_M[idx_fb, addr_t[idx_fb]] = fb_v[idx_fb]
                M_payload = new_M
                h_fb = mod.gru_fb(fbv, h)
                h = torch.where(fb_m.unsqueeze(-1), h_fb, h)

    # Support/Query boundary snapshot
    P_supp_end = P_blocks.clone()
    h_supp_end = h.clone()
    M_supp_end = M_payload.clone()

    if is_plastic and post_support_zeroP:
        P_blocks = torch.zeros_like(P_blocks)

    # Verify inactive ctx=1 block stayed bit-identical zero
    inactive_max = float(torch.max(torch.abs(P_blocks[:, 1])).item()) if is_plastic else 0.0
    assert inactive_max == 0.0, f"Inactive P block 1 was modified! max={inactive_max}"

    # Phase B: Query Steps (t = k_supp .. T - 1) — ZERO feedback, ZERO P update, ZERO P decay!
    qry_logits = []
    if independent_query_forks:
        for qi in range(k_qry):
            t = k_supp + qi
            lg_q, _, _, _, _ = _step_infer(
                X_obs[:, t, :], Addr_idx[:, t], Ctx_idx[:, t],
                h_supp_end.clone(), M_supp_end.clone(), M_meta.clone(), P_blocks.clone(),
            )
            qry_logits.append(lg_q)
    else:
        for qi in range(k_qry):
            t = k_supp + qi
            lg_q, h, _, M_payload, M_meta = _step_infer(
                X_obs[:, t, :], Addr_idx[:, t], Ctx_idx[:, t], h, M_payload, M_meta, P_blocks
            )
            qry_logits.append(lg_q)

    qry_logits_t = torch.stack(qry_logits, dim=1)  # [N, k_qry, 3]
    loss = nn.CrossEntropyLoss()(qry_logits_t.reshape(-1, 3), batch["Y_qry"].reshape(-1))

    # Assert P_blocks was bitwise frozen across entire query phase!
    if is_plastic and not post_support_zeroP:
        assert torch.equal(P_blocks, P_supp_end), "P mutated or decayed during query phase!"

    out: Dict[str, Any] = {
        "loss": loss,
        "qry_logits": qry_logits_t,
        "qry_probs": torch.softmax(qry_logits_t, dim=-1),
        "P_supp_end": P_supp_end,
        "P_qry_end": P_blocks,
        "h_supp_end": h_supp_end,
        "M_supp_end": M_supp_end,
        "inactive_blk1_max": inactive_max,
    }
    if collect_telemetry:
        # Summarize end-of-support P[:, 0] spectrum & matched Frobenius vs Spectral norms + span audit
        s_metrics = [compute_spectrum_metrics_per_block(P_supp_end[i, 0].detach()) for i in range(N)]
        valid_sm = [m for m in s_metrics if not m["is_zero"]]
        geom = {
            "n_episodes": N,
            "n_nonzero_end": len(valid_sm),
            "eff_rank_1_mean": round(float(np.mean([m["eff_rank_1"] for m in valid_sm])), 4) if valid_sm else 0.0,
            "eff_rank_2_mean": round(float(np.mean([m["eff_rank_2"] for m in valid_sm])), 4) if valid_sm else 0.0,
            "top1_e_mean": round(float(np.mean([m["top1_energy_frac"] for m in valid_sm])), 5) if valid_sm else 0.0,
            "top3_e_mean": round(float(np.mean([m["top3_energy_frac"] for m in valid_sm])), 5) if valid_sm else 0.0,
            "spec_norm_end_mean": round(float(np.mean([m["spec"] for m in valid_sm])), 4) if valid_sm else 0.0,
            "frob_norm_end_mean": round(float(np.mean([m["frob"] for m in valid_sm])), 4) if valid_sm else 0.0,
            "mean_svals_top6": np.mean([m["svals"][:6] for m in valid_sm], axis=0).round(5).tolist() if valid_sm else [0.0] * 6,
            "updates": telem["updates"],
            "skipped": telem["skipped_small_or_nonfinite"],
            "clip_hits": telem["clip_hits"],
            "clip_rate": round(telem["clip_hits"] / max(1, telem["updates"]), 6),
            "max_contraction_err": round(telem["max_contraction_identity_err"], 8),
            "delta_p_norm_mean": round(float(np.mean(telem["delta_P_norms"])), 5) if telem["delta_P_norms"] else 0.0,
            "e_norm_mean": round(float(np.mean(telem["e_norms"])), 5) if telem["e_norms"] else 0.0,
            "g_upd_mean": round(float(np.mean(telem["g_upd_vals"])), 5) if telem["g_upd_vals"] else 0.0,
            "cos_align_mean": round(float(np.mean(telem["cos_align"])), 5) if telem["cos_align"] else 0.0,
        }
        if record_span_world is not None and span_Z:
            wi = int(record_span_world)
            Zm = np.stack(span_Z, axis=0).astype(np.float64)
            Em = np.stack(span_E, axis=0).astype(np.float64)
            Pb = P_supp_end[wi, 0].detach().cpu().numpy().astype(np.float64)
            pn = float(np.linalg.norm(Pb))
            # Use MATCHED SVD basis tolerance 1e-6 for both rank count AND basis span projection (avoiding Gate 00 tolerance discrepancy!)
            tol = 1e-6
            U_z, sz, _ = np.linalg.svd(Zm.T, full_matrices=False)
            U_e, se, _ = np.linalg.svd(Em.T, full_matrices=False)
            sp_s = np.linalg.svd(Pb, compute_uv=False)
            rZ = int(np.sum(sz > tol))
            rE = int(np.sum(se > tol))
            rP = int(np.sum(sp_s > tol))
            Bz = U_z[:, :rZ]
            Be = U_e[:, :rE]
            out_col = float(np.linalg.norm(Pb - Be @ (Be.T @ Pb)) / max(1e-12, pn))
            out_row = float(np.linalg.norm(Pb - (Pb @ Bz) @ Bz.T) / max(1e-12, pn))
            geom["span_audit"] = {
                "matched_tol": tol,
                "n_updates": len(span_Z),
                "ambient_dim": 16,
                "rank_Z": rZ,
                "rank_E": rE,
                "rank_P": rP,
                "Z_proper_subspace": (rZ < 16),
                "E_proper_subspace": (rE < 16),
                "bound_holds": bool(rP <= min(rZ, rE)),
                "out_col_span_rel": out_col,
                "out_row_span_rel": out_row,
                "P_frob_norm": round(pn, 5),
            }
        out["telemetry"] = geom
    return out


class E2OPSerialArm:
    """
    Single-episode strict serial step-by-step runner verifying:
      - Exact state reset (`reset()` zeroes h, M, P, ledger)
      - Support prediction locked BEFORE authoritative feedback delivery
      - Zero feedback & frozen P during query steps
      - Bitwise / float32 parity (`<= 1e-5`) with batched `forward_e2op_batch`.
    """

    def __init__(self, arch: str, mod: nn.Module, eta_0: float = INHERITED_UPDATE_CONSTANTS["ETA_0_DEFAULT"]) -> None:
        self.arch = arch
        self.mod = mod
        self.eta_0 = float(eta_0)
        self.is_plastic = (arch == "P1_PlasticCTM_FastP_T4_W64")
        self.reset()

    def reset(self) -> None:
        self.mod.eval()
        self.h = torch.zeros(1, self.mod.width, dtype=torch.float32)
        self.M_payload = torch.zeros(1, 8, 8, dtype=torch.float32)
        self.M_meta = torch.full((1, 8, 4), -1.0, dtype=torch.float32)
        self.P_blocks = torch.zeros(1, 2, 16, 16, dtype=torch.float32)
        self.tick = 0
        self.pending: Optional[Dict[str, Any]] = None
        self.in_query_phase = False

    def observe_and_predict(self, x: Tuple[int, int, int, int], *, is_query: bool) -> np.ndarray:
        assert self.pending is None, "Feedback missing before next step!"
        if is_query:
            self.in_query_phase = True
        else:
            assert not self.in_query_phase, "Support step cannot follow query step!"
        x_t = torch.from_numpy(encode_e2op_event(x, is_query=is_query, ctx_id=0)).unsqueeze(0)
        addr_t = torch.tensor([public_addr_idx(x)], dtype=torch.long)
        ctx_t = torch.tensor([0], dtype=torch.long)
        with torch.no_grad():
            if self.is_plastic:
                ov = self.mod.m_write_obs(torch.cat([self.h, x_t], dim=-1))
                self.M_payload, self.M_meta = self.mod.write_M_slot(
                    self.M_payload, self.M_meta, addr_t, torch.tensor([True]), ov, is_fb=False
                )
                lg, self.h, z_t, _, _ = self.mod.infer_step(x_t, addr_t, ctx_t, self.h, self.M_payload, self.P_blocks)
            else:
                ov = torch.tanh(self.mod.m_write_obs(torch.cat([self.h, x_t], dim=-1)))
                self.M_payload = self.M_payload.clone()
                self.M_payload[0, addr_t[0]] = 0.5 * self.M_payload[0, addr_t[0]] + 0.5 * ov[0]
                m_q = self.M_payload[0:1, addr_t[0]]
                h_cur = self.h
                for _ in range(self.mod.T_within):
                    z_raw = torch.tanh(self.mod.proj_z(torch.cat([h_cur, x_t, m_q], dim=-1)))
                    zn = torch.sqrt(torch.sum(z_raw * z_raw, dim=-1, keepdim=True) + 1e-12)
                    z_t = z_raw / torch.clamp(zn, min=0.25)
                    u_p = torch.bmm(self.mod.fixed_P[ctx_t], z_t.unsqueeze(-1)).squeeze(-1)
                    h_cur = self.mod.gru_obs(torch.cat([x_t, m_q, u_p], dim=-1), h_cur)
                self.h = h_cur
                lg = self.mod.out_head(torch.cat([self.h, x_t, m_q], dim=-1))
            probs = torch.softmax(lg, dim=-1).squeeze(0)
        if not is_query:
            self.pending = {"x": x, "addr_t": addr_t, "ctx_t": ctx_t, "z_src": z_t, "p_src": probs.unsqueeze(0), "t": self.tick}
        self.tick += 1
        return probs.numpy()

    def deliver_support_feedback(self, x: Tuple[int, int, int, int], y_true: int) -> None:
        assert not self.in_query_phase and self.pending is not None
        assert self.pending["x"] == x, "Feedback source operand mismatch!"
        fb_t = torch.from_numpy(encode_e2op_fb(x, y_true, ctx_id=0)).unsqueeze(0)
        addr_t = self.pending["addr_t"]
        ctx_t = self.pending["ctx_t"]
        with torch.no_grad():
            if self.is_plastic:
                fv = self.mod.m_write_fb(torch.cat([self.h, fb_t], dim=-1))
                self.M_payload, self.M_meta = self.mod.write_M_slot(
                    self.M_payload, self.M_meta, addr_t, torch.tensor([True]), fv, is_fb=True,
                    src_tick=torch.tensor([self.pending["t"]], dtype=torch.long),
                )
                self.h = self.mod.gru_fb(fb_t, self.h)
                if self.eta_0 != 0.0:
                    self.P_blocks = self.mod.apply_P_delta_update(
                        self.P_blocks, ctx_t, torch.tensor([True]),
                        self.pending["z_src"], self.pending["p_src"],
                        torch.tensor([y_true], dtype=torch.long),
                        torch.tensor([1.0], dtype=torch.float32),
                        eta_0=self.eta_0, frozen_P=False,
                    )
            else:
                fv = torch.tanh(self.mod.m_write_fb(torch.cat([self.h, fb_t], dim=-1)))
                self.M_payload = self.M_payload.clone()
                self.M_payload[0, addr_t[0]] = fv[0]
                self.h = self.mod.gru_fb(fb_t, self.h)
        self.pending = None
