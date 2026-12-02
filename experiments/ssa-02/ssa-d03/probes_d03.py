"""Deterministic D02-TRAIN_FIT-only probe reconstruction for SSA-D03."""
from __future__ import annotations

from collections import defaultdict

import torch

import diagnostic_d02 as d02
from dag_readout_v04 import KINDS, ROLES
from registry_v02 import RELATIONS, ROLE_TYPES

ROLE_DIMS = (16, 64, 128, 192)
ROLE_REPRESENTATIONS = {
    'raw': ('raw', 1024, ROLE_DIMS),
    'local': ('local', 192, ROLE_DIMS),
    'node': ('node', 192, ROLE_DIMS),
}
RELATION_REPRESENTATIONS = {
    'raw': (1024, d02.PREDICATE_DIMS),
    'local': (192, (16, 64, 128, 192)),
    'node': (192, (16, 64, 128, 192)),
}


def build_d02_samples(rows: list[dict], references: list[dict], split: dict,
                      features: list[torch.Tensor], records: list[dict],
                      heads: dict[str, torch.nn.Module]) -> dict[str, list[dict]]:
    """Rebuild the exact D02 probe examples from the frozen cache and targets."""
    all_samples: dict[str, list[dict]] = {}
    for arm, head in heads.items():
        samples = []
        for row, graph, hidden, record in zip(rows, references, features, records):
            local = head.local(hidden)
            output = head(hidden, record)
            for sample in d02.node_target_items(record, hidden, local, output, row, graph,
                                                split[row['id']]):
                sample['hidden'] = hidden
                sample['local_full'] = local
                samples.append(sample)
        all_samples[arm] = samples
    return all_samples


def _candidate_feature(sample: dict, entity_i: int, representation: str,
                       candidate_representation: str, projection: torch.Tensor) -> torch.Tensor:
    node = sample[representation].detach().cpu().double() @ projection
    source = sample['hidden'] if candidate_representation == 'raw' else sample['local_full']
    mentions = sample['record']['mentions'][entity_i]
    if not mentions:
        raise ValueError('ROLE_PROBE_EMPTY_CANDIDATE_MENTION')
    entity = source[mentions].mean(0).detach().cpu().double() @ projection
    return torch.cat((node, entity, node * entity))


def fit_role_probe(samples: list[dict], role: str, representation: str,
                   candidate_representation: str, dimension: int,
                   holdouts: dict[str, str]) -> dict:
    fit = d02.role_examples(samples, 'TRAIN_FIT', role, representation,
                            candidate_representation, holdouts, True)
    if not fit:
        raise ValueError(f'NO_D02_TRAIN_FIT_ROLE_EXAMPLES:{role}:{representation}')
    input_dim = len(fit[0]['sample'][representation])
    projection = d02.basis(input_dim, dimension, d02.PROJECTION_SEED + 17)
    pairs = [(_candidate_feature(example['sample'], entity_i, representation,
                                 candidate_representation, projection),
              float(entity_i == example['target']))
             for example in fit for entity_i, _ in example['candidates']]
    return dict(role=role, representation=representation, candidate_representation=candidate_representation,
        dimension=dimension, projection=projection,
        train_x=torch.stack([pair[0] for pair in pairs]),
        train_y=torch.tensor([[pair[1]] for pair in pairs], dtype=torch.float64),
        fit_groups=len(fit), fit_candidates=len(pairs),
        fit_split='D02 TRAIN_FIT excluding predeclared D02 relation-template holdout')


