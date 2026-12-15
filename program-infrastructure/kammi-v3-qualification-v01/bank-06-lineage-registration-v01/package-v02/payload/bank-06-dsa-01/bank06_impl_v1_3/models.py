"""Deterministic CPU predictive architectures with non-crossing `[q05, q50, q95]` quantile head (v1.3)."""
from __future__ import annotations

import time
from dataclasses import dataclass

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from .features import D_ACT, D_HIST, D_NUM, D_POL, D_SURF, TOTAL_FEATURE_DIM

STATE_ACT_DIM = TOTAL_FEATURE_DIM - D_POL  # 104
NUM_IMM_CATS = 5
NUM_OUTCOMES = 6
NUM_COST_DIMS = 6
NUM_DH_QUANTILES = 3  # [q05, q50, q95] for realized signed delta_H_real
DH_TAUS = (0.05, 0.50, 0.95)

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


def _noncrossing_quantiles(q_raw: torch.Tensor, non_term: torch.Tensor) -> torch.Tensor:
    """Guarantee strict non-crossing `q05 <= q50 <= q95` and exact `0.0` on terminal actions."""
    q50_base = q_raw[:, 1:2]
    q50 = q50_base * non_term
    q05 = (q50_base - F.softplus(q_raw[:, 0:1])) * non_term
    q95 = (q50_base + F.softplus(q_raw[:, 2:3])) * non_term
    return torch.cat([q05, q50, q95], dim=-1)


class ConvexLinearActionCond(nn.Module):
    """F_SimpleActionCond (v1.3): Linear weights + action x key_state bilinear terms + non-crossing quantile head."""

    def __init__(self, in_dim: int = TOTAL_FEATURE_DIM):
        super().__init__()
        self.act_start = D_NUM + D_HIST + D_SURF
        self.inter_dim = 8 * len(KEY_INTERACTION_NUM_INDICES)
        full_dim = in_dim + self.inter_dim
        self.imm_head = nn.Linear(full_dim, NUM_IMM_CATS)
        self.imm_cost_head = nn.Linear(full_dim, NUM_COST_DIMS)
        self.out_head = nn.Linear(full_dim, NUM_OUTCOMES)
        self.unc_head = nn.Linear(full_dim, 5)
        self.dh_quant_head = nn.Linear(full_dim, NUM_DH_QUANTILES)
        self.down_cost_head = nn.Linear(full_dim, NUM_COST_DIMS)
        self.log_temp = nn.Parameter(torch.zeros(1))

    def _augment(self, x: torch.Tensor) -> torch.Tensor:
        key_s = x[:, KEY_INTERACTION_NUM_INDICES]
        act_oh = x[:, self.act_start : self.act_start + 8]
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
        return {
            "imm_logits": self.imm_head(z),
            "imm_cost": F.relu(self.imm_cost_head(z)) * non_term,
            "out_logits": self.out_head(z) / temp,
            "unc_pred": self.unc_head(z),
            "dh_quant": _noncrossing_quantiles(self.dh_quant_head(z), non_term),
            "down_cost": F.relu(self.down_cost_head(z)) * non_term,
        }


class FlatActionMLP(nn.Module):
    """G_FlatActionMLP (v1.3): Shared encoder with parallel heads + non-crossing quantile head."""

    def __init__(self, hidden_dim: int = 128, depth: int = 2, dropout: float = 0.05):
        super().__init__()
        self.act_start = D_NUM + D_HIST + D_SURF
        self.enc = _make_mlp(TOTAL_FEATURE_DIM, hidden_dim, depth, dropout)
        self.imm_head = nn.Linear(hidden_dim, NUM_IMM_CATS)
        self.imm_cost_head = nn.Linear(hidden_dim, NUM_COST_DIMS)
        self.out_head = nn.Linear(hidden_dim, NUM_OUTCOMES)
        self.unc_head = nn.Linear(hidden_dim, 5)
        self.dh_quant_head = nn.Linear(hidden_dim, NUM_DH_QUANTILES)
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
            "dh_quant": _noncrossing_quantiles(self.dh_quant_head(h), non_term),
            "down_cost": F.relu(self.down_cost_head(h)) * non_term,
        }


class FactorizedPred(nn.Module):
    """G_FactorizedPred (v1.3): Stage-1 differentiable transition -> Stage-2 conditioning + `[q05, q50, q95]` head."""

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
        self.dh_quant_head = nn.Linear(hidden_dim, NUM_DH_QUANTILES)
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
        imm_prob = F.softmax(imm_logits, dim=-1)
        imm_cost = F.relu(self.imm_cost_head(h)) * non_term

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
            "dh_quant": _noncrossing_quantiles(self.dh_quant_head(h2), non_term),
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
    val_pinball_loss: float
    temperature_fitted: float


