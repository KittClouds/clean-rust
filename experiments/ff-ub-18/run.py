"""Frozen context-sensitivity diagnostic: feature extraction and head inference."""
import sys
from collections import defaultdict

import numpy as np

from common import *


def extract():
    check_freeze()
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    assert not (OUT / 'FEATURES.npy').exists()
    parent = read(UB17 / 'RUN-MANIFEST.json')
    assert sha(UB17 / 'FEATURES.npy') == parent['files']['FEATURES.npy']
    prior = np.load(UB17 / 'FEATURES.npy', mmap_mode='r')
    features = np.empty((len(unique), 1536), np.float32)
    new_ids = [i for i, r in enumerate(unique) if r['parent_unique_index'] is None]
    copied_ids = [i for i, r in enumerate(unique) if r['parent_unique_index'] is not None]
    for i in copied_ids:
        features[i] = prior[unique[i]['parent_unique_index']]
    fresh, receipt = frozen('extract', UB12).encode([unique[i] for i in new_ids])
    features[new_ids] = fresh
    assert np.isfinite(features).all()
    save_npy(OUT / 'FEATURES.npy', features)
    receipt.update({'identity': 'FF-UB-18', 'new_unique_ids': new_ids,
        'copied_unique_ids': copied_ids, 'new_encoder_inputs': len(new_ids),
        'copied_parent_inputs': len(copied_ids), 'feature_sha256': sha(OUT / 'FEATURES.npy'),
        'protected_evaluation_opened': False})
    write(OUT / 'EXTRACTION.json', receipt)
    print('EXTRACTED', len(new_ids), 'new', len(copied_ids), 'copied', flush=True)


def infer(cases, features):
    return frozen('run', UB17).infer(cases, features)


def bootstrap(values, key):
    return frozen('run', UB17).bootstrap(values, key)


def metrics(cases, probabilities):
    classify = frozen('score', UB15).classification
    pred = probabilities.argmax(1)
    result = {'by_condition': {}, 'pairs': {}, 'contrasts': {}, 'class_recall_contrasts': {}}
    family_accuracy = defaultdict(dict); family_class = defaultdict(lambda: defaultdict(dict))
    for condition in ('D', 'E'):
        ids = [i for i, r in enumerate(cases) if r['condition'] == condition]
        result['by_condition'][condition] = classify([cases[i] for i in ids], probabilities[ids])
        families = defaultdict(list); classes = defaultdict(lambda: defaultdict(list)); pairs = defaultdict(dict)
        for i in ids:
            r = cases[i]; correct = int(r['label'] == pred[i]); fid = r['family_id']
            families[fid].append(correct); classes[fid][r['label']].append(correct)
            pairs[(fid, r['kind'])][r['contract']] = correct
        for fid, values in families.items():
            assert len(values) == 4
            family_accuracy[fid][condition] = float(np.mean(values))
            for label in (0, 1, 2):
                family_class[fid][label][condition] = float(np.mean(classes[fid][label]))
        for kind in ('unlisted_holder', 'positive_fact_control'):
            rr = [{'family_id': fid, 'both_correct': int(all(v.values()))}
                  for (fid, k), v in sorted(pairs.items()) if k == kind]
            values = [r['both_correct'] for r in rr]
            result['pairs'][condition + ':' + kind] = {'both_correct': sum(values), 'pairs': len(values),
                'families': rr, 'CI': bootstrap(values, condition + ':' + kind)}
    result['contrasts']['accuracy_E_minus_D'] = bootstrap(
        [v['E'] - v['D'] for fid, v in sorted(family_accuracy.items())], 'accuracy_E_minus_D')
    for label, name in enumerate(LABELS):
        result['class_recall_contrasts'][name] = bootstrap(
            [v[label]['E'] - v[label]['D'] for fid, v in sorted(family_class.items())], name + '_recall_E_minus_D')
    for kind in ('unlisted_holder', 'positive_fact_control'):
        d = result['pairs']['D:' + kind]['families']; e = result['pairs']['E:' + kind]['families']
        assert [r['family_id'] for r in d] == [r['family_id'] for r in e]
        result['contrasts'][kind + '_pair_E_minus_D'] = bootstrap(
            [b['both_correct'] - a['both_correct'] for a, b in zip(d, e)], kind + '_pair_E_minus_D')
    lookup = {(r['family_id'], r['kind'], r['contract'], r['condition']): i for i, r in enumerate(cases)}
    transitions = np.zeros((3, 3, 3), dtype=int); changed = 0; shifts = []
    for key, i in lookup.items():
        if key[-1] != 'D':
            continue
        j = lookup[(*key[:3], 'E')]; label = cases[i]['label']
        transitions[label, pred[i], pred[j]] += 1
        changed += int(pred[i] != pred[j])
        shifts.append(float(probabilities[j, label] - probabilities[i, label]))
    result['transitions'] = {'true_class_then_D_prediction_then_E_prediction': transitions.tolist(),
        'prediction_changes': changed, 'matched_cases': 480,
        'mean_true_class_probability_delta': float(np.mean(shifts))}
    return result


def score():
    check_freeze()
    assert sha(OUT / 'FEATURES.npy') == read(OUT / 'EXTRACTION.json')['feature_sha256']
    cases = list(rows(OUT / 'CASES.jsonl')); features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    probs, cost = infer(cases, features)
    parent = list(rows(UB17 / 'CASES.jsonl'))
    parent_index = {r['case_id']: i for i, r in enumerate(parent)}
    prior = np.load(UB17 / 'PROBABILITIES.npy')
    reference_delta = max(float(np.max(np.abs(probs[i] - prior[parent_index[r['parent_reference_case_id']]])))
                          for i, r in enumerate(cases) if r['condition'] == 'D')
    assert reference_delta <= 1e-6
    save_npy(OUT / 'PROBABILITIES.npy', probs)
    predictions = [{**r, 'prediction': int(probs[i].argmax()), 'probabilities': probs[i].tolist(),
                    'confidence': float(probs[i].max())} for i, r in enumerate(cases)]
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    jsonl(OUT / 'ERRORS.jsonl', [r for r in predictions if r['prediction'] != r['label']])
    result = metrics(cases, probs)
    result.update({'identity': 'FF-UB-18', 'cost': cost, 'reference_D_probability_max_delta': reference_delta,
                   'families': 120, 'rows': 960, 'protected_evaluation_opened': False})
    write(OUT / 'METRICS.json', result)
    print('CONTEXT_SCORED', {c: r['accuracy'] for c, r in result['by_condition'].items()}, flush=True)


if __name__ == '__main__':
    {'extract': extract, 'score': score}[sys.argv[1]]()
