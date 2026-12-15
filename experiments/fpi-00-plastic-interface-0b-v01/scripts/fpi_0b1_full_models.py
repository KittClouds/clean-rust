"""
FPI-00 Stage 0B.1 Full Matched Architecture Suite + Tier 0 B6b Local Delta Comparator.
Preserves pilot modules untouched; strict CPU-only, E2-T public interface, <= 50,000 total elements.
Implements:
  - Tier 0 extra ref: B6b_KeyDeltaSGD (bounded local key-indexed online delta SGD, zero RNN/CTM)
  - Tier 1: R0_Plain_GRU_W64 (35,619p), R1_Addressable_Fixed_GRU_W64 (35,619p, per-slot routing)
  - Tier 2: CTM_Base_W64 (41,931p, T_within in {1, 4})
  - Tier 3: UnifiedCMMCtrl_W64 (43,387p with use_M=True/False; + 512 static P_init = 43,899p CI-06)
  - Tier 4: PlasticCTM_FastP_W64_T4 (43,457 fixed + 96 M + 512 P = 44,065 total; from fpi_0b1_models.py)
Includes batched causal runners AND serial strict wrappers for Gate 00 parity proof (<= 1e-5).
"""
from __future__ import annotations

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
EXP_0A3T_SCRIPTS = EXP_0B_DIR.parent / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"
sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import E2TPublicEvent, FeedbackItem  # noqa: E402
from fpi_0a3t_baselines import addr_to_idx, encode_e2t_event, encode_feedback_vec  # noqa: E402
from fpi_0b1_models import (  # noqa: E402
    CTMBaseW64,
    PlasticCTMFastPW64,
    PlasticCTMOnlineArm,
    tensor_bytes_sha256,
    effective_rank_and_svals,
)


# ---------------------------------------------------------------------------
# Tier 0: B6b_KeyDeltaSGD (Bounded Ordinary Local Delta Rule on 8 Keys)
# ---------------------------------------------------------------------------
class B6bKeyDeltaSGD:
    """
    Bounded ordinary local key-indexed online softmax delta-SGD comparator (zero RNN, zero CTM, zero offline params).
    Maintains an 8 x 3 weight logit table updated via source-time cross-entropy SGD on due feedback,
    optionally fusing MATCH current obs with weight alpha_obs (tuned strictly on DEV_TUNE).
    """

    def __init__(self, lr: float = 1.5, decay: float = 0.05, alpha_obs: float = 0.5) -> None:
        self.name = f"B6b_KeyDeltaSGD_lr{lr}_dec{decay}_ao{alpha_obs}"
        self.lr = float(lr)
        self.decay = float(decay)
        self.alpha_obs = float(alpha_obs)
        self.param_count = 0
        self.mutable_elements = 24  # 8 x 3 floats
        self.w = np.zeros((8, 3), dtype=np.float64)
        self.handle_ledger: Dict[str, Tuple[int, np.ndarray, Tuple[int, int, int]]] = {}
        self.tick = 0

    def reset(self) -> None:
        self.w.fill(0.0)
        self.handle_ledger.clear()
        self.tick = 0

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        q_idx = addr_to_idx(ev.queried_address)
        if self.alpha_obs > 0.0 and ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None and ev.observed_value_idx is not None:
            o_idx = addr_to_idx(ev.observed_address)
            # Soft observation bias update toward observed label
            logits = self.w[o_idx]
            logits = logits - np.max(logits)
            p = np.exp(logits)
            p /= p.sum()
            tgt = np.zeros(3, dtype=np.float64)
            tgt[int(ev.observed_value_idx)] = 1.0
            self.w[o_idx] = (1.0 - 0.5 * self.decay) * self.w[o_idx] + (self.alpha_obs * self.lr) * (tgt - p)
            self.w[o_idx] = np.clip(self.w[o_idx], -6.0, 6.0)

        logits_q = self.w[q_idx]
        logits_q = logits_q - np.max(logits_q)
        p_q = np.exp(logits_q)
        p_q /= p_q.sum()
        self.handle_ledger[ev.event_handle] = (self.tick, p_q, ev.queried_address)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        if ev.event_handle in self.handle_ledger:
            return self.handle_ledger[ev.event_handle][1].tolist()
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown handle: {it.source_handle}")
            _, p_src, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            s_idx = addr_to_idx(it.source_key)
            tgt = np.zeros(3, dtype=np.float64)
            tgt[int(it.true_value)] = 1.0
            # Recompute residual using current logits or source residual (exact source delta)
            self.w[s_idx] = (1.0 - self.decay) * self.w[s_idx] + self.lr * (tgt - p_src)
            self.w[s_idx] = np.clip(self.w[s_idx], -6.0, 6.0)


