"""
FPI-00 Stage 0B.1 TRAIN-Only Pilot Models & Amended Fast-Weight Mechanisms.
Strict CPU-only execution, E2-T_TYPED_PUBLIC_OBSERVATION interface, out-of-place differentiable P_t.
Implements ONLY authorized pilot mechanisms:
  - PlasticCTM_FastP_W64_T4 (plus identical-checkpoint eta=0, freeze-P, and detach-P hooks)
  - CTM_Base_W64_T1 & CTM_Base_W64_T4 (identical parameter count/topology, T=1 vs T=4)
  - Exact_B6_Frozen_Control (lr=0 parity with StaticClassifier)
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
EXP_0B_DIR = SCRIPT_DIR.parent
EXPERIMENTS_ROOT = EXP_0B_DIR.parent
EXP_0A3T_SCRIPTS = EXPERIMENTS_ROOT / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
sys.path.insert(0, str(EXP_0A3T_SCRIPTS))

from fpi_0a3t_env import E2TPublicEvent, FeedbackItem  # noqa: E402
from fpi_0a3t_baselines import (  # noqa: E402
    addr_to_idx,
    encode_e2t_event,
    encode_feedback_vec,
    StaticClassifierArm,
    B6OnlineReadoutArm,
)


def tensor_bytes_sha256(t: torch.Tensor) -> str:
    return hashlib.sha256(t.detach().cpu().contiguous().numpy().tobytes()).hexdigest()


def effective_rank_and_svals(mat: torch.Tensor) -> Tuple[List[float], float]:
    """Compute singular values and Shannon effective rank exp(-sum p_i log p_i)."""
    with torch.no_grad():
        s = torch.linalg.svdvals(mat.detach().float())
        s_pos = torch.clamp(s, min=0.0)
        tot = float(s_pos.sum().item())
        if tot <= 1e-12:
            return s.tolist(), 0.0
        p = s_pos / tot
        mask = p > 1e-12
        ent = -float((p[mask] * torch.log(p[mask])).sum().item())
        return [round(float(v), 6) for v in s.tolist()], float(math.exp(ent))


class CTMBaseW64(nn.Module):
    """
    CTM-inspired within-event unroll base controller (no M_t writes, no P_t)
    supporting identical-parameter T_within=1 vs T_within=4 comparisons (41,931 params).
    """

    def __init__(self, width: int = 64, seed: int = 20261204) -> None:
        super().__init__()
        torch.manual_seed(seed)
        self.width = width
        # Unified cell input: x(32) + m_zero(8) + u_zero(16) = 56
        self.gru_obs = nn.GRUCell(56, width)
        self.gru_fb = nn.GRUCell(20, width)
        self.proj_z = nn.Linear(width + 40, 16)
        self.out_head = nn.Linear(width + 40, 3)

    def forward_step(self, x_t: torch.Tensor, h: torch.Tensor, T_within: int) -> Tuple[torch.Tensor, torch.Tensor]:
        B = x_t.shape[0]
        m_zero = torch.zeros(B, 8, dtype=x_t.dtype)
        u_zero = torch.zeros(B, 16, dtype=x_t.dtype)
        for _ in range(T_within):
            _ = self.proj_z(torch.cat([h, x_t, m_zero], dim=-1))
            h = self.gru_obs(torch.cat([x_t, m_zero, u_zero], dim=-1), h)
        logits = self.out_head(torch.cat([h, x_t, m_zero], dim=-1))
        return logits, h

    def feedback_step(self, x_fb: torch.Tensor, h: torch.Tensor) -> torch.Tensor:
        return self.gru_fb(x_fb, h)


class PlasticCTMFastPW64(nn.Module):
    """
    Authorized Pilot Architecture: PlasticCTM_FastP_W64_T4
    Matches the exact Lock 01-04 mathematical equations:
      - Unified operand z = z_raw / clamp(||z_raw||_2, min=0.25) used identically at read & write
      - Strict zero/near-zero/nonfinite guard before any decay or delta mutation
      - Pre-decay Q_c = (1 - lambda_P) * P_c -> delta -> Frobenius clip P_max = 4.0
      - Pure source-only learned error projection e_post (16-dim) + scalar gate g_upd (70 params)
      - Full out-of-place differentiable P_t progression across 64 steps; CI-01/02/detach-P hooks
    """

    Z_MIN_RAW = 0.25
    Z_SKIP_TOL = 1e-4
    LAMBDA_P = 0.02
    ETA_0_DEFAULT = 0.35
    E_MAX = 4.0
    P_MAX = 4.0
    EPS = 1e-4

    def __init__(self, width: int = 64, T_within: int = 4, seed: int = 20261204) -> None:
        super().__init__()
        torch.manual_seed(seed)
        self.width = width
        self.T_within = T_within

        # Core unified skeleton
        self.gru_obs = nn.GRUCell(56, width)       # x(32) + m(8) + u_p(16)
        self.gru_fb = nn.GRUCell(20, width)        # fb(20)
        self.proj_z = nn.Linear(width + 40, 16)    # [h; x; m] -> z_raw(16)
        self.m_write_obs = nn.Linear(width + 32, 8)
        self.m_write_fb = nn.Linear(width + 20, 8)
        self.out_head = nn.Linear(width + 40, 3)

        # Lock 03 clean P update parameters: 64 + 6 = 70 fixed params
        self.w_e = nn.Linear(3, 16, bias=True)     # delta_err(3) -> e_post(16)
        self.w_g = nn.Linear(5, 1, bias=True)      # [|delta_err|(3), conf_src(1), obs_match_src(1)] -> gate logit

    def parameter_census(self) -> Dict[str, int]:
        by_mod = {
            "gru_obs": sum(p.numel() for p in self.gru_obs.parameters()),
            "gru_fb": sum(p.numel() for p in self.gru_fb.parameters()),
            "proj_z": sum(p.numel() for p in self.proj_z.parameters()),
            "m_write_obs": sum(p.numel() for p in self.m_write_obs.parameters()),
            "m_write_fb": sum(p.numel() for p in self.m_write_fb.parameters()),
            "out_head": sum(p.numel() for p in self.out_head.parameters()),
            "w_e": sum(p.numel() for p in self.w_e.parameters()),
            "w_g": sum(p.numel() for p in self.w_g.parameters()),
        }
        by_mod["fixed_trainable_total"] = sum(by_mod.values())
        by_mod["retained_M_elements"] = 8 * 8 + 8 * 4  # 64 payload + 32 meta = 96
        by_mod["mutable_P_elements"] = 2 * 16 * 16     # 512 floats
        by_mod["total_accounted_elements"] = (
            by_mod["fixed_trainable_total"] + by_mod["retained_M_elements"] + by_mod["mutable_P_elements"]
        )
        return by_mod

    @staticmethod
    def _normalize_z(z_raw: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        # Smoothly differentiable Euclidean norm; returns (z_normed, norm_raw)
        z_norm = torch.sqrt(torch.sum(z_raw * z_raw, dim=-1, keepdim=True) + 1e-12)
        z = z_raw / torch.clamp(z_norm, min=PlasticCTMFastPW64.Z_MIN_RAW)
        return z, z_norm.squeeze(-1)

    def read_M(self, M_payload: torch.Tensor, q_idx: torch.Tensor) -> torch.Tensor:
        """M_payload: [B, 8, 8], q_idx: [B] long -> m_q: [B, 8]."""
        B = M_payload.shape[0]
        b_arange = torch.arange(B, dtype=torch.long)
        return M_payload[b_arange, q_idx]

    def write_M_slot(
        self,
        M_payload: torch.Tensor,
        M_meta: torch.Tensor,
        addr_idx: torch.Tensor,
        mask: torch.Tensor,
        val_vec: torch.Tensor,
        is_fb: bool,
        src_tick: Optional[torch.Tensor] = None,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        """Out-of-place key-indexed associative write to slot 0..7."""
        B = M_payload.shape[0]
        new_M = M_payload.clone()
        new_meta = M_meta.clone()
        if not bool(mask.any()):
            return new_M, new_meta

        idx_active = torch.nonzero(mask, as_tuple=False).squeeze(-1)
        slots = addr_idx[idx_active]
        if is_fb:
            # Check source-time ordering (meta[:, :, 0] holds latest fb tick; initialized -1)
            prev_ticks = new_meta[idx_active, slots, 0]
            assert src_tick is not None
            cur_t = src_tick[idx_active].float()
            valid = cur_t > prev_ticks
            if bool(valid.any()):
                va = idx_active[valid]
                vs = slots[valid]
                new_M[va, vs] = torch.tanh(val_vec[va])
                new_meta[va, vs, 0] = cur_t[valid]
                new_meta[va, vs, 1] = 1.0  # authoritative flag
        else:
            # Observation write: gentle exponential blend if no newer auth fb dominates
            new_M[idx_active, slots] = 0.5 * new_M[idx_active, slots] + 0.5 * torch.tanh(val_vec[idx_active])
            new_meta[idx_active, slots, 2] = new_meta[idx_active, slots, 2] + 1.0
        return new_M, new_meta

    def infer_step(
        self,
        x_t: torch.Tensor,          # [B, 32]
        q_idx: torch.Tensor,        # [B]
        q_ctx: torch.Tensor,        # [B] (0 or 1)
        h: torch.Tensor,            # [B, W]
        M_payload: torch.Tensor,    # [B, 8, 8]
        P_blocks: torch.Tensor,     # [B, 2, 16, 16]
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        """Run T_within refinement ticks reading M_t and transformed P_{t, q_ctx} z_{t, tau}."""
        B = x_t.shape[0]
        m_q = self.read_M(M_payload, q_idx)  # [B, 8]
        b_arange = torch.arange(B, dtype=torch.long)
        P_sel = P_blocks[b_arange, q_ctx]    # [B, 16, 16]

        z_final = None
        z_norm_final = None
        for _ in range(self.T_within):
            z_raw = torch.tanh(self.proj_z(torch.cat([h, x_t, m_q], dim=-1)))
            z_t, z_n = self._normalize_z(z_raw)
            u_p = torch.bmm(P_sel, z_t.unsqueeze(-1)).squeeze(-1)  # [B, 16]
            h = self.gru_obs(torch.cat([x_t, m_q, u_p], dim=-1), h)
            z_final = z_t
            z_norm_final = z_n

        logits = self.out_head(torch.cat([h, x_t, m_q], dim=-1))
        return logits, h, z_final, z_norm_final, m_q

    def apply_P_delta_update(
        self,
        P_blocks: torch.Tensor,      # [B, 2, 16, 16]
        target_ctx: torch.Tensor,    # [B] long
        active_mask: torch.Tensor,   # [B] bool
        z_src: torch.Tensor,         # [B, 16]
        p_src: torch.Tensor,         # [B, 3]
        y_true: torch.Tensor,        # [B] long
        obs_match_src: torch.Tensor, # [B] float
        *,
        eta_0: float = ETA_0_DEFAULT,
        frozen_P: bool = False,
        detach_P_grad: bool = False,
        telemetry_out: Optional[Dict[str, Any]] = None,
    ) -> torch.Tensor:
        """
        Amended Lock 01-03 normalized delta update on P_blocks.
        Out-of-place tensor ops; bitwise skip non-active items and non-target blocks (1 - target_ctx).
        When eta_0 == 0 or frozen_P: complete bypass (zero decay, zero delta, zero clip).
        """
        if eta_0 == 0.0 or frozen_P or not bool(active_mask.any()):
            return P_blocks

        B = P_blocks.shape[0]
        new_P = P_blocks.clone()

        # Check finite & norm >= Z_SKIP_TOL per item cleanly
        z_sq = torch.sum(z_src * z_src, dim=-1)
        z_norm = torch.sqrt(torch.clamp(z_sq, min=0.0))
        finite_ok = torch.isfinite(z_norm) & torch.isfinite(z_src).all(dim=-1) & torch.isfinite(p_src).all(dim=-1)
        valid_mask = active_mask & finite_ok & (z_norm >= self.Z_SKIP_TOL)

        skipped_invalid = int((active_mask & (~valid_mask)).sum().item())
        if not bool(valid_mask.any()):
            if telemetry_out is not None:
                telemetry_out["skipped_small_or_nonfinite"] += skipped_invalid
            return new_P

        onehot_y = torch.zeros(B, 3, dtype=P_blocks.dtype)
        onehot_y.scatter_(1, y_true.unsqueeze(-1), 1.0)
        delta_err = onehot_y - p_src                      # [B, 3]
        conf_src = torch.max(p_src, dim=-1).values.unsqueeze(-1)  # [B, 1]
        gate_in = torch.cat([torch.abs(delta_err), conf_src, obs_match_src.unsqueeze(-1)], dim=-1)

        e_raw = 2.0 * torch.tanh(self.w_e(delta_err))     # [B, 16]
        e_norm = torch.sqrt(torch.sum(e_raw * e_raw, dim=-1, keepdim=True) + 1e-12)
        e_post = e_raw / torch.clamp(e_norm / self.E_MAX, min=1.0)  # ||e_post||_2 <= 4.0

        g_upd = torch.sigmoid(self.w_g(gate_in)).squeeze(-1)  # [B]
        alpha = eta_0 * g_upd                                  # [B] in (0, eta_0]

        idx_act = torch.nonzero(valid_mask, as_tuple=False).squeeze(-1)
        ctx_act = target_ctx[idx_act]
        P_old_c = P_blocks[idx_act, ctx_act]                   # [K, 16, 16]
        if detach_P_grad:
            P_old_c = P_old_c.detach()
            z_s = z_src[idx_act].detach()
            e_p = e_post[idx_act].detach()
            al = alpha[idx_act].detach()
        else:
            z_s = z_src[idx_act]
            e_p = e_post[idx_act]
            al = alpha[idx_act]

        # 1. Pre-decay Q_c = (1 - lambda_P) * P_old_c
        Q_c = (1.0 - self.LAMBDA_P) * P_old_c

        # 2. Contraction correction along exact same z_s
        Qz = torch.bmm(Q_c, z_s.unsqueeze(-1)).squeeze(-1)  # [K, 16]
        res_before = e_p - Qz                               # [K, 16]
        denom = torch.clamp(z_sq[idx_act], min=self.Z_MIN_RAW ** 2) + self.EPS  # [K]
        step_scale = (al / denom).unsqueeze(-1).unsqueeze(-1)                   # [K, 1, 1]
        R_c = Q_c + step_scale * torch.bmm(res_before.unsqueeze(-1), z_s.unsqueeze(1))

        # 3. Frobenius norm projection P_max = 4.0
        R_norm = torch.sqrt(torch.sum(R_c * R_c, dim=(-2, -1), keepdim=True) + 1e-12)
        clip_ratio = R_norm / self.P_MAX
        P_next_c = R_c / torch.clamp(clip_ratio, min=1.0)
        if detach_P_grad:
            P_next_c = P_next_c.detach()

        if telemetry_out is not None:
            with torch.no_grad():
                clipped_count = int((clip_ratio.squeeze(-1).squeeze(-1) > 1.0).sum().item())
                Rz = torch.bmm(R_c, z_s.unsqueeze(-1)).squeeze(-1)
                res_after = e_p - Rz
                beta = al * z_sq[idx_act] / denom
                pred_after = (1.0 - beta) * torch.linalg.norm(res_before, dim=-1)
                actual_after = torch.linalg.norm(res_after, dim=-1)
                contraction_err = float(torch.max(torch.abs(actual_after - pred_after)).item())
                delta_p_norm = torch.linalg.norm(P_next_c - P_old_c, dim=(-2, -1))
                telemetry_out["updates"] += len(idx_act)
                telemetry_out["skipped_small_or_nonfinite"] += skipped_invalid
                telemetry_out["clip_hits"] += clipped_count
                telemetry_out["max_contraction_identity_err"] = max(
                    telemetry_out["max_contraction_identity_err"], contraction_err
                )
                telemetry_out["z_norms"].extend(z_norm[idx_act].tolist())
                telemetry_out["e_norms"].extend(torch.linalg.norm(e_p, dim=-1).tolist())
                telemetry_out["delta_P_norms"].extend(delta_p_norm.tolist())
                telemetry_out["P_norms_after"].extend(torch.linalg.norm(P_next_c, dim=(-2, -1)).tolist())

        # Assign ONLY target block (ctx_act); non-target block (1 - ctx_act) stays bitwise identical!
        new_P[idx_act, ctx_act] = P_next_c
        return new_P


class PlasticCTMOnlineArm:
    """
    Strict runtime wrapper enforcing E2-T_TYPED_PUBLIC_OBSERVATION firewall:
    exposes ONLY observe(), predict(), on_feedback(), reset(), holding opaque handle ledger,
    actual allocated trace fields, and intervention switches (eta_0, frozen_P).
    """

    def __init__(
        self,
        model: PlasticCTMFastPW64,
        *,
        eta_0: float = PlasticCTMFastPW64.ETA_0_DEFAULT,
        freeze_at_tick: Optional[int] = None,
    ) -> None:
        self.model = model
        self.eta_0 = float(eta_0)
        self.freeze_at_tick = freeze_at_tick
        self.name = f"PlasticCTM_FastP_W{model.width}_T{model.T_within}"
        self.h: Optional[torch.Tensor] = None
        self.M_payload: Optional[torch.Tensor] = None
        self.M_meta: Optional[torch.Tensor] = None
        self.P_blocks: Optional[torch.Tensor] = None
        self.tick = 0
        self.handle_ledger: Dict[str, Dict[str, Any]] = {}
        self.consumed_handles: set[str] = set()
        self.current_x: Optional[torch.Tensor] = None
        self.current_ev_qidx: Optional[torch.Tensor] = None
        self.current_ev_qctx: Optional[torch.Tensor] = None
        self.latest_probs: Optional[torch.Tensor] = None
        self.latest_z: Optional[torch.Tensor] = None
        self.telemetry: Dict[str, Any] = {}

    def reset(self) -> None:
        self.model.eval()
        self.h = torch.zeros(1, self.model.width, dtype=torch.float32)
        self.M_payload = torch.zeros(1, 8, 8, dtype=torch.float32)
        self.M_meta = torch.full((1, 8, 4), -1.0, dtype=torch.float32)
        self.P_blocks = torch.zeros(1, 2, 16, 16, dtype=torch.float32)
        self.tick = 0
        self.handle_ledger.clear()
        self.consumed_handles.clear()
        self.current_x = None
        self.latest_probs = None
        self.latest_z = None
        self.telemetry = {
            "updates": 0,
            "skipped_small_or_nonfinite": 0,
            "clip_hits": 0,
            "max_contraction_identity_err": 0.0,
            "z_norms": [],
            "e_norms": [],
            "delta_P_norms": [],
            "P_norms_after": [],
            "max_live_trace_entries": 0,
            "p_bytes_sha_history": [],
            "non_target_block_byte_preserved": True,
        }

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        x_np = encode_e2t_event(ev)
        x_t = torch.from_numpy(x_np).unsqueeze(0)
        q_idx = torch.tensor([addr_to_idx(ev.queried_address)], dtype=torch.long)
        q_ctx = torch.tensor([int(ev.queried_address[0])], dtype=torch.long)
        self.current_x = x_t
        self.current_ev_qidx = q_idx
        self.current_ev_qctx = q_ctx

        with torch.no_grad():
            if ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None:
                o_idx = torch.tensor([addr_to_idx(ev.observed_address)], dtype=torch.long)
                obs_val_vec = self.model.m_write_obs(torch.cat([self.h, x_t], dim=-1))
                self.M_payload, self.M_meta = self.model.write_M_slot(
                    self.M_payload,
                    self.M_meta,
                    o_idx,
                    torch.tensor([True]),
                    obs_val_vec,
                    is_fb=False,
                )

            logits, self.h, z_final, _, _ = self.model.infer_step(
                x_t, q_idx, q_ctx, self.h, self.M_payload, self.P_blocks
            )
            probs = torch.softmax(logits, dim=-1).squeeze(0)
            self.latest_probs = probs
            self.latest_z = z_final.squeeze(0)

        self.handle_ledger[ev.event_handle] = {
            "z_src": self.latest_z.detach().clone(),
            "p_src": self.latest_probs.detach().clone(),
            "conf_src": float(torch.max(self.latest_probs).item()),
            "obs_match_src": 1.0 if ev.correspondence == "MATCH" else 0.0,
            "local_ctx_src": int(ev.queried_address[0]),
            "qry_addr_src": ev.queried_address,
            "local_tick": self.tick,
        }
        self.telemetry["max_live_trace_entries"] = max(
            self.telemetry["max_live_trace_entries"], len(self.handle_ledger)
        )

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        arr = self.latest_probs.detach().cpu().numpy().astype(np.float64)
        return (arr / arr.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        frozen_now = (self.freeze_at_tick is not None) and (self.tick >= self.freeze_at_tick)
        with torch.no_grad():
            for it in items:
                if it.source_handle in self.consumed_handles:
                    raise AssertionError(f"Duplicate feedback handle rejected: {it.source_handle}")
                if it.source_handle not in self.handle_ledger:
                    raise AssertionError(f"Unknown feedback handle rejected: {it.source_handle}")
                snap = self.handle_ledger.pop(it.source_handle)
                self.consumed_handles.add(it.source_handle)
                if it.source_key != snap["qry_addr_src"]:
                    raise AssertionError(
                        f"Misassociated key for {it.source_handle}: {it.source_key} != {snap['qry_addr_src']}"
                    )

                age = max(0, self.tick - snap["local_tick"])
                fb_np = encode_feedback_vec(it.source_key, int(it.true_value), age)
                fb_t = torch.from_numpy(fb_np).unsqueeze(0)

                # Feedback M write before/alongside P update (Lock 03 explicit order)
                s_idx = torch.tensor([addr_to_idx(it.source_key)], dtype=torch.long)
                fb_val_vec = self.model.m_write_fb(torch.cat([self.h, fb_t], dim=-1))
                self.M_payload, self.M_meta = self.model.write_M_slot(
                    self.M_payload,
                    self.M_meta,
                    s_idx,
                    torch.tensor([True]),
                    fb_val_vec,
                    is_fb=True,
                    src_tick=torch.tensor([snap["local_tick"]], dtype=torch.long),
                )
                self.h = self.model.gru_fb(fb_t, self.h)

                # Byte-level hash of non-target P block BEFORE update
                tgt_ctx = snap["local_ctx_src"]
                other_ctx = 1 - tgt_ctx
                sha_other_before = tensor_bytes_sha256(self.P_blocks[0, other_ctx])

                self.P_blocks = self.model.apply_P_delta_update(
                    self.P_blocks,
                    target_ctx=torch.tensor([tgt_ctx], dtype=torch.long),
                    active_mask=torch.tensor([True]),
                    z_src=snap["z_src"].unsqueeze(0),
                    p_src=snap["p_src"].unsqueeze(0),
                    y_true=torch.tensor([int(it.true_value)], dtype=torch.long),
                    obs_match_src=torch.tensor([snap["obs_match_src"]], dtype=torch.float32),
                    eta_0=self.eta_0,
                    frozen_P=frozen_now,
                    telemetry_out=self.telemetry,
                )

                sha_other_after = tensor_bytes_sha256(self.P_blocks[0, other_ctx])
                if sha_other_before != sha_other_after:
                    self.telemetry["non_target_block_byte_preserved"] = False
                    raise AssertionError("Non-target P block mutated!")

        self.telemetry["p_bytes_sha_history"].append(
            (self.tick, tensor_bytes_sha256(self.P_blocks))
        )
