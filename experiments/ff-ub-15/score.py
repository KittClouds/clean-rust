"""One post-freeze evaluation, with family paired endpoints and raw errors."""
import time
from collections import defaultdict

import numpy as np

from common import *
from run import infer

ARMS = ('UB12', 'CONTROL', 'TEACHING')


def classification(cases, probabilities):
    y = np.asarray([r['label'] for r in cases]); pred = probabilities.argmax(1)
    cm = np.zeros((3, 3), dtype=int)
    np.add.at(cm, (y, pred), 1)
    recall = np.divide(cm.diagonal(), cm.sum(1), out=np.zeros(3), where=cm.sum(1) > 0)
    precision = np.divide(cm.diagonal(), cm.sum(0), out=np.zeros(3), where=cm.sum(0) > 0)
    f1 = np.divide(2 * precision * recall, precision + recall,
                   out=np.zeros(3), where=precision + recall > 0)
    known = y != 2; unknown = ~known
    return {'rows': len(y), 'accuracy': float((y == pred).mean()),
        'balanced_accuracy': float(recall.mean()), 'macro_f1': float(f1.mean()),
        'confusion_TRUE_FALSE_UNKNOWN': cm.tolist(), 'support': cm.sum(1).tolist(),
        'recall': recall.tolist(), 'precision': precision.tolist(),
        'known_truth_accuracy': float((y[known] == pred[known]).mean()) if known.any() else None,
        'unknown_recall': float((pred[unknown] == 2).mean()) if unknown.any() else None,
        'false_certainty': float((pred[unknown] != 2).mean()) if unknown.any() else None,
        'false_abstention_known': float((pred[known] == 2).mean()) if known.any() else None,
        'errors_above_99pct_confidence': int(((pred != y) & (probabilities.max(1) > .99)).sum())}


def boot(values, key):
    v = np.asarray(values, dtype=np.float64)
    if not len(v):
        return {'estimate': None, 'families': 0}
    rng = np.random.default_rng(stable([SEED, key]))
    draws = v[rng.integers(0, len(v), size=(5000, len(v)))].mean(1)
    return {'estimate': float(v.mean()), 'families': len(v),
            'lo95': float(np.quantile(draws, .025)), 'hi95': float(np.quantile(draws, .975))}


def pair_vectors(cases, predictions):
    pairs = defaultdict(dict)
    for r, p in zip(cases, predictions):
        pairs[(r['family_id'], r['variant'], r['kind'])][r['contract']] = (r, int(p))
    grouped = defaultdict(list)
    for (fid, view, kind), pair in sorted(pairs.items()):
        a, b = pair['complete'], pair['partial']
        grouped[(view, kind)].append({'family_id': fid,
            'both_correct': int(a[0]['label'] == a[1] and b[0]['label'] == b[1]),
            'complete_correct': int(a[0]['label'] == a[1]),
            'partial_correct': int(b[0]['label'] == b[1]),
            'complete_prediction': a[1], 'partial_prediction': b[1],
            'class_changed': int(a[1] != b[1]),
            'true_labels': [a[0]['label'], b[0]['label']]})
    return {view + ':' + kind: values for (view, kind), values in grouped.items()}


def binding_metrics(cases, prediction):
    lookup = {(r['family_id'], r['kind'], r['contract'], r['variant']): (r, int(p))
              for r, p in zip(cases, prediction)}
    output = {}
    for contract in ('complete', 'partial'):
        counts = defaultdict(int); per_family = defaultdict(list)
        for key, (r, p) in lookup.items():
            if key[-1] != 'base' or key[2] != contract:
                continue
            s, q = lookup[(*key[:3], 'entity_swap')]
            if r['label'] == s['label']:
                counts['unchanged_truth_pairs'] += 1
                continue
            a, b = p == r['label'], q == s['label']
            counts['eligible_pairs'] += 1
            counts['both_correct' if a and b else 'first_only' if a else 'second_only' if b else 'both_wrong'] += 1
            counts['unchanged_predictions'] += int(p == q)
            per_family[r['family_id']].append(int(a and b))
        output[contract] = {**counts,
            'family_clustered_both_correct': boot([np.mean(v) for _, v in sorted(per_family.items())],
                                                  'binding:' + contract)}
    return output