def predict_role_probe(probe: dict, samples: list[dict]) -> list[int | None]:
    features: list[torch.Tensor] = []
    groups: list[list[int]] = []
    for sample in samples:
        candidate_ids = [i for i, entity in enumerate(sample['row']['entities'])
                         if entity['type'] in ROLE_TYPES[probe['role']]
                         and sample['record']['mentions'][i]]
        groups.append(candidate_ids)
        features.extend(_candidate_feature(sample, i, probe['representation'],
                                            probe['candidate_representation'], probe['projection'])
                        for i in candidate_ids)
    if not features:
        return [None] * len(samples)
    scores = d02.ridge_scores(probe['train_x'], probe['train_y'], torch.stack(features)).flatten()
    predictions: list[int | None] = []
    cursor = 0
    for candidates in groups:
        if not candidates:
            predictions.append(None)
            continue
        count = len(candidates)
        predictions.append(candidates[int(scores[cursor:cursor + count].argmax())])
        cursor += count
    return predictions


def fit_relation_probe(samples: list[dict], representation: str, dimension: int,
                       holdouts: dict[str, str]) -> dict:
    train = [sample for sample in samples if sample['part'] == 'TRAIN_FIT'
             and sample['template'] != holdouts[sample['relation']]]
    labels = sorted({sample['relation'] for sample in train})
    if not train or not labels:
        raise ValueError(f'NO_D02_TRAIN_FIT_RELATION_EXAMPLES:{representation}')
    input_dim = len(train[0][representation])
    projection = d02.basis(input_dim, dimension, d02.PROJECTION_SEED)
    train_x = torch.stack([sample[representation].detach().cpu().double() @ projection for sample in train])
    train_y = d02.encode_labels([sample['relation'] for sample in train], labels)
    support = {label: sum(sample['relation'] == label for sample in train) for label in labels}
    return dict(representation=representation, dimension=dimension, projection=projection,
                train_x=train_x, train_y=train_y, labels=labels, fit_nodes=len(train),
                fit_support=support,
                fit_split='D02 TRAIN_FIT excluding predeclared D02 relation-template holdout')


def predict_relation_probe(probe: dict, samples: list[dict]) -> list[str]:
    x = torch.stack([sample[probe['representation']].detach().cpu().double() @ probe['projection']
                     for sample in samples])
    scores = d02.ridge_scores(probe['train_x'], probe['train_y'], x)
    return [probe['labels'][index] for index in scores.argmax(-1).tolist()]


def fit_surface_controls(samples: list[dict], role: str, holdouts: dict[str, str]) -> dict:
    fit = d02.role_examples(samples, 'TRAIN_FIT', role, 'raw', 'raw', holdouts, True)
    pairs = [(d02.hashed_surface(d02.candidate_surface(
                    example['sample']['row'], example['sample']['row']['entities'][entity_i]['id'])),
              float(entity_i == example['target']))
             for example in fit for entity_i, _ in example['candidates']]
    if not pairs:
        raise ValueError(f'NO_SURFACE_ROLE_FIT:{role}')
    return dict(role=role, train_x=torch.stack([item[0] for item in pairs]),
                train_y=torch.tensor([[item[1]] for item in pairs], dtype=torch.float64),
                fit_groups=len(fit), fit_candidates=len(pairs),
                fit_split='D02 TRAIN_FIT excluding predeclared D02 relation-template holdout')


def predict_surface_role(probe: dict, rows: list[dict]) -> list[int | None]:
    flattened = []
    groups = []
    for row in rows:
        candidates = [i for i, entity in enumerate(row['entities'])
                      if entity['type'] in ROLE_TYPES[probe['role']]]
        groups.append(candidates)
        flattened.extend(d02.hashed_surface(d02.candidate_surface(
            row, row['entities'][entity_i]['id'])) for entity_i in candidates)
    scores = d02.ridge_scores(probe['train_x'], probe['train_y'], torch.stack(flattened)).flatten()
    result = []
    cursor = 0
    for candidates in groups:
        if not candidates:
            result.append(None)
        else:
            result.append(candidates[int(scores[cursor:cursor + len(candidates)].argmax())])
            cursor += len(candidates)
    return result


