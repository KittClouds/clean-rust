"""Deterministic CPU predictive architectures, ablations, calibration, and Stage-2 intervention hooks."""
from __future__ import annotations

import math
import time
from dataclasses import dataclass
from typing import Any

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from .features import D_ACT, D_HIST, D_NUM, D_POL, D_SURF, TOTAL_FEATURE_DIM

STATE_ACT_DIM = TOTAL_FEATURE_DIM - D_POL  # 104
NUM_IMM_CATS = 5
NUM_OUTCOMES = 6
NUM_COST_DIMS = 6

# Exact key indices inside numeric block (0..24) used for explicit F_Simple linear interactions:
# 3: opp_status, 5: tail_header_inspected, 7: uninformative_heading_count,
# 9: opp_cues_seen, 11: cand_op_cnt, 14: rev_gap, 18: channel_status, 19: tokens_budget
KEY_INTERACTION_NUM_INDICES = (3, 5, 7, 9, 11, 14, 18, 19)


def set_deterministic_cpu(seed: int = 42) -> None:
    torch.manual_seed(seed)
    np.random.seed(seed)
    torch.use_deterministic_algorithms(True)


def _count_params(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters() if p.requires_grad)


def _make_mlp(in_dim: int, hidden_dim: int, depth: int, dropout: float) -> nn.Sequential:
    layers: list[nn.Module] = []
    cur = in_dim
    for _ in range(depth):
        layers.append(nn.Linear(cur, hidden_dim))
        layers.append(nn.LayerNorm(hidden_dim))
        layers.append(nn.SiLU())
        if dropout > 0.0:
            layers.append(nn.Dropout(dropout))
        cur = hidden_dim
    return nn.Sequential(*layers)


class ConvexLinearActionCond(nn.Module):
    """F_SimpleActionCond: Linear weights over features + explicit action x key_state bilinear terms."""

    def __init__(self, in_dim: int = TOTAL_FEATURE_DIM):
        super().__init__()
        self.act_start = D_NUM + D_HIST + D_SURF
        self.inter_dim = 8 * len(KEY_INTERACTION_NUM_INDICES)  # 8 actions x 8 key state cues = 64
        full_dim = in_dim + self.inter_dim
        self.imm_head = nn.Linear(full_dim, NUM_IMM_CATS)
        self.imm_cost_head = nn.Linear(full_dim, NUM_COST_DIMS)
        self.out_head = nn.Linear(full_dim, NUM_OUTCOMES)
        self.unc_head = nn.Linear(full_dim, 5)  # [exp_pos_shock, p_ent_inc, EIG_disp, EIG_Z, VOI_pi]
        self.down_cost_head = nn.Linear(full_dim, NUM_COST_DIMS)
        self.log_temp = nn.Parameter(torch.zeros(1))

    def _augment(self, x: torch.Tensor) -> torch.Tensor:
        key_s = x[:, KEY_INTERACTION_NUM_INDICES]         # [B, 8]
        act_oh = x[:, self.act_start : self.act_start + 8]  # [B, 8]
        inter = torch.einsum("bi,bj->bij", act_oh, key_s).reshape(x.shape[0], -1)
        return torch.cat([x, inter], dim=-1)

    def forward(
        self,
        x: torch.Tensor,
        transition_intervention: str = "none",
        oracle_imm_prob: torch.Tensor | None = None,
        apply_temp: bool = True,
    ) -> dict[str, torch.Tensor]:
        z = self._augment(x)
        act_s = self.act_start
        non_term = 1.0 - (x[:, act_s + 6] + x[:, act_s + 7]).clamp(0.0, 1.0).unsqueeze(-1)
        temp = torch.exp(self.log_temp).clamp(0.25, 4.0) if apply_temp else 1.0
        out_logits = self.out_head(z) / temp
        return {
            "imm_logits": self.imm_head(z),
            "imm_cost": F.relu(self.imm_cost_head(z)) * non_term,
            "out_logits": out_logits,
            "unc_pred": self.unc_head(z),  # [exp_pos_shock, p_ent_inc, EIG_disp, EIG_Z, VOI_pi]
            "down_cost": F.relu(self.down_cost_head(z)) * non_term,
        }


