"""Developmental specimens over one function observed as a stream (n=3, K=3).

Every specimen turns a batch of streams into per-step source marginals, so all
are scored the same way. A capture id names one physical measurement: a replay
repeats the id, an independent corroboration does not.
"""
from __future__ import annotations

import numpy as np
import torch
from torch import nn

from . import core

N, K, T = 3, 3, 40
MAPS = core.all_maps(N)                      # (64, 3)
H = len(MAPS)
X = core.all_inputs(N, K)                    # (64, 3)
OUT = core.table_from_maps(MAPS, X).astype(np.int64)     # (H, inputs, 3)
MARG = np.stack([np.eye(N + 1)[MAPS[:, j]] for j in range(N)])    # (3, H, 4)
CONDITIONS = ("stable", "replay", "single_corrupt", "correlated_corrupt", "burst", "change", "change_announced")
EPS = 0.1


def streams(condition, B, seed, eps=EPS, t_corrupt=10, t_change=20):
    """Event times are fixed integers, or "random" per stream (drawn from a separate generator)."""
    rng = np.random.default_rng(seed)
    when = np.random.default_rng(seed + 999_983)
    tc = when.integers(5, 31, B) if t_corrupt == "random" else np.full(B, t_corrupt)
    tx = when.integers(8, 33, B) if t_change == "random" else np.full(B, t_change)
    steps = np.arange(T)[None]
    f = rng.integers(0, H, B)
    g = (f + rng.integers(1, H, B)) % H
    xi = rng.integers(0, len(X), (B, T))
    truth = np.repeat(f[:, None], T, 1)
    if condition.startswith("change"):
        truth = np.where(steps >= tx[:, None], g[:, None], truth)
    y = OUT[truth, xi]
    flip = rng.random(y.shape) < eps
    y = np.where(flip, (y + rng.integers(1, K + 1, y.shape)) % (K + 1), y)
    capture = np.tile(np.arange(T), (B, 1))
    authorized = np.zeros((B, T), bool)
    corrupted = np.zeros((B, T), bool)
    rows = np.arange(B)
    # an input on which f and g disagree, so a corrupted observation really conflicts
    differs = (OUT[f] != OUT[g]).any(2)
    xc = np.array([rng.choice(np.flatnonzero(d)) if d.any() else 0 for d in differs])
    if condition in ("single_corrupt", "correlated_corrupt"):
        xi[rows, tc], y[rows, tc], corrupted[rows, tc] = xc, OUT[g, xc], True
        if condition == "correlated_corrupt":
            for k in range(1, 7):
                t = tc + k
                xi[rows, t], y[rows, t], capture[rows, t], corrupted[rows, t] = xc, OUT[g, xc], tc, True
    if condition == "burst":
        for k in (0, 1, 2):
            t = tc + k
            y[rows, t], corrupted[rows, t] = OUT[g, xi[rows, t]], True
    if condition == "replay":
        for t in range(8, T):
            take = rng.random(B) < 0.5
            src = rng.integers(0, 8, B)
            xi[take, t], y[take, t], capture[take, t] = xi[rows[take], src[take]], y[rows[take], src[take]], capture[rows[take], src[take]]
    if condition == "change_announced":
        authorized[rows, tx] = True
    replay = np.zeros((B, T), bool)
    for t in range(1, T):
        replay[:, t] = (capture[:, :t] == capture[:, t:t + 1]).any(1)
    queries = rng.integers(0, len(X), (B, 8))
    return {"xi": xi, "y": y, "capture": capture, "replay": replay, "authorized": authorized, "corrupted": corrupted,
            "truth": truth, "queries": queries, "f": f, "g": g, "tc": tc, "tx": tx}


def likelihood(xi_t, y_t, eps=EPS):
    """(B, H) probability of observation y under every hypothesis."""
    pred = OUT[:, xi_t].transpose(1, 0, 2)          # (B, H, 3)
    return np.where(pred == y_t[:, None, :], 1 - eps, eps / K).prod(2)


def marginals(b):
    return np.einsum("bh,jha->bja", b, MARG, optimize=True)


def run_filter(s, hazard=0.0, dedup=None, informed=False, eps=EPS):
    """Exact Markov-switching Bayes filter. dedup: None, "capture" or "content"."""
    B = len(s["f"])
    b = np.full((B, H), 1.0 / H)
    out = np.zeros((B, T, N, N + 1))
    seen = [set() for _ in range(B)]
    for t in range(T):
        if informed:
            change = s["truth"][:, t] != s["truth"][:, t - 1] if t else np.zeros(B, bool)
            b[change] = 1.0 / H
        else:
            b[s["authorized"][:, t]] = 1.0 / H
        use = np.ones(B, bool)
        if dedup == "capture":
            use = ~s["replay"][:, t]
        elif dedup == "content":
            for i in range(B):
                key = (int(s["xi"][i, t]), tuple(int(v) for v in s["y"][i, t]))
                use[i] = key not in seen[i]
                seen[i].add(key)
        if hazard > 0:
            b = (1 - hazard) * b + hazard / H
        new = b * likelihood(s["xi"][:, t], s["y"][:, t], eps)
        new /= new.sum(1, keepdims=True)
        b = np.where(use[:, None], new, b)
        out[:, t] = marginals(b)
    return out


