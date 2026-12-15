"""Clean-room PyTorch neural, memory, and plastic specimens for AE-01 (`S1..S4` + `S3-SEAM`).

Clean-room attribution notice:
- `CMMInspiredMachine` (`S2_CMM`) is a clean-room mathematical reimplementation inspired by
  SakanaAI Continuous Memory Machines (`cmm.py`), adapted to AE-01's batch-first
  dual-head interface with explicit `soft_sink` vs `explicit_noop` ablation and
  `S2-MDISABLED` / `S2-FIXED` controls.
- `FPIErrorPlasticMachine` (`S3_FPI`) and `SEAMExecDevVariant` (`S3_SEAM`) implement the
  FPI normalized delta-rule fast weights (`FAST-WEIGHT-UPDATE-SPEC.md`) with Clock-I
  lawful delayed feedback (`trace_fifo`) and explicit `(e, d)` execution/development split.
- `PlasticCTMSyncMachine` (`S4_PLASTIC_CTM`) is a clean-room mathematical reimplementation
  inspired by SakanaAI Plastic-CTM (`ctm.py`), using activity-driven pairwise neuron
  synchronization (`alpha_t`, `beta_t`, `S_t`) and Frobenius-scaled orthogonal+plastic
  weights without FPI supervised error residuals.
"""

from __future__ import annotations

import copy
import hashlib
import math
from dataclasses import asdict, dataclass, field
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import torch
import torch.nn as nn
import torch.nn.functional as F

from .capsule_io import (
    DEFAULT_DEV_HMAC_KEY,
    DEFAULT_SCHEMA_ID,
    DecodedCapsule,
    decode_capsule,
    decode_tensor_map,
    encode_capsule,
    encode_tensor_map,
)
from .vocab_and_encoding import (
    AUTHORITY_TO_ID,
    AE01Vocabulary,
    DIAGNOSTIC_MODES,
    MAX_CONTAINERS,
    MAX_PROMPT_TOKENS,
    N_OBS_STATES,
    N_REL_CLASSES,
    N_SYM_CLASSES,
    collate_episode_batch,
)

SUPPORTED_FAMILIES = (
    "S1_MLP",
    "S1_GRU",
    "S2_CMM",
    "S3_FPI",
    "S3_SEAM",
    "S4_PLASTIC_CTM",
)

SUPPORTED_STRUCTURAL_MODES = (
    "none",
    "typed_role_slots",
    "bilinear_interaction",
    "tp_binding",
)


@dataclass
class SpecimenConfig:
    family: str = "S1_GRU"
    control: str = "STANDARD"
    width: int = 32
    T_ticks: int = 2
    sink_mode: str = "soft_sink"
    structural_mode: str = "none"
    diagnostic_mode: str = "D0_RAW"
    vocab_size: int = field(default_factory=lambda: AE01Vocabulary().vocab_size)
    # S2 CMM parameters
    m_stm: int = 8
    k_ltm: int = 8
    n_heads: int = 4
    # S3 FPI / SEAM parameters
    n_slots: int = 8
    d_m: int = 16
    d_p: int = 16
    n_ctx: int = 2
    p_max: float = 4.0
    lambda_p: float = 0.02
    eta_max: float = 0.5
    novelty_thresh: float = 0.05
    # S4 Plastic-CTM parameters
    d_syn: int = 16
    trace_len: int = 8

    def __post_init__(self) -> None:
        if self.family not in SUPPORTED_FAMILIES:
            raise ValueError(f"Unsupported family {self.family!r}; expected one of {SUPPORTED_FAMILIES}")
        if self.width not in (32, 64):
            raise ValueError(f"width must be 32 or 64, got {self.width}")
        if self.T_ticks not in (1, 2, 4, 8):
            raise ValueError(f"T_ticks must be in {{1, 2, 4, 8}}, got {self.T_ticks}")
        if self.sink_mode not in ("soft_sink", "explicit_noop"):
            raise ValueError(f"Invalid sink_mode {self.sink_mode!r}")
        if self.structural_mode not in SUPPORTED_STRUCTURAL_MODES:
            raise ValueError(f"Invalid structural_mode {self.structural_mode!r}")
        if self.diagnostic_mode not in DIAGNOSTIC_MODES:
            raise ValueError(f"Invalid diagnostic_mode {self.diagnostic_mode!r}")


class ThreeClockLedger:
    """Enforces Clock I (experience dedup), Clock II (internal ticks), Clock III (commits)."""

    def __init__(self) -> None:
        self.reset()

    def reset(self) -> None:
        self.event_consumption_ledger: Dict[str, str] = {}
        self.pending_feedback: List[Dict[str, Any]] = []
        self.receipts: List[Dict[str, Any]] = []
        self.continuation_cursor: int = 0
        self.clock_ii_ticks_total: int = 0
        self.clock_iii_commit_version: int = 0
        self.stop_flags: Dict[str, bool] = {
            "STOP_READ_CERTIFIED": False,
            "STOP_TICK_CERTIFIED": False,
            "STOP_WRITE_CERTIFIED": False,
            "STOP_UPDATE_CERTIFIED": False,
            "STOP_COMMIT": False,
            "STOP_POLICY": False,
            "STOP_BUDGET": False,
        }

    def check_clock_i(self, event_id: str, payload_hash: str, authority: str) -> str:
        """Return ACCEPTED, REPLAY_SKIPPED, CONFLICT_REJECTED, or WITHHELD_NO_UPDATE."""
        if authority == "CONFLICT":
            self.receipts.append({"event_id": event_id, "status": "CONFLICT_REJECTED", "reason": "authority_conflict"})
            return "CONFLICT_REJECTED"

        prev_hash = self.event_consumption_ledger.get(event_id)
        if prev_hash is not None:
            if prev_hash == payload_hash:
                self.receipts.append({"event_id": event_id, "status": "REPLAY_SKIPPED"})
                return "REPLAY_SKIPPED"
            self.receipts.append({"event_id": event_id, "status": "CONFLICT_REJECTED", "reason": "hash_mismatch"})
            return "CONFLICT_REJECTED"

        self.event_consumption_ledger[event_id] = payload_hash
        self.continuation_cursor += 1
        if authority in ("WITHHELD", "SHAM"):
            self.receipts.append({"event_id": event_id, "status": "WITHHELD_NO_UPDATE", "authority": authority})
            return "WITHHELD_NO_UPDATE"

        self.receipts.append({"event_id": event_id, "status": "ACCEPTED", "authority": authority})
        return "ACCEPTED"

    def record_clock_ii_ticks(self, n_ticks: int) -> None:
        self.clock_ii_ticks_total += int(n_ticks)
        self.stop_flags["STOP_TICK_CERTIFIED"] = True

    def commit_clock_iii(self, reason: str = "checkpoint") -> int:
        self.clock_iii_commit_version += 1
        self.stop_flags["STOP_COMMIT"] = True
        self.receipts.append({"clock": "III", "version": self.clock_iii_commit_version, "reason": reason})
        return self.clock_iii_commit_version

    def to_dict(self) -> Dict[str, Any]:
        return {
            "event_consumption_ledger": dict(self.event_consumption_ledger),
            "pending_feedback": copy.deepcopy(self.pending_feedback),
            "continuation_cursor": int(self.continuation_cursor),
            "clock_ii_ticks_total": int(self.clock_ii_ticks_total),
            "clock_iii_commit_version": int(self.clock_iii_commit_version),
            "stop_flags": dict(self.stop_flags),
            "receipt_count": len(self.receipts),
        }

    def load_dict(self, data: Mapping[str, Any]) -> None:
        self.event_consumption_ledger = {
            str(k): str(v) for k, v in (data.get("event_consumption_ledger") or {}).items()
        }
        self.pending_feedback = copy.deepcopy(list(data.get("pending_feedback") or []))
        self.continuation_cursor = int(data.get("continuation_cursor", 0))
        self.clock_ii_ticks_total = int(data.get("clock_ii_ticks_total", 0))
        self.clock_iii_commit_version = int(data.get("clock_iii_commit_version", 0))
        loaded_flags = data.get("stop_flags") or {}
        for k in self.stop_flags:
            if k in loaded_flags:
                self.stop_flags[k] = bool(loaded_flags[k])


class RMSNorm(nn.Module):
    """Root-mean-square normalization over the last dimension."""

    def __init__(self, dim: int, eps: float = 1e-6) -> None:
        super().__init__()
        self.eps = eps
        self.weight = nn.Parameter(torch.ones(dim))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        rms = torch.sqrt(torch.mean(x * x, dim=-1, keepdim=True) + self.eps)
        return (x / rms) * self.weight


class SuperLinearGLU(nn.Module):
    """Per-slot / per-neuron independent linear transformation + GLU activation.

    Operates on `[B, N, D_in]` -> `[B, N, D_out]` via batched `einsum`, preserving
    per-neuron private dynamics without Python loops.
    """

    def __init__(self, n_units: int, d_in: int, d_out: int) -> None:
        super().__init__()
        self.n_units = n_units
        self.d_in = d_in
        self.d_out = d_out
        scale = 1.0 / math.sqrt(max(1, d_in))
        self.weight = nn.Parameter(torch.randn(n_units, d_in, 2 * d_out) * scale)
        self.bias = nn.Parameter(torch.zeros(n_units, 2 * d_out))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        # x: [B, N, D_in]
        proj = torch.einsum("bni,nio->bno", x, self.weight) + self.bias.unsqueeze(0)
        a, b = proj.chunk(2, dim=-1)
        return a * torch.sigmoid(b)