class FlatActionMLP(nn.Module):
    """G_FlatActionMLP: Shared encoder with parallel heads (no Stage-1 -> Stage-2 conditioning)."""

    def __init__(self, hidden_dim: int = 128, depth: int = 3, dropout: float = 0.05):
        super().__init__()
        self.act_start = D_NUM + D_HIST + D_SURF
        self.enc = _make_mlp(TOTAL_FEATURE_DIM, hidden_dim, depth, dropout)
        self.imm_head = nn.Linear(hidden_dim, NUM_IMM_CATS)
        self.imm_cost_head = nn.Linear(hidden_dim, NUM_COST_DIMS)
        self.out_head = nn.Linear(hidden_dim, NUM_OUTCOMES)
        self.unc_head = nn.Linear(hidden_dim, 5)
        self.down_cost_head = nn.Linear(hidden_dim, NUM_COST_DIMS)
        self.log_temp = nn.Parameter(torch.zeros(1))

    def forward(
        self,
        x: torch.Tensor,
        transition_intervention: str = "none",
        oracle_imm_prob: torch.Tensor | None = None,
        apply_temp: bool = True,
    ) -> dict[str, torch.Tensor]:
        h = self.enc(x)
        act_s = self.act_start
        non_term = 1.0 - (x[:, act_s + 6] + x[:, act_s + 7]).clamp(0.0, 1.0).unsqueeze(-1)
        temp = torch.exp(self.log_temp).clamp(0.25, 4.0) if apply_temp else 1.0
        return {
            "imm_logits": self.imm_head(h),
            "imm_cost": F.relu(self.imm_cost_head(h)) * non_term,
            "out_logits": self.out_head(h) / temp,
            "unc_pred": self.unc_head(h),
            "down_cost": F.relu(self.down_cost_head(h)) * non_term,
        }


class FactorizedPred(nn.Module):
    """
    G_FactorizedPred:
      Stage 1: h = Enc(x_state_act) -> soft_prob_cat = softmax(imm_head(h)), hat_c1 = imm_cost_head(h)
      Stage 2 (NO stop-grad): head([h, soft_prob_cat, hat_c1, e_pi_H]) -> 6-outcome, unc/EIG/VOI, down_cost
    Supports causal `transition_intervention` modes (`none`, `zero`, `permute`, `oracle_swap`) holding `h` fixed.
    """

    def __init__(self, hidden_dim: int = 128, depth: int = 2, dropout: float = 0.05):
        super().__init__()
        self.act_start = D_NUM + D_HIST + D_SURF
        self.enc = _make_mlp(STATE_ACT_DIM, hidden_dim, depth, dropout)
        self.imm_head = nn.Linear(hidden_dim, NUM_IMM_CATS)
        self.imm_cost_head = nn.Linear(hidden_dim, NUM_COST_DIMS)
        s2_in = hidden_dim + NUM_IMM_CATS + NUM_COST_DIMS + D_POL
        self.stage2_mlp = nn.Sequential(
            nn.Linear(s2_in, hidden_dim),
            nn.LayerNorm(hidden_dim),
            nn.SiLU(),
        )
        self.out_head = nn.Linear(hidden_dim, NUM_OUTCOMES)
        self.unc_head = nn.Linear(hidden_dim, 5)
        self.down_cost_head = nn.Linear(hidden_dim, NUM_COST_DIMS)
        self.log_temp = nn.Parameter(torch.zeros(1))

    def forward(
        self,
        x: torch.Tensor,
        transition_intervention: str = "none",
        oracle_imm_prob: torch.Tensor | None = None,
        apply_temp: bool = True,
    ) -> dict[str, torch.Tensor]:
        x_sa = x[:, :STATE_ACT_DIM]
        e_pi = x[:, STATE_ACT_DIM:]
        act_s = self.act_start
        non_term = 1.0 - (x[:, act_s + 6] + x[:, act_s + 7]).clamp(0.0, 1.0).unsqueeze(-1)
        h = self.enc(x_sa)
        imm_logits = self.imm_head(h)
        imm_prob = F.softmax(imm_logits, dim=-1)  # Differentiable path (no detach/stop_grad!)
        imm_cost = F.relu(self.imm_cost_head(h)) * non_term

        # Apply optional inference-time causal intervention cleanly keeping `h` unchanged
        s2_imm_prob = imm_prob
        if transition_intervention == "zero":
            s2_imm_prob = torch.zeros_like(imm_prob)
        elif transition_intervention == "permute":
            s2_imm_prob = torch.roll(imm_prob, shifts=1, dims=0)
        elif transition_intervention == "oracle_swap":
            assert oracle_imm_prob is not None
            s2_imm_prob = oracle_imm_prob

        s2_in = torch.cat([h, s2_imm_prob, torch.log1p(imm_cost), e_pi], dim=-1)
        h2 = self.stage2_mlp(s2_in)
        temp = torch.exp(self.log_temp).clamp(0.25, 4.0) if apply_temp else 1.0
        return {
            "imm_logits": imm_logits,
            "imm_prob": imm_prob,
            "imm_cost": imm_cost,
            "out_logits": self.out_head(h2) / temp,
            "unc_pred": self.unc_head(h2),
            "down_cost": F.relu(self.down_cost_head(h2)) * non_term,
        }


