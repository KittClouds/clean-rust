"""Span-only D08-B feature transforms; targets are not accepted here."""
from __future__ import annotations

import torch

from readouts_d05 import (FEATURE_WIDTH, ordered_pair_features, text_context)

DIMENSION = 128
ROW_KEYS = {'id', 'text', 'source_span', 'reference_time', 'entities', 'completeness'}
SPAN_KEYS = {'id', 'predicate_span', 'entity_spans'}
ENTITY_KEYS = {'id', 'name', 'type', 'aliases'}
FORBIDDEN = {'target', 'target_class', 'direction', 'arguments', 'agent_role',
             'recipient_role', 'construction_family', 'voice', 'square_id',
             'world_id', 'family', 'label'}


def assert_no_target_fields(row: dict, spans: dict) -> None:
    """Validate the model boundary and reject scorer-side metadata."""
    if set(row) != ROW_KEYS or set(spans) != SPAN_KEYS:
        raise ValueError('TARGET_FIELD_IN_FEATURE_INPUT:top_level')
    if len(row['entities']) != 2:
        raise ValueError('D08B_ENTITY_SPAN_CARDINALITY')
    for index, entity in enumerate(row['entities']):
        if set(entity) != ENTITY_KEYS or entity['id'] != f'e{index}' or entity['type'] != 'agent':
            raise ValueError('TARGET_FIELD_IN_FEATURE_INPUT:entity')
    entity_spans = spans['entity_spans']
    if set(entity_spans) != {'e0', 'e1'}:
        raise ValueError('TARGET_FIELD_IN_FEATURE_INPUT:entity_span_ids')
    for intervals in entity_spans.values():
        if not isinstance(intervals, list) or not intervals:
            raise ValueError('D08B_ENTITY_SPAN_EMPTY')
        if any(not isinstance(pair, list) or len(pair) != 2 or pair[0] < 0 or pair[0] >= pair[1]
               for pair in intervals):
            raise ValueError('D08B_ENTITY_SPAN_SHAPE')
    pred = spans['predicate_span']
    if not isinstance(pred, list) or len(pred) != 2 or pred[0] < 0 or pred[0] >= pred[1]:
        raise ValueError('D08B_PREDICATE_SPAN_SHAPE')
    if any(key in FORBIDDEN for key in _recursive_keys(row) | _recursive_keys(spans)):
        raise ValueError('TARGET_FIELD_IN_FEATURE_INPUT:nested')
    if spans['id'] != row['id']:
        raise ValueError('D08B_SPAN_ROW_ID_MISMATCH')


def _recursive_keys(value) -> set[str]:
    if isinstance(value, dict):
        result = set(value)
        for child in value.values():
            result.update(_recursive_keys(child))
        return result
    if isinstance(value, list):
        result: set[str] = set()
        for child in value:
            result.update(_recursive_keys(child))
        return result
    return set()


def token_indices(offsets: list[tuple[int, int]], span: list[int]) -> list[int]:
    start, end = span
    indexes = [i for i, (a, b) in enumerate(offsets)
               if b > a and a < end and start < b]
    if not indexes:
        raise ValueError('D08B_SPAN_HAS_NO_TOKENS')
    return indexes


def _span_token_indexes(offsets: list[tuple[int, int]], intervals: list[list[int]]) -> list[int]:
    result = []
    seen = set()
    for interval in intervals:
        for index in token_indices(offsets, interval):
            if index not in seen:
                seen.add(index)
                result.append(index)
    return result


def _project_mean(hidden: torch.Tensor, indexes: list[int], projection: torch.Tensor) -> torch.Tensor:
    if not indexes:
        raise ValueError('D08B_EMPTY_PROJECTED_SPAN')
    return hidden[indexes].detach().cpu().double().mean(0) @ projection


def _pair(p: torch.Tensor, a: torch.Tensor, b: torch.Tensor,
          interaction: str) -> torch.Tensor:
    if interaction == 'neutral':
        tail = p * (a + b)
    elif interaction == 'anchored':
        tail = p * (a - b)
    else:
        raise ValueError('D08B_UNKNOWN_INTERACTION')
    return torch.cat((p, a, b, a * b, tail))


