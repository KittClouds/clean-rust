"""D02-TRAIN_FIT-only matched role and ordered-pair readouts for SSA-D04."""
from __future__ import annotations

import re

import torch

import diagnostic_d02 as d02
from registry_v02 import ROLE_TYPES

PAIR_DIMS = (64, 128)
PAIR_CONTEXT_SEED = d02.PROJECTION_SEED + 31
PAIR_ENTITY_SEED = d02.PROJECTION_SEED + 47


def _eligible(sample: dict, holdouts: dict[str, str]) -> bool:
    return (sample['part'] == 'TRAIN_FIT' and sample['relation'] == 'TRUSTS'
            and sample['template'] != holdouts['TRUSTS']
            and {'agent', 'recipient'} <= set(sample['entity_targets']))


def _target_indices(sample: dict) -> tuple[int, int]:
    return sample['entity_targets']['agent'], sample['entity_targets']['recipient']


def _mention(sample: dict, entity_i: int, source: torch.Tensor) -> torch.Tensor:
    indexes = sample['record']['mentions'][entity_i]
    if not indexes:
        raise ValueError('D04_EMPTY_ENTITY_MENTION')
    return source[indexes].detach().cpu().double().mean(0)


def _pair_feature(sample: dict, agent_i: int, recipient_i: int,
                  representation: str, dimension: int,
                  context_projection: torch.Tensor,
                  entity_projection: torch.Tensor) -> torch.Tensor:
    if agent_i == recipient_i:
        raise ValueError('D04_IDENTICAL_ROLE_CANDIDATES')
    if representation == 'entity_pair':
        entity_source = sample['hidden']
        context = torch.zeros(dimension, dtype=torch.float64)
    else:
        context = sample[representation].detach().cpu().double() @ context_projection
        entity_source = sample['hidden'] if representation == 'raw' else sample['local_full']
    agent = _mention(sample, agent_i, entity_source) @ entity_projection
    recipient = _mention(sample, recipient_i, entity_source) @ entity_projection
    return torch.cat((context, agent, recipient, agent * recipient, agent - recipient))


def _projections(sample: dict, representation: str, dimension: int) -> tuple[torch.Tensor, torch.Tensor]:
    if representation == 'entity_pair':
        context_input = dimension
        entity_input = int(sample['hidden'].shape[-1])
    else:
        context_input = int(sample[representation].numel())
        entity_source = sample['hidden'] if representation == 'raw' else sample['local_full']
        entity_input = int(entity_source.shape[-1])
    return (d02.basis(context_input, dimension, PAIR_CONTEXT_SEED),
            d02.basis(entity_input, dimension, PAIR_ENTITY_SEED))


def _training_pairs(samples: list[dict], holdouts: dict[str, str],
                    representation: str, dimension: int):
    eligible = [sample for sample in samples if _eligible(sample, holdouts)]
    if not eligible:
        raise ValueError('D04_NO_D02_TRAIN_FIT_PAIR_SUPPORT')
    context_projection, entity_projection = _projections(eligible[0], representation, dimension)
    features: list[torch.Tensor] = []
    labels: list[float] = []
    for sample in eligible:
        agent, recipient = _target_indices(sample)
        candidates = sample['record']['mentions']
        if not candidates[agent] or not candidates[recipient]:
            continue
        # Positive and reversed counterfactual are matched within each source row.
        for a_i, r_i, label in ((agent, recipient, 1.0), (recipient, agent, 0.0)):
            features.append(_pair_feature(sample, a_i, r_i, representation,
                dimension, context_projection, entity_projection))
            labels.append(label)
    if not features or sum(labels) != len(labels) / 2:
        raise ValueError('D04_PAIR_TRAINING_BALANCE')
    return eligible, torch.stack(features), torch.tensor(labels, dtype=torch.float64)[:, None], \
        context_projection, entity_projection


def fit_pair_readout(samples: list[dict], holdouts: dict[str, str],
                     representation: str, dimension: int) -> dict:
    if representation not in ('raw', 'local', 'node', 'entity_pair'):
        raise ValueError('D04_PAIR_REPRESENTATION')
    eligible, train_x, train_y, context_projection, entity_projection = _training_pairs(
        samples, holdouts, representation, dimension)
    return dict(representation=representation, dimension=dimension,
        train_x=train_x, train_y=train_y,
        context_projection=context_projection, entity_projection=entity_projection,
        fit_rows=len(eligible), fit_pair_examples=len(train_y),
        fit_positive=int(train_y.sum().item()), fit_negative=int((1-train_y).sum().item()),
        split='D02 TRAIN_FIT TRUSTS only, excluding D02 hash-selected TRUSTS template holdout',
        alpha=d02.ALPHA, context_seed=PAIR_CONTEXT_SEED, entity_seed=PAIR_ENTITY_SEED)