@dataclass
class TrainTelemetry:
    model_name: str
    param_count: int
    epochs: int
    lr: float
    l2_weight_decay: float
    seed: int
    wall_time_sec: float
    best_dev_loss: float
    temperature_fitted: float


def compute_multitask_loss(
    preds: dict[str, torch.Tensor],
    y_imm: torch.Tensor,
    y_imm_cost: torch.Tensor,
    y_out: torch.Tensor,
    y_unc: torch.Tensor,
    y_down_cost: torch.Tensor,
    unsigned_entropy_only: bool = False,
) -> torch.Tensor:
    """Proper cross-entropy + Huber regression over analytical target expectations."""
    # Exact analytical soft cross-entropy (-sum y * log_softmax(logits))
    l_imm = -(y_imm * F.log_softmax(preds["imm_logits"], dim=-1)).sum(dim=-1).mean()
    l_out = -(y_out * F.log_softmax(preds["out_logits"], dim=-1)).sum(dim=-1).mean()

    target_unc = y_unc.clone()
    if unsigned_entropy_only:
        # Ab4 genuinely suppresses upward uncertainty-shock targets ([0]=expected_pos_entropy_shock, [1]=p_entropy_increase)
        target_unc[:, 0] = 0.0
        target_unc[:, 1] = 0.0

    l_unc = F.smooth_l1_loss(preds["unc_pred"], target_unc)
    # Normalize large token costs by 1000 cleanly in loss while evaluating in true scale
    scale = torch.tensor([1000.0, 1000.0, 1000.0, 1.0, 1.0, 50.0], dtype=torch.float32)
    l_c1 = F.smooth_l1_loss(preds["imm_cost"] / scale, y_imm_cost / scale)
    l_c2 = F.smooth_l1_loss(preds["down_cost"] / scale, y_down_cost / scale)
    return l_out + 0.8 * l_imm + 0.5 * l_unc + 0.8 * (l_c1 + l_c2)


