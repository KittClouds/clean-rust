"""V03 CompactCandidateScorer_d64 (12,099 params) supporting two explicitly declared modes:
- 'direct_selection': logits = f_theta(s_vec, e_cands)
- 'baseline_relative': logits = prior_b0(a) + residual_delta_theta(s_vec, e_cands)  (proposal deviation over H0_R)
"""

from __future__ import annotations

import torch
import torch.nn as nn

from v03_env import CAND_FEAT_DIM, OBS_FEAT_DIM


class CompactCandidateScorer(nn.Module):
    """Smallest justified current-state candidate scorer & dual-horizon critic (d=64, 12,099 params)."""

    def __init__(self, d_model: int = 64, mode: str = "direct_selection", seed: int = 0):
        super().__init__()
        if mode not in ("direct_selection", "baseline_relative"):
            raise ValueError(f"Unsupported mode: {mode}")
        self.d_model = d_model
        self.mode = mode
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
        self.score_h = nn.Linear(d_model, d_model)
        self.score_e = nn.Linear(d_model, d_model)
        self.score_out = nn.Linear(d_model, 1)
        self.v_curr = nn.Linear(d_model, 1)
        self.v_cont = nn.Linear(d_model, 1)

    def forward(
        self,
        s_vec: torch.Tensor,          # (B, OBS_FEAT_DIM)
        e_cands: torch.Tensor,        # (B, K, CAND_FEAT_DIM)
        mask: torch.Tensor,           # (B, K) bool
        baseline_priors: torch.Tensor | None = None,  # (B, K) float when mode == 'baseline_relative'
    ) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        h = self.state_enc(s_vec)
        e = self.cand_enc(e_cands)
        joint = torch.tanh(self.score_h(h).unsqueeze(1) + self.score_e(e))
        delta_logits = self.score_out(joint).squeeze(-1)
        if self.mode == "baseline_relative" and baseline_priors is not None:
            logits = baseline_priors + delta_logits
        else:
            logits = delta_logits
        logits = logits.masked_fill(~mask, -1e9)
        return logits, self.v_curr(h).squeeze(-1), self.v_cont(h).squeeze(-1)

    def param_count(self) -> int:
        return sum(p.numel() for p in self.parameters())
