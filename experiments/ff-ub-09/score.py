"""Score frozen reference and the two fixed trained heads on existing HOLDS DEV only."""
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
    support = cm.sum(1)
    predicted = cm.sum(0)
    recall = np.divide(cm.diagonal(), support, out=np.zeros(3, dtype=float), where=support > 0)
    precision = np.divide(cm.diagonal(), predicted, out=np.zeros(3, dtype=float), where=predicted > 0)
    f1 = np.divide(2 * recall * precision, recall + precision,
                   out=np.zeros(3, dtype=float), where=recall + precision > 0)
    correct = pred == y
    confidence = p.max(1)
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
        'unknown_false_certainty_rate': float(np.mean(pred[y == 2] != 2)) if np.any(y == 2) else None,
    }


def paired_root_metrics(rows_, probs, roots):
    by_root = defaultdict(dict)
    for row, prob in zip(rows_, probs):
        if row['root_id'] in roots and row['variant'] in ('base', 'entity_swap'):
            by_root[row['root_id']][row['variant']] = (int(row['label']), int(np.argmax(prob)))
    values = {}
    for root in roots:
        a, b = by_root[root]['base'], by_root[root]['entity_swap']
        values[root] = {
            'mean_two_view_accuracy': ((a[0] == a[1]) + (b[0] == b[1])) / 2.0,
            'both_views_correct': float(a[0] == a[1] and b[0] == b[1]),
            'base_only_correct': int(a[0] == a[1] and b[0] != b[1]),
            'swap_only_correct': int(a[0] != a[1] and b[0] == b[1]),
            'both_wrong': int(a[0] != a[1] and b[0] != b[1]),
            'prediction_changed': int(a[1] != b[1]),
            'truth_changed': int(a[0] != b[0]),
        }
    return values


def bootstrap_delta(left, right, seed, draws=2000):
    delta = np.asarray(right, dtype=np.float64) - np.asarray(left, dtype=np.float64)
    rng = np.random.default_rng(seed)
    sampled = rng.integers(0, len(delta), size=(draws, len(delta)))
    return {'delta': float(delta.mean()),
            'paired_root_bootstrap_95CI': np.quantile(delta[sampled].mean(1), [0.025, 0.975]).tolist(),
            'roots': len(delta), 'seed': seed, 'draws': draws}


