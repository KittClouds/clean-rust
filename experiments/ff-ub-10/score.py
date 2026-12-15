"""Score the single name-trained head and sealed FF-UB-09 candidate on exact DEV rows."""
from collections import defaultdict
import time

import numpy as np
import torch

from common import *
from fit import EvidenceHead


def metric(rows_, probs):
    y = np.asarray([int(x['label']) for x in rows_], dtype=np.int64)
    p = np.asarray(probs, dtype=np.float64)
    pred = p.argmax(1)
    cm = np.zeros((3, 3), dtype=np.int64)
    np.add.at(cm, (y, pred), 1)
    support, predicted = cm.sum(1), cm.sum(0)
    recall = np.divide(cm.diagonal(), support, out=np.zeros(3), where=support > 0)
    precision = np.divide(cm.diagonal(), predicted, out=np.zeros(3), where=predicted > 0)
    f1 = np.divide(2 * recall * precision, recall + precision,
                   out=np.zeros(3), where=recall + precision > 0)
    correct = pred == y
    confidence = p.max(1)
    known = y != 2
    unknown = y == 2
    return {
        'cases': len(rows_), 'accuracy': float(correct.mean()),
        'balanced_accuracy': float(recall[support > 0].mean()),
        'confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN': cm.tolist(),
        'support': support.tolist(), 'predicted_support': predicted.tolist(),
        'recall': {LABELS[i]: float(recall[i]) for i in range(3)},
        'precision': {LABELS[i]: float(precision[i]) for i in range(3)},
        'macro_f1': float(f1[support > 0].mean()),
        'mean_max_confidence_correct': float(confidence[correct].mean()) if correct.any() else None,
        'mean_max_confidence_incorrect': float(confidence[~correct].mean()) if (~correct).any() else None,
        'unknown_false_certainty_count': int(np.sum(unknown & (pred != 2)),),
        'unknown_false_certainty_rate': float(np.mean(pred[unknown] != 2)) if unknown.any() else None,
        'false_abstention_on_known_count': int(np.sum(known & (pred == 2))),
        'false_abstention_on_known_rate': float(np.mean(pred[known] == 2)) if known.any() else None,
        'predicted_unknown_rate': float(np.mean(pred == 2)),
    }


def pair_rows(rows_, probs, roots):
    groups = defaultdict(dict)
    for row, probability in zip(rows_, probs):
        if row['root_id'] in roots and row['variant'] in ('base', 'entity_swap'):
            groups[row['root_id']][row['variant']] = (int(row['label']), int(np.argmax(probability)))
    out = {}
    for root in roots:
        base, swap = groups[root]['base'], groups[root]['entity_swap']
        out[root] = {
            'mean_two_view_accuracy': ((base[0] == base[1]) + (swap[0] == swap[1])) / 2.0,
            'both_views_correct': float(base[0] == base[1] and swap[0] == swap[1]),
            'base_only_correct': int(base[0] == base[1] and swap[0] != swap[1]),
            'swap_only_correct': int(base[0] != base[1] and swap[0] == swap[1]),
            'both_wrong': int(base[0] != base[1] and swap[0] != swap[1]),
            'prediction_changed': int(base[1] != swap[1]),
            'truth_changed': int(base[0] != swap[0]),
        }
    return out


def bootstrap(left, right, seed, draws=2000):
    delta = np.asarray(right, dtype=np.float64) - np.asarray(left, dtype=np.float64)
    rng = np.random.default_rng(seed)
    indices = rng.integers(0, len(delta), size=(draws, len(delta)))
    return {
        'delta': float(delta.mean()),
        'paired_root_bootstrap_95CI': np.quantile(delta[indices].mean(1), [0.025, 0.975]).tolist(),
        'roots': len(delta), 'seed': seed, 'draws': draws,
    }