def fit_model_deterministic(
    model_name: str,
    make_fn,
    X_tr: np.ndarray,
    Y_tr: dict[str, np.ndarray],
    X_val: np.ndarray,
    Y_val: dict[str, np.ndarray],
    lr: float = 1e-3,
    weight_decay: float = 1e-4,
    epochs: int = 80,
    batch_size: int = 256,
    seed: int = 42,
    unsigned_entropy_only: bool = False,
) -> tuple[nn.Module, TrainTelemetry]:
    set_deterministic_cpu(seed)
    t0 = time.perf_counter()
    model: nn.Module = make_fn()
    p_cnt = _count_params(model)
    assert p_cnt <= 500_000, f"{model_name} exceeds 500K param budget: {p_cnt}"

    opt = torch.optim.AdamW([p for n, p in model.named_parameters() if n != "log_temp"], lr=lr, weight_decay=weight_decay)

    xt = torch.from_numpy(X_tr)
    y_imm_t = torch.from_numpy(Y_tr["imm_cat"])
    y_c1_t = torch.from_numpy(Y_tr["imm_cost"])
    y_out_t = torch.from_numpy(Y_tr["mu_Y"])
    y_unc_t = torch.from_numpy(Y_tr["unc"])
    y_c2_t = torch.from_numpy(Y_tr["down_cost"])

    xv = torch.from_numpy(X_val)
    v_out_t = torch.from_numpy(Y_val["mu_Y"])

    n = xt.shape[0]
    best_val_nll = float("inf")
    best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}

    for ep in range(epochs):
        model.train()
        perm = torch.randperm(n)
        for start in range(0, n, batch_size):
            idx = perm[start : start + batch_size]
            opt.zero_grad()
            preds = model(xt[idx], apply_temp=False)
            loss = compute_multitask_loss(
                preds,
                y_imm_t[idx],
                y_c1_t[idx],
                y_out_t[idx],
                y_unc_t[idx],
                y_c2_t[idx],
                unsigned_entropy_only=unsigned_entropy_only,
            )
            loss.backward()
            opt.step()

        model.eval()
        with torch.no_grad():
            vp = model(xv, apply_temp=False)
            val_nll = float(-(v_out_t * F.log_softmax(vp["out_logits"], dim=-1)).sum(dim=-1).mean().item())
            if val_nll < best_val_nll:
                best_val_nll = val_nll
                best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}

    model.load_state_dict(best_state)

    # Fit scalar temperature strictly on validation fold without touching weights
    model.eval()
    opt_t = torch.optim.LBFGS([model.log_temp], lr=0.1, max_iter=30)
    with torch.no_grad():
        raw_logits = model(xv, apply_temp=False)["out_logits"].detach()

    def closure():
        opt_t.zero_grad()
        temp = torch.exp(model.log_temp).clamp(0.25, 4.0)
        nll = -(v_out_t * F.log_softmax(raw_logits / temp, dim=-1)).sum(dim=-1).mean()
        nll.backward()
        return nll

    opt_t.step(closure)
    fitted_temp = float(torch.exp(model.log_temp).clamp(0.25, 4.0).item())
    wall = time.perf_counter() - t0

    return model, TrainTelemetry(
        model_name=model_name,
        param_count=p_cnt,
        epochs=epochs,
        lr=lr,
        l2_weight_decay=weight_decay,
        seed=seed,
        wall_time_sec=round(wall, 3),
        best_dev_loss=round(best_val_nll, 6),
        temperature_fitted=round(fitted_temp, 6),
    )


@torch.no_grad()
def predict_batch(
    model: nn.Module,
    X: np.ndarray,
    transition_intervention: str = "none",
    oracle_imm_prob: np.ndarray | None = None,
) -> dict[str, np.ndarray]:
    """
    Exact row-canonical prediction: deduplicates byte-identical rows when not permuting across batch
    so identical inputs yield EXACT `0.0` float32 difference independent of batch ordering/SIMD tiling.
    """
    model.eval()
    if transition_intervention != "permute" and len(X) > 1:
        uniq_map: dict[bytes, int] = {}
        uniq_rows: list[int] = []
        inv_idx: list[int] = []
        for i in range(len(X)):
            key = X[i].tobytes() + (oracle_imm_prob[i].tobytes() if oracle_imm_prob is not None else b"")
            if key not in uniq_map:
                uniq_map[key] = len(uniq_rows)
                uniq_rows.append(i)
            inv_idx.append(uniq_map[key])
        xt = torch.from_numpy(X[uniq_rows])
        o_t = torch.from_numpy(oracle_imm_prob[uniq_rows]) if oracle_imm_prob is not None else None
        out = model(xt, transition_intervention=transition_intervention, oracle_imm_prob=o_t, apply_temp=True)
        inv = np.array(inv_idx, dtype=np.int64)
        return {
            "imm_probs": F.softmax(out["imm_logits"], dim=-1).numpy()[inv],
            "imm_cost": out["imm_cost"].numpy()[inv],
            "out_probs": F.softmax(out["out_logits"], dim=-1).numpy()[inv],
            "unc": out["unc_pred"].numpy()[inv],
            "down_cost": out["down_cost"].numpy()[inv],
        }

    xt = torch.from_numpy(X)
    o_t = torch.from_numpy(oracle_imm_prob) if oracle_imm_prob is not None else None
    out = model(xt, transition_intervention=transition_intervention, oracle_imm_prob=o_t, apply_temp=True)
    return {
        "imm_probs": F.softmax(out["imm_logits"], dim=-1).numpy(),
        "imm_cost": out["imm_cost"].numpy(),
        "out_probs": F.softmax(out["out_logits"], dim=-1).numpy(),
        "unc": out["unc_pred"].numpy(),
        "down_cost": out["down_cost"].numpy(),
    }
