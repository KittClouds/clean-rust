"""Frozen encoder and teaching-head inference; no optimizer or fitting."""
import sys
import time
from collections import defaultdict

import numpy as np
import torch
from torch import nn

from common import *

CONDITIONS = ('A', 'B', 'C', 'D')


class EvidenceHead(nn.Module):
    def __init__(self):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(1536, 64), nn.GELU(), nn.Dropout(.1), nn.Linear(64, 3))

    def forward(self, x):
        return self.net(x)


def extract():
    check_freeze()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    assert not (OUT / 'FEATURES.npy').exists()
    parent = read(UB15 / 'RUN-MANIFEST.json')
    assert sha(UB15 / 'FEATURES.npy') == parent['files']['FEATURES.npy']
    prior = np.load(UB15 / 'FEATURES.npy', mmap_mode='r')
    features = np.empty((len(unique), 1536), np.float32)
    new_ids = [i for i, r in enumerate(unique) if r['parent_unique_index'] is None]
    copied_ids = [i for i, r in enumerate(unique) if r['parent_unique_index'] is not None]
    for i in copied_ids:
        features[i] = prior[unique[i]['parent_unique_index']]
    new, receipt = frozen('extract', UB12).encode([unique[i] for i in new_ids])
    features[new_ids] = new
    assert np.isfinite(features).all()
    save_npy(OUT / 'FEATURES.npy', features)
    receipt.update({'identity': 'FF-UB-17', 'new_unique_ids': new_ids,
        'copied_unique_ids': copied_ids, 'new_encoder_inputs': len(new_ids),
        'copied_parent_inputs': len(copied_ids), 'feature_sha256': sha(OUT / 'FEATURES.npy'),
        'kernel_sha256': sha(UB12 / 'source/extract.py'),
        'protected_evaluation_opened': False})
    write(OUT / 'EXTRACTION.json', receipt)
    print('EXTRACTION_COMPLETE', len(new_ids), 'new', len(copied_ids), 'copied', flush=True)


def infer(cases, features):
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    parent = read(UB15 / 'RUN-MANIFEST.json')
    for name in ('TEACHING-head.pt', 'TRAIN-SCALER.npz'):
        assert sha(UB15 / name) == parent['files'][name]
    model = EvidenceHead().to('cuda')
    model.load_state_dict(torch.load(UB15 / 'TEACHING-head.pt', weights_only=True,
                                    map_location='cpu')['state'], strict=True)
    model.eval(); model.requires_grad_(False)
    scale = np.load(UB15 / 'TRAIN-SCALER.npz')
    ids = list(dict.fromkeys(r['unique_index'] for r in cases))
    positions = {uid: i for i, uid in enumerate(ids)}
    x = (np.asarray(features[ids]) - scale['mean']) / scale['std']
    torch.cuda.reset_peak_memory_stats(); torch.cuda.synchronize(); start = time.perf_counter()
    result = []
    with torch.inference_mode():
        for first in range(0, len(x), 64):
            result.append(model(torch.as_tensor(x[first:first + 64], device='cuda')).softmax(-1).cpu().numpy())
    torch.cuda.synchronize()
    unique = np.concatenate(result)
    return unique[[positions[r['unique_index']] for r in cases]], {
        'seconds': time.perf_counter() - start, 'unique_inputs': len(ids), 'batch_size': 64,
        'cuda_peak_allocated_bytes': torch.cuda.max_memory_allocated(),
        'head_sha256': sha(UB15 / 'TEACHING-head.pt'),
        'scaler_sha256': sha(UB15 / 'TRAIN-SCALER.npz'), 'head_frozen': True}


def bootstrap(values, key):
    v = np.asarray(values, dtype=np.float64)
    rng = np.random.default_rng(stable([SEED, key]))
    draws = v[rng.integers(0, len(v), size=(5000, len(v)))].mean(1)
    return {'estimate': float(v.mean()), 'lo95': float(np.quantile(draws, .025)),
            'hi95': float(np.quantile(draws, .975)), 'families': len(v)}