def main():
    parents = verify_inputs(full=True)
    fit = read(OUT / 'FIT-RECEIPT.json')
    assert fit['status'] == 'ONE_FIXED_CANDIDATE_HEAD_TRAINED'
    cases = list(rows(UB09 / 'CASES-v02.jsonl'))
    dev = [x for x in cases if x['split'] == 'DEV']
    assert len(dev) == 612 and len({x['root_id'] for x in dev}) == 102
    old_probs = np.load(UB09 / 'candidate-probabilities-v02.npy', mmap_mode='r')
    assert old_probs.shape == (612, 3)
    old_predictions = list(rows(UB09 / 'PREDICTIONS-v02.jsonl'))
    assert len(old_predictions) == len(dev)
    assert all(a['case_id'] == b['case_id'] and a['label'] == b['label']
               for a, b in zip(old_predictions, dev))

    feature_store = np.load(UB09 / 'candidate-features-v02.npy', mmap_mode='r')
    scaler = np.load(OUT / 'TRAIN-SCALER.npz')
    features = np.asarray(feature_store[[int(x['unique_index']) for x in dev]], dtype=np.float32)
    normalized = (features - scaler['mean']) / scaler['std']
    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    device = 'cuda' if torch.cuda.is_available() else 'cpu'
    head = EvidenceHead().to(device)
    payload = torch.load(OUT / 'candidate-head.pt', map_location=device, weights_only=True)
    head.load_state_dict(payload['state'], strict=True)
    head.eval()
    positive = []
    started = time.perf_counter()
    with torch.inference_mode():
        for start in range(0, len(dev), 64):
            chunk = torch.as_tensor(normalized[start:start + 64], dtype=torch.float32, device=device)
            positive.append(head(chunk).softmax(-1).cpu().numpy())
    positive = np.concatenate(positive).astype(np.float32)
    compiler = frozen('compiler', UB07)
    compiled = np.empty_like(positive)
    for i, row in enumerate(dev):
        compiled[i] = np.asarray(compiler.apply_operator(positive[i], row['operator_id']), dtype=np.float32)
    old = np.asarray(old_probs, dtype=np.float32).copy()

    metrics = {}
    for name, probs in (('NAME_AUGMENTED', compiled), ('UB09_CANDIDATE', old)):
        by_view = {}
        for view in VIEWS:
            ids = [i for i, row in enumerate(dev) if row['variant'] == view]
            by_view[view] = metric([dev[i] for i in ids], probs[ids])
        metrics[name] = {'all_612': metric(dev, probs), 'by_view': by_view}

    roots = sorted({x['root_id'] for x in dev if x['variant'] == 'base'})
    by_root = defaultdict(dict)
    for row in dev:
        if row['variant'] in ('base', 'entity_swap'):
            by_root[row['root_id']][row['variant']] = row
    truth_roots = sorted(root for root in roots
                         if by_root[root]['base']['label'] != by_root[root]['entity_swap']['label'])
    assert len(roots) == 102 and len(truth_roots) == 34
    paired = {'units': {'all_root_families': 102, 'truth_changing_base_entity_swap': 34},
              'by_condition': {}, 'paired_bootstrap': {'comparisons': {}}}
    root_values = {}
    for name, probs in (('NAME_AUGMENTED', compiled), ('UB09_CANDIDATE', old)):
        for group_name, selected in (('all_102_roots', roots), ('truth_changing_34_roots', truth_roots)):
            values = pair_rows(dev, probs, selected)
            root_values[(name, group_name)] = values
            summary_name = 'summary_all_102' if group_name == 'all_102_roots' else 'summary_truth_changing_34'
            paired.setdefault('by_condition', {}).setdefault(name, {})[group_name] = values
            paired['by_condition'][name][summary_name] = {
                k: sum(v[k] for v in values.values()) for k in
                ('both_views_correct', 'base_only_correct', 'swap_only_correct', 'both_wrong', 'prediction_changed')
            }

    for group_name, selected in (('all_102_roots', roots), ('truth_changing_34_roots', truth_roots)):
        left = root_values[('UB09_CANDIDATE', group_name)]
        right = root_values[('NAME_AUGMENTED', group_name)]
        paired['paired_bootstrap']['comparisons'][group_name] = {}
        for score in ('mean_two_view_accuracy', 'both_views_correct'):
            paired['paired_bootstrap']['comparisons'][group_name][score] = bootstrap(
                [left[r][score] for r in selected], [right[r][score] for r in selected],
                SEED + (1 if group_name == 'all_102_roots' else 2) + (0 if score == 'mean_two_view_accuracy' else 10))
    paired['paired_bootstrap']['per_view_accuracy'] = {}
    for vi, view in enumerate(VIEWS):
        view_roots = sorted({x['root_id'] for x in dev if x['variant'] == view})
        baseline_by_root, candidate_by_root = {}, {}
        for root in view_roots:
            idx = next(i for i, x in enumerate(dev) if x['root_id'] == root and x['variant'] == view)
            label = int(dev[idx]['label'])
            baseline_by_root[root] = float(int(np.argmax(old[idx])) == label)
            candidate_by_root[root] = float(int(np.argmax(compiled[idx])) == label)
        paired['paired_bootstrap']['per_view_accuracy'][view] = bootstrap(
            [baseline_by_root[r] for r in view_roots], [candidate_by_root[r] for r in view_roots],
            SEED + 100 + vi)

    predictions = []
    for i, row in enumerate(dev):
        item = dict(row)
        item['ub09_candidate_probabilities'] = [float(x) for x in old[i]]
        item['name_augmented_probabilities'] = [float(x) for x in compiled[i]]
        item['ub09_candidate_prediction'] = int(np.argmax(old[i]))
        item['name_augmented_prediction'] = int(np.argmax(compiled[i]))
        item['name_augmented_correct'] = item['name_augmented_prediction'] == int(row['label'])
        item['ub09_candidate_correct'] = item['ub09_candidate_prediction'] == int(row['label'])
        predictions.append(item)
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    jsonl(OUT / 'ERRORS.jsonl', [x for x in predictions if not x['name_augmented_correct']])
    save_npy(OUT / 'positive-probabilities.npy', positive)
    save_npy(OUT / 'compiled-probabilities.npy', compiled)
    write(OUT / 'METRICS.json', {
        'identity': 'FF-UB-10', 'status': 'SCORED_EXISTING_DEV_ONLY',
        'condition_metrics': metrics, 'units': paired['units'],
        'comparison': 'single name-trained head versus the exact sealed FF-UB-09 candidate outputs on unchanged DEV rows',
        'protected_evaluation_opened': False, 'threshold_selection': False,
    })
    write(OUT / 'PAIRED-DIAGNOSTICS.json', paired)
    write(OUT / 'SCORING.json', {
        'identity': 'FF-UB-10', 'status': 'SCORED_EXISTING_DEV_ONLY',
        'rows': len(dev), 'families': len(roots), 'truth_changing_pairs': len(truth_roots),
        'candidate': 'one name-augmentation head with frozen FF-UB-09 interface',
        'baseline': 'exact saved FF-UB-09 candidate compiled probabilities',
        'dev_features': 'reused exact sealed FF-UB-09 candidate features by exact original full text',
        'scoring_seconds_excluding_model_load': time.perf_counter() - started,
        'parent_manifest_hashes': {str(root): sha(root / 'RUN-MANIFEST.json') for root in parents},
        'protected_evaluation_opened': False, 'threshold_selection': False,
    })
    print('SCORING_COMPLETE', {k: v['all_612']['accuracy'] for k, v in metrics.items()},
          'truth_both_correct', {k: v['summary_truth_changing_34']['both_views_correct']
                                 for k, v in paired['by_condition'].items()}, flush=True)


if __name__ == '__main__':
    main()