def role_neutral_pair(p: list[float], a: list[float], b: list[float]) -> tuple[list[float], list[float]]:
    """Small pure-Python form used to prove candidate-symmetric cancellation."""
    common = list(p)
    product = [x * y for x, y in zip(a, b)]
    shared = [x * (y + z) for x, y, z in zip(p, a, b)]
    ab = common + list(a) + list(b) + product + shared
    ba = common + list(b) + list(a) + product + shared
    return ab, ba


def predicate_anchored_pair(p: list[float], a: list[float], b: list[float]) -> tuple[list[float], list[float]]:
    common = list(p)
    product = [x * y for x, y in zip(a, b)]
    ab_tail = [x * (y - z) for x, y, z in zip(p, a, b)]
    ba_tail = [x * (y - z) for x, y, z in zip(p, b, a)]
    ab = common + list(a) + list(b) + product + ab_tail
    ba = common + list(b) + list(a) + product + ba_tail
    return ab, ba


def role_neutral_margin(p: list[float], a: list[float], b: list[float]) -> list[float]:
    ab, ba = role_neutral_pair(p, a, b)
    width = len(p)
    return [ab[i] - ba[i] for i in list(range(width)) +
            list(range(4 * width, 5 * width))]


def featurize(row: dict, spans: dict, record: dict, hidden: torch.Tensor,
              projections: tuple[torch.Tensor, torch.Tensor]) -> dict[str, torch.Tensor]:
    """Return feature tensors using only a public row, span sidecar and encoder output."""
    assert_no_target_fields(row, spans)
    if record['row']['id'] != row['id'] or record['row']['text'] != row['text']:
        raise ValueError('D08B_ENCODER_RECORD_MISMATCH')
    if len(record['offsets']) != hidden.shape[0]:
        raise ValueError('D08B_TOKEN_HIDDEN_ALIGNMENT')
    for entity, key in zip(row['entities'], ('e0', 'e1')):
        for start, end in spans['entity_spans'][key]:
            if row['text'][start:end] != entity['name']:
                raise ValueError('D08B_ENTITY_SPAN_TEXT_MISMATCH')
    p_start, p_end = spans['predicate_span']
    if p_end > len(row['text']) or 'trust' not in row['text'][p_start:p_end].casefold():
        raise ValueError('D08B_PREDICATE_SPAN_TEXT_MISMATCH')

    entity_projection = projections[1]
    predicate_projection = projections[0]
    entity_indexes = [_span_token_indexes(record['offsets'], spans['entity_spans'][key])
                      for key in ('e0', 'e1')]
    p_indexes = token_indices(record['offsets'], [p_start, p_end])
    p = _project_mean(hidden, p_indexes, predicate_projection)
    a = _project_mean(hidden, entity_indexes[0], entity_projection)
    b = _project_mean(hidden, entity_indexes[1], entity_projection)

    # Gold span intervals, not the tokenizer's heuristic mention detector, are
    # applied identically to the D07 baseline and both new feature maps.
    local_record = dict(record, mentions=entity_indexes)
    baseline = ordered_pair_features(text_context(hidden, local_record), hidden,
                                     local_record, projections)
    neutral = torch.stack((_pair(p, a, b, 'neutral'), _pair(p, b, a, 'neutral')))
    anchored = torch.stack((_pair(p, a, b, 'anchored'), _pair(p, b, a, 'anchored')))
    if any(tuple(t.shape) != (2, FEATURE_WIDTH) for t in (baseline, neutral, anchored)):
        raise ValueError('D08B_FEATURE_ABI')
    return {'baseline': baseline, 'role_neutral': neutral,
            'predicate_anchored': anchored, 'predicate': p,
            'entity0': a, 'entity1': b}


def replace_predicate(features: torch.Tensor, p: torch.Tensor) -> torch.Tensor:
    """Rebuild anchored features with a supplied projected predicate vector."""
    result = features.clone()
    if result.ndim != 2 or result.shape != (2, FEATURE_WIDTH) or p.shape != (DIMENSION,):
        raise ValueError('D08B_PREDICATE_REPLACEMENT_ABI')
    result[:, :DIMENSION] = p
    a = result[:, DIMENSION:2 * DIMENSION]
    b = result[:, 2 * DIMENSION:3 * DIMENSION]
    result[:, 4 * DIMENSION:5 * DIMENSION] = p * (a - b)
    return result