def main():
    parents = verify_inputs(full=True)
    assert read(OUT / 'FIT-SPEC-v02.json')['status'] == 'BOTH_MATCHED_HEADS_FIT_FIXED_EPOCHS'
    cases = list(rows(OUT / 'CASES-v02.jsonl'))
    dev = [x for x in cases if x['split'] == 'DEV']
    assert len(dev) == 612
    unique = list(rows(OUT / 'UNIQUE-TEXTS-v02.jsonl'))
    ub07_cases = list(rows(UB07 / 'CASES.jsonl'))
    ub07_probs = np.load(UB07 / 'COMPILED-probabilities.npy', mmap_mode='r')
    ub07_by_case = {x['case_id']: i for i, x in enumerate(ub07_cases)}
    assert len(ub07_by_case) == len(ub07_cases)
    reference = np.empty((len(dev), 3), dtype=np.float32)
    for i, row in enumerate(dev):
        j = ub07_by_case[row['case_id']]
        old = ub07_cases[j]
        assert old['target_label'] == row['label'] and old['family_id'] == row['family_id']
        assert old['compiled_question'] == row['canonical_question']
        assert old['operator_id'] == row['operator_id']
        reference[i] = ub07_probs[j]

    torch.set_num_threads(4)
    torch.backends.cuda.matmul.allow_tf32 = False
    torch.backends.cudnn.allow_tf32 = False
    device = 'cuda' if torch.cuda.is_available() else 'cpu'
    feature_files = {arm: np.load(OUT / f'{arm.lower()}-features-v02.npy', mmap_mode='r') for arm in ARMS}
    dev_indices = sorted({int(x['unique_index']) for x in dev})
    index_position = {idx: pos for pos, idx in enumerate(dev_indices)}
    positive_probs = {}
    score_started = time.perf_counter()
    for arm in ARMS:
        head = EvidenceHead().to(device)
        payload = torch.load(OUT / f'{arm.lower()}-head-v02.pt', map_location=device, weights_only=True)
        head.load_state_dict(payload['state'], strict=True)
        head.eval()
        scaler = np.load(OUT / f'{arm.lower()}-TRAIN-SCALER-v02.npz')
        feature = np.asarray(feature_files[arm][dev_indices], dtype=np.float32)
        normalized = (feature - scaler['mean']) / scaler['std']
        chunks = []
        with torch.inference_mode():
            for start in range(0, len(dev_indices), 64):
                x = torch.as_tensor(normalized[start:start + 64], dtype=torch.float32, device=device)
                chunks.append(head(x).softmax(-1).cpu().numpy())
        positive_probs[arm] = np.concatenate(chunks).astype(np.float32)

    final_probs = {'REFERENCE': reference.copy()}
    for arm in ARMS:
        out = np.empty((len(dev), 3), dtype=np.float32)
        compiler = frozen('compiler', UB07)
        for i, row in enumerate(dev):
            pos = index_position[int(row['unique_index'])]
            op = compiler.apply_operator(positive_probs[arm][pos], row['operator_id'])
            out[i] = np.asarray(op, dtype=np.float32)
        final_probs[arm] = out

    np.save(OUT / 'reference-probabilities-v02.npy', reference)
    for arm in ARMS:
        np.save(OUT / f'{arm.lower()}-positive-probabilities-v02.npy', positive_probs[arm])
        np.save(OUT / f'{arm.lower()}-probabilities-v02.npy', final_probs[arm])
    metric_summary = {}
    for condition, probs in final_probs.items():
        by_view = {}
        for view in VIEWS:
            ids = [i for i, row in enumerate(dev) if row['variant'] == view]
            by_view[view] = metric([dev[i] for i in ids], probs[ids])
        metric_summary[condition] = {'all_612': metric(dev, probs), 'by_view': by_view}
    truth_roots = sorted({x['root_id'] for x in dev if x['variant'] == 'base' and
                          next(y for y in dev if y['root_id'] == x['root_id'] and y['variant'] == 'entity_swap')['label'] != x['label']})
    all_roots = sorted({x['root_id'] for x in dev if x['variant'] == 'base'})
    assert len(all_roots) == 102 and len(truth_roots) == 34
    paired = {'units': {'all_root_families': len(all_roots), 'truth_changing_base_entity_swap': len(truth_roots)},
              'by_condition': {}, 'paired_bootstrap': {'comparisons': {}}}
    for condition, probs in final_probs.items():
        pair_all = paired_root_metrics(dev, probs, all_roots)
        pair_truth = paired_root_metrics(dev, probs, truth_roots)
        paired['by_condition'][condition] = {
            'all_102_roots': pair_all, 'truth_changing_34_roots': pair_truth,
            'summary_all_102': {k: sum(x[k] for x in pair_all.values()) for k in ('both_views_correct','base_only_correct','swap_only_correct','both_wrong','prediction_changed')},
            'summary_truth_changing_34': {k: sum(x[k] for x in pair_truth.values()) for k in ('both_views_correct','base_only_correct','swap_only_correct','both_wrong','prediction_changed')},
        }
    for label, roots in (('all_102_roots', all_roots), ('truth_changing_34_roots', truth_roots)):
        left_all = {c: paired_root_metrics(dev, final_probs[c], roots) for c in final_probs}
        comparisons = {}
        for score in ('mean_two_view_accuracy', 'both_views_correct'):
            comparisons[score] = {}
            for left, right, seed in (('WIDTH_CONTROL', 'CANDIDATE', SEED),
                                      ('REFERENCE', 'CANDIDATE', SEED + 1),
                                      ('REFERENCE', 'WIDTH_CONTROL', SEED + 2)):
                lv = [left_all[left][r][score] for r in roots]
                rv = [left_all[right][r][score] for r in roots]
                comparisons[score][right + '_minus_' + left] = bootstrap_delta(lv, rv, seed)
        paired['paired_bootstrap']['comparisons'][label] = comparisons
    predictions = []
    for i, row in enumerate(dev):
        item = dict(row)
        for condition, probs in final_probs.items():
            item[condition.lower() + '_probabilities'] = [float(x) for x in probs[i]]
            item[condition.lower() + '_prediction'] = int(np.argmax(probs[i]))
        item['reference_correct'] = item['reference_prediction'] == int(row['label'])
        item['candidate_correct'] = item['candidate_prediction'] == int(row['label'])
        item['width_control_correct'] = item['width_control_prediction'] == int(row['label'])
        predictions.append(item)
    errors = [x for x in predictions if not x['candidate_correct']]
    jsonl(OUT / 'PREDICTIONS-v02.jsonl', predictions)
    jsonl(OUT / 'ERRORS-v02.jsonl', errors)
    write(OUT / 'METRICS-v02.json', {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'SCORED_EXISTING_DEV_ONLY',
        'condition_metrics': metric_summary,
        'truth_changing_root_units': 34, 'all_root_family_units': 102,
        'condition_comparison_scope': 'candidate vs width control is matched trained-head contrast under the same augmented TRAIN data; reference is historical UB07 question-only head trained on all 1008 TRAIN predicates',
    })
    write(OUT / 'PAIRED-DIAGNOSTICS-v02.json', paired)
    write(OUT / 'SCORING-v02.json', {
        'identity': 'FF-UB-09', 'version': 2, 'dev_rows': len(dev), 'unique_dev_texts': len(dev_indices),
        'reference_source': 'exact case_id match to frozen UB07 COMPILED-probabilities',
        'trained_arms': list(ARMS), 'operator_application': 'frozen UB07 compiler three-valued map; UNKNOWN invariant under NOT',
        'score_seconds_excluding_model_load': time.perf_counter() - score_started,
        'scoring': 'no calibration, threshold selection or checkpoint choice',
        'parent_manifest_hashes': {str(root): sha(root / 'RUN-MANIFEST.json') for root in parents},
        'protected_evaluation_opened': False,
    })
    print('SCORING_COMPLETE', {c: metric_summary[c]['all_612']['accuracy'] for c in final_probs},
          'truth_changing_both_correct', {c: paired['by_condition'][c]['summary_truth_changing_34']['both_views_correct'] for c in final_probs}, flush=True)


if __name__ == '__main__':
    main()