# ---------------------------------------------------------------------------
# Tier 1: R1_Addressable_Fixed_GRU_W64 (35,619p matching R0_Plain_GRU_W64!)
# ---------------------------------------------------------------------------
class R1AddressableFixedGRUW64(nn.Module):
    """
    Addressable Fixed Recurrent Controller (width W=64, T_within=1):
    Exact 35,619 fixed parameters matching R0_Plain_GRU_W64!
    Recurrent state h_slots in R^{8 x 64} stores per-key hidden vectors.
    On observation (when obs_present), updates slot `obs_idx`; reads slot `q_idx` at prediction;
    on feedback, updates slot `src_key_idx`. Tests isolated slot recurrence WITHOUT CTM T>1 or P_t.
    """

    def __init__(self, width: int = 64, seed: int = 20261204) -> None:
        super().__init__()
        torch.manual_seed(seed)
        self.width = width
        # Exact same module sizes as B7GRUNet (32->64 GRU, 20->64 GRU, (64+32)->3 Linear = 35,619!)
        self.gru_obs = nn.GRUCell(32, width)
        self.gru_fb = nn.GRUCell(20, width)
        self.head = nn.Linear(width + 32, 3)

    def forward_episode_batch(self, batch: Dict[str, torch.Tensor]) -> Tuple[torch.Tensor, torch.Tensor]:
        X_obs = batch["X_obs"]
        B = X_obs.shape[0]
        b_arange = torch.arange(B, dtype=torch.long)
        h_slots = torch.zeros(B, 8, self.width, dtype=torch.float32)
        logits_hist = []

        for t in range(64):
            x_t = X_obs[:, t, :]
            o_mask = batch["O_mask"][:, t]
            o_idx = batch["O_idx"][:, t]
            q_idx = batch["Q_idx"][:, t]

            # Update addressed observation slot if obs present, else only run on queried slot if MATCH
            if bool(o_mask.any()):
                h_o_old = h_slots[b_arange, o_idx]
                h_o_new = self.gru_obs(x_t, h_o_old)
                new_slots = h_slots.clone()
                idx_a = torch.nonzero(o_mask, as_tuple=False).squeeze(-1)
                new_slots[idx_a, o_idx[idx_a]] = h_o_new[idx_a]
                h_slots = new_slots

            # Read queried slot (and refine queried slot once for query alignment when no obs wrote to q_idx)
            h_q = h_slots[b_arange, q_idx]
            need_q_step = (~o_mask) | (o_idx != q_idx)
            if bool(need_q_step.any()):
                h_q_upd = self.gru_obs(x_t, h_q)
                h_q_out = torch.where(need_q_step.unsqueeze(-1), h_q_upd, h_q)
            else:
                h_q_out = h_q

            logits_hist.append(self.head(torch.cat([h_q_out, x_t], dim=-1)))

            fb_m = batch["FB_due_mask"][:, t]
            if bool(fb_m.any()):
                s_idx = batch["FB_src_key_idx"][:, t]
                h_s_old = h_slots[b_arange, s_idx]
                h_s_new = self.gru_fb(batch["FB_due_vec"][:, t, :], h_s_old)
                new_slots_fb = h_slots.clone()
                idx_fb = torch.nonzero(fb_m, as_tuple=False).squeeze(-1)
                new_slots_fb[idx_fb, s_idx[idx_fb]] = h_s_new[idx_fb]
                h_slots = new_slots_fb

        all_logits = torch.stack(logits_hist, dim=1)
        loss = nn.CrossEntropyLoss()(all_logits.reshape(-1, 3), batch["Y_tgt"].reshape(-1))
        return loss, all_logits