def exact_expected_pinball_loss(
    q_pred: torch.Tensor,
    dh_vals: torch.Tensor,
    dh_probs: torch.Tensor,
) -> torch.Tensor:
    """Exact expected pinball loss across tau in {0.05, 0.50, 0.95} summed over discrete obs atoms."""
    losses = []
    for j, tau in enumerate(DH_TAUS):
        err = dh_vals - q_pred[:, j : j + 1]
        rho = torch.where(err >= 0.0, tau * err, (tau - 1.0) * err)
        losses.append(torch.sum(dh_probs * rho, dim=-1).mean())
    return sum(losses) / float(len(DH_TAUS))


def compute_multitask_loss(
    preds: dict[str, torch.Tensor],
    y_imm: torch.Tensor,
    y_imm_cost: torch.Tensor,
    y_out: torch.Tensor,
    y_unc: torch.Tensor,
    y_down_cost: torch.Tensor,
    y_dh_vals: torch.Tensor,
    y_dh_probs: torch.Tensor,
    unsigned_entropy_only: bool = False,
) -> torch.Tensor:
    """Proper cross-entropy + Huber regression + exact analytical expected pinball loss."""
    l_imm = -(y_imm * F.log_softmax(preds["imm_logits"], dim=-1)).sum(dim=-1).mean()
    l_out = -(y_out * F.log_softmax(preds["out_logits"], dim=-1)).sum(dim=-1).mean()

    target_unc = y_unc.clone()
    dh_vals_use = y_dh_vals
    if unsigned_entropy_only:
        target_unc[:, 0] = 0.0
        target_unc[:, 1] = 0.0
        dh_vals_use = torch.clamp(y_dh_vals, max=0.0)

    l_unc = F.smooth_l1_loss(preds["unc_pred"], target_unc)
    l_pinball = exact_expected_pinball_loss(preds["dh_quant"], dh_vals_use, y_dh_probs)
    scale = torch.tensor([1000.0, 1000.0, 1000.0, 1.0, 1.0, 50.0], dtype=torch.float32)
    l_c1 = F.smooth_l1_loss(preds["imm_cost"] / scale, y_imm_cost / scale)
    l_c2 = F.smooth_l1_loss(preds["down_cost"] / scale, y_down_cost / scale)
    return l_out + 0.8 * l_imm + 0.5 * l_unc + 1.0 * l_pinball + 0.8 * (l_c1 + l_c2)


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
    y_dhv_t = torch.from_numpy(Y_tr["dh_vals"])
    y_dhp_t = torch.from_numpy(Y_tr["dh_probs"])

    xv = torch.from_numpy(X_val)
    v_out_t = torch.from_numpy(Y_val["mu_Y"])
    v_dhv_t = torch.from_numpy(Y_val["dh_vals"])
    v_dhp_t = torch.from_numpy(Y_val["dh_probs"])

    n = xt.shape[0]
    best_val_score = float("inf")
    best_val_nll = float("inf")
    best_val_pin = float("inf")
    best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}

    for _ep in range(epochs):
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
                y_dhv_t[idx],
                y_dhp_t[idx],
                unsigned_entropy_only=unsigned_entropy_only,
            )
            loss.backward()
            opt.step()

        model.eval()
        with torch.no_grad():
            vp = model(xv, apply_temp=False)
            val_nll = float(-(v_out_t * F.log_softmax(vp["out_logits"], dim=-1)).sum(dim=-1).mean().item())
            dhv_eval = torch.clamp(v_dhv_t, max=0.0) if unsigned_entropy_only else v_dhv_t
            val_pin = float(exact_expected_pinball_loss(vp["dh_quant"], dhv_eval, v_dhp_t).item())
            val_score = val_nll + 0.5 * val_pin
            if val_score < best_val_score:
                best_val_score = val_score
                best_val_nll = val_nll
                best_val_pin = val_pin
                best_state = {k: v.detach().clone() for k, v in model.state_dict().items()}

    model.load_state_dict(best_state)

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
        val_pinball_loss=round(best_val_pin, 6),
        temperature_fitted=round(fitted_temp, 6),
    )


@torch.no_grad()
def predict_batch(
    model: nn.Module,
    X: np.ndarray,
    transition_intervention: str = "none",
    oracle_imm_prob: np.ndarray | None = None,
) -> dict[str, np.ndarray]:
    """Exact row-canonical prediction yielding `0.0` exact float32 parity on byte-identical inputs."""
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
            "dh_quant": out["dh_quant"].numpy()[inv],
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
        "dh_quant": out["dh_quant"].numpy(),
        "down_cost": out["down_cost"].numpy(),
    }
