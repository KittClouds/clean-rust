"""Prospectively fixed public-transfer metrics and family-paired comparisons."""
from collections import defaultdict
import sys
import time
import numpy as np
import heads
from common import *
from extract import check_freeze
from heads import ARTIFACTS, infer


def helper():
    verify_parent(UB10, full=True)
    sys.modules['fit'] = heads  # ABI-only import expected by the sealed metric module
    return frozen('score', UB10)


def summary(raw, inputs, probabilities):
    h = helper()
    metrics, pairs, bootstrap, name_checks = {}, {}, {}, {}
    raw_root = defaultdict(dict)
    for i, row in enumerate(raw):
        raw_root[row['root_id']][row['variant']] = i
    roots = sorted(raw_root)
    changing = [r for r in roots if raw[raw_root[r]['base']]['label'] != raw[raw_root[r]['entity_swap']]['label']]
    novelty = {r['root_id']: r for r in rows(OUT / 'STRUCTURAL-NOVELTY.jsonl')}
    collisions = read(OUT / 'COLLISIONS.json')['canonical_text_rows']
    for arm, probs in probabilities.items():
        ii = [r for r in inputs if r['arm'] == arm]
        assert [r['case_id'] for r in ii] == [r['case_id'] for r in raw]
        metrics[arm] = {'all': h.metric(raw, probs), 'by_view': {}, 'slices': {}}
        for view in VIEWS:
            ids = [i for i, r in enumerate(raw) if r['variant'] == view]
            metrics[arm]['by_view'][view] = h.metric([raw[i] for i in ids], probs[ids])
        selectors = {}
        for regions in (1, 2, 3):
            selectors[f'regions_{regions}'] = [i for i, r in enumerate(raw) if r['regions'] == regions]
        for regime in sorted({r['regime'] for r in raw}):
            selectors['regime_' + regime] = [i for i, r in enumerate(raw) if r['regime'] == regime]
        selectors['self_query_actual'] = [i for i, r in enumerate(ii) if r['compiled']['subject'] == r['compiled']['object_or_state']]
        selectors['self_roots_base'] = [i for i, r in enumerate(raw) if r['root_stratum'] == 'self_relation' and r['variant'] == 'base']
        selectors['regular_roots_all_views'] = [i for i, r in enumerate(raw) if r['root_stratum'] == 'regular']
        for complete in (True, False):
            selectors[f'base_query_complete_{complete}'] = [i for i, r in enumerate(raw) if r['variant'] == 'base' and r['root_query_complete'] == complete]
        selectors['graph_novel_to_prior_TRAIN_and_DEV'] = [i for i, r in enumerate(raw) if not any(
            novelty[r['root_id']][f'equivalent_public_graph_in_prior_{s}'] for s in ('TRAIN', 'DEV'))]
        overlapping = {r['root_id'] for r in collisions if r['arm'] == arm and r['prior_split'] == 'TRAIN'}
        selectors['exclude_canonical_TRAIN_overlap_families'] = [i for i, r in enumerate(raw) if r['root_id'] not in overlapping]
        for name, ids in selectors.items():
            metrics[arm]['slices'][name] = {'rows': len(ids), 'families': len({raw[i]['root_id'] for i in ids}),
                'metric': h.metric([raw[i] for i in ids], probs[ids]) if ids else None}
        pairs[arm] = {}
        for group, rr in [('all_roots', roots), ('truth_changing', changing)]:
            values = h.pair_rows(raw, probs, rr)
            pairs[arm][group] = {'support': len(rr), 'by_root': values,
                'totals': {key: sum(r[key] for r in values.values()) for key in
                    ('both_views_correct', 'base_only_correct', 'swap_only_correct', 'both_wrong', 'prediction_changed')}}
        name_checks[arm] = sum(np.array_equal(probs[v['base']], probs[v['renamed']]) for v in raw_root.values())
        if arm in ('UB11', 'UB12'):
            assert name_checks[arm] == len(roots)
    for baseline in ('UB09', 'UB11'):
        bootstrap[baseline] = {'by_view': {}, 'truth_changing_pairs': {}}
        for vi, view in enumerate(VIEWS):
            ids = [raw_root[r][view] for r in roots]
            y = np.array([raw[i]['label'] for i in ids])
            bootstrap[baseline]['by_view'][view] = h.bootstrap(
                (probabilities[baseline][ids].argmax(1) == y).astype(float),
                (probabilities['UB12'][ids].argmax(1) == y).astype(float), SEED + vi)
        root_correct = {}
        for arm in (baseline, 'UB12'):
            root_correct[arm] = [np.mean([probabilities[arm][j].argmax() == raw[j]['label'] for j in raw_root[r].values()]) for r in roots]
        bootstrap[baseline]['all_views_root_mean_accuracy'] = h.bootstrap(root_correct[baseline], root_correct['UB12'], SEED + 20)
        for key in ('both_views_correct', 'mean_two_view_accuracy'):
            bootstrap[baseline]['truth_changing_pairs'][key] = h.bootstrap(
                [pairs[baseline]['truth_changing']['by_root'][r][key] for r in changing],
                [pairs['UB12']['truth_changing']['by_root'][r][key] for r in changing], SEED + 30)
    return {'metrics': metrics, 'pairs': pairs, 'bootstrap_UB12_minus_baseline': bootstrap,
        'identical_base_renamed_predictions': name_checks,
        'unit': '480 independent new seed/world families, each with 6 dependent views',
        'protected_evaluation_opened': False}


def main():
    verify_inputs(full=True)
    check_freeze()
    assert not (OUT / 'METRICS.json').exists()
    raw = list(rows(OUT / 'PUBLIC-CASES.jsonl'))
    inputs = list(rows(OUT / 'CASE-INPUTS.jsonl'))
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    output, positive_output = {}, {}
    started = time.perf_counter()
    for arm in ARTIFACTS:
        cases = [r for r in inputs if r['arm'] == arm]
        positive, final = infer(arm, cases, features)
        output[arm], positive_output[arm] = final, positive
        save_npy(OUT / f'{arm}-POSITIVE-PROBABILITIES.npy', positive)
        save_npy(OUT / f'{arm}-PROBABILITIES.npy', final)
    results = summary(raw, inputs, output)
    predictions = [{**r, 'estimates': {arm: {'prediction': int(p[i].argmax()),
        'probabilities': p[i].tolist(), 'confidence': float(p[i].max())} for arm, p in output.items()}}
        for i, r in enumerate(raw)]
    jsonl(OUT / 'PREDICTIONS.jsonl', predictions)
    jsonl(OUT / 'UB12-ERRORS.jsonl', [r for r in predictions if r['estimates']['UB12']['prediction'] != r['label']])
    write(OUT / 'METRICS.json', results)
    write(OUT / 'SCORING.json', {'seconds': time.perf_counter() - started, 'training_or_fitting': False,
        'heads_and_scalers': {a: {n: sha(root / n) for n in (h, s)} for a, (root, h, s) in ARTIFACTS.items()},
        'no_threshold_or_checkpoint_selection': True, 'protected_evaluation_opened': False})
    print('SCORED', {a: r['all']['accuracy'] for a, r in results['metrics'].items()},
          'both_correct', {a: r['truth_changing']['totals']['both_views_correct'] for a, r in results['pairs'].items()}, flush=True)


if __name__ == '__main__':
    main()
