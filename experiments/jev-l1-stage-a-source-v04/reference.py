"""Independent synthetic reference, source only; no data or artifact access."""
from __future__ import annotations

import math

import torch
from torch import Tensor
from torch.nn import functional as F


def score(state: Tensor, candidates: Tensor, parameters: dict[str, Tensor]) -> Tensor:
    """Unmodified MLP semantics, independently expressed with functional ops."""
    s = F.linear(state, parameters["state_projection.weight"])
    c = F.linear(candidates, parameters["candidate_projection.weight"])
    s = s[:, None, :].expand_as(c)
    x = torch.cat([s, c, s * c, torch.abs(s - c)], dim=-1)
    x = F.linear(x, parameters["mlp.0.weight"], parameters["mlp.0.bias"])
    x = F.gelu(x)
    return F.linear(x, parameters["mlp.2.weight"], parameters["mlp.2.bias"]).squeeze(-1)


def coordinate_replace(recipient: Tensor, donor: Tensor, indices: tuple[int, ...]) -> Tensor:
    output = recipient.clone()
    for index in indices:
        output[..., index] = donor[..., index]
    return output


def interval_index(n: int, confidence: float) -> int:
    """Independent binomial summation, for fixture comparisons only."""
    if n <= 0 or not 0.0 < confidence < 1.0:
        raise ValueError("invalid interval inputs")
    best = 0
    for k in range(1, n // 2 + 1):
        outside = sum(math.comb(n, i) for i in range(k))
        if 1.0 - 2.0 * outside / (2 ** n) >= confidence:
            best = k
        else:
            break
    if best == 0:
        raise ValueError("no valid finite interval at required coverage")
    return best - 1


