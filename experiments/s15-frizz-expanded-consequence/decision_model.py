"""Prepared unary decoder helpers; no selected-ID supervision or setwise model."""
from dataclasses import dataclass
import torch
from torch import nn
from torch.nn import functional as F


class UnaryDecoder(nn.Module):
    def __init__(self, features):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(features, 64), nn.GELU(),
                                 nn.Linear(64, 32), nn.GELU(), nn.Linear(32, 1))

    def forward(self, features):
        return self.net(features).squeeze(-1)


class RootNormalizer:
    """Each public TRAIN root/view/run has equal weight, regardless of menu size."""
    def __init__(self, dimensions):
        self.total = torch.zeros(dimensions, dtype=torch.float64)
        self.squares = torch.zeros(dimensions, dtype=torch.float64)
        self.roots = 0

    def add(self, features, split):
        if split != 'TRAIN':
            raise ValueError('TRAIN-only normalization')
        if features.ndim != 2 or features.shape[1] != len(self.total) or not len(features):
            raise ValueError('normalizer feature shape')
        if not torch.isfinite(features).all():
            raise ValueError('nonfinite normalization input')
        x = features.detach().cpu().double()
        self.total += x.mean(0)
        self.squares += x.square().mean(0)
        self.roots += 1

    def finish(self):
        if not self.roots:
            raise ValueError('empty TRAIN normalization population')
        mean = self.total / self.roots
        variance = (self.squares / self.roots - mean.square()).clamp_min(0)
        return {'mean': mean.float(), 'scale': variance.sqrt().clamp_min(1e-6).float(),
                'root_view_run_contributions': self.roots, 'split': 'TRAIN'}


@dataclass
class CostOrder:
    ids: torch.Tensor
    shorter: torch.Tensor
    longer: torch.Tensor

    @property
    def pairs(self):
        return len(self.shorter)

    def to(self, device):
        return CostOrder(self.ids.to(device), self.shorter.to(device), self.longer.to(device))


def certified_cost_order(teacher, allowed, public_edge_cost):
    """TRAIN teacher: immediate public cost + certified remaining policy cost.

    Costs are never read from selected/optimal IDs. Unknown/null certification
    supplies no order, and equal total costs supply no strict pair.
    """
    allowed = torch.as_tensor(allowed, dtype=torch.bool)
    edge = torch.as_tensor(public_edge_cost, dtype=torch.float32)
    legal = teacher['legal_successor_mask'].bool()
    if edge.shape != legal.shape or allowed.shape != legal.shape:
        raise ValueError('cost-order candidate shape')
    ids = (allowed & legal & teacher['numeric_mask'][:, 2]).nonzero().flatten()
    costs = edge[ids] + teacher['numeric'][ids, 2]
    if not torch.isfinite(costs).all():
        raise ValueError('nonfinite certified total cost')
    shorter, longer = (costs[:, None] < costs[None, :]).nonzero(as_tuple=True)
    return CostOrder(ids, shorter, longer)


def ordering_loss(scores, plan):
    if not plan.pairs:
        return scores.sum() * 0
    unary = scores[plan.ids]
    return F.softplus(-(unary[plan.shorter] - unary[plan.longer])).mean()


def ordering_metrics(scores, plan):
    if not plan.pairs:
        return {'strict_pairs': 0, 'correct': 0, 'predicted_ties': 0}
    unary = scores[plan.ids]
    delta = unary[plan.shorter] - unary[plan.longer]
    return {'strict_pairs': plan.pairs, 'correct': int((delta > 0).sum()),
            'predicted_ties': int((delta == 0).sum())}
