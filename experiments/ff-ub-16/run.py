"""Inference-only frozen-head evaluation on exact parent cache entries."""
import time
from collections import defaultdict

import numpy as np
import torch
from torch import nn

from common import *

ARMS = ('CONTROL', 'TEACHING')
COMBOS = ('OO', 'OP', 'PO', 'PP')


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(), nn.Dropout(.1), nn.Linear(64, 3))

    def forward(self, value):
        return self.net(value)


def infer(arm, unique):
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    model = EvidenceHead().to('cuda')
    model.load_state_dict(torch.load(UB15 / (arm + '-head.pt'), weights_only=True,
                                    map_location='cpu')['state'], strict=True)
    model.eval(); model.requires_grad_(False)
    assert sum(p.numel() for p in model.parameters()) == 98563
    features = np.load(UB15 / 'FEATURES.npy', mmap_mode='r')
    scaler = np.load(UB15 / 'TRAIN-SCALER.npz')
    ids = [r['parent_unique_index'] for r in unique]
    x = (np.asarray(features[ids]) - scaler['mean']) / scaler['std']
    assert np.isfinite(x).all()
    output = []
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize()
    started = time.perf_counter()
    with torch.inference_mode():
        for first in range(0, len(x), 64):
            output.append(model(torch.as_tensor(x[first:first + 64], device='cuda')).softmax(-1).cpu().numpy())
    torch.cuda.synchronize()
    return np.concatenate(output), {'seconds': time.perf_counter() - started,
        'unique_inputs': len(x), 'batch_size': 64,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'head_sha256': sha(UB15 / (arm + '-head.pt')),
        'scaler_sha256': sha(UB15 / 'TRAIN-SCALER.npz'),
        'feature_cache_sha256': sha(UB15 / 'FEATURES.npy'),
        'training': False, 'encoder_executions': 0}


def bootstrap(values, key):
    values = np.asarray(values, dtype=np.float64)
    rng = np.random.default_rng(stable([SEED, key]))
    samples = values[rng.integers(0, len(values), size=(5000, len(values)))].mean(1)
    return {'estimate': float(values.mean()), 'lo95': float(np.quantile(samples, .025)),
            'hi95': float(np.quantile(samples, .975)), 'families': len(values)}


def metrics(cases, probs):
    classify = frozen('score', UB15).classification
    guess = probs.argmax(1)
    result = {'by_combo': {}, 'pairs': {}, 'contrasts': {}}
    family_accuracy = defaultdict(dict)
    for combo in COMBOS:
        ids = [i for i, r in enumerate(cases) if r['combo'] == combo]
        result['by_combo'][combo] = classify([cases[i] for i in ids], probs[ids])
        family_values = defaultdict(list)
        paired = defaultdict(dict)
        for i in ids:
            r = cases[i]
            correct = int(r['label'] == guess[i])
            family_values[r['family_id']].append(correct)
            paired[(r['family_id'], r['kind'])][r['contract']] = (r, int(guess[i]))
        for fid, values in family_values.items():
            assert len(values) == 4
            family_accuracy[fid][combo] = float(np.mean(values))
        for kind in ('unlisted_holder', 'positive_fact_control'):
            values, rows_for_pairs = [], []
            for (fid, k), pair in sorted(paired.items()):
                if k != kind:
                    continue
                a, b = pair['complete'], pair['partial']
                correct = int(a[0]['label'] == a[1] and b[0]['label'] == b[1])
                values.append(correct)
                rows_for_pairs.append({'family_id': fid, 'both_correct': correct,
                    'complete_prediction': a[1], 'partial_prediction': b[1]})
            result['pairs'][combo + ':' + kind] = {'pairs': len(values), 'both_correct': sum(values),
                'CI': bootstrap(values, combo + ':' + kind), 'families': rows_for_pairs}
    definitions = {
        'question_on_original_observation': lambda x: x['OP'] - x['OO'],
        'question_on_paraphrase_observation': lambda x: x['PP'] - x['PO'],
        'observation_on_original_question': lambda x: x['PO'] - x['OO'],
        'observation_on_paraphrase_question': lambda x: x['PP'] - x['OP'],
        'interaction': lambda x: (x['PP'] - x['PO']) - (x['OP'] - x['OO'])}
    for key, function in definitions.items():
        result['contrasts'][key] = bootstrap([function(x) for _, x in sorted(family_accuracy.items())], key)
    lookup = {(r['family_id'], r['kind'], r['contract'], r['combo']): i for i, r in enumerate(cases)}
    checks = 0
    for key, i in lookup.items():
        if key[-1] in ('OO', 'PO'):
            other = lookup[(*key[:3], 'OP' if key[-1] == 'OO' else 'PP')]
            assert np.array_equal(probs[i], probs[other])
            checks += 1
    result['mechanical_question_probability_identity_pairs'] = checks
    return result


def main():
    started = time.perf_counter(); check_freeze()
    cases = list(rows(OUT / 'CASES.jsonl')); unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    parent_cases = list(rows(UB15 / 'EVAL.jsonl'))
    parent_indices = {r['case_id']: i for i, r in enumerate(parent_cases)}
    results, costs, probabilities = {}, {}, {}
    for arm in ARMS:
        up, cost = infer(arm, unique)
        p = up[[r['unique_index'] for r in cases]]
        parent = np.load(UB15 / (arm + '-PROBABILITIES.npy'))
        delta = float(np.max(np.abs(p - parent[[parent_indices[r['parent_reference_case_id']] for r in cases]])))
        assert delta <= 1e-6, (arm, delta)
        save_npy(OUT / (arm + '-PROBABILITIES.npy'), p)
        results[arm] = metrics(cases, p)
        cost['parent_probability_max_abs_delta'] = delta
        costs[arm] = cost; probabilities[arm] = p
    records, errors = [], []
    for i, r in enumerate(cases):
        record = {**r, 'estimates': {a: {'prediction': int(p[i].argmax()),
            'probabilities': p[i].tolist(), 'confidence': float(p[i].max())}
            for a, p in probabilities.items()}}
        records.append(record)
        if any(int(p[i].argmax()) != r['label'] for p in probabilities.values()):
            errors.append(record)
    jsonl(OUT / 'PREDICTIONS.jsonl', records); jsonl(OUT / 'ERRORS.jsonl', errors)
    write(OUT / 'METRICS.json', {'identity': 'FF-UB-16', 'arms': results, 'costs': costs,
        'seconds': time.perf_counter() - started, 'families': 120, 'rows': 1920,
        'exploratory_on_inspected_families': True, 'protected_evaluation_opened': False})
    print('INFERENCE_COMPLETE', {a: {c: r['by_combo'][c]['accuracy'] for c in COMBOS}
                                 for a, r in results.items()}, flush=True)


if __name__ == '__main__':
    main()