def run_point(s, seed=0):
    """Execution state only: one source per output, overwritten on disagreement."""
    rng = np.random.default_rng(seed)
    B = len(s["f"])
    a = rng.integers(0, N + 1, (B, N))
    out = np.zeros((B, T, N, N + 1))
    for t in range(T):
        src = np.concatenate([np.zeros((B, 1), np.int64), X[s["xi"][:, t]]], 1)
        match = src[:, None, :] == s["y"][:, t][:, :, None]          # (B, 3, 4)
        ok = np.take_along_axis(match, a[:, :, None], 2)[:, :, 0]
        pick = (match + rng.random(match.shape) * 0.5).argmax(2)
        a = np.where(~ok & match.any(2), pick, a)
        out[:, t] = np.eye(N + 1)[a]
    return out


def run_version_space(s):
    B = len(s["f"])
    alive = np.ones((B, H), bool)
    out = np.zeros((B, T, N, N + 1))
    for t in range(T):
        cons = (OUT[:, s["xi"][:, t]].transpose(1, 0, 2) == s["y"][:, t][:, None, :]).all(2)
        new = alive & cons
        empty = ~new.any(1)
        new[empty] = cons[empty]
        still = ~new.any(1)
        new[still] = alive[still]
        alive = new
        out[:, t] = marginals(alive / alive.sum(1, keepdims=True))
    return out


class Controller(nn.Module):
    """Chooses, per observation, how much to forget and how much to count it."""

    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(6, 32), nn.GELU(), nn.Linear(32, 32), nn.GELU(), nn.Linear(32, 2))
        with torch.no_grad():
            self.net[-1].bias.copy_(torch.tensor([-3.0, 2.0]))

    def forward(self, s):
        B = len(s["f"])
        lik = torch.from_numpy(np.stack([likelihood(s["xi"][:, t], s["y"][:, t]) for t in range(T)], 1)).float()
        replay = torch.from_numpy(s["replay"]).float()
        auth = torch.from_numpy(s["authorized"]).float()
        b = torch.full((B, H), 1.0 / H)
        beliefs = []
        prev = torch.zeros(B)
        for t in range(T):
            l = lik[:, t]
            pred = (b * l).sum(1).clamp(min=1e-9)
            ent = -(b * b.clamp(min=1e-9).log()).sum(1)
            surprise = -pred.log() / 3
            feat = torch.stack([surprise, prev, ent / 4, replay[:, t], auth[:, t], torch.full((B,), t / T)], 1)
            g = self.net(feat)
            hazard, weight = 0.9 * torch.sigmoid(g[:, 0]), torch.sigmoid(g[:, 1])
            b = (1 - hazard[:, None]) * b + hazard[:, None] / H
            b = b * l.clamp(min=1e-9) ** weight[:, None]
            b = b / b.sum(1, keepdim=True)
            beliefs.append(b)
            prev = surprise
        return torch.stack(beliefs, 1)


class EdgeGRU(nn.Module):
    """One GRU shared across all (output, source) edges."""

    def __init__(self, width=24):
        super().__init__()
        self.cell = nn.GRU(6, width, batch_first=True)
        self.head = nn.Linear(width, 1)

    def features(self, s):
        B = len(s["f"])
        src = np.concatenate([np.zeros((B, T, 1), np.int64), X[s["xi"]]], 2)          # (B,T,4)
        y = s["y"]
        shape = (B, T, N, N + 1)
        a0 = np.zeros(shape)
        a0[..., 0] = 1
        feats = np.stack([np.broadcast_to(y[:, :, :, None] == src[:, :, None, :], shape),
                          np.broadcast_to((y == 0)[:, :, :, None], shape), a0,
                          np.broadcast_to((src == 0)[:, :, None, :], shape),
                          np.broadcast_to(s["replay"][:, :, None, None], shape),
                          np.broadcast_to(s["authorized"][:, :, None, None], shape)], -1).astype(np.float32)
        return torch.from_numpy(feats).permute(0, 2, 3, 1, 4).reshape(B * N * (N + 1), T, 6)

    def forward(self, s, state=None, start=0, stop=T):
        B = len(s["f"])
        h, last = self.cell(self.features(s)[:, start:stop], state)
        logits = self.head(h).reshape(B, N, N + 1, stop - start).permute(0, 3, 1, 2)
        return torch.log_softmax(logits, -1), last


def target_marginals(truth):
    return torch.from_numpy(np.eye(N + 1)[MAPS[truth]]).float()          # (B,T,3,4)


def score(marg, s):
    """(B, T) fraction of the 8 queries answered exactly right at each step."""
    B = len(s["f"])
    q = s["queries"]
    src = np.concatenate([np.zeros((B, 8, 1), np.int64), X[q]], 2)
    hot = np.eye(K + 1)[src]                                        # (B,8,4,4)
    pred = np.einsum("btja,bqav->btqjv", marg, hot, optimize=True).argmax(-1)   # (B,T,8,3)
    truth = OUT[s["truth"][:, :, None], q[:, None, :]]              # (B,T,8,3)
    return (pred == truth).all(-1).mean(-1)