class MatchedEpisodeEncoder(nn.Module):
    """Shared text/world/query encoder matched identically across all specimens `S1..S4`."""

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__()
        d = cfg.width
        self.d_model = d

        self.token_emb = nn.Embedding(cfg.vocab_size, d, padding_idx=0)
        self.pos_emb = nn.Embedding(MAX_PROMPT_TOKENS, d)
        self.d1_span_emb = nn.Embedding(8, d, padding_idx=0)
        self.d2_handle_emb = nn.Embedding(MAX_CONTAINERS + 1, d, padding_idx=0)
        self.obs_emb = nn.Embedding(N_OBS_STATES, d)
        self.role_emb = nn.Embedding(12, d)
        self.handle_emb = nn.Embedding(MAX_CONTAINERS, d)
        self.query_kind_emb = nn.Embedding(2, d)
        self.auth_emb = nn.Embedding(5, d)

        self.seq_gru = nn.GRU(d, d, batch_first=True, bidirectional=True)
        self.seq_proj = nn.Linear(2 * d, d)
        self.attn_score = nn.Linear(d, 1)
        self.ast_proj = nn.Linear(d, d)

        self.slot_proj = nn.Linear(4 * d, d)
        self.slot_txt_attn = nn.MultiheadAttention(d, num_heads=cfg.n_heads, batch_first=True)
        self.slot_txt_ln = nn.LayerNorm(d)
        self.trans_proj = nn.Linear(3 * d, d)
        self.world_pool_proj = nn.Linear(d, d)
        self.sup_fuse = nn.Sequential(
            nn.Linear(4 * d, d),
            nn.LayerNorm(d),
            nn.GELU(),
        )
        self.qry_fuse = nn.Sequential(
            nn.Linear(4 * d, d),
            nn.LayerNorm(d),
            nn.GELU(),
        )
        self.rel_target_proj = nn.Linear(2 * d, d)
        self.sym_emb = nn.Embedding(N_SYM_CLASSES, d)

    def _encode_token_seq(
        self,
        token_ids: torch.Tensor,
        token_mask: torch.Tensor,
        d1_spans: Optional[torch.Tensor] = None,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        # token_ids: [N, L]
        N, L = token_ids.shape
        pos = torch.arange(L, device=token_ids.device).unsqueeze(0).expand(N, L)
        x = self.token_emb(token_ids) + self.pos_emb(pos)
        if d1_spans is not None:
            x = x + self.d1_span_emb(d1_spans)
        out_bi, _ = self.seq_gru(x)
        out = self.seq_proj(out_bi)
        logits = self.attn_score(out).squeeze(-1)
        logits = logits.masked_fill(token_mask == 0, -1e9)
        weights = torch.softmax(logits, dim=-1)
        has_tok = (token_mask.sum(dim=-1, keepdim=True) > 0).float()
        weights = weights * has_tok
        pooled = torch.sum(out * weights.unsqueeze(-1), dim=1)
        return pooled, out

    def _encode_world_slots(
        self,
        obs_vals: torch.Tensor,
        role_ids: torch.Tensor,
        surface_ids: torch.Tensor,
        c_mask: torch.Tensor,
        seq_hidden: Optional[torch.Tensor] = None,
        seq_mask: Optional[torch.Tensor] = None,
        d2_handles: Optional[torch.Tensor] = None,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        N = obs_vals.shape[0]
        handles = torch.arange(MAX_CONTAINERS, device=obs_vals.device).unsqueeze(0).expand(N, MAX_CONTAINERS)
        h_emb = self.handle_emb(handles)
        o_emb = self.obs_emb(obs_vals)
        r_emb = self.role_emb(role_ids.clamp(0, 11))
        s_emb = self.token_emb(surface_ids)
        if d2_handles is not None:
            h_emb = h_emb + self.d2_handle_emb(d2_handles)
        slots = torch.tanh(self.slot_proj(torch.cat([o_emb, r_emb, h_emb, s_emb], dim=-1)))
        if seq_hidden is not None and seq_mask is not None:
            key_pad = (seq_mask == 0)
            # Guard all-padded rows from NaN softmax
            all_pad = key_pad.all(dim=-1)
            if bool(all_pad.any()):
                key_pad = key_pad.clone()
                key_pad[all_pad, 0] = False
            ctx_txt, _ = self.slot_txt_attn(slots, seq_hidden, seq_hidden, key_padding_mask=key_pad)
            slots = self.slot_txt_ln(slots + ctx_txt * (~all_pad).view(N, 1, 1).float())
        slots = slots * c_mask.unsqueeze(-1)
        denom = c_mask.sum(dim=-1, keepdim=True).clamp(min=1.0)
        pooled = self.world_pool_proj(slots.sum(dim=1) / denom)
        return slots, pooled

    def encode_all_support_steps(
        self,
        batch: Mapping[str, Any],
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        """Vectorized encoding of all `S_max` support events + pre-feedback vectors in one pass."""
        tok_ids = batch["support_tokens"]         # [B, S, T_p]
        B, S, T_p = tok_ids.shape
        N = B * S
        tok_mask = batch["support_mask"].reshape(N, T_p)
        d1 = batch["support_d1_spans"].reshape(N, T_p)
        txt_vec, seq_h = self._encode_token_seq(tok_ids.reshape(N, T_p), tok_mask, d1_spans=d1)

        T_a = batch["support_ast_tokens"].shape[-1]
        ast_mask = batch["support_ast_mask"].reshape(N, T_a)
        ast_has = (ast_mask.sum(dim=-1, keepdim=True) > 0).float()
        ast_vec_raw, _ = self._encode_token_seq(batch["support_ast_tokens"].reshape(N, T_a), ast_mask)
        txt_vec = txt_vec + self.ast_proj(ast_vec_raw) * ast_has

        role_ids = batch["role_ids"].unsqueeze(1).expand(B, S, MAX_CONTAINERS).reshape(N, MAX_CONTAINERS)
        surf_ids = batch["surface_ids"].unsqueeze(1).expand(B, S, MAX_CONTAINERS).reshape(N, MAX_CONTAINERS)
        c_mask = batch["query_container_mask"].unsqueeze(1).expand(B, S, MAX_CONTAINERS).reshape(N, MAX_CONTAINERS)
        d2 = batch["support_d2_handles"].reshape(N, MAX_CONTAINERS)
        init_obs = batch["support_initial_obs"].reshape(N, MAX_CONTAINERS)
        final_obs = batch["support_final_obs"].reshape(N, MAX_CONTAINERS)
        fa = batch["support_final_avail"].reshape(N, 1, 1)

        init_slots, init_pool = self._encode_world_slots(
            init_obs, role_ids, surf_ids, c_mask, seq_hidden=seq_h, seq_mask=tok_mask, d2_handles=d2
        )
        final_slots, _ = self._encode_world_slots(
            final_obs, role_ids, surf_ids, c_mask, seq_hidden=seq_h, seq_mask=tok_mask, d2_handles=d2
        )
        trans_slots = torch.tanh(
            self.trans_proj(torch.cat([init_slots, final_slots * fa, (final_slots - init_slots) * fa], dim=-1))
        ) * c_mask.unsqueeze(-1)
        denom = c_mask.sum(dim=-1, keepdim=True).clamp(min=1.0)
        trans_pool = self.world_pool_proj(trans_slots.sum(dim=1) / denom)

        a_vec = self.auth_emb(batch["support_authority_id"].reshape(N))
        x_sup = self.sup_fuse(torch.cat([txt_vec, init_pool, trans_pool, a_vec], dim=-1))
        x_sup_pre = self.sup_fuse(torch.cat([txt_vec, init_pool, torch.zeros_like(trans_pool), a_vec], dim=-1))
        x_sup = x_sup.view(B, S, self.d_model)
        x_sup_pre = x_sup_pre.view(B, S, self.d_model)
        trans_slots = trans_slots.view(B, S, MAX_CONTAINERS, self.d_model)
        local_ctx = (batch["role_ids"][:, 0] % 2).long()
        return x_sup, trans_slots, local_ctx, x_sup_pre

    def encode_support_step(
        self,
        batch: Mapping[str, Any],
        s_idx: int,
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Encode support step `s_idx` -> `(x_sup [B, d], sup_slots [B, 6, d], local_ctx [B])`."""
        tok_ids = batch["support_tokens"][:, s_idx]
        tok_mask = batch["support_mask"][:, s_idx]
        d1 = batch["support_d1_spans"][:, s_idx]
        d2 = batch["support_d2_handles"][:, s_idx]
        ast_ids = batch["support_ast_tokens"][:, s_idx]
        ast_mask = batch["support_ast_mask"][:, s_idx]
        init_obs = batch["support_initial_obs"][:, s_idx]
        final_obs = batch["support_final_obs"][:, s_idx]
        final_avail = batch["support_final_avail"][:, s_idx]
        auth_id = batch["support_authority_id"][:, s_idx]
        role_ids = batch["role_ids"]
        surf_ids = batch["surface_ids"]
        c_mask = batch["query_container_mask"]

        txt_vec, seq_h = self._encode_token_seq(tok_ids, tok_mask, d1_spans=d1)
        ast_has = (ast_mask.sum(dim=-1, keepdim=True) > 0).float()
        ast_raw, _ = self._encode_token_seq(ast_ids, ast_mask)
        txt_vec = txt_vec + self.ast_proj(ast_raw) * ast_has

        init_slots, init_pool = self._encode_world_slots(
            init_obs, role_ids, surf_ids, c_mask, seq_hidden=seq_h, seq_mask=tok_mask, d2_handles=d2
        )
        final_slots, _ = self._encode_world_slots(
            final_obs, role_ids, surf_ids, c_mask, seq_hidden=seq_h, seq_mask=tok_mask, d2_handles=d2
        )
        fa = final_avail.view(-1, 1, 1)
        trans_slots = torch.tanh(
            self.trans_proj(torch.cat([init_slots, final_slots * fa, (final_slots - init_slots) * fa], dim=-1))
        ) * c_mask.unsqueeze(-1)
        denom = c_mask.sum(dim=-1, keepdim=True).clamp(min=1.0)
        trans_pool = self.world_pool_proj(trans_slots.sum(dim=1) / denom)

        a_vec = self.auth_emb(auth_id)
        x_sup = self.sup_fuse(torch.cat([txt_vec, init_pool, trans_pool, a_vec], dim=-1))
        local_ctx = (role_ids[:, 0] % 2).long()
        return x_sup, trans_slots, local_ctx

    def encode_query(
        self,
        batch: Mapping[str, Any],
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Encode `QueryItem` -> `(q_vec [B, d], q_slots [B, 6, d], local_ctx [B])`."""
        txt_vec, seq_h = self._encode_token_seq(
            batch["query_tokens"],
            batch["query_mask"],
            d1_spans=batch["query_d1_spans"],
        )
        ast_has = (batch["query_ast_mask"].sum(dim=-1, keepdim=True) > 0).float()
        ast_raw, _ = self._encode_token_seq(batch["query_ast_tokens"], batch["query_ast_mask"])
        txt_vec = txt_vec + self.ast_proj(ast_raw) * ast_has

        q_slots, q_pool = self._encode_world_slots(
            batch["query_initial_obs"],
            batch["role_ids"],
            batch["surface_ids"],
            batch["query_container_mask"],
            seq_hidden=seq_h,
            seq_mask=batch["query_mask"],
            d2_handles=batch["query_d2_handles"],
        )

        kind_vec = self.query_kind_emb(batch["query_kind"])
        rel_h = self.handle_emb(batch["query_rel_handle"])
        rel_s = self.sym_emb(batch["query_rel_sym"])
        rel_vec = self.rel_target_proj(torch.cat([rel_h, rel_s], dim=-1)) * batch["query_has_rel"].unsqueeze(-1)

        q_vec = self.qry_fuse(torch.cat([txt_vec, q_pool, kind_vec, rel_vec], dim=-1))
        local_ctx = (batch["role_ids"][:, 0] % 2).long()
        return q_vec, q_slots, local_ctx


class SharedPredictionHeads(nn.Module):
    """Shared dual prediction heads + targeted structural diagnostic modules."""

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__()
        d = cfg.width
        self.d_model = d
        self.structural_mode = cfg.structural_mode

        if self.structural_mode == "none":
            self.fuse = nn.Sequential(nn.Linear(2 * d, d), nn.LayerNorm(d), nn.GELU())
        elif self.structural_mode == "typed_role_slots":
            self.slot_attn = nn.MultiheadAttention(d, num_heads=4, batch_first=True)
            self.slot_ln = nn.LayerNorm(d)
            self.fuse = nn.Sequential(nn.Linear(3 * d, d), nn.LayerNorm(d), nn.GELU())
        elif self.structural_mode == "bilinear_interaction":
            self.u_proj = nn.Linear(d, d)
            self.v_proj = nn.Linear(d, d)
            self.fuse = nn.Sequential(nn.Linear(3 * d, d), nn.LayerNorm(d), nn.GELU())
        elif self.structural_mode == "tp_binding":
            self.n_roles = 4
            self.r_dim = max(4, d // 4)
            self.role_proj = nn.Linear(d, self.n_roles * self.r_dim)
            self.filler_proj = nn.Linear(d, self.n_roles * self.r_dim)
            self.tp_out = nn.Linear(self.n_roles * self.r_dim * self.r_dim, d)
            self.fuse = nn.Sequential(nn.Linear(3 * d, d), nn.LayerNorm(d), nn.GELU())
        else:
            raise ValueError(f"Unsupported structural_mode {self.structural_mode!r}")

        self.slot_world_head = nn.Sequential(
            nn.Linear(2 * d, d),
            nn.GELU(),
            nn.Linear(d, N_SYM_CLASSES),
        )
        self.rel_head = nn.Sequential(
            nn.Linear(d, d),
            nn.GELU(),
            nn.Linear(d, N_REL_CLASSES),
        )
        self.abstain_head = nn.Sequential(
            nn.Linear(d, d // 2),
            nn.GELU(),
            nn.Linear(d // 2, 1),
        )

    def forward(
        self,
        e_read: torch.Tensor,
        q_vec: torch.Tensor,
        q_slots: torch.Tensor,
        container_mask: torch.Tensor,
    ) -> Dict[str, torch.Tensor]:
        B = e_read.shape[0]
        if self.structural_mode == "none":
            fused = self.fuse(torch.cat([e_read, q_vec], dim=-1))
            slots_ctx = q_slots
        elif self.structural_mode == "typed_role_slots":
            kv = torch.cat([e_read.unsqueeze(1), q_slots], dim=1)
            attn_out, _ = self.slot_attn(q_slots, kv, kv)
            slots_ctx = self.slot_ln(q_slots + attn_out)
            slot_summary = slots_ctx.mean(dim=1)
            fused = self.fuse(torch.cat([e_read, q_vec, slot_summary], dim=-1))
        elif self.structural_mode == "bilinear_interaction":
            inter = torch.tanh(self.u_proj(e_read)) * torch.tanh(self.v_proj(q_vec))
            fused = self.fuse(torch.cat([e_read, q_vec, inter], dim=-1))
            slots_ctx = q_slots
        else:  # tp_binding
            roles = torch.tanh(self.role_proj(q_vec)).view(B, self.n_roles, self.r_dim)
            fillers = torch.tanh(self.filler_proj(e_read)).view(B, self.n_roles, self.r_dim)
            tp = torch.einsum("bri,brj->brij", roles, fillers).reshape(B, -1)
            tp_vec = self.tp_out(tp)
            fused = self.fuse(torch.cat([e_read, q_vec, tp_vec], dim=-1))
            slots_ctx = q_slots

        fused_exp = fused.unsqueeze(1).expand(B, MAX_CONTAINERS, self.d_model)
        world_logits = self.slot_world_head(torch.cat([fused_exp, slots_ctx], dim=-1))
        # Keep masked padded containers cleanly near zero logit variation if needed by consumers
        world_logits = world_logits * container_mask.unsqueeze(-1)
        rel_logits = self.rel_head(fused)
        abstain_logit = self.abstain_head(fused)
        return {
            "world_logits": world_logits,
            "rel_logits": rel_logits,
            "abstain_logit": abstain_logit,
        }


class AEBaseSpecimen(nn.Module):
    """Unified base contract for all AE-01 neural, memory, and plastic specimens."""

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__()
        self.config = cfg
        self.encoder = MatchedEpisodeEncoder(cfg)
        self.heads = SharedPredictionHeads(cfg)
        self.ledger = ThreeClockLedger()
        self.vocab = AE01Vocabulary()
        self._active_batch_size = 1
        self._runtime_e: Dict[str, torch.Tensor] = {}
        self._runtime_d: Dict[str, torch.Tensor] = {}

    def _apply(self, fn):
        super()._apply(fn)
        self._runtime_e = {k: fn(v) for k, v in self._runtime_e.items()}
        self._runtime_d = {k: fn(v) for k, v in self._runtime_d.items()}
        return self

    def _ensure_runtime_state(self) -> None:
        if not self._runtime_e:
            self.reset_episode(batch_size=self._active_batch_size, device=self.device)

    @classmethod
    def instantiate(cls, config: SpecimenConfig) -> "AEBaseSpecimen":
        return build_specimen(config)

    @property
    def device(self) -> torch.device:
        return next(self.parameters()).device

    def parameter_count(self, trainable_only: bool = False) -> int:
        if trainable_only:
            return sum(p.numel() for p in self.parameters() if p.requires_grad)
        return sum(p.numel() for p in self.parameters())

    def fixed_params_sha256(self) -> str:
        h = hashlib.sha256()
        for name, param in sorted(self.named_parameters()):
            arr = param.detach().to(device="cpu", dtype=torch.float32).contiguous().numpy()
            h.update(name.encode("utf-8"))
            h.update(arr.tobytes())
        return h.hexdigest()

    def _init_episode_states(
        self, batch_size: int, device: torch.device
    ) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        raise NotImplementedError

    def _support_step_differentiable(
        self,
        e_state: Dict[str, torch.Tensor],
        d_state: Dict[str, torch.Tensor],
        x_sup: torch.Tensor,
        sup_slots: torch.Tensor,
        local_ctx: torch.Tensor,
        batch: Mapping[str, Any],
        s_idx: int,
        update_mask: torch.Tensor,
    ) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        raise NotImplementedError

    def _query_readout_differentiable(
        self,
        e_state: Dict[str, torch.Tensor],
        d_state: Dict[str, torch.Tensor],
        q_vec: torch.Tensor,
        q_slots: torch.Tensor,
        local_ctx: torch.Tensor,
        batch: Mapping[str, Any],
    ) -> Tuple[torch.Tensor, Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        raise NotImplementedError

    def reset_episode(self, batch_size: int = 1, device: Optional[torch.device | str] = None) -> None:
        dev = torch.device(device) if device is not None else self.device
        self._active_batch_size = int(batch_size)
        self.ledger.reset()
        e_st, d_st = self._init_episode_states(self._active_batch_size, dev)
        self._runtime_e = e_st
        self._runtime_d = d_st

    def forward(self, batch: Mapping[str, Any]) -> Dict[str, Any]:
        """Differentiable batch-first forward pass across support events + Clock-II query ticks."""
        sup_tokens = batch["support_tokens"]
        B, S_max, _ = sup_tokens.shape
        dev = sup_tokens.device

        e_state, d_state = self._init_episode_states(B, dev)
        sup_valid = batch["support_valid"]
        sup_auth = batch["support_authority_id"]

        all_x_sup, all_sup_slots, local_ctx, all_x_sup_pre = self.encoder.encode_all_support_steps(batch)
        batch_ctx = dict(batch)
        batch_ctx["_cached_x_sup_pre"] = all_x_sup_pre

        for s_idx in range(S_max):
            # Lawful authority mask: LAWFUL_OBSERVED (0) or NOISY_OBS (1) update; WITHHELD/CONFLICT/SHAM skipped
            lawful = (sup_auth[:, s_idx] <= AUTHORITY_TO_ID["NOISY_OBS"]) & sup_valid[:, s_idx]
            e_state, d_state = self._support_step_differentiable(
                e_state,
                d_state,
                all_x_sup[:, s_idx],
                all_sup_slots[:, s_idx],
                local_ctx,
                batch_ctx,
                s_idx,
                lawful.float(),
            )

        q_vec, q_slots, q_ctx = self.encoder.encode_query(batch)
        e_read, e_final, d_final = self._query_readout_differentiable(
            e_state, d_state, q_vec, q_slots, q_ctx, batch
        )
        preds = self.heads(e_read, q_vec, q_slots, batch["query_container_mask"])
        preds["aux"] = {"e_state": e_final, "d_state": d_final}
        return preds

    @torch.no_grad()
    def observe(self, event: Mapping[str, Any], *, n_containers: int, containers_meta: Optional[Sequence[Mapping[str, Any]]] = None) -> str:
        """Observe a single `SupportEvent` through Clock-I dedup/conflict checking."""
        self._ensure_runtime_state()
        ep_stub = {
            "episode_id": str(event.get("event_id", "ep")).split(":")[0],
            "n_containers": n_containers,
            "containers_meta": list(containers_meta or []),
            "support_events": [event],
            "query": {"query_id": "stub", "query_kind": "EXECUTION", "prompt_text": "", "initial_obs": [-1] * n_containers},
        }
        batch = collate_episode_batch(
            [ep_stub],
            vocab=self.vocab,
            mode=self.config.diagnostic_mode,
            include_targets=False,
            device=self.device,
        )
        ev_id = batch["support_event_ids"][0][0]
        p_hash = batch["support_payload_hashes"][0][0]
        auth = batch["support_authorities"][0][0]

        status = self.ledger.check_clock_i(ev_id, p_hash, auth)
        if status != "ACCEPTED":
            return status

        x_sup, sup_slots, local_ctx = self.encoder.encode_support_step(batch, 0)
        mask = torch.ones((1,), dtype=torch.float32, device=self.device)
        e_next, d_next = self._support_step_differentiable(
            self._runtime_e, self._runtime_d, x_sup, sup_slots, local_ctx, batch, 0, mask
        )
        self._runtime_e = e_next
        self._runtime_d = d_next
        self.ledger.stop_flags["STOP_WRITE_CERTIFIED"] = True
        self.ledger.stop_flags["STOP_UPDATE_CERTIFIED"] = True
        return status

    @torch.no_grad()
    def acquire(self, episode: Mapping[str, Any]) -> List[str]:
        """Reset episode state (if cursor==0) and acquire all `support_events` through Clock-I."""
        self.reset_episode(batch_size=1, device=self.device)
        return self.resume_acquisition(episode)

    @torch.no_grad()
    def resume_acquisition(self, episode: Mapping[str, Any]) -> List[str]:
        """Continue acquiring `support_events` preserving existing `ThreeClockLedger` & state."""
        self._ensure_runtime_state()
        batch = collate_episode_batch(
            [episode],
            vocab=self.vocab,
            mode=self.config.diagnostic_mode,
            include_targets=False,
            device=self.device,
        )
        S_max = batch["support_tokens"].shape[1]
        statuses: List[str] = []
        for s_idx in range(S_max):
            if not bool(batch["support_valid"][0, s_idx]):
                continue
            ev_id = batch["support_event_ids"][0][s_idx]
            p_hash = batch["support_payload_hashes"][0][s_idx]
            auth = batch["support_authorities"][0][s_idx]
            status = self.ledger.check_clock_i(ev_id, p_hash, auth)
            statuses.append(status)
            if status != "ACCEPTED":
                continue
            x_sup, sup_slots, local_ctx = self.encoder.encode_support_step(batch, s_idx)
            mask = torch.ones((1,), dtype=torch.float32, device=self.device)
            self._runtime_e, self._runtime_d = self._support_step_differentiable(
                self._runtime_e, self._runtime_d, x_sup, sup_slots, local_ctx, batch, s_idx, mask
            )
        self.ledger.stop_flags["STOP_WRITE_CERTIFIED"] = True
        self.ledger.stop_flags["STOP_UPDATE_CERTIFIED"] = True
        return statuses

    @torch.no_grad()
    def execute(self, episode_or_query: Mapping[str, Any], *, mutate_runtime: bool = False) -> Dict[str, torch.Tensor]:
        """Execute query with `T_ticks` Clock-II ticks. Read-only on active `(e, d)` by default."""
        self._ensure_runtime_state()
        if "query" in episode_or_query:
            ep = dict(episode_or_query)
            ep["support_events"] = []
        else:
            n_c = len(episode_or_query.get("initial_obs") or []) or MAX_CONTAINERS
            ep = {
                "episode_id": "exec_q",
                "n_containers": n_c,
                "containers_meta": [],
                "support_events": [],
                "query": episode_or_query,
            }
        batch = collate_episode_batch(
            [ep],
            vocab=self.vocab,
            mode=self.config.diagnostic_mode,
            include_targets=False,
            device=self.device,
        )
        q_vec, q_slots, q_ctx = self.encoder.encode_query(batch)
        e_in = {k: v.clone() for k, v in self._runtime_e.items()}
        d_in = {k: v.clone() for k, v in self._runtime_d.items()}
        e_read, e_out, d_out = self._query_readout_differentiable(e_in, d_in, q_vec, q_slots, q_ctx, batch)
        preds = self.heads(e_read, q_vec, q_slots, batch["query_container_mask"])
        self.ledger.record_clock_ii_ticks(self.config.T_ticks)
        self.ledger.stop_flags["STOP_READ_CERTIFIED"] = True
        if mutate_runtime:
            self._runtime_e = e_out
            self._runtime_d = d_out
        return preds

    def inspect_state(self) -> Dict[str, Any]:
        self._ensure_runtime_state()
        e_sq = sum(float((v.detach().float() ** 2).sum().item()) for v in self._runtime_e.values())
        d_sq = sum(float((v.detach().float() ** 2).sum().item()) for v in self._runtime_d.values())
        active_bytes = sum(v.numel() * v.element_size() for v in self._runtime_e.values()) + sum(
            v.numel() * v.element_size() for v in self._runtime_d.values()
        )
        return {
            "family": self.config.family,
            "control": self.config.control,
            "width": self.config.width,
            "T_ticks": self.config.T_ticks,
            "structural_mode": self.config.structural_mode,
            "e_norm": math.sqrt(e_sq),
            "d_norm": math.sqrt(d_sq),
            "active_state_bytes": int(active_bytes),
            "trainable_params": self.parameter_count(trainable_only=True),
            "total_params": self.parameter_count(trainable_only=False),
            "ledger": self.ledger.to_dict(),
        }

    def fork(self) -> "AEBaseSpecimen":
        """Deep-clone specimen weights, runtime `(e, d)` tensors, and ThreeClockLedger."""
        self._ensure_runtime_state()
        clone = build_specimen(copy.deepcopy(self.config)).to(self.device)
        clone.load_state_dict(copy.deepcopy(self.state_dict()))
        clone._active_batch_size = self._active_batch_size
        clone._runtime_e = {k: v.detach().clone() for k, v in self._runtime_e.items()}
        clone._runtime_d = {k: v.detach().clone() for k, v in self._runtime_d.items()}
        clone.ledger.load_dict(self.ledger.to_dict())
        return clone

    def extract_capsule(
        self,
        *,
        capability_id: str = "ae01.specimen",
        parent_gen: str = "gen0",
        manifest_id: str = "ae01.dev.manifest",
        hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
    ) -> bytes:
        """Serialize slow parameters, execution state `e`, and developmental state `d` to `AE_CAPSULE_V1`."""
        self._ensure_runtime_state()
        self.ledger.commit_clock_iii("extract_capsule")
        param_tensors = {k: v for k, v in self.state_dict().items()}
        exec_payload = {
            "specimen_config": asdict(self.config),
            "fixed_params_sha256": self.fixed_params_sha256(),
            "tensors": encode_tensor_map(param_tensors),
            "acquired_execution_state": {
                "tensors": encode_tensor_map(self._runtime_e),
            },
        }
        dev_payload = {
            "developmental_state": {
                "tensors": encode_tensor_map(self._runtime_d),
            },
            "pending_feedback": copy.deepcopy(self.ledger.pending_feedback),
            "continuation_cursor": int(self.ledger.continuation_cursor),
            "event_consumption_ledger": dict(self.ledger.event_consumption_ledger),
            "clock_ii_ticks_total": int(self.ledger.clock_ii_ticks_total),
            "clock_iii_commit_version": int(self.ledger.clock_iii_commit_version),
            "stop_flags": dict(self.ledger.stop_flags),
        }
        auth_payload = {
            "evidence_manifest_identity": manifest_id,
            "permitted_operation_contract": "RESEARCH_HOLD_EXEC_AND_ACQUIRE",
            "expected_parent_gen": parent_gen,
            "generation_authority": "PROPOSED_RESEARCH_HOLD",
            "state_only_verified": True,
        }
        return encode_capsule(
            capability_id=capability_id,
            parent_gen=parent_gen,
            schema_id=DEFAULT_SCHEMA_ID,
            exec_op=f"{self.config.family}:{self.config.control}:Q",
            upd_op=f"{self.config.family}:{self.config.control}:U",
            manifest_id=manifest_id,
            execution_payload=exec_payload,
            development_payload=dev_payload,
            authority_payload=auth_payload,
            hmac_key=hmac_key,
        )

    def restore_decoded_capsule(self, decoded: DecodedCapsule, *, restore_mode: str = "FULL") -> None:
        """Atomically restore decoded capsule into this specimen (`FULL` or `CR1_EXEC_ONLY`)."""
        if restore_mode not in ("FULL", "CR1_EXEC_ONLY"):
            raise ValueError(f"Invalid restore_mode {restore_mode!r}")

        dev = self.device
        # Stage everything into temporary variables first so failure leaves self untouched
        param_tensors = decoded.execution.get("tensors_decoded")
        if param_tensors is None:
            param_tensors = decode_tensor_map(decoded.execution.get("tensors", {}), device=dev)
        else:
            param_tensors = {k: v.to(device=dev) for k, v in param_tensors.items()}

        exec_state_raw = (decoded.execution.get("acquired_execution_state") or {}).get("tensors_decoded")
        if exec_state_raw is None:
            exec_state_raw = decode_tensor_map(
                (decoded.execution.get("acquired_execution_state") or {}).get("tensors", {}), device=dev
            )
        else:
            exec_state_raw = {k: v.to(device=dev) for k, v in exec_state_raw.items()}

        if restore_mode == "FULL":
            dev_state_raw = (decoded.development.get("developmental_state") or {}).get("tensors_decoded")
            if dev_state_raw is None:
                dev_state_raw = decode_tensor_map(
                    (decoded.development.get("developmental_state") or {}).get("tensors", {}), device=dev
                )
            else:
                dev_state_raw = {k: v.to(device=dev) for k, v in dev_state_raw.items()}
            ledger_snapshot = {
                "event_consumption_ledger": decoded.development.get("event_consumption_ledger", {}),
                "pending_feedback": decoded.development.get("pending_feedback", []),
                "continuation_cursor": decoded.development.get("continuation_cursor", 0),
                "clock_ii_ticks_total": decoded.development.get("clock_ii_ticks_total", 0),
                "clock_iii_commit_version": decoded.development.get("clock_iii_commit_version", 0),
                "stop_flags": decoded.development.get("stop_flags", {}),
            }
        else:
            # CR1_EXEC_ONLY: keep acquired execution `e`, reset developmental `d` and ledger fresh
            _, dev_state_raw = self._init_episode_states(1, dev)
            ledger_snapshot = {}

        # Atomic swap after all validations pass
        self.load_state_dict(param_tensors, strict=True)
        self._runtime_e = exec_state_raw
        self._runtime_d = dev_state_raw
        self.ledger.reset()
        if ledger_snapshot:
            self.ledger.load_dict(ledger_snapshot)

    def restore_capsule(
        self,
        capsule_bytes: bytes,
        *,
        hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
        expected_parent_gen: Optional[str] = None,
        restore_mode: str = "FULL",
    ) -> DecodedCapsule:
        decoded = decode_capsule(
            capsule_bytes,
            hmac_key=hmac_key,
            expected_parent_gen=expected_parent_gen,
            device=self.device,
        )
        self.restore_decoded_capsule(decoded, restore_mode=restore_mode)
        return decoded


# ---------------------------------------------------------------------------
# S1: Conventional GRU & Static MLP Diagnostic
# ---------------------------------------------------------------------------


class StaticMLPDiagnostic(AEBaseSpecimen):
    """`AE01-S1-MLP`: Static pooled support encoder + MLP readout without recurrent ticks."""

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__(cfg)
        d = cfg.width
        self.pool_proj = nn.Sequential(nn.Linear(2 * d, d), nn.LayerNorm(d), nn.GELU())

    def _init_episode_states(self, batch_size: int, device: torch.device) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        d = self.config.width
        return (
            {
                "sum_sup": torch.zeros((batch_size, d), device=device),
                "count_sup": torch.zeros((batch_size, 1), device=device),
            },
            {"d_stub": torch.zeros((batch_size, 1), device=device)},
        )

    def _support_step_differentiable(
        self, e_state, d_state, x_sup, sup_slots, local_ctx, batch, s_idx, update_mask
    ):
        m = update_mask.unsqueeze(-1)
        return (
            {
                "sum_sup": e_state["sum_sup"] + m * x_sup,
                "count_sup": e_state["count_sup"] + m,
            },
            d_state,
        )

    def _query_readout_differentiable(self, e_state, d_state, q_vec, q_slots, local_ctx, batch):
        mean_sup = e_state["sum_sup"] / e_state["count_sup"].clamp(min=1.0)
        e_read = self.pool_proj(torch.cat([mean_sup, q_vec], dim=-1))
        return e_read, e_state, d_state


class ConventionalGRU(AEBaseSpecimen):
    """`AE01-S1`: Conventional GRU accumulating support events + `T_ticks` Clock-II ticks."""

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__(cfg)
        d = cfg.width
        self.gru = nn.GRUCell(d, d)
        self.tick_in = nn.Linear(d, d)

    def _init_episode_states(self, batch_size: int, device: torch.device) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        d = self.config.width
        return (
            {"h": torch.zeros((batch_size, d), device=device)},
            {"d_stub": torch.zeros((batch_size, 1), device=device)},
        )

    def _support_step_differentiable(
        self, e_state, d_state, x_sup, sup_slots, local_ctx, batch, s_idx, update_mask
    ):
        h = e_state["h"]
        h_cand = self.gru(x_sup, h)
        m = update_mask.unsqueeze(-1)
        h_next = m * h_cand + (1.0 - m) * h
        return {"h": h_next}, d_state

    def _query_readout_differentiable(self, e_state, d_state, q_vec, q_slots, local_ctx, batch):
        h = e_state["h"]
        q_drive = torch.tanh(self.tick_in(q_vec))
        for _ in range(self.config.T_ticks):
            h = self.gru(q_drive, h)
        return h, {"h": h}, d_state


# ---------------------------------------------------------------------------
# S2: Sakana CMM-Inspired Nonlinear Memory Machine
# ---------------------------------------------------------------------------


class MemoryTransformerBlock(nn.Module):
    """Pre-LN Multihead Self-Attention + FFN over `[sink_or_noop, ltm, stm]`."""

    def __init__(self, d_model: int, n_heads: int, sink_mode: str) -> None:
        super().__init__()
        self.d_model = d_model
        self.n_heads = n_heads
        self.d_head = d_model // n_heads
        assert d_model % n_heads == 0
        self.sink_mode = sink_mode

        self.ln1 = nn.LayerNorm(d_model)
        self.q_proj = nn.Linear(d_model, d_model)
        self.k_proj = nn.Linear(d_model, d_model)
        self.v_proj = nn.Linear(d_model, d_model)
        self.out_proj = nn.Linear(d_model, d_model)

        if sink_mode == "soft_sink":
            self.sink_token = nn.Parameter(torch.randn(1, 1, d_model) * 0.02)
        else:
            # explicit_noop: learnable key for attention competition, strictly ZERO value!
            self.noop_key = nn.Parameter(torch.randn(1, 1, d_model) * 0.02)

        self.ln2 = nn.LayerNorm(d_model)
        self.ffn = nn.Sequential(
            nn.Linear(d_model, 2 * d_model),
            nn.GELU(),
            nn.Linear(2 * d_model, d_model),
        )

    def forward(self, tokens: torch.Tensor) -> torch.Tensor:
        # tokens: [B, L, d_model]
        B, L, D = tokens.shape
        x_norm = self.ln1(tokens)

        q = self.q_proj(x_norm)
        k_body = self.k_proj(x_norm)
        v_body = self.v_proj(x_norm)

        if self.sink_mode == "soft_sink":
            sink = self.ln1(self.sink_token.expand(B, 1, D))
            k_sink = self.k_proj(sink)
            v_sink = self.v_proj(sink)
        else:
            k_sink = self.noop_key.expand(B, 1, D)
            v_sink = torch.zeros((B, 1, D), device=tokens.device, dtype=tokens.dtype)

        k = torch.cat([k_sink, k_body], dim=1)
        v = torch.cat([v_sink, v_body], dim=1)

        q_h = q.view(B, L, self.n_heads, self.d_head).transpose(1, 2)
        k_h = k.view(B, L + 1, self.n_heads, self.d_head).transpose(1, 2)
        v_h = v.view(B, L + 1, self.n_heads, self.d_head).transpose(1, 2)

        attn_scores = torch.matmul(q_h, k_h.transpose(-2, -1)) / math.sqrt(self.d_head)
        attn_probs = torch.softmax(attn_scores, dim=-1)
        attn_out = torch.matmul(attn_probs, v_h).transpose(1, 2).contiguous().view(B, L, D)

        h = tokens + self.out_proj(attn_out)
        h = h + self.ffn(self.ln2(h))
        return h


class CMMInspiredMachine(AEBaseSpecimen):
    """`AE01-S2`: Clean-room CMM-inspired STM + persistent LTM + MemoryUpdater + GLU NLM.

    Controls:
    - `STANDARD`: full STM + LTM + MemoryUpdater + SuperLinearGLU NLM.
    - `S2-MDISABLED`: excludes LTM tokens from attention & updates (STM-only control).
    - `S2-FIXED`: freezes LTM at initialization (`ltm_init`), disabling within-episode LTM writes.
    """

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__(cfg)
        d = cfg.width
        self.m_stm = cfg.m_stm
        self.k_ltm = cfg.k_ltm

        self.ltm_init = nn.Parameter(torch.randn(1, cfg.k_ltm, d) * 0.02)
        self.mem_block = MemoryTransformerBlock(d, cfg.n_heads, cfg.sink_mode)
        self.stm_nlm = SuperLinearGLU(cfg.m_stm, d, d)
        self.ltm_nlm = SuperLinearGLU(cfg.k_ltm, d, d)
        self.ltm_gate = nn.Linear(2 * d, d)
        self.readout_proj = nn.Sequential(nn.Linear(2 * d, d), nn.LayerNorm(d), nn.GELU())

    def _init_episode_states(self, batch_size: int, device: torch.device) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        d = self.config.width
        stm = torch.zeros((batch_size, self.m_stm, d), device=device)
        ltm = self.ltm_init.expand(batch_size, self.k_ltm, d).clone()
        return (
            {"stm": stm, "ltm": ltm},
            {"stm_cursor": torch.zeros((batch_size, 1), device=device)},
        )

    def _run_memory_step(
        self,
        stm_raw: torch.Tensor,
        ltm: torch.Tensor,
        update_ltm: bool,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        """Run `MemoryTransformerBlock` + `SuperLinearGLU`; NEVER overwrites raw `stm_raw`."""
        use_ltm = self.config.control != "S2-MDISABLED"
        if use_ltm:
            seq = torch.cat([ltm, stm_raw], dim=1)
            out = self.mem_block(seq)
            ltm_out_raw = out[:, : self.k_ltm, :]
            stm_out_raw = out[:, self.k_ltm :, :]
            ltm_cand = self.ltm_nlm(ltm_out_raw)
        else:
            stm_out_raw = self.mem_block(stm_raw)
            ltm_cand = ltm

        stm_out = self.stm_nlm(stm_out_raw)
        if use_ltm and update_ltm and self.config.control != "S2-FIXED":
            g = torch.sigmoid(self.ltm_gate(torch.cat([ltm, ltm_cand], dim=-1)))
            ltm_next = (1.0 - g) * ltm + g * ltm_cand
        else:
            ltm_next = ltm
        return stm_out, ltm_next

    def _support_step_differentiable(
        self, e_state, d_state, x_sup, sup_slots, local_ctx, batch, s_idx, update_mask
    ):
        stm = e_state["stm"]
        ltm = e_state["ltm"]
        m = update_mask.view(-1, 1, 1)

        # Shift rolling STM window cleanly without modifying masked-out batch elements
        stm_shifted = torch.cat([stm[:, 1:, :], x_sup.unsqueeze(1)], dim=1)
        stm_next = m * stm_shifted + (1.0 - m) * stm

        _, ltm_cand_next = self._run_memory_step(stm_next, ltm, update_ltm=True)
        ltm_next = m * ltm_cand_next + (1.0 - m) * ltm
        cursor = d_state["stm_cursor"] + update_mask.unsqueeze(-1)
        return {"stm": stm_next, "ltm": ltm_next}, {"stm_cursor": cursor}

    def _query_readout_differentiable(self, e_state, d_state, q_vec, q_slots, local_ctx, batch):
        stm_raw = e_state["stm"]
        ltm = e_state["ltm"]
        # Clock-II ticks attend over [ltm, stm_raw + query] without overwriting raw `stm_raw`
        stm_query_view = torch.cat([stm_raw[:, 1:, :], q_vec.unsqueeze(1)], dim=1)
        stm_out = stm_query_view
        for _ in range(self.config.T_ticks):
            stm_out, ltm = self._run_memory_step(stm_query_view, ltm, update_ltm=False)

        stm_summary = stm_out.mean(dim=1)
        if self.config.control == "S2-MDISABLED":
            ltm_summary = torch.zeros_like(stm_summary)
        else:
            ltm_summary = ltm.mean(dim=1)
        e_read = self.readout_proj(torch.cat([stm_summary, ltm_summary], dim=-1))
        return e_read, {"stm": stm_raw, "ltm": ltm}, d_state


# ---------------------------------------------------------------------------
# S3: FPI-Inspired Error-Driven Plastic Machine & S3-SEAM
# ---------------------------------------------------------------------------


class FPIErrorPlasticMachine(AEBaseSpecimen):
    """`AE01-S3`: Addressable `M_slots` + normalized delta outer-product fast weights `P_t`.

    Controls:
    - `S3-ADAPTIVE`: unguarded delta updates whenever lawful feedback is available.
    - `S3-GUARDED`: Three-Clock + novelty guard skipping low-residual/duplicate shifts.
    - `S3-FIXED`: frozen `P_0` fast weight matrix (no within-episode delta updates).
    - `S3-ZERO`: `eta = 0`, `P = 0` identically (exact parity baseline without fast weights).
    """

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__(cfg)
        d = cfg.width
        self.n_slots = cfg.n_slots
        self.d_m = cfg.d_m
        self.d_p = cfg.d_p
        self.n_ctx = cfg.n_ctx

        if cfg.control == "S3-FIXED":
            self.p_init = nn.Parameter(torch.randn(1, cfg.n_ctx, cfg.d_p, cfg.d_p) * 0.05)
        else:
            self.register_buffer("p_init", torch.zeros(1, cfg.n_ctx, cfg.d_p, cfg.d_p))

        self.slot_key_proj = nn.Linear(d, cfg.d_m)
        self.slot_val_proj = nn.Linear(d, cfg.d_m)
        self.slot_write_gate = nn.Linear(d + cfg.d_m, 1)

        self.w_a = nn.Linear(2 * d + cfg.d_m, cfg.d_p)
        self.a_ln = nn.LayerNorm(cfg.d_p)
        self.gru = nn.GRUCell(d + cfg.d_m + cfg.d_p, d)

        # Error-projection & gating for normalized delta rule (strictly source-time / feedback-due)
        self.k_src_proj = nn.Linear(d, cfg.d_p)
        self.src_world_head = nn.Linear(d, MAX_CONTAINERS * N_SYM_CLASSES)
        self.w_e = nn.Linear(MAX_CONTAINERS * N_SYM_CLASSES, cfg.d_p)
        self.w_m = nn.Linear(d, cfg.d_p)
        self.eta_head = nn.Linear(d, 1)
        self.g_upd_head = nn.Linear(MAX_CONTAINERS * N_SYM_CLASSES + 1, 1)
        self.ctx_gate = nn.Linear(2 * d, 1)
        self.read_proj = nn.Sequential(nn.Linear(d + cfg.d_m, d), nn.LayerNorm(d), nn.GELU())

    def _init_episode_states(self, batch_size: int, device: torch.device) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        d = self.config.width
        h = torch.zeros((batch_size, d), device=device)
        m_slots = torch.zeros((batch_size, self.n_slots, self.d_m), device=device)
        if self.config.control == "S3-ZERO":
            p_fast = torch.zeros((batch_size, self.n_ctx, self.d_p, self.d_p), device=device)
        else:
            p_fast = self.p_init.expand(batch_size, self.n_ctx, self.d_p, self.d_p).clone()
        d_dev = {
            "d_stabilizer": torch.zeros((batch_size, d), device=device),
            "d_history_ema": torch.zeros((batch_size, self.d_p), device=device),
        }
        return {"h": h, "m_slots": m_slots, "p_fast": p_fast}, d_dev

    def _read_memory_slots(self, m_slots: torch.Tensor, q_vec: torch.Tensor) -> torch.Tensor:
        q_k = self.slot_key_proj(q_vec)  # [B, d_m]
        scores = torch.einsum("bd,bsd->bs", q_k, m_slots) / math.sqrt(self.d_m)
        attn = torch.softmax(scores, dim=-1)
        return torch.einsum("bs,bsd->bd", attn, m_slots)

    def _select_ctx_p(self, p_fast: torch.Tensor, local_ctx: torch.Tensor) -> torch.Tensor:
        B = p_fast.shape[0]
        idx = local_ctx.clamp(0, self.n_ctx - 1)
        return p_fast[torch.arange(B, device=p_fast.device), idx]

    def _clip_frobenius(self, p_mat: torch.Tensor) -> torch.Tensor:
        p_max = float(self.config.p_max)
        norms = torch.linalg.matrix_norm(p_mat, ord="fro", dim=(-2, -1)).clamp(min=1e-6)
        scale = torch.clamp(p_max / norms, max=1.0).unsqueeze(-1).unsqueeze(-1)
        return p_mat * scale

    def _plastic_ticks(
        self,
        h: torch.Tensor,
        m_q: torch.Tensor,
        p_ctx: torch.Tensor,
        x_in: torch.Tensor,
        n_ticks: int,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        """Run `n_ticks` within-event plastic inference steps."""
        a_last = torch.zeros((h.shape[0], self.d_p), device=h.device, dtype=h.dtype)
        is_zero = self.config.control == "S3-ZERO"
        for _ in range(n_ticks):
            a_raw = torch.tanh(self.w_a(torch.cat([h, x_in, m_q], dim=-1)))
            a_t = self.a_ln(a_raw)
            if is_zero:
                u_t = torch.zeros_like(a_t)
            else:
                u_t = torch.bmm(p_ctx, a_t.unsqueeze(-1)).squeeze(-1)
            h = self.gru(torch.cat([x_in, m_q, u_t], dim=-1), h)
            a_last = a_t
        return h, a_last

    def _apply_delta_update(
        self,
        p_fast: torch.Tensor,
        local_ctx: torch.Tensor,
        a_src: torch.Tensor,
        k_src: torch.Tensor,
        e_post: torch.Tensor,
        g_upd: torch.Tensor,
        eta: torch.Tensor,
        apply_mask: torch.Tensor,
    ) -> torch.Tensor:
        if self.config.control in ("S3-ZERO", "S3-FIXED"):
            return p_fast

        B = p_fast.shape[0]
        p_ctx = self._select_ctx_p(p_fast, local_ctx)
        pred_p = torch.bmm(p_ctx, a_src.unsqueeze(-1)).squeeze(-1)
        err = e_post - pred_p
        outer = torch.bmm(err.unsqueeze(-1), k_src.unsqueeze(1))
        k_norm2 = (k_src * k_src).sum(dim=-1, keepdim=True).unsqueeze(-1) + 1e-4

        lam = float(self.config.lambda_p)
        coeff = (eta * g_upd).view(B, 1, 1)
        p_cand = (1.0 - lam) * p_ctx + coeff * (outer / k_norm2)
        p_cand = self._clip_frobenius(p_cand)

        m = apply_mask.view(B, 1, 1)
        p_ctx_next = m * p_cand + (1.0 - m) * p_ctx

        # Scatter update strictly into context block `local_ctx` (preserving other context block!)
        ctx_oh = F.one_hot(local_ctx.clamp(0, self.n_ctx - 1), num_classes=self.n_ctx).to(p_fast.dtype)
        ctx_oh = ctx_oh.view(B, self.n_ctx, 1, 1)
        return p_fast * (1.0 - ctx_oh) + p_ctx_next.unsqueeze(1) * ctx_oh

    def _compute_feedback_delta_inputs(
        self,
        h_src: torch.Tensor,
        x_sup: torch.Tensor,
        m_q: torch.Tensor,
        final_obs: torch.Tensor,
        final_avail: torch.Tensor,
        d_state: Dict[str, torch.Tensor],
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        B = h_src.shape[0]
        p_src = torch.softmax(self.src_world_head(h_src).view(B, MAX_CONTAINERS, N_SYM_CLASSES), dim=-1)
        # final_obs: 0=UNKNOWN, 1..7 -> 0..6
        obs_valid = (final_obs > 0).float() * final_avail.unsqueeze(-1)
        obs_cls = (final_obs - 1).clamp(min=0, max=N_SYM_CLASSES - 1)
        y_oh = F.one_hot(obs_cls, num_classes=N_SYM_CLASSES).float() * obs_valid.unsqueeze(-1)
        delta_err = (y_oh - p_src * obs_valid.unsqueeze(-1)).reshape(B, -1)

        k_src = torch.tanh(self.k_src_proj(x_sup))
        e_post = self.w_e(delta_err) + self.w_m(h_src) * k_src

        conf = torch.tensor(1.0, device=h_src.device).expand(B, 1) * final_avail.unsqueeze(-1)
        g_upd = torch.sigmoid(self.g_upd_head(torch.cat([torch.abs(delta_err), conf], dim=-1)))
        eta = torch.sigmoid(self.eta_head(h_src)) * float(self.config.eta_max)

        fb_mask = final_avail
        if self.config.control == "S3-GUARDED":
            # Novelty gate: skip updates with negligible residual
            err_norm = torch.linalg.vector_norm(delta_err, dim=-1)
            fb_mask = fb_mask * (err_norm >= float(self.config.novelty_thresh)).float()

        return k_src, e_post, g_upd, eta, fb_mask

    def _support_step_differentiable(
        self, e_state, d_state, x_sup, sup_slots, local_ctx, batch, s_idx, update_mask
    ):
        h = e_state["h"]
        m_slots = e_state["m_slots"]
        p_fast = e_state["p_fast"]
        B = h.shape[0]

        m_q = self._read_memory_slots(m_slots, x_sup)
        p_ctx = self._select_ctx_p(p_fast, local_ctx)
        # Source prediction strictly prior to final_obs reveal (`x_sup_pre`) so delta rule measures real surprise!
        x_pre_all = batch.get("_cached_x_sup_pre")
        x_pre = x_pre_all[:, s_idx] if x_pre_all is not None else x_sup
        h_src, a_src = self._plastic_ticks(h, m_q, p_ctx, x_pre, n_ticks=1)

        # Incorporate full lawful event observation (`x_sup`) into hidden state
        h_next, _ = self._plastic_ticks(h, m_q, p_ctx, x_sup, n_ticks=1)
        m = update_mask.unsqueeze(-1)
        h_next = m * h_next + (1.0 - m) * h

        # Addressable slot memory update
        w_key = torch.softmax(
            torch.einsum("bd,bsd->bs", self.slot_key_proj(x_sup), m_slots + 1e-4) / math.sqrt(self.d_m),
            dim=-1,
        )
        w_val = torch.tanh(self.slot_val_proj(x_sup))
        write_g = torch.sigmoid(self.slot_write_gate(torch.cat([x_sup, m_q], dim=-1))) * m
        m_slots_cand = m_slots + (write_g * w_key).unsqueeze(-1) * (w_val.unsqueeze(1) - m_slots)
        m_slots_next = m.unsqueeze(-1) * m_slots_cand + (1.0 - m.unsqueeze(-1)) * m_slots

        # Lawful feedback delta update (only when feedback_avail == 1 and Clock-I accepted)
        final_obs = batch["support_final_obs"][:, s_idx]
        final_avail = batch["support_final_avail"][:, s_idx] * update_mask
        k_src, e_post, g_upd, eta, fb_mask = self._compute_feedback_delta_inputs(
            h_src, x_pre, m_q, final_obs, final_avail, d_state
        )
        p_fast_next = self._apply_delta_update(p_fast, local_ctx, a_src, k_src, e_post, g_upd, eta, fb_mask)

        # Developmental state tracking (EMA of plastic error/key traces)
        d_stab = 0.9 * d_state["d_stabilizer"] + 0.1 * m * h_next
        d_hist = 0.9 * d_state["d_history_ema"] + 0.1 * m * e_post
        return (
            {"h": h_next, "m_slots": m_slots_next, "p_fast": p_fast_next},
            {"d_stabilizer": d_stab, "d_history_ema": d_hist},
        )

    def _query_readout_differentiable(self, e_state, d_state, q_vec, q_slots, local_ctx, batch):
        h = e_state["h"]
        m_slots = e_state["m_slots"]
        p_fast = e_state["p_fast"]
        m_q = self._read_memory_slots(m_slots, q_vec)
        p_ctx = self._select_ctx_p(p_fast, local_ctx)
        h_out, _ = self._plastic_ticks(h, m_q, p_ctx, q_vec, n_ticks=self.config.T_ticks)
        e_read = self.read_proj(torch.cat([h_out, m_q], dim=-1))
        return e_read, {"h": h_out, "m_slots": m_slots, "p_fast": p_fast}, d_state

    @torch.no_grad()
    def observe(self, event: Mapping[str, Any], *, n_containers: int, containers_meta: Optional[Sequence[Mapping[str, Any]]] = None) -> str:
        """Observe event and enqueue `trace_fifo` entry if feedback is delayed (`feedback_delay > 0`)."""
        status = super().observe(event, n_containers=n_containers, containers_meta=containers_meta)
        if status == "ACCEPTED" and int(event.get("feedback_delay", 0)) > 0:
            self.ledger.pending_feedback.append(
                {
                    "event_id": str(event.get("event_id", "")),
                    "due_step": self.ledger.continuation_cursor + int(event.get("feedback_delay", 0)),
                    "source_key": str(event.get("event_id", "")),
                    "h_norm": float(self._runtime_e["h"].norm().item()),
                }
            )
        return status


class SEAMExecDevVariant(FPIErrorPlasticMachine):
    """`S3-SEAM`: Explicit `(e, d)` execution vs developmental state separation.

    Contract invariants:
    - `Q(e, x)` (`_query_readout_differentiable`) consumes STRICTLY `e` (`h`, `m_slots`, `p_fast`)
      and NEVER reads `d` (`d_stabilizer`, `d_history_ema`). Thus arbitrary perturbations of `d`
      yield 0.0 difference in `Q(e, x)`.
    - `(e', d') = U(e, d, xi)` (`_support_step_differentiable`) uses `d` to modulate plastic
      update gating (`g_upd`, `eta`) while updating both `e` and `d`.
    """

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__(cfg)
        d = cfg.width
        self.dev_eta_mod = nn.Linear(d + cfg.d_p, 1)

    def _compute_feedback_delta_inputs(
        self,
        h_src: torch.Tensor,
        x_sup: torch.Tensor,
        m_q: torch.Tensor,
        final_obs: torch.Tensor,
        final_avail: torch.Tensor,
        d_state: Dict[str, torch.Tensor],
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        k_src, e_post, g_upd, eta, fb_mask = super()._compute_feedback_delta_inputs(
            h_src, x_sup, m_q, final_obs, final_avail, d_state
        )
        # Developmental state `d` modulates update step size during U(e, d, xi) ONLY
        d_mod = torch.sigmoid(
            self.dev_eta_mod(torch.cat([d_state["d_stabilizer"], d_state["d_history_ema"]], dim=-1))
        )
        eta_mod = eta * (0.5 + d_mod)
        return k_src, e_post, g_upd, eta_mod, fb_mask

    def _query_readout_differentiable(self, e_state, d_state, q_vec, q_slots, local_ctx, batch):
        # Strictly ignores `d_state` in Q(e, x) and passes `d_state` untouched
        h = e_state["h"]
        m_slots = e_state["m_slots"]
        p_fast = e_state["p_fast"]
        m_q = self._read_memory_slots(m_slots, q_vec)
        p_ctx = self._select_ctx_p(p_fast, local_ctx)
        h_out, _ = self._plastic_ticks(h, m_q, p_ctx, q_vec, n_ticks=self.config.T_ticks)
        e_read = self.read_proj(torch.cat([h_out, m_q], dim=-1))
        return e_read, {"h": h_out, "m_slots": m_slots, "p_fast": p_fast}, d_state


# ---------------------------------------------------------------------------
# S4: Plastic-CTM-Inspired Synchronization-Driven Machine
# ---------------------------------------------------------------------------


class PlasticCTMSyncMachine(AEBaseSpecimen):
    """`AE01-S4`: Clean-room Plastic-CTM-inspired synchronization machine.

    Uses activity-driven pairwise synchronization (`alpha_t`, `beta_t`, `S_t`) reshaped to
    `weights_plastic`, combined with orthogonal `weights_fixed` via adaptive Frobenius
    scaling, plus a per-neuron `SuperLinearGLU` NLM over the recent neuron trace.
    Clock-II ticks legitimately evolve `(z_t, trace_buf, alpha_t, beta_t, weights_plastic)`
    WITHOUT re-consuming or fabricating external Clock-I supervision!

    Controls:
    - `S4-ADAPTIVE`: unguarded synchronization evolution across support & ticks.
    - `S4-GUARDED`: Three-Clock separation + Frobenius norm bound on plastic sync weights.
    - `S4-FIXED`: freezes `alpha_t, beta_t` (plastic contribution stays at initial state).
    - `S4-NOSYNC`: disables sync fast weights (`scale = 0`, `W_eff = W_fixed`).
    """

    def __init__(self, cfg: SpecimenConfig) -> None:
        super().__init__(cfg)
        d = cfg.width
        self.d_syn = cfg.d_syn
        self.trace_len = cfg.trace_len
        self.n_pairs = cfg.d_syn * cfg.d_syn

        self.in_to_syn = nn.Linear(d, cfg.d_syn)
        self.ctrl_gru = nn.GRUCell(d + cfg.d_syn, d)

        # Orthogonal fixed synapse matrix + learnable sync decay & Frobenius scale
        w_orth = torch.empty(cfg.d_syn, cfg.d_syn)
        nn.init.orthogonal_(w_orth)
        self.weights_fixed = nn.Parameter(w_orth)
        self.decay_rate_raw = nn.Parameter(torch.full((1, self.n_pairs), -1.0))
        self.beta_scale_logit = nn.Parameter(torch.tensor(0.0))
        self.sync_rmsnorm = RMSNorm(self.n_pairs)

        # Per-neuron GLU NLM over recent `trace_len` activation history
        self.neuron_nlm = SuperLinearGLU(cfg.d_syn, cfg.trace_len, 1)
        self.syn_ln = nn.LayerNorm(cfg.d_syn)
        self.sync_summary_proj = nn.Linear(self.n_pairs, d)
        self.readout_proj = nn.Sequential(nn.Linear(2 * d + cfg.d_syn, d), nn.LayerNorm(d), nn.GELU())

    def _init_episode_states(self, batch_size: int, device: torch.device) -> Tuple[Dict[str, torch.Tensor], Dict[str, torch.Tensor]]:
        d = self.config.width
        h_ctrl = torch.zeros((batch_size, d), device=device)
        z = torch.zeros((batch_size, self.d_syn), device=device)
        trace_buf = torch.zeros((batch_size, self.d_syn, self.trace_len), device=device)
        alpha = torch.zeros((batch_size, self.n_pairs), device=device)
        beta = torch.ones((batch_size, self.n_pairs), device=device)
        w_plastic = torch.zeros((batch_size, self.d_syn, self.d_syn), device=device)
        return (
            {"h_ctrl": h_ctrl, "z": z, "w_plastic": w_plastic},
            {"trace_buf": trace_buf, "alpha": alpha, "beta": beta},
        )

    def _sync_tick(
        self,
        z: torch.Tensor,
        trace_buf: torch.Tensor,
        alpha: torch.Tensor,
        beta: torch.Tensor,
        w_plastic: torch.Tensor,
        drive: torch.Tensor,
        update_sync: bool,
    ) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        B = z.shape[0]
        w_fixed_norm = torch.linalg.matrix_norm(self.weights_fixed, ord="fro")

        if self.config.control == "S4-NOSYNC":
            w_eff = self.weights_fixed.unsqueeze(0).expand(B, self.d_syn, self.d_syn)
        else:
            wp_norm = torch.linalg.matrix_norm(w_plastic, ord="fro", dim=(-2, -1)).clamp(min=1e-6)
            scale = torch.sigmoid(self.beta_scale_logit) * (w_fixed_norm / wp_norm)
            w_eff = self.weights_fixed.unsqueeze(0) + scale.view(B, 1, 1) * w_plastic

        pre_act = torch.bmm(w_eff, z.unsqueeze(-1)).squeeze(-1) + self.in_to_syn(drive)
        z_cand = torch.tanh(pre_act)

        trace_next = torch.cat([trace_buf[:, :, 1:], z_cand.unsqueeze(-1)], dim=-1)
        nlm_out = self.neuron_nlm(trace_next).squeeze(-1)
        z_next = self.syn_ln(z_cand + nlm_out)

        if update_sync and self.config.control not in ("S4-FIXED", "S4-NOSYNC"):
            z_z = (z_next.unsqueeze(2) * z_next.unsqueeze(1)).reshape(B, self.n_pairs)
            decay = torch.exp(-F.softplus(self.decay_rate_raw))
            alpha_next = decay * alpha + z_z
            beta_next = decay * beta + 1.0
            s_t = self.sync_rmsnorm(alpha_next / (torch.sqrt(beta_next) + 1e-6))
            w_plastic_next = s_t.view(B, self.d_syn, self.d_syn)
            if self.config.control == "S4-GUARDED":
                wp_n = torch.linalg.matrix_norm(w_plastic_next, ord="fro", dim=(-2, -1)).clamp(min=1e-6)
                clip = torch.clamp(float(self.config.p_max) / wp_n, max=1.0).view(B, 1, 1)
                w_plastic_next = w_plastic_next * clip
        else:
            alpha_next, beta_next, w_plastic_next = alpha, beta, w_plastic
            s_t = self.sync_rmsnorm(alpha_next / (torch.sqrt(beta_next) + 1e-6))

        return z_next, trace_next, alpha_next, beta_next, w_plastic_next, s_t

    def _support_step_differentiable(
        self, e_state, d_state, x_sup, sup_slots, local_ctx, batch, s_idx, update_mask
    ):
        h_ctrl = e_state["h_ctrl"]
        z = e_state["z"]
        w_plastic = e_state["w_plastic"]
        trace_buf = d_state["trace_buf"]
        alpha = d_state["alpha"]
        beta = d_state["beta"]

        z_next, trace_next, alpha_next, beta_next, wp_next, _ = self._sync_tick(
            z, trace_buf, alpha, beta, w_plastic, x_sup, update_sync=True
        )
        h_cand = self.ctrl_gru(torch.cat([x_sup, z_next], dim=-1), h_ctrl)

        m1 = update_mask.unsqueeze(-1)
        m2 = update_mask.view(-1, 1, 1)
        return (
            {
                "h_ctrl": m1 * h_cand + (1.0 - m1) * h_ctrl,
                "z": m1 * z_next + (1.0 - m1) * z,
                "w_plastic": m2 * wp_next + (1.0 - m2) * w_plastic,
            },
            {
                "trace_buf": m2 * trace_next + (1.0 - m2) * trace_buf,
                "alpha": m1 * alpha_next + (1.0 - m1) * alpha,
                "beta": m1 * beta_next + (1.0 - m1) * beta,
            },
        )

    def _query_readout_differentiable(self, e_state, d_state, q_vec, q_slots, local_ctx, batch):
        h_ctrl = e_state["h_ctrl"]
        z = e_state["z"]
        w_plastic = e_state["w_plastic"]
        trace_buf = d_state["trace_buf"]
        alpha = d_state["alpha"]
        beta = d_state["beta"]

        s_t = self.sync_rmsnorm(alpha / (torch.sqrt(beta) + 1e-6))
        for _ in range(self.config.T_ticks):
            z, trace_buf, alpha, beta, w_plastic, s_t = self._sync_tick(
                z, trace_buf, alpha, beta, w_plastic, q_vec, update_sync=True
            )
            h_ctrl = self.ctrl_gru(torch.cat([q_vec, z], dim=-1), h_ctrl)

        s_vec = torch.tanh(self.sync_summary_proj(s_t))
        e_read = self.readout_proj(torch.cat([h_ctrl, z, s_vec], dim=-1))
        return (
            e_read,
            {"h_ctrl": h_ctrl, "z": z, "w_plastic": w_plastic},
            {"trace_buf": trace_buf, "alpha": alpha, "beta": beta},
        )


def build_specimen(cfg: SpecimenConfig) -> AEBaseSpecimen:
    """Factory mapping `SpecimenConfig.family` to its specimen class."""
    registry = {
        "S1_MLP": StaticMLPDiagnostic,
        "S1_GRU": ConventionalGRU,
        "S2_CMM": CMMInspiredMachine,
        "S3_FPI": FPIErrorPlasticMachine,
        "S3_SEAM": SEAMExecDevVariant,
        "S4_PLASTIC_CTM": PlasticCTMSyncMachine,
    }
    spec = registry[cfg.family](cfg)
    spec.reset_episode(batch_size=1)
    return spec
