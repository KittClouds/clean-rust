"""Matched frozen-feature joint-pair readouts for SSA-D05."""
from __future__ import annotations

import torch
from torch import nn
from torch.nn import functional as F

import diagnostic_d02 as d02

DIMENSION = 128
CONTEXT_SEED = 140245
ENTITY_SEED = 140261
FEATURE_WIDTH = DIMENSION * 5


def make_projections() -> tuple[torch.Tensor, torch.Tensor]:
    return (d02.basis(1024, DIMENSION, CONTEXT_SEED),
            d02.basis(1024, DIMENSION, ENTITY_SEED))


def mention_mean(hidden: torch.Tensor, record: dict, entity_i: int) -> torch.Tensor:
    indexes = record['mentions'][entity_i]
    if not indexes:
        raise ValueError('D05_EMPTY_ENTITY_MENTION')
    return hidden[indexes].detach().cpu().double().mean(0)


def text_context(hidden: torch.Tensor, record: dict) -> torch.Tensor:
    indexes = [i for i, (start, end) in enumerate(record['offsets']) if end > start]
    if not indexes:
        raise ValueError('D05_EMPTY_TEXT_CONTEXT')
    return hidden[indexes].detach().cpu().double().mean(0)


def pair_feature(context: torch.Tensor, hidden: torch.Tensor, record: dict,
                 agent_i: int, recipient_i: int,
                 projections: tuple[torch.Tensor, torch.Tensor]) -> torch.Tensor:
    if agent_i == recipient_i:
        raise ValueError('D05_IDENTICAL_ROLE_CANDIDATES')
    context_projection, entity_projection = projections
    ctx = context.detach().cpu().double() @ context_projection
    agent = mention_mean(hidden, record, agent_i) @ entity_projection
    recipient = mention_mean(hidden, record, recipient_i) @ entity_projection
    feature = torch.cat((ctx, agent, recipient, agent * recipient, agent - recipient))
    if feature.numel() != FEATURE_WIDTH or not torch.isfinite(feature).all():
        raise ValueError('D05_PAIR_FEATURE_SHAPE_OR_FINITE')
    return feature


def ordered_pair_features(context: torch.Tensor, hidden: torch.Tensor, record: dict,
                          projections: tuple[torch.Tensor, torch.Tensor],
                          agent_i: int = 0, recipient_i: int = 1) -> torch.Tensor:
    return torch.stack((
        pair_feature(context, hidden, record, agent_i, recipient_i, projections),
        pair_feature(context, hidden, record, recipient_i, agent_i, projections),
    ))


def new_model(seed: int) -> nn.Linear:
    torch.manual_seed(seed)
    model = nn.Linear(FEATURE_WIDTH, 1, bias=True, dtype=torch.float32)
    return model


def pair_scores(model: nn.Linear, pair_features: torch.Tensor) -> torch.Tensor:
    if pair_features.ndim != 3 or pair_features.shape[1:] != (2, FEATURE_WIDTH):
        raise ValueError('D05_PAIR_SCORE_INPUT_SHAPE')
    flat = pair_features.to(dtype=torch.float32).reshape(-1, FEATURE_WIDTH)
    return model(flat).reshape(-1, 2)


def make_optimizer(model: nn.Linear) -> torch.optim.Optimizer:
    return torch.optim.Adam(model.parameters(), lr=0.02, weight_decay=0.0001)


def fit_one_epoch(model: nn.Linear, optimizer: torch.optim.Optimizer,
                  train_x: torch.Tensor, train_y: torch.Tensor) -> float:
    if train_x.shape[0] != train_y.numel() or train_x.shape[1:] != (2, FEATURE_WIDTH):
        raise ValueError('D05_TRAIN_SHAPE')
    model.train()
    optimizer.zero_grad(set_to_none=True)
    loss = F.cross_entropy(pair_scores(model, train_x), train_y.long())
    loss.backward()
    optimizer.step()
    return float(loss.detach())


def fit_epochs(model: nn.Linear, train_x: torch.Tensor, train_y: torch.Tensor,
               epochs: int = 64) -> list[dict]:
    optimizer = make_optimizer(model)
    history = []
    for epoch in range(1, epochs + 1):
        loss_value = fit_one_epoch(model, optimizer, train_x, train_y)
        history.append(dict(epoch=epoch, train_loss=loss_value,
                            train_exact=int((pair_scores(model, train_x).argmax(-1) == train_y).sum())))
    return history


@torch.no_grad()
def predict_classes(model: nn.Linear, features: torch.Tensor) -> list[int]:
    model.eval()
    return pair_scores(model, features).argmax(-1).cpu().tolist()
