"""SSA-D02: bounded frozen-representation diagnostic, development only.

No SSA head or backbone is trained. Tiny ridge readouts are fitted on the
already opened TRAIN_FIT split; all selection/audit rows are TRAIN_VAL.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import sys
import time
from collections import Counter, defaultdict
from importlib.metadata import version
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false')
sys.dont_write_bytecode = True

import torch

from common import MODEL, REVISION, digest, lines, read, sha, write, jsonl
from dag_readout_v04 import Readout, token_record, decode, KINDS, ROLES, LABELS
from graph_v04 import assemble, operator, ref, signatures, validate
from registry_v02 import RELATIONS, ROLE_TYPES
from score_v04 import case

PACKAGE = Path('C:/phoenix-target-overgraph/ssa-02-20261011-v01')
CORPUS = PACKAGE / 'development-v04'
RUN = PACKAGE / 'matched-development-v03'
OUT = Path('C:/phoenix-target-overgraph/ssa-d02-weighing-proposition-20261018-v04')
FEATURES = RUN / 'FROZEN-FEATURES.pt'
CAPACITY = RUN / 'TOKEN-CAPACITY.json'
SEEDS = {'R1': 211, 'R2': 211}
HEAD_HASHES = {
    'R1': '730422e4d58d5ab49914fb8005953a7ab4847b1983f8dc066f289e981fe1ecad',
    'R2': '4b725733bb915079e9359d855f7c339d2bb42b067df6d53406700507b22dc749',
}
SOURCE_HASHES = {
    'INPUTS.jsonl': '2e8312028d08acb76b7566cb91f48c3d3813ade53526c098ee3e101f6841d038',
    'PAIRS.jsonl': 'dec40c9ef8d34a08417979ae2ff09c11187d5212a5757da705b96787180c4e45',
    'REFERENCES.jsonl': '1f8bef0ea16e42a329cbc1de3f9286e6c07fad2840b544b31d5a7b0df68b14ca',
    'REVIEW.jsonl': 'd99e142ec5a837781b0cb2d14fe6b5ab239305a531b4eb4cc5c48783638c216d',
    'SPLIT.json': '8972b1b0520e19d65feccda9f5761667e712319f783439bc907adafc2ec1246a',
}
RULING = Path('C:/code land/clean-rust/experiments/ssa-02-qualification/COMPARISON-RULING-v01.md')
FEATURE_SHA = 'd885fd61d492123078dce15a537d3f98edffa127e39afb009d5a25b5bd001f5e'
ALPHA = 1.0
PROJECTION_SEED = 140214
PREDICATE_DIMS = (16, 64, 256, 512, 1024)
ROLE_DIMS = (16, 64, 128, 192)
SYNTHETIC_NAME_PAIRS = (
    ('Kavi', 'Neris'), ('Zorven', 'Mavika'), ('Talen', 'Vorri'), ('Selka', 'Dorien'),
    ('Ivara', 'Quell'), ('Rovan', 'Thess'), ('Nyra', 'Calven'), ('Eris', 'Thoran'),
    ('Velin', 'Marra'), ('Jorik', 'Serel'), ('Oryn', 'Lask'), ('Fenna', 'Davik'),
    ('Yara', 'Keth'), ('Elian', 'Tressa'), ('Varek', 'Nomi'), ('Cerys', 'Ulren'))


def load_jsonl(path: Path) -> list[dict]:
    return list(lines(path))


def choose_template_holdouts(samples: list[dict]) -> dict[str, str]:
    choices: dict[str, set[str]] = defaultdict(set)
    for sample in samples:
        choices[sample['relation']].add(sample['template'])
    if any(len(values) < 2 for values in choices.values()):
        raise ValueError('TEMPLATE_SUPPORT_BELOW_TWO')
    return {relation: min(values, key=lambda text: hashlib.sha256(
        (relation + '\0' + text).encode()).hexdigest()) for relation, values in choices.items()}


def anonymize_clause(row: dict, interval: list[int]) -> str:
    base = row.get('source_span', [0, len(row['text'])])[0]
    text = row['text'][interval[0] - base:interval[1] - base]
    entities = sorted(row['entities'], key=lambda e: -max(
        [len(e['name']), *(len(a) for a in e.get('aliases', []))]))
    for entity in entities:
        for surface in sorted((entity['name'], *entity.get('aliases', [])), key=len, reverse=True):
            text = re.sub(r'(?<!\w)' + re.escape(surface) + r'(?!\w)',
                          '<' + entity['type'].upper() + '>', text, flags=re.I)
    text = re.sub(r'[^\w<>]+', ' ', text.lower(), flags=re.UNICODE)
    return re.sub(r'\s+', ' ', text).strip()


def status_label(graph: dict) -> str:
    expressions = signatures(graph)
    if not expressions or graph.get('acquisition_status') != 'COMPLETE':
        return 'ACQUISITION_UNRESOLVED'
    expr = expressions[0]
    if expr['type'] == 'AND':
        return 'CONJUNCTION'
    kind = expr['type']
    if kind == 'ASSERT':
        child = expr['target']
        if child.get('type') == 'NEGATE':
            return 'NEGATIVE_ASSERTION'
        if expr['operator_time'] == 'PRESENT' and expr['proposition_time'] == 'PRESENT':
            return 'POSITIVE_ASSERTION'
        return 'ASSERT_' + str(expr['proposition_time'])
    return kind


def span_mean(values: torch.Tensor, first: int, last: int) -> torch.Tensor:
    return values[first:last + 1].mean(0).detach().cpu().float()


def node_target_items(record: dict, hidden: torch.Tensor, local: torch.Tensor,
                      output: dict, row: dict, graph: dict, part: str) -> list[dict]:
    result = []
    for ci, target in enumerate(record['targets']):
        for ni, kind in enumerate(target['kind']):
            if kind == KINDS.index('NONE'):
                continue
            first, last = target['evidence'][ni]
            raw = span_mean(hidden, first, last)
            loc = span_mean(local, first, last)
            node = output['node_embeddings'][ci, ni].detach().cpu().float()
            if kind == KINDS.index('CONTENT'):
                relation = tuple(RELATIONS)[target['relation'][ni]]
                base = row.get('source_span', [0, len(row['text'])])[0]
                char_interval = [base + record['offsets'][first][0],
                                 base + record['offsets'][last][1]]
                role_targets = {}
                for role_i, role in enumerate(ROLES):
                    entity_i = target['roles'][ni][role_i]
                    if 0 <= entity_i < len(row['entities']) and role in RELATIONS[relation]:
                        role_targets[role] = entity_i
                result.append(dict(row_id=row['id'], family=row['family'], part=part,
                    relation=relation, template=anonymize_clause(row, char_interval),
                    raw=raw, local=loc, node=node, entity_targets=role_targets,
                    graph=graph, record=record, row=row, ci=ci, ni=ni,
                    evidence=(first, last)))
    return result


def status_item(record: dict, hidden: torch.Tensor, local: torch.Tensor,
                output: dict, row: dict, graph: dict, part: str) -> dict:
    ci = next((i for i, target in enumerate(record['targets']) if target['root'] >= 0), 0)
    root = max(0, record['targets'][ci]['root'])
    return dict(row_id=row['id'], family=row['family'], part=part,
        status=status_label(graph), raw=hidden.mean(0).detach().cpu().float(),
        local=local.mean(0).detach().cpu().float(),
        node=output['node_embeddings'][ci, root].detach().cpu().float(),
        row=row, graph=graph)


def role_candidates(sample: dict, representation: torch.Tensor,
                    candidate_representation: torch.Tensor, allowed: tuple[str, ...]) -> list[tuple[int, torch.Tensor]]:
    record = sample['record']; row = sample['row']; result = []
    for entity_i, (entity, mentions) in enumerate(zip(row['entities'], record['mentions'])):
        if entity['type'] not in allowed or not mentions:
            continue
        entity_vec = candidate_representation[mentions].mean(0).detach().cpu().float()
        result.append((entity_i, torch.cat((representation, entity_vec, representation * entity_vec))))
    return result


def basis(input_dim: int, output_dim: int, seed: int) -> torch.Tensor:
    if output_dim > input_dim:
        raise ValueError('PROJECTION_DIMENSION')
    if output_dim == input_dim:
        return torch.eye(input_dim, dtype=torch.float64)
    generator = torch.Generator(device='cpu').manual_seed(seed + input_dim * 31 + output_dim)
    raw = torch.randn(input_dim, output_dim, generator=generator, dtype=torch.float64)
    return torch.linalg.qr(raw, mode='reduced').Q.contiguous()


def standardize(train: torch.Tensor, test: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
    mean = train.mean(0)
    scale = train.std(0, unbiased=False).clamp_min(1e-8)
    return (train - mean) / scale, (test - mean) / scale


def ridge_scores(train_x: torch.Tensor, train_y: torch.Tensor,
                 test_x: torch.Tensor, alpha: float = ALPHA) -> torch.Tensor:
    """Centered dual ridge; labels may be one-hot or scalar +/-1."""
    tx, vx = standardize(train_x.double(), test_x.double())
    y = train_y.double()
    ymean = y.mean(0, keepdim=True)
    yc = y - ymean
    if tx.shape[1] <= tx.shape[0]:
        gram = tx.T @ tx
        coef = torch.linalg.solve(gram + alpha * torch.eye(tx.shape[1], dtype=tx.dtype), tx.T @ yc)
        return vx @ coef + ymean
    kernel = tx @ tx.T
    solved = torch.linalg.solve(kernel + alpha * torch.eye(len(tx), dtype=tx.dtype), yc)
    return vx @ tx.T @ solved + ymean


def metric_classification(y_true: list[str], y_pred: list[str], labels: list[str]) -> dict:
    support = Counter(y_true); correct = sum(a == b for a, b in zip(y_true, y_pred))
    per_class = {label: dict(support=support[label], correct=sum(
        a == b == label for a, b in zip(y_true, y_pred)),
        accuracy=(sum(a == b == label for a, b in zip(y_true, y_pred)) / support[label]
                  if support[label] else None)) for label in labels}
    recalls = [v['accuracy'] for v in per_class.values() if v['accuracy'] is not None]
    return dict(correct=correct, support=len(y_true), exact=correct / len(y_true) if y_true else None,
                balanced_accuracy=sum(recalls) / len(recalls) if recalls else None,
                per_class=per_class)


def encode_labels(values: list[str], labels: list[str]) -> torch.Tensor:
    lookup = {label: i for i, label in enumerate(labels)}
    return torch.nn.functional.one_hot(torch.tensor([lookup[v] for v in values]), len(labels)).double()


def ridge_label_metrics(train_x: torch.Tensor, train_y: list[str], test_x: torch.Tensor,
                        test_y: list[str], labels: list[str], alpha: float = ALPHA) -> tuple[dict, list[str]]:
    onehot = encode_labels(train_y, labels)
    pred_scores = ridge_scores(train_x, onehot, test_x, alpha)
    predicted = [labels[i] for i in pred_scores.argmax(-1).tolist()]
    return metric_classification(test_y, predicted, labels), predicted


def hashed_surface(text: str, width: int = 4096) -> torch.Tensor:
    output = torch.zeros(width, dtype=torch.float64)
    tokens = re.findall(r'<[^>]+>|[a-z0-9]+', text.lower())
    for n in (1, 2, 3):
        for start in range(max(0, len(tokens) - n + 1)):
            item = ' '.join(tokens[start:start + n]).encode('utf-8')
            value = int.from_bytes(hashlib.blake2b(item, digest_size=8).digest(), 'little')
            output[value % width] += 1.0 if value >> 63 == 0 else -1.0
    return output


def candidate_surface(row: dict, candidate_id: str) -> str:
    surfaces = []
    for entity in row['entities']:
        for surface in (entity['name'], *entity.get('aliases', [])):
            surfaces.append((surface, 'TARGET' if entity['id'] == candidate_id else
                             '<' + entity['type'].upper() + '>'))
    text = row['text']
    for surface, replacement in sorted(surfaces, key=lambda item: -len(item[0])):
        text = re.sub(r'(?<!\w)' + re.escape(surface) + r'(?!\w)', replacement, text, flags=re.I)
    return re.sub(r'\s+', ' ', text.lower())


def surface_metrics(train_samples: list[dict], val_samples: list[dict], labels: list[str]) -> dict:
    fit = [s for s in train_samples if s['part'] == 'TRAIN_FIT' and s['relation'] in labels]
    val = [s for s in val_samples if s['part'] == 'TRAIN_VAL' and s['relation'] in labels]
    train_x = torch.stack([hashed_surface(s['template']) for s in fit])
    val_x = torch.stack([hashed_surface(s['template']) for s in val])
    m, _ = ridge_label_metrics(train_x, [s['relation'] for s in fit], val_x,
                               [s['relation'] for s in val], labels)
    return m


def surface_role_probe(samples: list[dict], role: str, holdouts: dict[str, str],
                       template_heldout: bool = False) -> dict:
    groups = {'TRAIN_FIT': [], 'TRAIN_VAL': []}
    for sample in samples:
        if role not in sample['entity_targets']:
            continue
        held = sample['template'] == holdouts[sample['relation']]
        if template_heldout and ((sample['part'] == 'TRAIN_FIT' and held) or
                                 (sample['part'] == 'TRAIN_VAL' and not held)):
            continue
        candidates = role_candidates(sample, sample['raw'], sample['hidden'], ROLE_TYPES[role])
        if len(candidates) < 2:
            continue
        groups[sample['part']].append((sample, [i for i, _ in candidates]))
    fit_groups = groups['TRAIN_FIT']; val_groups = groups['TRAIN_VAL']
    pairs = [(hashed_surface(candidate_surface(sample['row'], sample['row']['entities'][eid]['id'])),
              float(eid == sample['entity_targets'][role]))
             for sample, ids in fit_groups for eid in ids]
    if not pairs or not val_groups:
        return dict(role=role, fit_groups=len(fit_groups), validation_groups=len(val_groups), exact=None)
    train_x = torch.stack([p[0] for p in pairs])
    train_y = torch.tensor([[p[1]] for p in pairs], dtype=torch.float64)
    all_x = torch.stack([hashed_surface(candidate_surface(sample['row'], sample['row']['entities'][eid]['id']))
                         for sample, ids in val_groups for eid in ids])
    all_scores = ridge_scores(train_x, train_y, all_x).flatten()
    pos = 0; correct = 0; details = []
    for sample, ids in val_groups:
        scores = all_scores[pos:pos + len(ids)]; pos += len(ids)
        predicted = ids[int(scores.argmax())]; target = sample['entity_targets'][role]
        ok = predicted == target; correct += int(ok)
        details.append(dict(row_id=sample['row_id'], predicted=predicted, target=target, exact=ok))
    return dict(role=role, fit_groups=len(fit_groups), validation_groups=len(val_groups),
                correct=correct, exact=correct / len(val_groups), details=details,
                name_removed=True, feature='hashed candidate-marked 1-3gram surface windows')


def synthetic_surface_role(samples: list[dict], role: str, holdouts: dict[str, str],
                           rows: list[dict], graphs: list[dict]) -> dict:
    fit = role_examples(samples, 'TRAIN_FIT', role, 'raw', 'raw', holdouts, True)
    pairs = [(hashed_surface(candidate_surface(ex['sample']['row'],
                    ex['sample']['row']['entities'][eid]['id'])), float(eid == ex['target']))
             for ex in fit for eid, _ in ex['candidates']]
    train_x = torch.stack([p[0] for p in pairs])
    train_y = torch.tensor([[p[1]] for p in pairs], dtype=torch.float64)
    predictions = []
    for row, graph in zip(rows, graphs):
        target_id = graph['contents'][0]['arguments'][role]
        candidates = [i for i, entity in enumerate(row['entities']) if entity['type'] == 'agent']
        features = torch.stack([hashed_surface(candidate_surface(row, row['entities'][i]['id']))
                                for i in candidates])
        scores = ridge_scores(train_x, train_y, features).flatten()
        predicted = candidates[int(scores.argmax())]
        target = next(i for i, entity in enumerate(row['entities']) if entity['id'] == target_id)
        predictions.append(dict(id=row['id'], predicted=row['entities'][predicted]['name'],
                                target=row['entities'][target]['name'], exact=predicted == target))
    correct = sum(item['exact'] for item in predictions)
    return dict(correct=correct, support=len(predictions), exact=correct / len(predictions),
                training_groups=len(fit), predictions=predictions)


def relation_probe(samples: list[dict], holdouts: dict[str, str], rep_name: str,
                   dims: tuple[int, ...], out_of_template: bool = False) -> dict:
    train = [s for s in samples if s['part'] == 'TRAIN_FIT' and
             (not out_of_template or s['template'] != holdouts[s['relation']])]
    val = [s for s in samples if s['part'] == 'TRAIN_VAL' and
           (not out_of_template or s['template'] == holdouts[s['relation']])]
    labels = sorted({s['relation'] for s in train})
    rows = []
    for dim in dims:
        q = basis(len(train[0][rep_name]), dim, PROJECTION_SEED)
        tx = torch.stack([s[rep_name] for s in train]).double() @ q
        vx = torch.stack([s[rep_name] for s in val]).double() @ q
        metric, _ = ridge_label_metrics(tx, [s['relation'] for s in train], vx,
                                        [s['relation'] for s in val], labels)
        rows.append(dict(representation=rep_name, projected_dimension=dim,
                         affine_parameters=dim * len(labels), metric=metric,
                         fit_nodes=len(train), validation_nodes=len(val)))
    return dict(rows=rows, labels=labels, fit_nodes=len(train), validation_nodes=len(val))


def status_probe(samples: list[dict], rep_name: str, dims: tuple[int, ...]) -> dict:
    train = [s for s in samples if s['part'] == 'TRAIN_FIT']
    val = [s for s in samples if s['part'] == 'TRAIN_VAL']
    labels = sorted({s['status'] for s in train})
    rows = []
    for dim in dims:
        q = basis(len(train[0][rep_name]), dim, PROJECTION_SEED + 43)
        tx = torch.stack([s[rep_name] for s in train]).double() @ q
        vx = torch.stack([s[rep_name] for s in val]).double() @ q
        metric, _ = ridge_label_metrics(tx, [s['status'] for s in train], vx,
                                        [s['status'] for s in val], labels)
        rows.append(dict(representation=rep_name, projected_dimension=dim,
                         affine_parameters=dim * len(labels), metric=metric,
                         fit_rows=len(train), validation_rows=len(val)))
    return dict(rows=rows, labels=labels, fit_rows=len(train), validation_rows=len(val))


def role_examples(samples: list[dict], part: str, role: str,
                  rep_name: str, candidate_rep: str, holdouts: dict[str, str] | None = None,
                  template_heldout: bool = False) -> list[dict]:
    result = []
    for sample in samples:
        if sample['part'] != part or role not in sample['entity_targets']:
            continue
        if template_heldout and holdouts is not None:
            held = sample['template'] == holdouts[sample['relation']]
            if (part == 'TRAIN_FIT' and held) or (part == 'TRAIN_VAL' and not held):
                continue
        entity_source = sample['hidden'] if candidate_rep == 'raw' else sample['local_full']
        candidates = role_candidates(sample, sample[rep_name], entity_source, ROLE_TYPES[role])
        if len(candidates) < 2:
            continue
        target = sample['entity_targets'][role]
        if not any(entity_i == target for entity_i, _ in candidates):
            continue
        result.append(dict(sample=sample, candidates=candidates, target=target))
    return result


def evaluate_role_probe(train_samples: list[dict], val_samples: list[dict], role: str,
                        rep_name: str, candidate_rep: str, dim: int,
                        holdouts: dict[str, str] | None = None,
                        template_heldout: bool = False) -> dict:
    fit = role_examples(train_samples, 'TRAIN_FIT', role, rep_name, candidate_rep, holdouts, template_heldout)
    val = role_examples(val_samples, 'TRAIN_VAL', role, rep_name, candidate_rep, holdouts, template_heldout)
    input_dim = len(fit[0]['sample'][rep_name])
    q = basis(input_dim, dim, PROJECTION_SEED + 17)
    def projected(example: dict) -> list[tuple[int, torch.Tensor]]:
        sample = example['sample']; result = []
        for entity_i, _ in example['candidates']:
            raw_entity = sample['record']['mentions'][entity_i]
            if candidate_rep == 'raw': source = sample['hidden']
            else: source = sample['local_full']
            ev = source[raw_entity].mean(0).detach().cpu().double()
            node = sample[rep_name].double() @ q
            ev = ev @ q
            nv = node
            result.append((entity_i, torch.cat((nv, ev, nv * ev))))
        return result
    fit_pairs = [(feature, float(entity_i == example['target']))
                 for example in fit for entity_i, feature in projected(example)]
    val_pairs = [(example, projected(example)) for example in val]
    if not fit_pairs or not val_pairs:
        return dict(role=role, representation=rep_name, dimension=dim,
                    fit_groups=len(fit), validation_groups=len(val), exact=None)
    tx = torch.stack([p[0] for p in fit_pairs]); ty = torch.tensor([[p[1]] for p in fit_pairs], dtype=torch.float64)
    # One scalar candidate score, then groupwise argmax preserves the ABI's set.
    vx = torch.stack([feature for _, candidates in val_pairs for _, feature in candidates])
    scores = ridge_scores(tx, ty, vx).reshape(-1)
    cursor = 0; correct = exact_groups = 0; details = []
    for example, candidates in val_pairs:
        local_scores = scores[cursor:cursor + len(candidates)]; cursor += len(candidates)
        predicted = candidates[int(local_scores.argmax())][0]
        ok = predicted == example['target']; correct += int(ok)
        sample = example['sample']; details.append((sample['row_id'], predicted, example['target'], ok))
    return dict(role=role, representation=rep_name, dimension=dim,
                fit_groups=len(fit), validation_groups=len(val), correct=correct,
                exact=correct / len(val), group_accuracy=correct / len(val), details=details)


def head_metrics(records: list[dict], head_outputs: list[dict], refs: list[dict],
                 rows: list[dict], indexes: list[int], tokenizer_records: list[dict],
                 head: Readout, features: list[torch.Tensor]) -> dict:
    rel = Counter(); role = Counter(); operator = Counter(); op_time = Counter(); prop_time = Counter()
    full = []; predictions = []
    relation_labels = list(RELATIONS)
    op_labels = list(LABELS['operator'])
    time_labels = list(LABELS['operator_time'])
    for i in indexes:
        record = tokenizer_records[i]; output = head_outputs[i]; target_graph = refs[i]
        target = record['targets']
        for ci, t in enumerate(target):
            for ni, kind in enumerate(t['kind']):
                if kind == KINDS.index('CONTENT'):
                    truth_relation = tuple(RELATIONS)[t['relation'][ni]]
                    pred_relation = relation_labels[int(output['relation'][ci, ni].argmax())]
                    rel['n'] += 1; rel['correct'] += int(pred_relation == truth_relation)
                    for ri, rname in enumerate(ROLES):
                        target_entity = t['roles'][ni][ri]
                        if rname not in RELATIONS[truth_relation] or target_entity < 0:
                            continue
                        pred_entity = int(output['roles'][ci, ni, ri].argmax())
                        role['n'] += 1; role['correct'] += int(pred_entity == target_entity)
                elif kind == KINDS.index('OPERATOR'):
                    pred_op = op_labels[int(output['operator'][ci, ni].argmax())]
                    true_op = tuple(LABELS['operator'])[t['operator'][ni]]
                    operator['n'] += 1; operator['correct'] += int(pred_op == true_op)
                    pred_ot = time_labels[int(output['operator_time'][ci, ni].argmax())]
                    true_ot = tuple(LABELS['operator_time'])[t['operator_time'][ni]]
                    op_time['n'] += 1; op_time['correct'] += int(pred_ot == true_ot)
                    pred_pt = time_labels[int(output['proposition_time'][ci, ni].argmax())]
                    true_pt = tuple(LABELS['proposition_time'])[t['proposition_time'][ni]]
                    prop_time['n'] += 1; prop_time['correct'] += int(pred_pt == true_pt)
        predicted_graph = decode(head, features[i], record)
        scored = case(rows[i], refs[i], predicted_graph)
        full.append(scored)
        predictions.append(dict(id=rows[i]['id'], prediction=predicted_graph,
            meaning_exact=scored['meaning_exact'], graph_exact=scored['graph_exact'],
            false_operative_promotions=scored['false_operative_promotions'],
            incorrect_current_assignments=scored['incorrect_current_assignments']))
    summarize = lambda c: dict(correct=c['correct'], support=c['n'], exact=c['correct'] / c['n'] if c['n'] else None)
    return dict(component_gold_span=dict(relation=summarize(rel), typed_role=summarize(role),
                 operator=summarize(operator), operator_time=summarize(op_time),
                 proposition_time=summarize(prop_time)),
                 full_decode=dict(rows=len(full), meaning_exact=sum(x['meaning_exact'] for x in full),
                   strict_graph_exact=sum(x['graph_exact'] for x in full),
                   false_operative_promotions=sum(x['false_operative_promotions'] for x in full),
                   incorrect_current_assignments=sum(x['incorrect_current_assignments'] for x in full),
                   predictions=predictions))


def build_synthetic() -> tuple[list[dict], list[dict]]:
    names = SYNTHETIC_NAME_PAIRS
    inputs: list[dict] = []; refs: list[dict] = []
    for pair_index, (subject, other) in enumerate(names):
        variants = [
            (f'{subject} trusts {other}.', 'ASSERT', subject, other, None),
            (f'{other} trusts {subject}.', 'ASSERT', other, subject, None),
            (f'{subject} does not trust {other}.', 'NEGATE', subject, other, None),
            (f'{subject} wondered whether {other} trusted him.', 'UNCERTAIN', other, subject, subject),
        ]
        for vi, (text, status, agent, recipient, holder) in enumerate(variants):
            k_id, n_id = f'agent-{pair_index}-kavi', f'agent-{pair_index}-neris'
            entities = [dict(id=k_id, name=subject, type='agent', aliases=['him'] if holder else []),
                        dict(id=n_id, name=other, type='agent', aliases=[])]
            row = dict(id=f'd02-synthetic-{pair_index}-{vi}', family=f'd02-synthetic-family-{pair_index}',
                text=text, source_span=[0, len(text)], reference_time=dict(value='2026-10-18T00:00:00Z',
                provenance='PUBLIC_INPUT_METADATA'), entities=entities, completeness={})
            if vi == 0:
                clause_start = 0; op_span = [0, len(text)]
            elif vi == 1:
                clause_start = 0; op_span = [0, len(text)]
            elif vi == 2:
                clause_start = 0; op_span = [0, len(text)]
            else:
                clause_start = text.index(f'{other} trusted')
                op_span = [0, clause_start]
            content_span = [clause_start, len(text.rstrip('.'))]
            content = dict(id='n1', relation='TRUSTS',
                arguments=dict(agent=k_id if agent == subject else n_id,
                               recipient=k_id if recipient == subject else n_id),
                value=None, evidence_intervals=[content_span])
            roots: list[str]; operators: list[dict]
            if status == 'NEGATE':
                negate = operator('n2', 'NEGATE', 'n1', [[0, len(text)],],
                                  operator_time='NOT_APPLICABLE', proposition_time='PRESENT')
                assertion = operator('n0', 'ASSERT', 'n2', [[0, len(text)]],
                                     operator_time='PRESENT', proposition_time='NOT_APPLICABLE')
                operators = [assertion, negate]; roots = ['n0']
            else:
                opts = dict(operator_time='PRESENT', proposition_time='PRESENT')
                if holder:
                    opts['holder'] = ref(k_id, 'KNOWN')
                op = operator('n0', status, 'n1', [op_span], **opts)
                operators = [op]; roots = ['n0']
            ref_graph = assemble(row, [content], operators, roots,
                [dict(id='c0', span=[0, len(text)], root_ids=roots, status='ACCOUNTED', reason=None)])
            validate(row, ref_graph)
            inputs.append(row); refs.append(ref_graph)
    return inputs, refs


def extract_features(records: list[dict]) -> list[torch.Tensor]:
    from transformers import AutoModelForMaskedLM
    wrapper, info = AutoModelForMaskedLM.from_pretrained(MODEL, local_files_only=True,
        trust_remote_code=True, attn_implementation='eager', dtype=torch.float32,
        output_loading_info=True)
    if info['missing_keys'] or info['unexpected_keys'] or info['mismatched_keys']:
        raise ValueError('SYNTHETIC_ENCODER_LOAD_MISMATCH')
    encoder = wrapper.lfm2.eval().requires_grad_(False)
    result = []
    with torch.no_grad():
        for record in records:
            encoded = {k: torch.tensor([v], dtype=torch.long) for k, v in record['encoded'].items()}
            result.append(encoder(**encoded, use_cache=False).last_hidden_state[0].cpu())
    del encoder, wrapper
    return result


def main() -> None:
    started = time.perf_counter()
    torch.set_num_threads(1); torch.use_deterministic_algorithms(True)
    if OUT.exists():
        raise FileExistsError('OUTPUT_ALREADY_EXISTS; preserve and use a new versioned run root')
    manifest = read(CORPUS / 'MANIFEST.json')
    for name, expected in SOURCE_HASHES.items():
        if sha(CORPUS / name) != expected or manifest['files'][name] != expected:
            raise ValueError('SOURCE_HASH_MISMATCH:' + name)
    feature_receipt = read(RUN / 'FEATURE-RECEIPT.json')
    if sha(FEATURES) != FEATURE_SHA or feature_receipt['cache_sha256'] != FEATURE_SHA:
        raise ValueError('FEATURE_CACHE_HASH_MISMATCH')
    if feature_receipt['model_revision'] != REVISION or feature_receipt['GPU_used']:
        raise ValueError('FEATURE_PROVENANCE_MISMATCH')
    rows = load_jsonl(CORPUS / 'INPUTS.jsonl'); refs = load_jsonl(CORPUS / 'REFERENCES.jsonl')
    split = read(CORPUS / 'SPLIT.json'); pairs = load_jsonl(CORPUS / 'PAIRS.jsonl')
    if len(rows) != 621 or len(refs) != len(rows) or sum(split[r['id']] == 'TRAIN_FIT' for r in rows) != 414:
        raise ValueError('CORPUS_CARDINALITY')
    if any(r['id'] != g['input_id'] for r, g in zip(rows, refs)):
        raise ValueError('CORPUS_ORDER_MISMATCH')
    if {r['family'] for r in rows if split[r['id']] == 'TRAIN_FIT'} & {
            r['family'] for r in rows if split[r['id']] == 'TRAIN_VAL'}:
        raise ValueError('FAMILY_CROSSING')
    features = torch.load(FEATURES, map_location='cpu', weights_only=True)
    feature_bytes = sum(t.numel() * t.element_size() for t in features)
    if len(features) != len(rows) or feature_bytes != feature_receipt['feature_bytes']:
        raise ValueError('FEATURE_PAYLOAD_SHAPE_OR_SIZE')
    synthetic_names = {name.casefold() for pair in SYNTHETIC_NAME_PAIRS for name in pair}
    corpus_names = {entity['name'].casefold() for row in rows for entity in row['entities']}
    if synthetic_names & corpus_names or any(re.search(r'(?<!\w)' + re.escape(name) + r'(?!\w)', row['text'], re.I)
        for name in synthetic_names for row in rows):
        raise ValueError('SYNTHETIC_NAME_OVERLAPS_CORPUS')
    tokenizer_capacity = read(CAPACITY)
    from transformers import AutoTokenizer
    tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True, trust_remote_code=True)
    records = [token_record(tokenizer, row, ref_graph) for row, ref_graph in zip(rows, refs)]
    order_digest = digest([r['encoded']['input_ids'] for r in records])
    if order_digest != tokenizer_capacity['input_ids_order_sha256'] or max(len(r['offsets']) for r in records) != tokenizer_capacity['maximum_tokens']:
        raise ValueError('TOKEN_ORDER_OR_CAPACITY_MISMATCH')
    heads: dict[str, Readout] = {}
    pre_receipts = {}
    head_receipts = {}
    for arm, seed in SEEDS.items():
        head_path = RUN / f'{arm}-seed-{seed}' / 'HEAD.pt'
        receipt_path = RUN / f'{arm}-seed-{seed}' / 'RECEIPT.json'
        if sha(head_path) != HEAD_HASHES[arm]:
            raise ValueError('FROZEN_HEAD_HASH_MISMATCH:' + arm)
        model_receipt = read(receipt_path)
        if model_receipt['checkpoint_sha256'] != HEAD_HASHES[arm] or model_receipt['seed'] != seed:
            raise ValueError('FROZEN_HEAD_RECEIPT_MISMATCH:' + arm)
        head = Readout(arm)
        head.load_state_dict(torch.load(head_path, map_location='cpu', weights_only=True), strict=True)
        head.eval().requires_grad_(False); heads[arm] = head
        head_receipts[arm] = dict(path=str(head_path), sha256=sha(head_path), seed=seed,
                                  receipt_path=str(receipt_path), receipt_sha256=sha(receipt_path))
    OUT.mkdir(parents=True, exist_ok=False)
    write(OUT / 'STARTED.json', dict(status='STARTED', timestamp_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()),
        protocol='SSA-D02 development-only; no frozen model or SSA head updates', source_corpus=str(CORPUS)))
    write(OUT / 'PROTOCOL.json', dict(name='SSA-D02 Weighing the Proposition', status='DEVELOPMENT_DIAGNOSTIC_ONLY',
        source_corpus=str(CORPUS), family_split='existing family-disjoint TRAIN_FIT / TRAIN_VAL; no fresh qualification material',
        fixed_heads='existing R1-seed-211 flat control and R2-seed-211 selected head only',
        no_head_or_backbone_training=True, alpha=ALPHA, probe='closed-form standardized dual ridge; CPU float64',
        capacity_ladder=dict(predicate=list(PREDICATE_DIMS), role=list(ROLE_DIMS), basis='TRAIN-independent fixed seeded orthonormal projections'),
        template_holdout='per relation, one exact entity-anonymized clause template selected by SHA256, chosen without accuracy; train rows of that template excluded; validation subset only',
        synthetic_panel='four text counterfactuals replicated across 16 name pairs absent from development-v04; frozen local encoder inference only',
        operator_labels=['POSITIVE_ASSERTION','NEGATIVE_ASSERTION','UNCERTAIN'],
        user_counterfactuals=['Kavi trusts Neris.','Neris trusts Kavi.','Kavi does not trust Neris.','Kavi wondered whether Neris trusted him.'],
        interpretation='Probe success is decodability, not causal use by the original SSA head; no operational authority.'))
    write(OUT / 'SOURCE-RECEIPTS.json', dict(corpus_manifest_sha256=sha(CORPUS / 'MANIFEST.json'),
        corpus_files={name: sha(CORPUS / name) for name in SOURCE_HASHES},
        feature_cache=dict(path=str(FEATURES), sha256=sha(FEATURES), receipt_sha256=sha(RUN / 'FEATURE-RECEIPT.json'),
          rows=len(features), bytes=sum(t.numel() * t.element_size() for t in features), token_order_sha256=order_digest,
          model_revision=REVISION, tokenizer_version=version('transformers')),
        frozen_heads=head_receipts, protocol_sha256=sha(RUN / 'PROSPECTIVE-PROTOCOL.json'),
        development_report_sha256=sha(PACKAGE / 'DEVELOPMENT-REPORT-v06.md'),
        comparison_ruling=dict(path=str(RULING), sha256=sha(RULING)),
        diagnostic_script=dict(path=str(Path(__file__).resolve()), sha256=sha(__file__)),
        names=dict(unique_agent_names_fit=len({e['name'].casefold() for row in rows
          if split[row['id']] == 'TRAIN_FIT' for e in row['entities'] if e['type'] == 'agent'}),
          unique_agent_names_val=len({e['name'].casefold() for row in rows
          if split[row['id']] == 'TRAIN_VAL' for e in row['entities'] if e['type'] == 'agent'}),
          val_agent_name_overlap=len({e['name'].casefold() for row in rows
          if split[row['id']] == 'TRAIN_VAL' for e in row['entities'] if e['type'] == 'agent'} &
          {e['name'].casefold() for row in rows if split[row['id']] == 'TRAIN_FIT'
           for e in row['entities'] if e['type'] == 'agent'}),
          synthetic_name_pairs=[list(pair) for pair in SYNTHETIC_NAME_PAIRS], synthetic_disjoint=True)))

    all_samples: dict[str, list[dict]] = {}
    all_status: dict[str, list[dict]] = {}
    head_outputs: dict[str, list[dict]] = {}
    head_components: dict[str, dict] = {}
    val_indexes = [i for i, row in enumerate(rows) if split[row['id']] == 'TRAIN_VAL']
    fit_indexes = [i for i, row in enumerate(rows) if split[row['id']] == 'TRAIN_FIT']
    for arm, head in heads.items():
        print('EXTRACTING', arm, flush=True)
        samples = []; outputs = []
        for i, (row, graph, hidden, record) in enumerate(zip(rows, refs, features, records)):
            local_full = head.local(hidden)
            output = head(hidden, record)
            outputs.append(output)
            part = split[row['id']]
            for sample in node_target_items(record, hidden, local_full, output, row, graph, part):
                sample['hidden'] = hidden
                sample['local_full'] = local_full
                samples.append(sample)
        all_samples[arm] = samples; head_outputs[arm] = outputs
        all_status[arm] = [status_item(record, features[i], head.local(features[i]), outputs[i],
            rows[i], refs[i], split[rows[i]['id']]) for i, record in enumerate(records)]
        head_components[arm] = head_metrics(records, outputs, refs, rows, val_indexes, records, head, features)
        print('HEAD_VALIDATION', arm, head_components[arm]['full_decode']['meaning_exact'],
              head_components[arm]['full_decode']['strict_graph_exact'], flush=True)

    # Template holdouts are determined by fit+validation text but never by labels or scores.
    reference_samples = all_samples['R1']
    holdouts = choose_template_holdouts(reference_samples)
    labels = list(RELATIONS)
    probe_report = dict(template_holdouts=holdouts, heads={})
    for arm, samples in all_samples.items():
        rep_report = {}
        reps = {'raw': (1024, PREDICATE_DIMS), 'local': (192, (16, 64, 128, 192)),
                'node': (192, (16, 64, 128, 192))}
        for rep_name, (_, dims) in reps.items():
            rep_report[rep_name] = dict(family_disjoint=relation_probe(samples, holdouts, rep_name, dims),
                                        template_heldout=relation_probe(samples, holdouts, rep_name, dims, True))
        surface_all = surface_metrics(samples, samples, labels)
        # Lexical baseline counterpart on exact target clauses after entity anonymization.
        train_s = [s for s in samples if s['part'] == 'TRAIN_FIT']
        val_s = [s for s in samples if s['part'] == 'TRAIN_VAL']
        templates_fit = [s for s in train_s if s['template'] != holdouts[s['relation']]]
        templates_val = [s for s in val_s if s['template'] == holdouts[s['relation']]]
        template_surface = surface_metrics(templates_fit, templates_val, labels)
        rep_report['surface_only'] = dict(family_disjoint=surface_all, template_heldout=template_surface,
            name_removed=True, feature='hashed 1-3gram bag on content evidence after entity/type anonymization')
        role_report = {}
        for role in ('agent', 'recipient'):
            for rep_name, candidate_rep in (('raw', 'raw'), ('local', 'local'), ('node', 'local')):
                for dim in ROLE_DIMS:
                    if rep_name != 'raw' and dim > 192:
                        continue
                    role_report[f'{role}:{rep_name}:{dim}'] = dict(
                        family_disjoint=evaluate_role_probe(samples, samples, role, rep_name,
                            candidate_rep, dim),
                        template_heldout=evaluate_role_probe(samples, samples, role, rep_name,
                            candidate_rep, dim, holdouts, True))
        role_surface = {}
        for role in ('agent', 'recipient'):
            role_surface[role] = dict(family_disjoint=surface_role_probe(samples, role, holdouts),
                template_heldout=surface_role_probe(samples, role, holdouts, True))
        rep_report['role_binding'] = role_report
        rep_report['surface_only_role_binding'] = role_surface
        rep_report['assertion_status'] = dict(
            raw=status_probe(all_status[arm], 'raw', PREDICATE_DIMS),
            local=status_probe(all_status[arm], 'local', (16, 64, 128, 192)),
            node=status_probe(all_status[arm], 'node', (16, 64, 128, 192)))
        probe_report['heads'][arm] = rep_report
    # The raw surface baseline is identical for R1/R2; retain one copy only.
    probe_report['surface_baseline_identical_between_heads'] = True
    probe_report['frozen_head_validation'] = head_components
    write(OUT / 'PROBE-RESULTS.json', probe_report)
    print('RIDGE_PROBES_COMPLETE', flush=True)

    # Standard and relation-template heldout counters for role reversal pairs.
    val_pairs = []
    index_by_id = {row['id']: i for i, row in enumerate(rows)}
    for pair in pairs:
        if pair['kind'] != 'ROLE' or not all(split[item] == 'TRAIN_VAL' for item in pair['ids']):
            continue
        a, b = (index_by_id[item] for item in pair['ids'])
        va = refs[a]['contents'][0]['arguments']; vb = refs[b]['contents'][0]['arguments']
        val_pairs.append(dict(family=pair['family'], ids=pair['ids'], kind=pair['kind'],
            relation_a=refs[a]['contents'][0]['relation'], relation_b=refs[b]['contents'][0]['relation'],
            target_role_reversal=dict(agent_changed=va.get('agent') != vb.get('agent'),
                                      recipient_changed=va.get('recipient') != vb.get('recipient')),
            family_disjoint=True))
    write(OUT / 'ROLE-REVERSAL-PAIRS.json', dict(support=len(val_pairs), pairs=val_pairs,
        warning='Small pre-existing PAIRS support is a diagnostic, not an independent test.'))

    # Synthetic counterfactual is separate from all bank denominators.
    synth_rows, synth_refs = build_synthetic()
    print('SYNTHETIC_FROZEN_ENCODER_INFERENCE', len(synth_rows), flush=True)
    synth_records = [token_record(tokenizer, r, g) for r, g in zip(synth_rows, synth_refs)]
    synth_features = extract_features(synth_records)
    print('SYNTHETIC_ENCODER_COMPLETE', flush=True)
    # Score frozen heads and the frozen-representation raw-pair probes on each beat.
    synth_rows_out = []; synth_status_items = {'R1': [], 'R2': []}
    for i, (row, graph, record, hidden) in enumerate(zip(synth_rows, synth_refs, synth_records, synth_features)):
        item = dict(id=row['id'], text=row['text'], target_status=status_label(graph),
                    target_relation=graph['contents'][0]['relation'],
                    target_arguments=graph['contents'][0]['arguments'], heads={})
        for arm, head in heads.items():
            output = head(hidden, record); pred = decode(head, hidden, record)
            scored = case(row, graph, pred)
            ci, ni = next((ci, ni) for ci, target in enumerate(record['targets'])
                           for ni, kind in enumerate(target['kind']) if kind == KINDS.index('CONTENT'))
            op_ci, op_ni = next((ci, ni) for ci, target in enumerate(record['targets'])
                                for ni, kind in enumerate(target['kind']) if kind == KINDS.index('OPERATOR'))
            local = head.local(hidden)
            roles = {}
            for role in ('agent', 'recipient'):
                index = ROLES.index(role); choice = int(output['roles'][ci, ni, index].argmax())
                roles[role] = row['entities'][choice]['id'] if choice < len(row['entities']) else None
            item['heads'][arm] = dict(gold_span_relation=tuple(RELATIONS)[int(output['relation'][ci, ni].argmax())],
                gold_span_arguments=roles,
                gold_span_operator=tuple(LABELS['operator'])[int(output['operator'][op_ci, op_ni].argmax())],
                decoded_status=status_label(pred),
                decoded_arguments=pred['contents'][0]['arguments'] if pred['contents'] else {},
                decoded_meaning_exact=scored['meaning_exact'], decoded_strict_graph_exact=scored['graph_exact'],
                decoded_false_operative_promotions=scored['false_operative_promotions'])
            synth_status_items[arm].append(status_item(record, hidden, head.local(hidden),
                output, row, graph, 'SYNTHETIC'))
        synth_rows_out.append(item)
    # Apply the raw node/entity probe fitted on TRAIN_FIT; no synthetic fitting.
    synthetic_role_results = {}
    for role in ('agent', 'recipient'):
        role_report = {}
        for dim in (16, 64, 128, 192):
            fit_ex = role_examples(all_samples['R1'], 'TRAIN_FIT', role, 'raw', 'raw', holdouts, True)
            if dim > 1024:
                continue
            q = basis(1024, dim, PROJECTION_SEED + 17)
            fit_pairs = []
            for ex in fit_ex:
                s = ex['sample']; node = s['raw'].double() @ q
                for eid, _ in ex['candidates']:
                    mention = s['record']['mentions'][eid]
                    ent = s['hidden'][mention].mean(0).double() @ q
                    fit_pairs.append((torch.cat((node, ent, node * ent)), float(eid == ex['target'])))
            if not fit_pairs:
                continue
            x = torch.stack([p[0] for p in fit_pairs]); y = torch.tensor([[p[1]] for p in fit_pairs], dtype=torch.float64)
            correct = 0; total = 0; variant_details = []
            for i, (row, graph, record, hidden) in enumerate(zip(synth_rows, synth_refs, synth_records, synth_features)):
                ci, ni = next((ci, ni) for ci, target in enumerate(record['targets'])
                              for ni, kind in enumerate(target['kind']) if kind == KINDS.index('CONTENT'))
                t = record['targets'][ci]; first, last = t['evidence'][ni]
                node = hidden[first:last + 1].mean(0).double() @ q
                candidates=[]
                for eid, (entity, mention) in enumerate(zip(row['entities'], record['mentions'])):
                    if entity['type'] not in ROLE_TYPES[role] or not mention:
                        continue
                    ent = hidden[mention].mean(0).double() @ q
                    candidates.append((eid, torch.cat((node, ent, node * ent))))
                pred_scores = ridge_scores(x, y, torch.stack([c[1] for c in candidates])).flatten()
                predicted = candidates[int(pred_scores.argmax())][0]
                target = t['roles'][ni][ROLES.index(role)]
                ok = predicted == target; correct += int(ok); total += 1
                variant_details.append(dict(id=row['id'], role=role,
                    predicted_entity=row['entities'][predicted]['name'],
                    target_entity=row['entities'][target]['name'], exact=ok))
            role_report[str(dim)] = dict(correct=correct, support=total, exact=correct / total if total else None,
                                         variants=variant_details)
        synthetic_role_results[role] = role_report
    raw_fit = [s for s in all_samples['R1'] if s['part'] == 'TRAIN_FIT']
    relation_train = [s for s in raw_fit if s['template'] != holdouts[s['relation']]]
    rel_labels = sorted({s['relation'] for s in relation_train})
    rel_q = basis(1024, 1024, PROJECTION_SEED)
    synthetic_content = []
    for record, hidden in zip(synth_records, synth_features):
        ci, ni = next((ci, ni) for ci, target in enumerate(record['targets'])
                      for ni, kind in enumerate(target['kind']) if kind == KINDS.index('CONTENT'))
        first, last = record['targets'][ci]['evidence'][ni]
        synthetic_content.append(span_mean(hidden, first, last))
    rel_scores = ridge_scores(torch.stack([s['raw'] for s in relation_train]).double() @ rel_q,
        encode_labels([s['relation'] for s in relation_train], rel_labels),
        torch.stack(synthetic_content).double() @ rel_q)
    rel_probe_labels = [rel_labels[i] for i in rel_scores.argmax(-1).tolist()]
    for item, predicted in zip(synth_rows_out, rel_probe_labels):
        item['raw_hidden_ridge_relation_probe'] = predicted
    surface_fit = torch.stack([hashed_surface(s['template']) for s in relation_train])
    surface_y = encode_labels([s['relation'] for s in relation_train], rel_labels)
    surface_syn = torch.stack([hashed_surface(anonymize_clause(row, graph['contents'][0]['evidence_intervals'][0]))
                               for row, graph in zip(synth_rows, synth_refs)])
    surface_scores = ridge_scores(surface_fit, surface_y, surface_syn)
    for item, predicted in zip(synth_rows_out, [rel_labels[i] for i in surface_scores.argmax(-1).tolist()]):
        item['surface_only_ridge_relation_probe'] = predicted

    status_synthetic = {}
    for arm, status_fit in ((arm, [s for s in all_status[arm] if s['part'] == 'TRAIN_FIT']) for arm in heads):
        status_synthetic[arm] = {}
        for rep_name, dim in (('raw', 1024), ('node', 192)):
            train_rows = status_fit
            labels_status = sorted({s['status'] for s in train_rows})
            test_rows = synth_status_items[arm]
            q = basis(len(train_rows[0][rep_name]), dim, PROJECTION_SEED + 43)
            scores = ridge_scores(torch.stack([s[rep_name] for s in train_rows]).double() @ q,
                encode_labels([s['status'] for s in train_rows], labels_status),
                torch.stack([s[rep_name] for s in test_rows]).double() @ q)
            status_synthetic[arm][rep_name] = [labels_status[i] for i in scores.argmax(-1).tolist()]
    for index, item in enumerate(synth_rows_out):
        item['raw_hidden_ridge_status_probe'] = status_synthetic['R1']['raw'][index]
        item['head_node_ridge_status_probe'] = {arm: status_synthetic[arm]['node'][index] for arm in heads}

    synthetic_surface_roles = {role: synthetic_surface_role(all_samples['R1'], role, holdouts,
        synth_rows, synth_refs) for role in ('agent', 'recipient')}
    synthetic_summary = {'heads': {}, 'raw_relation_probe': {}, 'surface_relation_probe': {},
                         'raw_status_probe': {}, 'role_probe': synthetic_role_results,
                         'surface_only_role_probe': synthetic_surface_roles}
    for arm in heads:
        entries = [item['heads'][arm] for item in synth_rows_out]
        role_correct = sum(entry['gold_span_arguments'] == item['target_arguments']
                           for entry, item in zip(entries, synth_rows_out))
        synthetic_summary['heads'][arm] = dict(
            decoded_meaning_exact=sum(entry['decoded_meaning_exact'] for entry in entries),
            decoded_strict_graph_exact=sum(entry['decoded_strict_graph_exact'] for entry in entries),
            decoded_false_operative_promotions=sum(entry['decoded_false_operative_promotions'] for entry in entries),
            gold_span_relation_correct=sum(entry['gold_span_relation'] == item['target_relation']
                for entry, item in zip(entries, synth_rows_out)),
            gold_span_arguments_both_roles_exact=role_correct)
    synthetic_summary['raw_relation_probe'] = dict(correct=sum(item['raw_hidden_ridge_relation_probe'] == item['target_relation'] for item in synth_rows_out), support=len(synth_rows_out))
    synthetic_summary['surface_relation_probe'] = dict(correct=sum(item['surface_only_ridge_relation_probe'] == item['target_relation'] for item in synth_rows_out), support=len(synth_rows_out))
    synthetic_summary['raw_status_probe'] = dict(correct=sum(item['raw_hidden_ridge_status_probe'] == item['target_status'] for item in synth_rows_out), support=len(synth_rows_out))
    write(OUT / 'SYNTHETIC-COUNTERFACTUAL.json', dict(status='PASS', summary=synthetic_summary, panel=synth_rows_out,
        raw_representation_role_probe=synthetic_role_results,
        contracts=dict(no_target_or_reference_in_encoder=True, frozen_encoder=True,
        source='four predeclared synthetic paraphrase/counterfactual strings replicated across 16 name pairs',
          scope='not external language qualification; not part of TRAIN_VAL metric denominators',
          coreference='him -> Kavi is explicit in synthetic registry alias and this is disclosed as a supplied reference, not inferred')))
    # A compact single-file receipt binds every output written above.
    receipt = dict(status='PASS', diagnostic='SSA-D02_WEIGHING_THE_PROPOSITION',
        scope='opened development-v04 plus four synthetic counterfactuals; no qualification contact',
        seconds=time.perf_counter() - started, GPU_used=False, backbone_updated=False,
        SSA_heads_updated=False, output_hashes={p.name: sha(p) for p in OUT.iterdir() if p.is_file()},
        source_hashes=dict(cache=FEATURE_SHA, corpus=SOURCE_HASHES, heads=HEAD_HASHES),
        runtime=dict(python=sys.version.split()[0], torch=torch.__version__, transformers=version('transformers')))
    write(OUT / 'RECEIPT.json', receipt)
    report = [
        '# SSA-D02: Weighing the Proposition', '',
        '**Status:** bounded development diagnostic; not qualification or operational promotion.', '',
        f"- Frozen comparison: seed-211 R1 and R2; cached features {FEATURE_SHA}.",
        '- Fit source: existing TRAIN_FIT only; audit source: family-disjoint TRAIN_VAL only.',
        '- Probe: fixed-regularization CPU ridge; no encoder/head training, thresholds, or external input contact.',
        '- Primary counterfactual: Kavi/Neris argument reversal, with polarity and embedded uncertainty beats; see the synthetic receipt.',
        '- Surface controls anonymize names in the content-clause n-gram baseline; name strings do not enter that control.',
        '- Results and complete layer/capacity tables are in `PROBE-RESULTS.json`; frozen head full-decode baseline is preserved there.',
        '- Role reversal support from the existing validation PAIRS is in `ROLE-REVERSAL-PAIRS.json` and is small.',
        '- The synthetic inputs are not added to bank metrics; “him” is mapped to the subject by the supplied registry alias.',
        '- Probe decodability does not establish causal use by R1/R2. Fresh qualification remained unopened.', '',
        '## Paired diagnostic results', '',
    ]
    name_note = read(OUT / 'SOURCE-RECEIPTS.json')['names']
    report.append(f"- Agent-name split audit: TRAIN_VAL shares {name_note['val_agent_name_overlap']}/{name_note['unique_agent_names_val']} identities with TRAIN_FIT; it has no novel agent-name support, so the standard role score does not establish unseen-name transfer.")
    for arm in ('R1', 'R2'):
        components = head_components[arm]
        raw = probe_report['heads'][arm]['raw']['family_disjoint']['rows'][-1]['metric']
        raw_ood = probe_report['heads'][arm]['raw']['template_heldout']['rows'][-1]['metric']
        surface = probe_report['heads'][arm]['surface_only']['family_disjoint']
        surface_ood = probe_report['heads'][arm]['surface_only']['template_heldout']
        role = probe_report['heads'][arm]['role_binding']['agent:raw:128']
        role_template = role['template_heldout']
        full = components['full_decode']
        comp = components['component_gold_span']
        report.append(f"- **{arm}:** frozen full decode meaning {full['meaning_exact']}/207, strict graph {full['strict_graph_exact']}/207, false promotions {full['false_operative_promotions']}; gold-span relation {comp['relation']['correct']}/{comp['relation']['support']}, role slots {comp['typed_role']['correct']}/{comp['typed_role']['support']}. Raw hidden relation ridge: {raw['exact']:.3f} family-disjoint, {raw_ood['exact']:.3f} template-heldout; anonymized surface baseline: {surface['exact']:.3f}, {surface_ood['exact']:.3f}. Raw role probe for agent: {role['family_disjoint']['exact']:.3f} on {role['family_disjoint']['validation_groups']} groups and {role_template['exact']:.3f} on {role_template['validation_groups']} template-heldout groups.")
    report.extend(['', '## Four-beat synthetic counterfactual',
        'Replicated across 16 name pairs (64 prompts); all names are absent from the opened corpus. Only the original Kavi/Neris four are printed here.', ''])
    for item in synth_rows_out:
        if item['id'].startswith('d02-synthetic-0-'):
            report.append(f"- {item['text']} — target {item['target_status']}; role probe/head outputs are in `SYNTHETIC-COUNTERFACTUAL.json`.")
    report.extend(['', f"Execution seconds: {receipt['seconds']:.2f}."])
    (OUT / 'REPORT.md').write_text('\n'.join(report) + '\n', encoding='utf-8', newline='\n')
    receipt['output_hashes']['REPORT.md'] = sha(OUT / 'REPORT.md')
    receipt['output_hashes']['RECEIPT.json'] = sha(OUT / 'RECEIPT.json')
    write(OUT / 'FINAL-RECEIPT.json', receipt)
    print(json.dumps(dict(status='PASS', output=str(OUT), seconds=receipt['seconds'],
                          train_fit=414, train_val=207, synthetic=len(synth_rows)), sort_keys=True))


if __name__ == '__main__':
    main()
