"""The two matched arms of the pairwise comparison. Everything except the pair function is shared.

Common candidate projection P:   365 -> 128 -> GELU -> 96            (identical initial weights in both arms)

Arm A  unary Bradley-Terry:      u_i = f(P(x_i)),   r_ij = u_i - u_j
    f is a unary head 96 -> a -> GELU -> 192 -> GELU -> 1 with ``a`` chosen so the total parameter count matches the
    relation network (a = 298, see ``matched_unary_width``). Preference factors through an independent scalar utility.

Arm B  antisymmetric Relation Network:   h_i = P(x_i),   q_ij = phi([h_i ; h_j ; h_i - h_j ; h_i * h_j])
    phi: 384 -> 192 -> GELU -> 64 -> GELU -> 1,   r_ij = q_ij - q_ji     (antisymmetric BY CONSTRUCTION: r_ji = -r_ij, r_ii = 0)

No self/cross attention, recurrence, LoRA, legality head, Plackett-Luce, cardinality head, positional/index/pair-ID features.
Plain layers only (no residual / LayerNorm): that choice was fixed before any DEV scoring.

``relation_matrix`` returns the full N x N logit matrix r (batch, N, N); padded slots are the caller's to mask.
``LeakyRelationNet`` is a NEGATIVE CONTROL that violates antisymmetry; it exists only so the tests can show the detector works.
"""
import torch
import torch.nn as nn

from data import TOKEN_DIM

D_PROJ = 96
H_PROJ = 128


class Projection(nn.Module):
    def __init__(self, d_in=TOKEN_DIM, h=H_PROJ, d=D_PROJ):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(d_in, h), nn.GELU(), nn.Linear(h, d))

    def forward(self, x):
        return self.net(x)


def _phi(d=D_PROJ):
    return nn.Sequential(nn.Linear(4 * d, 192), nn.GELU(), nn.Linear(192, 64), nn.GELU(), nn.Linear(64, 1))


def _n_params(m):
    return sum(p.numel() for p in m.parameters() if p.requires_grad)


def matched_unary_width():
    """Hidden width ``a`` of the unary head 96 -> a -> 192 -> 1 whose total parameter count is closest to the relation net."""
    target = _n_params(Projection()) + _n_params(_phi())
    best = min(range(64, 600), key=lambda a: abs(_n_params(Projection()) + 96 * a + a + a * 192 + 192 + 192 + 1 - target))
    return best


UNARY_WIDTH = matched_unary_width()


class UnaryBT(nn.Module):
    kind = 'unary_bt'

    def __init__(self, seed=0):
        super().__init__()
        torch.manual_seed(seed)
        self.proj = Projection()                                            # same RNG stream position => same initial P in both arms
        self.head = nn.Sequential(nn.Linear(D_PROJ, UNARY_WIDTH), nn.GELU(), nn.Linear(UNARY_WIDTH, 192), nn.GELU(), nn.Linear(192, 1))

    def utilities(self, x):
        return self.head(self.proj(x)).squeeze(-1)

    def pair_logits(self, x, b, i, j):
        u = self.utilities(x)
        return u[b, i] - u[b, j]

    def relation_matrix(self, x):
        u = self.utilities(x)
        return u[:, :, None] - u[:, None, :]


class RelationNet(nn.Module):
    kind = 'relation_net'

    def __init__(self, seed=0):
        super().__init__()
        torch.manual_seed(seed)
        self.proj = Projection()
        self.phi = _phi()

    def q(self, hi, hj):
        return self.phi(torch.cat([hi, hj, hi - hj, hi * hj], -1)).squeeze(-1)

    def pair_logits(self, x, b, i, j):
        h = self.proj(x)
        hi, hj = h[b, i], h[b, j]
        return self.q(hi, hj) - self.q(hj, hi)

    def relation_matrix(self, x):
        h = self.proj(x)
        n = h.shape[1]
        hi = h[:, :, None, :].expand(-1, -1, n, -1)
        hj = h[:, None, :, :].expand(-1, n, -1, -1)
        Q = self.q(hi, hj)                                                  # Q[b, i, j] = q(h_i, h_j)
        return Q - Q.transpose(1, 2)


class LeakyRelationNet(RelationNet):
    """NEGATIVE CONTROL (tests only): r_ij = q_ij - 0.8 q_ji, which is NOT antisymmetric."""
    kind = 'leaky_relation_net'

    def pair_logits(self, x, b, i, j):
        h = self.proj(x)
        hi, hj = h[b, i], h[b, j]
        return self.q(hi, hj) - 0.8 * self.q(hj, hi)

    def relation_matrix(self, x):
        h = self.proj(x)
        n = h.shape[1]
        Q = self.q(h[:, :, None, :].expand(-1, -1, n, -1), h[:, None, :, :].expand(-1, n, -1, -1))
        return Q - 0.8 * Q.transpose(1, 2)


def build(arm, seed=0):
    return {'unary_bt': UnaryBT, 'relation_net': RelationNet}[arm](seed)


def count_params(model):
    return _n_params(model)
