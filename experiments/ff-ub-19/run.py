"""Raw-half crossover scoring through the frozen original scaler and head."""
from collections import defaultdict

import numpy as np

from common import *

CONDITIONS = ('DD', 'DE', 'ED', 'EE')


def infer(cases, features):
    return frozen('run', UB17).infer(cases, features)


def bootstrap(values, key):
    return frozen('run', UB17).bootstrap(values, key)


def summarize_geometry(changes):
    def stats(records):
        out = {}
        for half in ('question', 'evidence'):
            out[half] = {}
            for metric in ('raw_delta_rms', 'raw_delta_l2', 'raw_reference_rms',
                           'standardized_delta_rms', 'standardized_delta_l2', 'cosine_similarity'):
                v = [r[half][metric] for r in records if r[half][metric] is not None]
                out[half][metric] = {'count': len(v),
                    'mean': float(np.mean(v)) if v else None,
                    'median': float(np.median(v)) if v else None,
                    'p95': float(np.quantile(v, .95)) if v else None}
        return out
    return {'all': stats(changes),
        'by_true_class': {name: stats([r for r in changes if r['label'] == label])
                          for label, name in enumerate(LABELS)},
        'note': '480 matched query/contract cases clustered in120 families; descriptive distances are not information or causal influence estimates.'}


def metrics(cases, probabilities):
    classify = frozen('score', UB15).classification
    pred = probabilities.argmax(1)
    result = {'by_condition': {}, 'pairs': {}, 'contrasts': {}, 'transitions_from_DD': {}}
    family_accuracy = defaultdict(dict)
    for condition in CONDITIONS:
        ids = [i for i, r in enumerate(cases) if r['condition'] == condition]
        result['by_condition'][condition] = classify([cases[i] for i in ids], probabilities[ids])
        result['by_condition'][condition]['mean_true_class_probability'] = float(np.mean([
            probabilities[i, cases[i]['label']] for i in ids]))
        families, pairs = defaultdict(list), defaultdict(dict)
        for i in ids:
            r = cases[i]; correct = int(r['label'] == pred[i])
            families[r['family_id']].append(correct)
            pairs[(r['family_id'], r['kind'])][r['contract']] = correct
        for fid, values in families.items():
            assert len(values) == 4
            family_accuracy[fid][condition] = float(np.mean(values))
        for kind in ('unlisted_holder', 'positive_fact_control'):
            rr = [{'family_id': fid, 'both_correct': int(all(v.values()))}
                  for (fid, k), v in sorted(pairs.items()) if k == kind]
            values = [r['both_correct'] for r in rr]
            result['pairs'][condition + ':' + kind] = {'pairs': len(values), 'both_correct': sum(values),
                'CI': bootstrap(values, condition + ':' + kind), 'families': rr}
    functions = {
        'Q_change_at_D_evidence': lambda x: x['ED'] - x['DD'],
        'E_change_at_D_question': lambda x: x['DE'] - x['DD'],
        'Q_change_at_E_evidence': lambda x: x['EE'] - x['DE'],
        'E_change_at_E_question': lambda x: x['EE'] - x['ED'],
        'ED_minus_DE': lambda x: x['ED'] - x['DE'],
        'interaction': lambda x: x['EE'] - x['ED'] - x['DE'] + x['DD']}
    for key, fn in functions.items():
        result['contrasts'][key] = bootstrap([fn(v) for fid, v in sorted(family_accuracy.items())], key)
    lookup = {(r['family_id'], r['kind'], r['contract'], r['condition']): i for i, r in enumerate(cases)}
    for condition in ('DE', 'ED', 'EE'):
        transitions = np.zeros((3, 3, 3), dtype=int); shifts = []; changed = 0
        for key, i in lookup.items():
            if key[-1] != 'DD':
                continue
            j = lookup[(*key[:3], condition)]; target = cases[i]['label']
            transitions[target, pred[i], pred[j]] += 1
            changed += int(pred[i] != pred[j])
            shifts.append(float(probabilities[j, target] - probabilities[i, target]))
        result['transitions_from_DD'][condition] = {
            'true_class_then_reference_prediction_then_cross_prediction': transitions.tolist(),
            'prediction_changes': changed, 'matched_cases': 480,
            'mean_true_class_probability_delta': float(np.mean(shifts))}
    return result


def main():
    check_freeze()
    parent_manifest = read(UB18 / 'RUN-MANIFEST.json')
    assert sha(UB18 / 'PROBABILITIES.npy') == parent_manifest['files']['PROBABILITIES.npy']
    cases = list(rows(OUT / 'CASES.jsonl')); features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    probabilities, cost = infer(cases, features)
    parent_cases = list(rows(UB18 / 'CASES.jsonl'))
    parent_index = {r['case_id']: i for i, r in enumerate(parent_cases)}
    parent_probs = np.load(UB18 / 'PROBABILITIES.npy')
    parity = {}
    for condition in ('DD', 'EE'):
        ids = [i for i, r in enumerate(cases) if r['condition'] == condition]
        reference = parent_probs[[parent_index[cases[i]['parent_reference_case_id']] for i in ids]]
        delta = float(np.max(np.abs(probabilities[ids] - reference)))
        assert delta <= 1e-6
        assert np.array_equal(probabilities[ids].argmax(1), reference.argmax(1))
        parity[condition] = {'rows': len(ids), 'probability_max_abs_delta': delta, 'argmax_mismatches': 0}
    save_npy(OUT / 'PROBABILITIES.npy', probabilities)
    records = [{**r, 'prediction': int(probabilities[i].argmax()),
        'probabilities': probabilities[i].tolist(), 'confidence': float(probabilities[i].max())}
        for i, r in enumerate(cases)]
    jsonl(OUT / 'PREDICTIONS.jsonl', records)
    jsonl(OUT / 'ERRORS.jsonl', [r for r in records if r['prediction'] != r['label']])
    changes = list(rows(OUT / 'FEATURE-CHANGES.jsonl'))
    write(OUT / 'GEOMETRY-SUMMARY.json', summarize_geometry(changes))
    result = metrics(cases, probabilities)
    result.update({'identity': 'FF-UB-19', 'cost': cost, 'reference_parity': parity,
        'families': 120, 'cases': len(cases), 'encoder_executions': 0,
        'training': False, 'protected_evaluation_opened': False})
    write(OUT / 'METRICS.json', result)
    print('HALVES_SCORED', {c: r['accuracy'] for c, r in result['by_condition'].items()}, flush=True)


if __name__ == '__main__':
    main()