def fit_surface_relation(samples: list[dict], holdouts: dict[str, str]) -> dict:
    train = [sample for sample in samples if sample['part'] == 'TRAIN_FIT'
             and sample['template'] != holdouts[sample['relation']]]
    labels = sorted({sample['relation'] for sample in train})
    return dict(train_x=torch.stack([d02.hashed_surface(sample['template']) for sample in train]),
                train_y=d02.encode_labels([sample['relation'] for sample in train], labels),
                labels=labels, fit_nodes=len(train),
                fit_split='D02 TRAIN_FIT excluding predeclared D02 relation-template holdout')


def predict_surface_relation(probe: dict, rows: list[dict]) -> list[str]:
    text_features = [d02.hashed_surface(d02.anonymize_clause(row, row['source_span'])) for row in rows]
    scores = d02.ridge_scores(probe['train_x'], probe['train_y'], torch.stack(text_features))
    return [probe['labels'][index] for index in scores.argmax(-1).tolist()]


def role_order_predictions(samples: list[dict], order: str) -> list[dict]:
    output = []
    for sample in samples:
        choices = []
        for entity_i, token_ids in enumerate(sample['record']['mentions']):
            if not token_ids:
                continue
            offsets = [sample['record']['offsets'][token_i][0] for token_i in token_ids
                       if sample['record']['offsets'][token_i][1] > sample['record']['offsets'][token_i][0]]
            if offsets:
                choices.append((min(offsets), entity_i))
        choices.sort()
        if len(choices) < 2:
            output.append(dict(agent=None, recipient=None))
            continue
        agent = choices[0 if order == 'first' else -1][1]
        recipient = next(entity_i for _, entity_i in choices if entity_i != agent)
        output.append(dict(agent=agent, recipient=recipient))
    return output


def lexical_construction_predictions(rows: list[dict]) -> list[dict]:
    """A fixed, explicit surface parser for only the eight predeclared D03 frames."""
    import re

    output = []
    for row in rows:
        text = row['text']
        lower = text.casefold()
        if any(cue in lower for cue in ('trust', 'relies', 'rely', 'relied')):
            relation = 'TRUSTS'
        elif any(cue in lower for cue in ('advice', 'advis', 'counsel')):
            relation = 'ADVISES'
        else:
            relation = None
        by = re.search(r'\bby\s+([^.!?]+)', text, flags=re.IGNORECASE)
        agent_i = None
        if by:
            tail = by.group(1).strip()
            for i, entity in enumerate(row['entities']):
                if tail.casefold().startswith(entity['name'].casefold()):
                    agent_i = i
                    break
        if agent_i is None:
            positions = []
            for i, entity in enumerate(row['entities']):
                found = re.search(r'(?<!\w)' + re.escape(entity['name']) + r'(?!\w)',
                                  text, flags=re.IGNORECASE)
                if found:
                    positions.append((found.start(), i))
            if positions:
                agent_i = min(positions)[1]
        recipient_i = None if agent_i is None else 1 - agent_i
        output.append(dict(relation=relation, arguments={
            'agent': None if agent_i is None else row['entities'][agent_i]['id'],
            'recipient': None if recipient_i is None else row['entities'][recipient_i]['id']}))
    return output


def predictions_from_head_output(output: dict, row: dict, ci: int, ni: int) -> dict:
    relation_i = int(output['relation'][ci, ni].argmax())
    relation = tuple(RELATIONS)[relation_i]
    arguments = {}
    for role in ('agent', 'recipient'):
        role_i = ROLES.index(role)
        entity_i = int(output['roles'][ci, ni, role_i].argmax())
        arguments[role] = row['entities'][entity_i]['id'] if entity_i < len(row['entities']) else None
    return dict(relation=relation, arguments=arguments)


def output_control_contract() -> dict:
    return dict(
        role_pointer_is_relation_conditioned=False,
        gold_relation_control='Gold relation only restricts scored role slots to agent and recipient; it does not alter the forward pass or role logits.',
        gold_span_control='Gold assertion span is supplied to the frozen readout, while relation and both roles remain predictions.',
    )