def predict_pair_readout(model: dict, samples: list[dict]) -> list[dict]:
    all_features: list[torch.Tensor] = []
    row_ranges: list[tuple[int, int]] = []
    for sample in samples:
        start = len(all_features)
        candidates = [i for i, entity in enumerate(sample['row']['entities'])
            if entity['type'] in ROLE_TYPES['agent'] and sample['record']['mentions'][i]]
        for agent_i in candidates:
            for recipient_i in candidates:
                if agent_i != recipient_i:
                    all_features.append(_pair_feature(sample, agent_i, recipient_i,
                        model['representation'], model['dimension'],
                        model['context_projection'], model['entity_projection']))
        row_ranges.append((start, len(all_features)))
    scores = d02.ridge_scores(model['train_x'], model['train_y'],
        torch.stack(all_features)).flatten()
    result = []
    for sample, (start, end) in zip(samples, row_ranges):
        candidates = [i for i, entity in enumerate(sample['row']['entities'])
            if entity['type'] in ROLE_TYPES['agent'] and sample['record']['mentions'][i]]
        if end == start:
            result.append(dict(relation=None, arguments={'agent': None, 'recipient': None}))
            continue
        local_scores = scores[start:end]
        pair_order = [(a, r) for a in candidates for r in candidates if a != r]
        best = pair_order[int(local_scores.argmax())]
        row = sample['row']
        result.append(dict(relation='TRUSTS', arguments={
            'agent': row['entities'][best[0]]['id'],
            'recipient': row['entities'][best[1]]['id']}))
    return result


def _marked_pair_text(row: dict, agent_i: int, recipient_i: int) -> str:
    replacements = []
    for entity_i, entity in enumerate(row['entities']):
        marker = ('<AGENT_CANDIDATE>' if entity_i == agent_i else
                  '<RECIPIENT_CANDIDATE>' if entity_i == recipient_i else
                  '<OTHER_AGENT>' if entity['type'] in ROLE_TYPES['agent'] else
                  '<' + entity['type'].upper() + '>')
        for surface in (entity['name'], *entity.get('aliases', [])):
            replacements.append((surface, marker))
    text = row['text']
    for surface, marker in sorted(replacements, key=lambda pair: -len(pair[0])):
        text = re.sub(r'(?<!\w)' + re.escape(surface) + r'(?!\w)', marker,
                      text, flags=re.IGNORECASE)
    return re.sub(r'\s+', ' ', text.lower())


def _surface_pairs(samples: list[dict], holdouts: dict[str, str],
                   training: bool) -> tuple[torch.Tensor, torch.Tensor | None]:
    features: list[torch.Tensor] = []
    labels: list[float] = []
    for sample in samples:
        if training and not _eligible(sample, holdouts):
            continue
        if not training and (sample['part'] != 'TRAIN_VAL' or sample['relation'] != 'TRUSTS'
                             or sample['template'] != holdouts['TRUSTS']):
            continue
        agent, recipient = _target_indices(sample)
        for a_i, r_i, label in ((agent, recipient, 1.0), (recipient, agent, 0.0)):
            features.append(d02.hashed_surface(_marked_pair_text(sample['row'], a_i, r_i)))
            labels.append(label)
    if not features:
        raise ValueError('D04_SURFACE_PAIR_SUPPORT')
    x = torch.stack(features)
    y = torch.tensor(labels, dtype=torch.float64)[:, None] if training else None
    return x, y


def fit_surface_pair(samples: list[dict], holdouts: dict[str, str]) -> dict:
    train_x, train_y = _surface_pairs(samples, holdouts, True)
    return dict(train_x=train_x, train_y=train_y,
        fit_rows=len(train_y)//2, fit_pair_examples=len(train_y),
        split='D02 TRAIN_FIT TRUSTS only, excluding D02 hash-selected TRUSTS template holdout',
        alpha=d02.ALPHA, hash_width=4096, ngram_range=[1, 3])


def predict_surface_pair(model: dict, samples: list[dict],
                         holdouts: dict[str, str]) -> list[dict]:
    predictions = []
    for sample in samples:
        row = sample['row']
        candidates = [i for i, entity in enumerate(row['entities'])
            if entity['type'] in ROLE_TYPES['agent'] and sample['record']['mentions'][i]]
        pairs = [(a, r) for a in candidates for r in candidates if a != r]
        features = torch.stack([d02.hashed_surface(_marked_pair_text(row, a, r))
                                for a, r in pairs])
        scores = d02.ridge_scores(model['train_x'], model['train_y'], features).flatten()
        if not pairs:
            predictions.append(dict(relation=None, arguments={'agent': None, 'recipient': None}))
        else:
            agent, recipient = pairs[int(scores.argmax())]
            predictions.append(dict(relation='TRUSTS', arguments={
                'agent': row['entities'][agent]['id'], 'recipient': row['entities'][recipient]['id']}))
    return predictions