# ---------------------------------------------------------------------------
# Tier 3: Unified CMM Controller (W64, T=4): M-enabled, M-disabled, MatchedFixedP
# ---------------------------------------------------------------------------
class UnifiedCMMCtrlW64(nn.Module):
    """
    Unified CMM-inspired T_within=4 controller sharing exact 43,387-param cell topology with PlasticCTM_FastP_W64_T4:
      - use_M=True, use_fixed_P=False  -> CMM_Ctrl_W64_T4 (43,387 fixed + 96 M)
      - use_M=False, use_fixed_P=False -> CMM_MDisabled_W64_T4 (43,387 fixed, M completely disabled throughout train & eval)
      - use_M=True, use_fixed_P=True   -> CMM_MatchedFixedP_W64_T4 (43,899 fixed = +512 static P_init + 96 M)
    Supports CI-04 mid-episode reset_M hook.
    """

    def __init__(
        self,
        width: int = 64,
        T_within: int = 4,
        use_M: bool = True,
        use_fixed_P: bool = False,
        seed: int = 20261204,
    ) -> None:
        super().__init__()
        torch.manual_seed(seed)
        self.width = width
        self.T_within = T_within
        self.use_M = bool(use_M)
        self.use_fixed_P = bool(use_fixed_P)

        self.gru_obs = nn.GRUCell(56, width)
        self.gru_fb = nn.GRUCell(20, width)
        self.proj_z = nn.Linear(width + 40, 16)
        self.m_write_obs = nn.Linear(width + 32, 8)
        self.m_write_fb = nn.Linear(width + 20, 8)
        self.out_head = nn.Linear(width + 40, 3)

        if self.use_fixed_P:
            self.fixed_P = nn.Parameter(0.05 * torch.randn(2, 16, 16))
        else:
            self.fixed_P = None

    def parameter_census(self) -> Dict[str, int]:
        fixed_p = sum(p.numel() for p in self.parameters())
        m_el = 96 if self.use_M else 0
        return {
            "fixed_trainable_total": fixed_p,
            "retained_M_elements": m_el,
            "mutable_P_elements": 0,
            "total_accounted_elements": fixed_p + m_el,
        }

    def forward_episode_batch(
        self,
        batch: Dict[str, torch.Tensor],
        *,
        reset_M_at_step: Optional[int] = None,
        zero_M_read: bool = False,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        X_obs = batch["X_obs"]
        B = X_obs.shape[0]
        b_arange = torch.arange(B, dtype=torch.long)
        h = torch.zeros(B, self.width, dtype=torch.float32)
        M_payload = torch.zeros(B, 8, 8, dtype=torch.float32)
        M_meta = torch.full((B, 8, 4), -1.0, dtype=torch.float32)
        logits_hist = []

        for t in range(64):
            if reset_M_at_step is not None and t == reset_M_at_step:
                M_payload = torch.zeros_like(M_payload)
                M_meta = torch.full_like(M_meta, -1.0)

            x_t = X_obs[:, t, :]
            q_idx = batch["Q_idx"][:, t]
            q_ctx = batch["Q_ctx"][:, t]
            o_idx = batch["O_idx"][:, t]
            o_mask = batch["O_mask"][:, t]

            if self.use_M and bool(o_mask.any()):
                obs_v = torch.tanh(self.m_write_obs(torch.cat([h, x_t], dim=-1)))
                new_M = M_payload.clone()
                idx_a = torch.nonzero(o_mask, as_tuple=False).squeeze(-1)
                slots = o_idx[idx_a]
                new_M[idx_a, slots] = 0.5 * new_M[idx_a, slots] + 0.5 * obs_v[idx_a]
                M_payload = new_M

            if not self.use_M or zero_M_read:
                m_q = torch.zeros(B, 8, dtype=torch.float32)
            else:
                m_q = M_payload[b_arange, q_idx]

            for _ in range(self.T_within):
                z_raw = torch.tanh(self.proj_z(torch.cat([h, x_t, m_q], dim=-1)))
                z_norm = torch.sqrt(torch.sum(z_raw * z_raw, dim=-1, keepdim=True) + 1e-12)
                z_t = z_raw / torch.clamp(z_norm, min=0.25)
                if self.use_fixed_P and self.fixed_P is not None:
                    u_p = torch.bmm(self.fixed_P[q_ctx], z_t.unsqueeze(-1)).squeeze(-1)
                else:
                    u_p = torch.zeros(B, 16, dtype=torch.float32)
                h = self.gru_obs(torch.cat([x_t, m_q, u_p], dim=-1), h)

            logits_hist.append(self.out_head(torch.cat([h, x_t, m_q], dim=-1)))

            fb_m = batch["FB_due_mask"][:, t]
            if bool(fb_m.any()):
                fb_vec = batch["FB_due_vec"][:, t, :]
                if self.use_M:
                    s_idx = batch["FB_src_key_idx"][:, t]
                    src_t = batch["FB_src_step"][:, t].float()
                    fb_v = torch.tanh(self.m_write_fb(torch.cat([h, fb_vec], dim=-1)))
                    idx_fb = torch.nonzero(fb_m, as_tuple=False).squeeze(-1)
                    sl_fb = s_idx[idx_fb]
                    prev_t = M_meta[idx_fb, sl_fb, 0]
                    valid = src_t[idx_fb] > prev_t
                    if bool(valid.any()):
                        va = idx_fb[valid]
                        vs = sl_fb[valid]
                        new_M2 = M_payload.clone()
                        new_meta = M_meta.clone()
                        new_M2[va, vs] = fb_v[va]
                        new_meta[va, vs, 0] = src_t[va]
                        M_payload = new_M2
                        M_meta = new_meta
                h_fb = self.gru_fb(fb_vec, h)
                h = torch.where(fb_m.unsqueeze(-1), h_fb, h)

        all_logits = torch.stack(logits_hist, dim=1)
        loss = nn.CrossEntropyLoss()(all_logits.reshape(-1, 3), batch["Y_tgt"].reshape(-1))
        return loss, all_logits


# ---------------------------------------------------------------------------
# Serial Runtime Wrappers for Tier 1-3 Batched vs Serial Parity Verification
# ---------------------------------------------------------------------------
class GenericBatchParityArm:
    """Wraps a 1-world serial inference pass cleanly via E2TPublicEvent FIFO for strict Gate 00 parity proof."""

    def __init__(self, model_kind: str, model: nn.Module, *, T_within: int = 4) -> None:
        self.model_kind = model_kind
        self.model = model
        self.T_within = T_within
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.h: Optional[torch.Tensor] = None
        self.h_slots: Optional[torch.Tensor] = None
        self.M_payload: Optional[torch.Tensor] = None
        self.M_meta: Optional[torch.Tensor] = None
        self.latest_probs: Optional[torch.Tensor] = None

    def reset(self) -> None:
        self.model.eval()
        self.tick = 0
        self.handle_ledger.clear()
        self.h = torch.zeros(1, self.model.width, dtype=torch.float32)
        self.h_slots = torch.zeros(1, 8, self.model.width, dtype=torch.float32)
        self.M_payload = torch.zeros(1, 8, 8, dtype=torch.float32)
        self.M_meta = torch.full((1, 8, 4), -1.0, dtype=torch.float32)
        self.latest_probs = None

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        x_t = torch.from_numpy(encode_e2t_event(ev)).unsqueeze(0)
        q_idx = torch.tensor([addr_to_idx(ev.queried_address)], dtype=torch.long)
        q_ctx = torch.tensor([int(ev.queried_address[0])], dtype=torch.long)
        with torch.no_grad():
            if self.model_kind == "R1":
                o_mask = ev.observed_presence and ev.observed_is_eligible and (ev.observed_address is not None)
                o_i = addr_to_idx(ev.observed_address) if o_mask else 0
                if o_mask:
                    self.h_slots[0, o_i] = self.model.gru_obs(x_t, self.h_slots[:, o_i]).squeeze(0)
                q_i = int(q_idx.item())
                h_q = self.h_slots[:, q_i]
                if (not o_mask) or (o_i != q_i):
                    h_q = self.model.gru_obs(x_t, h_q)
                logits = self.model.head(torch.cat([h_q, x_t], dim=-1))
            elif self.model_kind == "CTM":
                logits, self.h = self.model.forward_step(x_t, self.h, T_within=self.T_within)
            elif self.model_kind == "CMM":
                if self.model.use_M and ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None:
                    o_i = addr_to_idx(ev.observed_address)
                    obs_v = torch.tanh(self.model.m_write_obs(torch.cat([self.h, x_t], dim=-1)))
                    self.M_payload[0, o_i] = 0.5 * self.M_payload[0, o_i] + 0.5 * obs_v[0]
                m_q = self.M_payload[:, int(q_idx.item())] if self.model.use_M else torch.zeros(1, 8)
                for _ in range(self.T_within):
                    z_raw = torch.tanh(self.model.proj_z(torch.cat([self.h, x_t, m_q], dim=-1)))
                    z_norm = torch.sqrt(torch.sum(z_raw * z_raw, dim=-1, keepdim=True) + 1e-12)
                    z_t = z_raw / torch.clamp(z_norm, min=0.25)
                    u_p = torch.bmm(self.model.fixed_P[q_ctx], z_t.unsqueeze(-1)).squeeze(-1) if (self.model.use_fixed_P and self.model.fixed_P is not None) else torch.zeros(1, 16)
                    self.h = self.model.gru_obs(torch.cat([x_t, m_q, u_p], dim=-1), self.h)
                logits = self.model.out_head(torch.cat([self.h, x_t, m_q], dim=-1))
            else:
                raise ValueError(self.model_kind)
            self.latest_probs = torch.softmax(logits, dim=-1).squeeze(0)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        arr = self.latest_probs.detach().cpu().numpy().astype(np.float64)
        return (arr / arr.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        with torch.no_grad():
            for it in items:
                if it.source_handle not in self.handle_ledger:
                    raise AssertionError(f"Unknown handle: {it.source_handle}")
                src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
                if it.source_key != exp_key:
                    raise AssertionError(f"Misassociated handle: {it.source_key} != {exp_key}")
                # Convert 1-based tick to 0-based step idx matching batch format
                src_step_0 = src_tick - 1
                age = max(0, (self.tick - 1) - src_step_0)
                fb_t = torch.from_numpy(encode_feedback_vec(it.source_key, it.true_value, age)).unsqueeze(0)
                s_i = addr_to_idx(it.source_key)
                if self.model_kind == "R1":
                    self.h_slots[0, s_i] = self.model.gru_fb(fb_t, self.h_slots[:, s_i]).squeeze(0)
                elif self.model_kind == "CTM":
                    self.h = self.model.feedback_step(fb_t, self.h)
                elif self.model_kind == "CMM":
                    if self.model.use_M and float(src_step_0) > float(self.M_meta[0, s_i, 0].item()):
                        fb_v = torch.tanh(self.model.m_write_fb(torch.cat([self.h, fb_t], dim=-1)))
                        self.M_payload[0, s_i] = fb_v[0]
                        self.M_meta[0, s_i, 0] = float(src_step_0)
                    self.h = self.model.gru_fb(fb_t, self.h)
