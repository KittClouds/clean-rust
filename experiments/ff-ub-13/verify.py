"""Fresh-process public generation, prediction and metric replay. Never trains."""
from collections import defaultdict
import numpy as np

from common import *
from generate import one_world, rendered
from prepare import arm_input, validate, ARMS
from structure import prior_index, novelty
from extract import check_freeze
from heads import infer
from score import summary


def independent_metric(cases, probs, expected):
    cm = [[0]*3 for _ in range(3)]
    for row, p in zip(cases, probs):
        cm[row['label']][int(p.argmax())] += 1
    assert cm == expected['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']
    assert abs(sum(cm[i][i] for i in range(3))/len(cases) - expected['accuracy']) < 1e-12
    for i, name in enumerate(LABELS):
        recall = cm[i][i] / max(1, sum(cm[i]))
        precision = cm[i][i] / max(1, sum(r[i] for r in cm))
        assert abs(recall - expected['recall'][name]) < 1e-12
        assert abs(precision - expected['precision'][name]) < 1e-12
    assert sum(cm[i][2] for i in (0,1)) == expected['false_abstention_on_known_count']


def main():
    parents_before = verify_inputs(full=True)
    freeze = check_freeze()
    worlds = list(rows(OUT / 'FRESH-WORLDS.jsonl'))
    raw = list(rows(OUT / 'PUBLIC-CASES.jsonl'))
    inputs = list(rows(OUT / 'CASE-INPUTS.jsonl'))
    input_lookup = {(r['arm'], r['case_id']):r for r in inputs}
    assert len(worlds) == 480 and len(raw) == 2880 and len(inputs) == 8640
    for wi, saved in enumerate(worlds):
        generated = one_world(saved['job'])
        assert generated == saved, ('generation replay', saved['root_id'])
        assert rendered(generated) == raw[6*wi:6*(wi+1)]
    semantic_checks = 0
    for row in raw:
        for arm in ARMS:
            inp = arm_input(row, arm)
            stored = input_lookup[(arm, row['case_id'])]
            for k, value in inp.items():
                assert stored[k] == value
            assert validate(row, inp) == stored['positive_label']
            semantic_checks += 1
    # Rebuild all name/order-independent exact graph novelty classifications.
    index, profiles = prior_index()
    old_novelty = list(rows(OUT / 'STRUCTURAL-NOVELTY.jsonl'))
    for i, row in enumerate(raw[::6]):
        assert {'root_id': row['root_id'], **novelty(row, index, profiles)} == old_novelty[i]
    features = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    assert sha(OUT / 'FEATURES.npy') == read(OUT / 'EXTRACTION.json')['features_sha256']
    output, deltas = {}, {}
    for arm in ARMS:
        cases = [r for r in inputs if r['arm'] == arm]
        positive, final = infer(arm, cases, features)
        old_positive = np.load(OUT / f'{arm}-POSITIVE-PROBABILITIES.npy')
        old_final = np.load(OUT / f'{arm}-PROBABILITIES.npy')
        delta = max(float(np.max(np.abs(positive-old_positive))), float(np.max(np.abs(final-old_final))))
        assert delta <= 1e-6
        assert np.array_equal(final.argmax(1), old_final.argmax(1))
        output[arm], deltas[arm] = final, delta
    saved_metrics = read(OUT / 'METRICS.json')
    assert summary(raw, inputs, output) == saved_metrics
    metric_checks = 0
    for arm in ARMS:
        independent_metric(raw, output[arm], saved_metrics['metrics'][arm]['all'])
        metric_checks += 1
        for view in VIEWS:
            ids = [i for i,r in enumerate(raw) if r['variant'] == view]
            independent_metric([raw[i] for i in ids], output[arm][ids], saved_metrics['metrics'][arm]['by_view'][view])
            metric_checks += 1
    groups = defaultdict(dict)
    for i, row in enumerate(raw):
        groups[row['root_id']][row['variant']] = i
    roots = sorted(groups)
    changing = [r for r in roots if raw[groups[r]['base']]['label'] != raw[groups[r]['entity_swap']]['label']]
    pair_checks = 0
    for arm in ARMS:
        count = 0
        for r in changing:
            a,b = groups[r]['base'], groups[r]['entity_swap']
            count += int(output[arm][a].argmax() == raw[a]['label'] and output[arm][b].argmax() == raw[b]['label'])
        assert count == saved_metrics['pairs'][arm]['truth_changing']['totals']['both_views_correct']
        pair_checks += 1
    for baseline in ('UB09', 'UB11'):
        for key in ('both_views_correct', 'mean_two_view_accuracy'):
            vals = saved_metrics['pairs']
            delta = np.array([vals['UB12']['truth_changing']['by_root'][r][key] - vals[baseline]['truth_changing']['by_root'][r][key] for r in changing])
            sample = np.random.default_rng(SEED+30).integers(0,len(changing),size=(2000,len(changing)))
            ci = np.quantile(delta[sample].mean(1),[.025,.975]).tolist()
            assert ci == saved_metrics['bootstrap_UB12_minus_baseline'][baseline]['truth_changing_pairs'][key]['paired_root_bootstrap_95CI']
            pair_checks += 1
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    sample_ids = sorted(set(np.linspace(0,len(unique)-1,15,dtype=int).tolist()))
    actual, _ = frozen('extract', UB12).encode(unique, samples=sample_ids)
    feature_deltas = {str(i):float(np.max(np.abs(actual[i] - features[i]))) for i in sample_ids}
    assert max(feature_deltas.values()) <= 1e-4
    assert verify_inputs(full=True) == parents_before
    assert check_freeze() == freeze
    write(OUT / 'REPLAY.json', {'status':'PASS', 'fresh_process':True,
        'generated_worlds_replayed':480, 'renderings_replayed':2880, 'public_semantic_replays':semantic_checks,
        'exact_graph_novelty_replays':480, 'independent_metric_checks':metric_checks,
        'independent_pair_and_bootstrap_checks':pair_checks,
        'saved_head_probability_max_deltas':deltas, 'sampled_feature_max_deltas':feature_deltas,
        'parent_artifacts_unchanged':True, 'no_training_or_fitting':True,
        'protected_evaluation_opened':False})
    print('REPLAY_PASS', deltas, 'features',max(feature_deltas.values()),flush=True)


if __name__ == '__main__':
    main()