def metrics(cases, probabilities):
    classify = frozen('score', UB15).classification
    pred = probabilities.argmax(1)
    output = {'by_condition': {}, 'pairs': {}, 'contrasts': {}, 'A_transitions': {}}
    family_accuracy = defaultdict(dict)
    for condition in CONDITIONS:
        ids = [i for i, r in enumerate(cases) if r['condition'] == condition]
        output['by_condition'][condition] = classify([cases[i] for i in ids], probabilities[ids])
        families, pairs = defaultdict(list), defaultdict(dict)
        for i in ids:
            r = cases[i]; correct = int(r['label'] == pred[i])
            families[r['family_id']].append(correct)
            pairs[(r['family_id'], r['kind'])][r['contract']] = correct
        for fid, values in families.items():
            assert len(values) == 4
            family_accuracy[fid][condition] = float(np.mean(values))
        for kind in ('unlisted_holder', 'positive_fact_control'):
            rows_for_pairs = [{'family_id': fid, 'both_correct': int(all(pair.values()))}
                              for (fid, k), pair in sorted(pairs.items()) if k == kind]
            v = [r['both_correct'] for r in rows_for_pairs]
            output['pairs'][condition + ':' + kind] = {'pairs': len(v), 'both_correct': sum(v),
                'CI': bootstrap(v, condition + ':' + kind), 'families': rows_for_pairs}
    formulas = {
        'fact_at_original_closure': lambda x: x['B'] - x['A'],
        'fact_at_paraphrase_closure': lambda x: x['D'] - x['C'],
        'closure_at_original_fact': lambda x: x['C'] - x['A'],
        'closure_at_paraphrase_fact': lambda x: x['D'] - x['B'],
        'interaction': lambda x: x['D'] - x['C'] - x['B'] + x['A']}
    for key, fn in formulas.items():
        output['contrasts'][key] = bootstrap([fn(x) for fid, x in sorted(family_accuracy.items())], key)
    lookup = {(r['family_id'], r['kind'], r['contract'], r['condition']): i for i, r in enumerate(cases)}
    for condition in ('B', 'C', 'D'):
        transitions = np.zeros((3, 3, 3), dtype=int)
        target_shifts = []
        for key, a in lookup.items():
            if key[-1] != 'A':
                continue
            b = lookup[(*key[:3], condition)]; label = cases[a]['label']
            transitions[label, pred[a], pred[b]] += 1
            target_shifts.append(float(probabilities[b, label] - probabilities[a, label]))
        output['A_transitions'][condition] = {'true_class_then_A_prediction_then_condition_prediction': transitions.tolist(),
            'mean_true_class_probability_delta': float(np.mean(target_shifts))}
    return output


def score():
    check_freeze()
    assert sha(OUT / 'FEATURES.npy') == read(OUT / 'EXTRACTION.json')['feature_sha256']
    cases = list(rows(OUT / 'CASES.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    probs, cost = infer(cases, features)
    parent_cases = list(rows(UB15 / 'EVAL.jsonl'))
    parent_index = {r['case_id']: i for i, r in enumerate(parent_cases)}
    parent_probs = np.load(UB15 / 'TEACHING-PROBABILITIES.npy')
    reference_delta = max(float(np.max(np.abs(probs[i] - parent_probs[parent_index[r['parent_reference_case_id']]])))
                          for i, r in enumerate(cases) if r['condition'] == 'A')
    assert reference_delta <= 1e-6
    save_npy(OUT / 'PROBABILITIES.npy', probs)
    records = [{**r, 'prediction': int(probs[i].argmax()), 'probabilities': probs[i].tolist(),
                'confidence': float(probs[i].max())} for i, r in enumerate(cases)]
    jsonl(OUT / 'PREDICTIONS.jsonl', records)
    jsonl(OUT / 'ERRORS.jsonl', [r for r in records if r['prediction'] != r['label']])
    result = metrics(cases, probs)
    result.update({'identity': 'FF-UB-17', 'cost': cost, 'parent_A_probability_max_delta': reference_delta,
        'families': 120, 'rows': len(cases), 'protected_evaluation_opened': False})
    write(OUT / 'METRICS.json', result)
    print('SCORED', {k: v['accuracy'] for k, v in result['by_condition'].items()}, flush=True)


if __name__ == '__main__':
    {'extract': extract, 'score': score}[sys.argv[1]]()
