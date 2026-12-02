"""Unexecuted L1 synthetic instrument candidate; no model or dataset access."""
from __future__ import annotations

import math
from dataclasses import dataclass

import torch
from torch import Tensor, nn
from torch.nn import functional as F


@dataclass(frozen=True)
class JoinKey:
    history: str
    neighborhood: str
    view: str
    candidate: str


def require_matched(donor: JoinKey, recipient: JoinKey) -> None:
    if donor != recipient or donor.view not in ("anchor", "fact"):
        raise ValueError("donor/recipient join mismatch")


class SyntheticInstrument(nn.Module):
    """Same head shape; only externally generated synthetic tensors allowed."""

    def __init__(self) -> None:
        super().__init__()
        self.state_projection = nn.Linear(2048, 128, bias=False)
        self.candidate_projection = nn.Linear(2048, 128, bias=False)
        self.mlp = nn.Sequential(nn.Linear(512, 128), nn.GELU(), nn.Linear(128, 1))

    def activate(self, state: Tensor, candidates: Tensor) -> Tensor:
        if state.device.type != "cpu" or candidates.device.type != "cpu":
            raise ValueError("CPU tensors only")
        if state.ndim != 2 or state.shape[1] != 2048:
            raise ValueError("state shape")
        if candidates.shape != (state.shape[0], 4, 2048):
            raise ValueError("candidate shape")
        if not bool(torch.isfinite(state).all() and torch.isfinite(candidates).all()):
            raise ValueError("nonfinite input")
        state_proj = self.state_projection(state).unsqueeze(1).expand(-1, 4, -1)
        candidate_proj = self.candidate_projection(candidates)
        features = torch.cat((state_proj, candidate_proj, state_proj * candidate_proj,
                              (state_proj - candidate_proj).abs()), dim=-1)
        return self.mlp[1](self.mlp[0](features))

    def score(self, activation: Tensor) -> Tensor:
        if activation.device.type != "cpu" or activation.shape[-2:] != (4, 128):
            raise ValueError("activation shape or device")
        if not bool(torch.isfinite(activation).all()):
            raise ValueError("nonfinite activation")
        return self.mlp[2](activation).squeeze(-1)

    def forward(self, state: Tensor, candidates: Tensor) -> Tensor:
        return self.score(self.activate(state, candidates))


def replace(recipient: Tensor, donor: Tensor, basis: Tensor,
            indices: tuple[int, ...], donor_key: JoinKey, recipient_key: JoinKey) -> Tensor:
    require_matched(donor_key, recipient_key)
    if recipient.shape != donor.shape or recipient.shape[-1] != 128:
        raise ValueError("activation shape mismatch")
    if any(x.device.type != "cpu" for x in (recipient, donor, basis)):
        raise ValueError("CPU tensors only")
    if basis.shape != (128, 128) or len(set(indices)) != len(indices):
        raise ValueError("basis or repeated index")
    if any(i < 0 or i >= 128 for i in indices):
        raise ValueError("mask index")
    if not all(bool(torch.isfinite(x).all()) for x in (recipient, donor, basis)):
        raise ValueError("nonfinite input")
    q = basis.to(dtype=torch.float64)
    identity = torch.eye(128, dtype=torch.float64, device="cpu")
    if float((q.T @ q - identity).abs().max()) > 1e-8:
        raise ValueError("nonorthonormal basis")
    if not indices:
        return recipient.clone()
    cols = q[:, list(indices)]
    delta = (donor.to(torch.float64) - recipient.to(torch.float64)) @ cols @ cols.T
    return recipient + delta.to(recipient.dtype)


def median_interval(values: list[float]) -> tuple[float, float, int]:
    """Narrowest symmetric order-statistic interval, coverage >= 0.9875."""
    if len(values) != 128 or not all(math.isfinite(x) for x in values):
        raise ValueError("requires 128 finite histories")
    ordered = sorted(values)
    n = len(ordered)
    tail = 0
    k = 0
    while k < n // 2:
        next_tail = tail + math.comb(n, k)
        if 1 - 2 * next_tail / (2 ** n) < 0.9875:
            break
        tail = next_tail
        k += 1
    if k == 0:
        raise ValueError("no valid finite interval at required coverage")
    index = k - 1
    return ordered[index], ordered[n - 1 - index], index


def selective_gate(a: list[float], g: list[float], b: list[float],
                   j: list[float], margin: float = 0.010) -> bool:
    al, _, _ = median_interval(a)
    gl, _, _ = median_interval(g)
    _, bu, _ = median_interval(b)
    _, ju, _ = median_interval(j)
    return al > margin and gl > margin and bu < -margin and ju < -margin


