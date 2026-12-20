"""Arity-independent learned organs: edge scorer (U4) and acquisition proposal (A6)."""
from __future__ import annotations

import torch
from torch import nn

KMAX = 4


def mlp(i, h, o):
    return nn.Sequential(nn.Linear(i, h), nn.GELU(), nn.Linear(h, h), nn.GELU(), nn.Linear(h, o))


class EdgeScorer(nn.Module):
    """p(a_j | observations) from shared per-(output, source) features.

    features="eq": equality and emptiness relations. features="raw": one-hot values.
    aggregate="sum" keeps the amount of evidence; "mean" discards it.
    """

    def __init__(self, features="eq", aggregate="sum", width=32):
        super().__init__()
        self.features, self.aggregate = features, aggregate
        dim = 5 if features == "eq" else 2 * (KMAX + 1) + 2
        self.phi = mlp(dim, width, width)
        self.rho = mlp(width + 2, width, 1)

    def forward(self, x, y, revealed, eps):
        """x, y: (B,T,n) long; revealed: (B,T,n) bool; eps: (B,). Returns (B,n,n+1) logits."""
        B, T, n = x.shape
        src = torch.cat([torch.zeros_like(x[..., :1]), x], -1)
        ys, ss = y[:, :, :, None].expand(B, T, n, n + 1), src[:, :, None, :].expand(B, T, n, n + 1)
        a0 = torch.zeros(n + 1)
        a0[0] = 1
        a0 = a0.expand(B, T, n, n + 1)
        e = eps[:, None, None, None].expand(B, T, n, n + 1)
        if self.features == "eq":
            f = torch.stack([(ys == ss).float(), (ys == 0).float(), (ss == 0).float(), a0, e * 10], -1)
        else:
            f = torch.cat([nn.functional.one_hot(ys, KMAX + 1).float(), nn.functional.one_hot(ss, KMAX + 1).float(),
                           a0[..., None], e[..., None] * 10], -1)
        w = revealed[:, :, :, None, None].float()
        pooled = (self.phi(f) * w).sum(1)
        if self.aggregate == "mean":
            pooled = pooled / w.sum(1).clamp(min=1)
        none = torch.zeros(n + 1)
        none[0] = 1
        extra = torch.stack([none.expand(B, n, n + 1), (eps * 10)[:, None, None].expand(B, n, n + 1)], -1)
        return self.rho(torch.cat([pooled, extra], -1)).squeeze(-1)


class Proposal(nn.Module):
    """Autoregressive choice of an input state, one slot at a time.

    A deterministic permutation-equivariant map of a symmetric posterior cannot
    give different slots different values, so slots are assigned in sequence.
    """

    def __init__(self, width=32):
        super().__init__()
        self.phi = mlp(4, width, width)
        self.rho = nn.Sequential(nn.Linear(width, width), nn.GELU(), nn.Linear(width, 1))

    def forward(self, p, K, greedy=False, generator=None):
        """p: (B,n,n+1). Returns actions (B,n) in 1..K and their log probability (B,)."""
        B, n, _ = p.shape
        order = torch.argsort(torch.rand(B, n, generator=generator), 1)
        q = torch.zeros(B, n, K)
        remaining = p[:, :, 1:].sum(2)
        x = torch.zeros(B, n, dtype=torch.long)
        logp = torch.zeros(B)
        rows = torch.arange(B)
        for step in range(n):
            a = order[:, step]
            pa = p[rows, :, a + 1]
            remaining = remaining - pa
            feat = torch.stack([pa[:, :, None].expand(B, n, K), q, remaining[:, :, None].expand(B, n, K),
                                p[:, :, 0:1].expand(B, n, K)], -1)
            logits = self.rho(self.phi(feat).mean(1)).squeeze(-1)
            lp = torch.log_softmax(logits, -1)
            if greedy:
                v = (lp + 1e-6 * torch.rand(B, K, generator=generator)).argmax(1)
            else:
                v = torch.multinomial(lp.exp(), 1, generator=generator).squeeze(1)
            logp = logp + lp[rows, v]
            x[rows, a] = v + 1
            q = q + pa[:, :, None] * nn.functional.one_hot(v, K).float()[:, None, :]
        return x, logp


def eig_torch(p, x, K, eps):
    """Exact expected information gain of inputs x (B,n) under factorised posterior p."""
    onehot = nn.functional.one_hot(x, K + 1).float()
    pred = torch.einsum("bja,bav->bjv", p[:, :, 1:], onehot)
    pred[:, :, 0] += p[:, :, 0]
    noise = 0.0
    if eps > 0:
        pred = (1 - eps - eps / K) * pred + eps / K
        noise = -((1 - eps) * torch.log(torch.tensor(1 - eps)) + eps * torch.log(torch.tensor(eps / K)))
    h = -(pred * pred.clamp(min=1e-12).log()).sum(-1)
    return (h - noise).sum(-1)
