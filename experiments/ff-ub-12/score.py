"""Paired existing-DEV evaluation; no model or threshold selection."""
from collections import defaultdict
import time

import numpy as np
import torch

from common import *
from extract import check_design
from fit import EvidenceHead


def helper():
    verify_parent(UB10, full=True)
    return frozen('score', UB10)


def probabilities(cases, features, scaler, state):
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    model = EvidenceHead().to('cuda')
    model.load_state_dict(state, strict=True)
    model.eval()
    unique_ids = list(dict.fromkeys(r['unique_index'] for r in cases))
    position = {uid: i for i, uid in enumerate(unique_ids)}
    x = (features[unique_ids] - scaler['mean']) / scaler['std']
    result = []
    started = time.perf_counter()
    with torch.inference_mode():
        for start in range(0, len(unique_ids), 64):
            batch = torch.as_tensor(x[start:start + 64], device='cuda')
            result.append(model(batch).softmax(-1).cpu().numpy())
    unique_positive = np.concatenate(result).astype(np.float32)
    positive = unique_positive[[position[r['unique_index']] for r in cases]]
    compiler = frozen('compiler', UB07)
    final = np.array([compiler.apply_operator(positive[i], row['operator_id'])
                      for i, row in enumerate(cases)], dtype=np.float32)
    return positive, final, time.perf_counter() - started


def summaries(dev, candidate, reference):
    h = helper()
    observation_first = np.load(UB11 / 'COMPILED-PROBABILITIES.npy', mmap_mode='r')
    old_dev = [r for r in rows(UB11 / 'CASES.jsonl') if r['split'] == 'DEV']
    assert [(r['case_id'], r['label']) for r in dev] == [(r['case_id'], r['label']) for r in old_dev]
    conditions = [('UB12', candidate), ('UB11', observation_first), ('UB09', reference)]
    metrics = {}
    for name, probs in conditions:
        metrics[name] = {'all': h.metric(dev, probs), 'by_view': {}}
        for view in VIEWS:
            ids = [i for i, row in enumerate(dev) if row['variant'] == view]
            metrics[name]['by_view'][view] = h.metric([dev[i] for i in ids], probs[ids])
    groups = defaultdict(dict)
    for i, row in enumerate(dev):
        groups[row['root_id']][row['variant']] = i
    roots = sorted(groups)
    changing = [r for r in roots if dev[groups[r]['base']]['label'] != dev[groups[r]['entity_swap']]['label']]
    assert len(roots) == 102 and len(changing) == 34
    pairs = {}
    for group, rr in [('all_102', roots), ('truth_changing_34', changing)]:
        records = {name: h.pair_rows(dev, probs, rr)
                   for name, probs in conditions}
        pairs[group] = {'by_root': records, 'totals': {}, 'bootstrap': {}, 'bootstrap_vs_UB11': {}}
        for name, values in records.items():
            pairs[group]['totals'][name] = {key: sum(row[key] for row in values.values())
                for key in ('both_views_correct', 'base_only_correct', 'swap_only_correct',
                            'both_wrong', 'prediction_changed')}
        for key in ('mean_two_view_accuracy', 'both_views_correct'):
            pairs[group]['bootstrap'][key] = h.bootstrap(
                [records['UB09'][r][key] for r in rr], [records['UB12'][r][key] for r in rr], SEED)
            pairs[group]['bootstrap_vs_UB11'][key] = h.bootstrap(
                [records['UB11'][r][key] for r in rr], [records['UB12'][r][key] for r in rr], SEED)
    per_view, per_view_11 = {}, {}
    for vi, view in enumerate(VIEWS):
        ids = [groups[r][view] for r in roots]
        y = np.array([dev[i]['label'] for i in ids])
        per_view[view] = h.bootstrap((reference[ids].argmax(1) == y).astype(float),
                                    (candidate[ids].argmax(1) == y).astype(float), SEED + vi)
        per_view_11[view] = h.bootstrap((observation_first[ids].argmax(1) == y).astype(float),
                                       (candidate[ids].argmax(1) == y).astype(float), SEED + vi)
    invariance = {'byte_identical_pairs': 102, 'positive_probability_pairs_exact': 0,
                  'compiled_probability_pairs_exact': 0}
    for r in roots:
        a, b = groups[r]['base'], groups[r]['renamed']
        assert dev[a]['text'] == dev[b]['text']
        assert np.array_equal(candidate[a], candidate[b])
        invariance['compiled_probability_pairs_exact'] += 1
    return {'metrics': metrics, 'pairs': pairs, 'per_view_bootstrap': per_view,
            'per_view_bootstrap_vs_UB11': per_view_11, 'name_invariance': invariance}


def main():
    verify_inputs(full=True)
    check_design()
    assert not (OUT / 'METRICS.json').exists()
    dev = [r for r in rows(OUT / 'CASES.jsonl') if r['split'] == 'DEV']
    original = [r for r in rows(UB09 / 'CASES-v02.jsonl') if r['split'] == 'DEV']
    assert [(r['case_id'], r['label']) for r in dev] == [(r['case_id'], r['label']) for r in original]
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    scaler = np.load(OUT / 'TRAIN-SCALER.npz')
    state = torch.load(OUT / 'candidate-head.pt', map_location='cpu', weights_only=True)['state']
    positive, compiled, seconds = probabilities(dev, features, scaler, state)
    old = np.load(UB09 / 'candidate-probabilities-v02.npy', mmap_mode='r')
    old_11 = np.load(UB11 / 'COMPILED-PROBABILITIES.npy', mmap_mode='r')
    results = summaries(dev, compiled, old)
    lookup = defaultdict(dict)
    for i, r in enumerate(dev):
        lookup[r['root_id']][r['variant']] = i
    for v in lookup.values():
        assert np.array_equal(positive[v['base']], positive[v['renamed']])
        results['name_invariance']['positive_probability_pairs_exact'] += 1
    save_npy(OUT / 'POSITIVE-PROBABILITIES.npy', positive)
    save_npy(OUT / 'COMPILED-PROBABILITIES.npy', compiled)
    predictions = [{**r, 'probabilities': compiled[i].tolist(),
                    'prediction': int(compiled[i].argmax()),
                    'ub09_probabilities': old[i].tolist(),
                    'ub09_prediction': int(old[i].argmax()),
                    'ub11_probabilities': old_11[i].tolist(),
                    'ub11_prediction': int(old_11[i].argmax()),
                    'confidence': float(compiled[i].max())} for i, r in enumerate(dev)]
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    jsonl(OUT / 'ERRORS.jsonl', [r for r in predictions if r['prediction'] != r['label']])
    write(OUT / 'METRICS.json', results)
    write(OUT / 'SCORING.json', {'dev_rows': 612, 'dev_families': 102,
        'truth_changing_pairs': 34, 'seconds_excluding_load': seconds,
        'metrics_helper_manifest_sha256': sha(UB10 / 'RUN-MANIFEST.json'),
        'reference': 'exact saved sealed UB09 and UB11 probabilities; unchanged DEV case IDs/labels',
        'exploratory_previously_inspected_dev': True, 'protected_evaluation_opened': False})
    print('SCORED', {k: v['all']['accuracy'] for k, v in results['metrics'].items()},
          'binding', results['pairs']['truth_changing_34']['totals'], flush=True)


if __name__ == '__main__':
    main()
