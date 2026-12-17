"""Neural Policy Architectures (H1, H2, H3 Plastic CTM, H4-P, H4-M) and Masked Recurrent PPO.

H3 directly imports upstream `ContinuousThoughtMachineCell` (plastic=True, d_model=64)
read-only from `cmm-01-developing-organism-v01/references/plastic-rnns` under pinned PyTorch 2.9.0+cpu.
"""

from __future__ import annotations

from pathlib import Path
import sys
import types
from typing import Any

import torch
import torch.nn as nn
import torch.nn.functional as F

from eden_env import CAND_FEAT_DIM, OBS_FEAT_DIM


PLASTIC_RNNS_ROOT = Path(
    r"c:\code land\clean-rust\experiments\cmm-01-developing-organism-v01\references\plastic-rnns"
)


def _import_plastic_ctm_cell():
    """Isolated namespace import matching cmm-01/tools/source_cell_smoke.py (no donor edits)."""
    if "models.cells.ctm" not in sys.modules:
        models_pkg = types.ModuleType("models")
        models_pkg.__path__ = [str(PLASTIC_RNNS_ROOT / "models")]
        models_pkg.__package__ = "models"
        sys.modules["models"] = models_pkg

        cells_pkg = types.ModuleType("models.cells")
        cells_pkg.__path__ = [str(PLASTIC_RNNS_ROOT / "models" / "cells")]
        cells_pkg.__package__ = "models.cells"
        sys.modules["models.cells"] = cells_pkg

    from models.cells.ctm import ContinuousThoughtMachineCell
    return ContinuousThoughtMachineCell


class PersistentMemModule(nn.Module):
    """Ordinary slot-based addressable vector memory (for H4-M only; no symbolic synthesis)."""

    def __init__(self, d_model: int = 64, n_slots: int = 8, slot_dim: int = 16):
        super().__init__()
        self.n_slots = n_slots
        self.slot_dim = slot_dim
        self.q_proj = nn.Linear(d_model, slot_dim)
        self.k_proj = nn.Linear(d_model, slot_dim)
        self.v_proj = nn.Linear(d_model, slot_dim)
        self.gate_proj = nn.Linear(d_model, 1)
        self.out_proj = nn.Linear(slot_dim, d_model)

    def init_mem(self, batch_size: int = 1) -> tuple[torch.Tensor, torch.Tensor]:
        keys = torch.zeros(batch_size, self.n_slots, self.slot_dim)
        vals = torch.zeros(batch_size, self.n_slots, self.slot_dim)
        return keys, vals

    def step(self, h: torch.Tensor, mem: tuple[torch.Tensor, torch.Tensor]) -> tuple[torch.Tensor, tuple[torch.Tensor, torch.Tensor]]:
        keys, vals = mem
        B = h.shape[0]
        q = self.q_proj(h).unsqueeze(1)  # (B, 1, slot_dim)
        attn = F.softmax((q @ keys.transpose(-2, -1)) / (self.slot_dim ** 0.5), dim=-1)
        read = (attn @ vals).squeeze(1)  # (B, slot_dim)
        # Soft LRU / FIFO rolling slot write gated by controller
        g = torch.sigmoid(self.gate_proj(h))  # (B, 1)
        new_k = self.k_proj(h).unsqueeze(1)
        new_v = self.v_proj(h).unsqueeze(1)
        keys_next = torch.cat([keys[:, 1:, :], g.unsqueeze(-1) * new_k + (1.0 - g.unsqueeze(-1)) * keys[:, :1, :]], dim=1)
        vals_next = torch.cat([vals[:, 1:, :], g.unsqueeze(-1) * new_v + (1.0 - g.unsqueeze(-1)) * vals[:, :1, :]], dim=1)
        return self.out_proj(read), (keys_next, vals_next)