def metrics(cases, probs):
    prediction = probs.argmax(1)
    pairs = pair_vectors(cases, prediction)
    result = {'all': classification(cases, probs), 'by_view': {}, 'pairs': {},
              'binding': binding_metrics(cases, prediction), 'by_region': {}}
    for view in VIEWS:
        ids = [i for i, r in enumerate(cases) if r['variant'] == view]
        result['by_view'][view] = classification([cases[i] for i in ids], probs[ids])
    for key, values in pairs.items():
        matrix = np.zeros((3, 3), dtype=int)
        for v in values:
            matrix[v['complete_prediction'], v['partial_prediction']] += 1
        result['pairs'][key] = {'pairs': len(values),
            'both_correct': sum(v['both_correct'] for v in values),
            'complete_correct': sum(v['complete_correct'] for v in values),
            'partial_correct': sum(v['partial_correct'] for v in values),
            'prediction_changes': sum(v['class_changed'] for v in values),
            'transition_matrix_TFU': matrix.tolist(),
            'both_correct_CI': boot([v['both_correct'] for v in values], key),
            'pair_invariant_query': not key.startswith('entity_swap:'), 'families': values}
    for n in (1, 2, 3):
        ids = [i for i, r in enumerate(cases) if r['regions'] == n]
        result['by_region'][str(n)] = classification([cases[i] for i in ids], probs[ids])
    return result


def comparisons(cases, all_probs):
    out = {}
    vectors = {a: pair_vectors(cases, p.argmax(1)) for a, p in all_probs.items()}
    for other in ('CONTROL', 'UB12'):
        by_key = {}
        for key in vectors['TEACHING']:
            a = vectors['TEACHING'][key]; b = vectors[other][key]
            assert [r['family_id'] for r in a] == [r['family_id'] for r in b]
            by_key[key] = boot([x['both_correct'] - y['both_correct'] for x, y in zip(a, b)],
                               'TEACHING-minus-' + other + ':' + key)
        out['TEACHING_minus_' + other] = by_key
    return out


def main():
    check_freeze()
    freeze = read(OUT / 'MODEL-FREEZE.json')
    for name, digest in freeze['artifacts'].items():
        assert sha(OUT / name) == digest
    cases = list(rows(OUT / 'EVAL.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    probabilities, results, costs = {}, {}, {}
    for arm in ARMS:
        positive, final, cost = infer(arm, cases, features)
        save_npy(OUT / (arm + '-POSITIVE-PROBABILITIES.npy'), positive)
        save_npy(OUT / (arm + '-PROBABILITIES.npy'), final)
        probabilities[arm] = final; results[arm] = metrics(cases, final); costs[arm] = cost
    predictions, errors = [], []
    for i, r in enumerate(cases):
        record = {**r, 'estimates': {a: {'prediction': int(p[i].argmax()),
            'probabilities': p[i].tolist(), 'confidence': float(p[i].max())}
            for a, p in probabilities.items()}}
        predictions.append(record)
        if any(int(p[i].argmax()) != r['label'] for p in probabilities.values()):
            errors.append(record)
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    jsonl(OUT / 'ERRORS.jsonl', errors)
    write(OUT / 'METRICS.json', {'identity': 'FF-UB-15', 'arms': results,
        'paired_comparisons': comparisons(cases, probabilities),
        'eval_rows': 2880, 'independent_families': 120,
        'views_are_dependent': True, 'costs': costs,
        'selection': 'no evaluation-driven tuning or selection',
        'protected_evaluation_opened': False})
    print('EVAL_COMPLETE', {a: r['pairs']['base:unlisted_holder']['both_correct']
                           for a, r in results.items()}, flush=True)


if __name__ == '__main__':
    main()
