"""
FPI-00 Stage 0B.2B-I-CM · Compositional Acquisition Pilot Models & Exact Differentiable GF(3) Composition.

STRICT PRESERVATION OF SUBSTRATE:
- Inherits exact PlasticCTMFastPW64 (`W=64, T_within=4, 8-slot M, 512 P [256 active ctx0, 256 zero ctx1]`).
- Preserves exact Stage 0B.1 normalized delta law constants:
    ETA_0_DEFAULT=0.35, LAMBDA_P=0.02, EPS=1e-4, Z_MIN_RAW=0.25, Z_SKIP_TOL=1e-4, P_MAX=4.0, E_MAX=4.0.
- Original native `out_head: Linear(104, 3)` (315 params) is PRESERVED for ALL support-step predictions in EVERY arm.
- `C_omega: Linear(320, 15)` (4,815 params) reads ONLY support-end snapshot `s_end = [h_supp_end, vec(P_ctx0_end)]`.
  Zero query features enter C_omega; omega_probs remain constant across all queries of an episode.
- Structured query readout executes exact ternary circular convolution (`conv3`) over the 5 categorical
  distributions [w0, w1, w2, w3, b] (no hidden solver, no unconstrained chi head, no probability clipping to repair invalid outputs).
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
EXP_CM_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CM_DIR.parent.parent

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))

from fpi_0b1_models import PlasticCTMFastPW64  # noqa: E402
from fpi_0b2a_models import compute_spectrum_metrics_per_block, model_state_sha256  # noqa: E402
from e2op_pilot_env import encode_e2op_event, encode_e2op_fb, public_addr_idx  # noqa: E402
from e2op_pilot_models import INHERITED_UPDATE_CONSTANTS, verify_parent_constants_unchanged  # noqa: E402


ARMS = ("M00", "M01", "M10", "M11")
LOG_PROB_FLOOR = 1e-12


def conv3_batch(p: torch.Tensor, r: torch.Tensor) -> torch.Tensor:
    """
    Exact differentiable ternary circular convolution over last dimension of length 3:
      conv3(p, r)[..., k] = sum_{i=0..2} p[..., i] * r[..., (k - i) mod 3]
    Both p and r have shape [..., 3]. Preserves sum==1 and nonnegativity cleanly.
    """
    p0, p1, p2 = p[..., 0], p[..., 1], p[..., 2]
    r0, r1, r2 = r[..., 0], r[..., 1], r[..., 2]
    c0 = p0 * r0 + p1 * r2 + p2 * r1
    c1 = p0 * r1 + p1 * r0 + p2 * r2
    c2 = p0 * r2 + p1 * r1 + p2 * r0
    return torch.stack([c0, c1, c2], dim=-1)


def compose_modular_probs(omega_probs: torch.Tensor, qry_x: torch.Tensor) -> torch.Tensor:
    """
    Exact differentiable modular probability composition on GF(3)^4 -> GF(3):
      omega_probs: [N, 5, 3]  -> categorical probs for (w0, w1, w2, w3, b)
      qry_x:       [N, K, 4]  integer values in {0, 1, 2}
    Returns p_y:   [N, K, 3]
    For coordinate i:
      x_i == 0 -> contribution [1, 0, 0]   (since c*0 mod 3 == 0 always)
      x_i == 1 -> contribution [p0, p1, p2]
      x_i == 2 -> contribution [p0, p2, p1] (since 1*2=2, 2*2=1 mod 3)
    """
    N, K, _ = qry_x.shape
    p_w = omega_probs[:, :4, :]  # [N, 4, 3]
    p_b = omega_probs[:, 4, :].unsqueeze(1).expand(N, K, 3)  # [N, K, 3]

    # Build lookup distributions per x_val in {0, 1, 2}: [N, 4, 3_xval, 3_resid]
    ones_zero = torch.zeros_like(p_w)
    ones_zero[..., 0] = 1.0  # sum(p_wi) == 1 -> deterministic 0 contribution when x_i == 0
    contrib_x1 = p_w
    contrib_x2 = torch.stack([p_w[..., 0], p_w[..., 2], p_w[..., 1]], dim=-1)
    table = torch.stack([ones_zero, contrib_x1, contrib_x2], dim=2)  # [N, 4, 3, 3]

    # Differentiable selector using one-hot of public integer qry_x [N, K, 4, 3]
    x_onehot = torch.nn.functional.one_hot(qry_x.long(), num_classes=3).to(dtype=omega_probs.dtype)
    # contribs[n, k, i, t] = sum_{xv} x_onehot[n, k, i, xv] * table[n, i, xv, t]
    contribs = torch.einsum("nkix,nixt->nkit", x_onehot, table)  # [N, K, 4, 3]

    p_y = p_b
    for i in range(4):
        p_y = conv3_batch(p_y, contribs[:, :, i, :])
    return p_y


class CompositionalPlasticCTM(nn.Module):
    """
    Matched container holding unchanged PlasticCTMFastPW64 core plus:
      - `C_omega: Linear(320, 15)` (present cleanly in M01, M10, M11; excluded from M00).
    For identical matched comparison, `core` is instantiated identically from the same seed
    across M00/M01/M10/M11, and `C_omega` identically across M01/M10/M11.
    """

    def __init__(self, arm: str, seed: int = 20261204) -> None:
        super().__init__()
        if arm not in ARMS:
            raise ValueError(f"Unknown arm: {arm}")
        self.arm = arm
        self.core = PlasticCTMFastPW64(width=64, T_within=4, seed=seed)
        if arm in ("M01", "M10", "M11"):
            torch.manual_seed(seed + 100003)
            self.C_omega: Optional[nn.Linear] = nn.Linear(320, 15)
        else:
            self.C_omega = None

    def parameter_census(self) -> Dict[str, Any]:
        core_c = self.core.parameter_census()
        core_fixed = int(core_c["fixed_trainable_total"])
        c_omega_params = int(sum(p.numel() for p in self.C_omega.parameters())) if self.C_omega is not None else 0
        out_head_params = int(sum(p.numel() for p in self.core.out_head.parameters()))

        if self.arm == "M00":
            train_active = core_fixed
            train_aux_only = 0
            eval_active = core_fixed
            coeff_payload = 0
        elif self.arm == "M01":
            train_active = core_fixed + c_omega_params
            train_aux_only = c_omega_params
            eval_active = core_fixed
            coeff_payload = 15
        else:  # M10 or M11
            train_active = core_fixed + c_omega_params
            train_aux_only = 0
            eval_active = core_fixed + c_omega_params
            coeff_payload = 15

        return {
            "arm": self.arm,
            "core_fixed_params": core_fixed,
            "out_head_preserved_support_params": out_head_params,
            "C_omega_params": c_omega_params,
            "active_trainable_params_train": train_active,
            "training_only_aux_params": train_aux_only,
            "active_inference_params_eval": eval_active,
            "allocated_mutable_h_floats": 64,
            "allocated_mutable_M_floats": 96,
            "allocated_mutable_P_floats": 512,
            "active_mutable_P_floats_ctx0": 256,
            "inactive_mutable_P_floats_ctx1": 256,
            "support_end_coeff_payload_floats": coeff_payload,
            "temp_eval_bytes_per_query_approx": 64 * 4 + 96 * 4 + 256 * 4 if self.arm in ("M00", "M01") else 15 * 4 + 12 * 4,
            "active_trainable_bytes_train": train_active * 4,
            "active_inference_bytes_eval": eval_active * 4,
        }


def forward_cm_batch(
    comp_mod: CompositionalPlasticCTM,
    batch: Dict[str, Any],
    *,
    eta_0: float = INHERITED_UPDATE_CONSTANTS["ETA_0_DEFAULT"],
    lambda_aux: float = 0.20,
    detach_P_grad: bool = False,
    post_support_zeroP: bool = False,
    zeroP_throughout: bool = False,
    native_sequential_queries: bool = False,
    use_vectorized_indep_forks: bool = True,
    collect_telemetry: bool = False,
    record_span_world: Optional[int] = None,
) -> Dict[str, Any]:
    """
    Exact forward pass honoring Gates 02-08:
      1. Support phase (t = 0 .. k_supp-1):
         IDENTICAL across all 4 arms: uses `core.out_head` to form support predictions p_src
         BEFORE feedback delivery, updates M & h, updates P via `core.apply_P_delta_update`.
      2. Snapshot s_end = concat([h_supp_end, P_supp_end[:, 0].reshape(N, 256)], -1).
      3. Optional `CI-B` intervention (`post_support_zeroP=True`): zeroes P AFTER saving
         `s_end` pre-CI-B? WAIT — Gate 11 specifies:
         "For structured readouts, CI-B must recompute the coefficient head after zeroing P.
          Do not retain a cached native coefficient vector across the intervention."
         So `s_end` MUST be constructed from `(h_supp_end, P_blocks[:, 0])` AFTER applying `post_support_zeroP`!
      4. Query phase:
         - M00 / M01: uses `core.infer_step` + `core.out_head` under independent query forks (primary)
           OR native sequential queries (diagnostic). Zero P mutation or P decay.
         - M10 / M11: uses static `omega_probs` from `C_omega(s_end)` + exact `compose_modular_probs`!
           Zero query-step GRU evolution or P mutation!
    """
    core = comp_mod.core
    arm = comp_mod.arm
    N = int(batch["N"])
    k_supp = int(batch["k_supp"])
    k_qry = int(batch["k_qry"])

    X_obs = batch["X_obs"]
    Addr_idx = batch["Addr_idx"]
    Ctx_idx = batch["Ctx_idx"]
    FB_mask = batch["FB_mask"]
    FB_vec = batch["FB_vec"]
    FB_y = batch["FB_y"]
    Y_qry = batch["Y_qry"]
    Qry_x_int = batch["Qry_x_int"]  # [N, k_qry, 4]

    h = torch.zeros(N, core.width, dtype=torch.float32)
    M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
    M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)
    P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)

    eff_eta = 0.0 if zeroP_throughout else float(eta_0)

    telem: Dict[str, Any] = {
        "updates": 0, "skipped_small_or_nonfinite": 0, "clip_hits": 0,
        "max_contraction_identity_err": 0.0, "z_norms": [], "e_norms": [],
        "delta_P_norms": [], "P_norms_after": [], "g_upd_vals": [],
    }
    span_Z: List[np.ndarray] = []
    span_E: List[np.ndarray] = []

    # Phase A: Support rollout
    for t in range(k_supp):
        xt = X_obs[:, t, :]
        at = Addr_idx[:, t]
        ct = Ctx_idx[:, t]
        obs_v = core.m_write_obs(torch.cat([h, xt], dim=-1))
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
        lg, h, z_src, _, _ = core.infer_step(xt, at, ct, h, M_payload, P_blocks)
        p_src = torch.softmax(lg, dim=-1)

        fb_m = FB_mask[:, t]
        if bool(fb_m.any()):
            fbv = FB_vec[:, t, :]
            fb_v = core.m_write_fb(torch.cat([h, fbv], dim=-1))
            src_t = torch.full((N,), t, dtype=torch.long)
            M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, fb_m, fb_v, is_fb=True, src_tick=src_t)
            h = torch.where(fb_m.unsqueeze(-1), core.gru_fb(fbv, h), h)
            if eff_eta != 0.0:
                if collect_telemetry:
                    with torch.no_grad():
                        oh = torch.zeros(N, 3, dtype=torch.float32)
                        oh.scatter_(1, FB_y[:, t].unsqueeze(-1), 1.0)
                        de = oh - p_src
                        conf = torch.max(p_src, dim=-1).values.unsqueeze(-1)
                        gi = torch.cat([torch.abs(de), conf, torch.ones(N, 1)], dim=-1)
                        gu = torch.sigmoid(core.w_g(gi)).squeeze(-1)
                        telem["g_upd_vals"].extend(gu[fb_m].tolist())
                        if record_span_world is not None and bool(fb_m[record_span_world]):
                            wi = int(record_span_world)
                            span_Z.append(z_src[wi].detach().cpu().numpy().copy())
                            eraw = 2.0 * torch.tanh(core.w_e(de[wi : wi + 1]))
                            enorm = torch.sqrt(torch.sum(eraw * eraw, dim=-1, keepdim=True) + 1e-12)
                            ep = (eraw / torch.clamp(enorm / core.E_MAX, min=1.0)).squeeze(0).detach().cpu().numpy().copy()
                            span_E.append(ep)
                P_blocks = core.apply_P_delta_update(
                    P_blocks, ct, fb_m, z_src, p_src, FB_y[:, t],
                    torch.ones(N, dtype=torch.float32),
                    eta_0=eff_eta,
                    frozen_P=False,
                    detach_P_grad=detach_P_grad,
                    telemetry_out=(telem if collect_telemetry else None),
                )

    P_supp_end = P_blocks.clone()
    h_supp_end = h.clone()
    M_supp_end = M_payload.clone()

    # Apply CI-B post-support ZeroP BEFORE computing s_end & C_omega (Gate 11 rule!)
    if post_support_zeroP:
        P_blocks = torch.zeros_like(P_blocks)

    # Assert inactive ctx1 block remained bitwise 0.0
    inactive_max = float(torch.max(torch.abs(P_blocks[:, 1])).item())
    assert inactive_max == 0.0, f"Inactive P block 1 modified: max={inactive_max}"

    # Support-end snapshot s_end = [h_supp_end, P_ctx0_end_after_intervention] (dim = 320)
    P_ctx0_flat = P_blocks[:, 0].reshape(N, 256)
    s_end = torch.cat([h_supp_end, P_ctx0_flat], dim=-1)  # [N, 320]

    omega_logits: Optional[torch.Tensor] = None
    omega_probs: Optional[torch.Tensor] = None
    if comp_mod.C_omega is not None:
        omega_logits = comp_mod.C_omega(s_end).view(N, 5, 3)
        omega_probs = torch.softmax(omega_logits, dim=-1)

    # Phase B: Query evaluation / execution
    P_before_q = P_blocks.clone()
    if arm in ("M00", "M01"):
        if native_sequential_queries:
            q_logits_list = []
            Mp_seq, Mm_seq, h_seq = M_payload, M_meta, h
            for qi in range(k_qry):
                t = k_supp + qi
                xt, at, ct = X_obs[:, t, :], Addr_idx[:, t], Ctx_idx[:, t]
                obs_v = core.m_write_obs(torch.cat([h_seq, xt], dim=-1))
                Mp_seq, Mm_seq = core.write_M_slot(Mp_seq, Mm_seq, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
                lg_q, h_seq, _, _, _ = core.infer_step(xt, at, ct, h_seq, Mp_seq, P_blocks)
                q_logits_list.append(lg_q)
            qry_logits = torch.stack(q_logits_list, dim=1)
        elif use_vectorized_indep_forks:
            # Vectorized independent query forks over N * k_qry simultaneously!
            # Mathematically identical to per-query independent clones of (h_supp_end, M_supp_end, P_blocks).
            NK = N * k_qry
            xt_f = X_obs[:, k_supp:, :].reshape(NK, 32)
            at_f = Addr_idx[:, k_supp:].reshape(NK)
            ct_f = Ctx_idx[:, k_supp:].reshape(NK)
            h_f = h_supp_end.unsqueeze(1).expand(N, k_qry, core.width).reshape(NK, core.width)
            Mp_f = M_supp_end.unsqueeze(1).expand(N, k_qry, 8, 8).reshape(NK, 8, 8)
            Mm_f = M_meta.unsqueeze(1).expand(N, k_qry, 8, 4).reshape(NK, 8, 4)
            Pb_f = P_blocks.unsqueeze(1).expand(N, k_qry, 2, 16, 16).reshape(NK, 2, 16, 16)

            obs_v = core.m_write_obs(torch.cat([h_f, xt_f], dim=-1))
            Mp_f2, _ = core.write_M_slot(Mp_f, Mm_f, at_f, torch.ones(NK, dtype=torch.bool), obs_v, is_fb=False)
            lg_f, _, _, _, _ = core.infer_step(xt_f, at_f, ct_f, h_f, Mp_f2, Pb_f)
            qry_logits = lg_f.view(N, k_qry, 3)
        else:
            q_logits_list = []
            for qi in range(k_qry):
                t = k_supp + qi
                xt, at, ct = X_obs[:, t, :], Addr_idx[:, t], Ctx_idx[:, t]
                obs_v = core.m_write_obs(torch.cat([h_supp_end, xt], dim=-1))
                Mp_i, _ = core.write_M_slot(M_supp_end, M_meta, at, torch.ones(N, dtype=torch.bool), obs_v, is_fb=False)
                lg_q, _, _, _, _ = core.infer_step(xt, at, ct, h_supp_end, Mp_i, P_blocks)
                q_logits_list.append(lg_q)
            qry_logits = torch.stack(q_logits_list, dim=1)

        qry_probs = torch.softmax(qry_logits, dim=-1)
        loss_qry = nn.CrossEntropyLoss()(qry_logits.reshape(-1, 3), Y_qry.reshape(-1))
    else:
        assert omega_probs is not None
        qry_probs = compose_modular_probs(omega_probs, Qry_x_int)  # [N, k_qry, 3]
        qry_logits = torch.log(torch.clamp(qry_probs, min=LOG_PROB_FLOOR))
        loss_qry = nn.NLLLoss()(qry_logits.reshape(-1, 3), Y_qry.reshape(-1))

    # Bitwise freeze check on P across query phase
    assert torch.equal(P_blocks, P_before_q), "P mutated during query phase!"

    # Auxiliary offline supervision loss (ONLY for M01 & M11 when Omega_tgt supplied)
    loss_aux = torch.tensor(0.0, dtype=torch.float32)
    loss_total = loss_qry
    if arm in ("M01", "M11") and ("Omega_tgt" in batch) and (batch["Omega_tgt"] is not None):
        assert omega_logits is not None
        loss_aux = nn.CrossEntropyLoss()(omega_logits.reshape(-1, 3), batch["Omega_tgt"].reshape(-1))
        loss_total = loss_qry + float(lambda_aux) * loss_aux

    out: Dict[str, Any] = {
        "loss_total": loss_total,
        "loss_qry": loss_qry,
        "loss_aux": loss_aux,
        "qry_probs": qry_probs,
        "qry_logits": qry_logits,
        "s_end": s_end,
        "omega_probs": omega_probs,
        "P_supp_end": P_supp_end,
        "h_supp_end": h_supp_end,
        "M_supp_end": M_supp_end,
        "inactive_blk1_max": inactive_max,
    }
    if collect_telemetry:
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
            "updates": telem["updates"],
            "skipped": telem["skipped_small_or_nonfinite"],
            "clip_hits": telem["clip_hits"],
            "max_contraction_err": round(telem["max_contraction_identity_err"], 8),
            "delta_p_norm_mean": round(float(np.mean(telem["delta_P_norms"])), 5) if telem["delta_P_norms"] else 0.0,
            "e_norm_mean": round(float(np.mean(telem["e_norms"])), 5) if telem["e_norms"] else 0.0,
            "g_upd_mean": round(float(np.mean(telem["g_upd_vals"])), 5) if telem["g_upd_vals"] else 0.0,
        }
        if record_span_world is not None and span_Z:
            wi = int(record_span_world)
            Zm = np.stack(span_Z, axis=0).astype(np.float64)
            Em = np.stack(span_E, axis=0).astype(np.float64)
            Pb = P_supp_end[wi, 0].detach().cpu().numpy().astype(np.float64)
            sp_s = np.linalg.svd(Pb, compute_uv=False)
            geom["span_audit"] = {
                "rank_Z": int(np.sum(np.linalg.svd(Zm.T, compute_uv=False) > 1e-6)),
                "rank_E": int(np.sum(np.linalg.svd(Em.T, compute_uv=False) > 1e-6)),
                "rank_P": int(np.sum(sp_s > 1e-6)),
                "P_frob_norm": round(float(np.linalg.norm(Pb)), 5),
            }
        out["telemetry"] = geom
    return out