class EDENNeuralAgent(nn.Module):
    """Unified structured-candidate PPO agent supporting arms H1, H2, H3, H4-P, H4-M."""

    def __init__(
        self,
        arm: str,
        d_model: int = 64,
        ctm_ticks: int = 4,
        seed: int = 0,
    ):
        super().__init__()
        if arm not in ("H1", "H2", "H3", "H4-P", "H4-M"):
            raise ValueError(f"Unknown neural arm: {arm}")
        self.arm = arm
        self.d_model = d_model
        self.ctm_ticks = ctm_ticks

        torch.manual_seed(seed)
        self.state_enc = nn.Sequential(
            nn.Linear(OBS_FEAT_DIM, d_model),
            nn.LayerNorm(d_model),
            nn.Tanh(),
        )
        self.cand_enc = nn.Sequential(
            nn.Linear(CAND_FEAT_DIM, d_model),
            nn.Tanh(),
        )

        if arm == "H3":
            CTMCell = _import_plastic_ctm_cell()
            self.core = CTMCell(
                d_input=d_model,
                d_model=d_model,
                memory_length=4,
                dropout=0.0,
                plastic=True,
            ).cpu()
            # Materialize LazyLinear immediately so weights/state_dict are fully shaped & restorable
            with torch.no_grad():
                _ = self.core(torch.zeros(1, d_model), self.core.initialize_state())
        else:
            self.core = nn.GRUCell(d_model, d_model)

        self.mem_module = PersistentMemModule(d_model=d_model) if arm == "H4-M" else None

        # Structured candidate scorer f_theta(h, e(a)) + value heads
        self.score_h = nn.Linear(d_model, d_model)
        self.score_e = nn.Linear(d_model, d_model)
        self.score_out = nn.Linear(d_model, 1)

        self.value_curr = nn.Linear(d_model, 1)
        self.value_cont = nn.Linear(d_model, 1)

        # Predictive auxiliary heads for H2 (epistemic, constructive, developmental, metabolic)
        self.pred_head = nn.Linear(d_model, 4) if arm == "H2" else None

    def init_recurrent(self, batch_size: int = 1) -> Any:
        if self.arm == "H3":
            st = self.core.initialize_state()
            if batch_size > 1:
                st = tuple(t.expand(batch_size, *t.shape[1:]).contiguous() for t in st)
            return st
        h = torch.zeros(batch_size, self.d_model)
        if self.arm == "H4-M" and self.mem_module is not None:
            return (h, self.mem_module.init_mem(batch_size))
        return h

    def forward_step(
        self,
        s_vec: torch.Tensor,  # (B, OBS_FEAT_DIM)
        rec_state: Any,
        wipe_context: bool = False,
    ) -> tuple[torch.Tensor, Any, torch.Tensor, torch.Tensor, torch.Tensor | None]:
        if wipe_context:
            if self.arm == "H4-M":
                # Transient hidden state resets while ordinary persistent memory survives (Block 3 wipe contrast)
                _, mem = rec_state
                rec_state = (torch.zeros_like(rec_state[0]), mem)
            else:
                rec_state = self.init_recurrent(batch_size=s_vec.shape[0])

        x = self.state_enc(s_vec)
        if self.arm == "H3":
            st = rec_state
            out = None
            for _ in range(self.ctm_ticks):
                out, st = self.core(x, st)
            h_out = out
            next_rec = st
        elif self.arm == "H4-M" and self.mem_module is not None:
            h_prev, mem = rec_state
            h_next = self.core(x, h_prev)
            mem_out, mem_next = self.mem_module.step(h_next, mem)
            h_out = torch.tanh(h_next + mem_out)
            next_rec = (h_out, mem_next)
        else:
            h_next = self.core(x, rec_state)
            h_out = h_next
            next_rec = h_next

        v_curr = self.value_curr(h_out).squeeze(-1)
        v_cont = self.value_cont(h_out).squeeze(-1)
        preds = self.pred_head(h_out) if self.pred_head is not None else None
        return h_out, next_rec, v_curr, v_cont, preds

    def score_candidates(
        self,
        h_out: torch.Tensor,     # (B, d_model)
        e_cands: torch.Tensor,   # (B, K, CAND_FEAT_DIM)
        mask: torch.Tensor,      # (B, K) bool
    ) -> torch.Tensor:
        e_emb = self.cand_enc(e_cands)  # (B, K, d_model)
        h_proj = self.score_h(h_out).unsqueeze(1)  # (B, 1, d_model)
        e_proj = self.score_e(e_emb)
        joint = torch.tanh(h_proj + e_proj)
        logits = self.score_out(joint).squeeze(-1)  # (B, K)
        return logits.masked_fill(~mask, -1e9)
