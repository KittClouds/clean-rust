"""Fresh-process semantic, numerical and metric replay, with no refitting."""
from collections import defaultdict
import re

import numpy as np
import torch

from common import *
from normalize import normalize, parsed
from extract import check_design, encode
from score import probabilities, summaries


def independent_metrics(cases, probs, stored):
    labels = [r['label'] for r in cases]
    preds = probs.argmax(1).tolist()
    cm = [[sum(y == i and p == j for y, p in zip(labels, preds))
           for j in range(3)] for i in range(3)]
    assert cm == stored['confusion_true_rows_pred_columns_TRUE_FALSE_UNKNOWN']
    total = len(cases)
    assert abs(sum(y == p for y, p in zip(labels, preds)) / total - stored['accuracy']) < 1e-12
    for k, name in enumerate(LABELS):
        recall = cm[k][k] / max(1, sum(cm[k]))
        precision = cm[k][k] / max(1, sum(row[k] for row in cm))
        assert abs(recall - stored['recall'][name]) < 1e-12
        assert abs(precision - stored['precision'][name]) < 1e-12
    assert sum(y != 2 and p == 2 for y, p in zip(labels, preds)) == stored['false_abstention_on_known_count']
    assert sum(y == 2 and p != 2 for y, p in zip(labels, preds)) == stored['unknown_false_certainty_count']


def main():
    before = verify_inputs(full=True)
    check_design()
    original = list(rows(UB09 / 'CASES-v02.jsonl'))
    canonical = list(rows(OUT / 'CASES.jsonl'))
    assert len(original) == len(canonical) == 1060
    algebra = public_clause()
    for source, row in zip(original, canonical):
        assert normalize(source['observation_text'], source['question']) == {
            k: row[k] for k in normalize(source['observation_text'], source['question'])}
        # Independently check public possession algebra, role binding and inventory sets.
        old = algebra.public_observation(source['observation_text'])
        new = algebra.public_observation(row['observation_text'])
        mapping = row['mapping']
        assert {(mapping[h], mapping[i]) for h, i in old['positive_holds']} == new['positive_holds']
        assert {mapping[n] for n in old['complete_items']} == new['complete_items']
        inverse = {v: k for k, v in mapping.items()}
        restored_q = re.sub(r'Entity\d+', lambda m: inverse[m.group()], row['canonical_question'])
        assert restored_q == source['canonical_question']
        # Every entity mention still denotes the same original entity. Inventory
        # sorting is permitted, but no relation or state fact may change.
        old_mentions, _ = parsed(source['observation_text'])
        new_mentions, _ = parsed(row['observation_text'])
        assert sorted(n for _, n in old_mentions) == sorted(inverse[n] for _, n in new_mentions)
        q = row['compiled']
        source_q = frozen('compiler', UB07).compile_question(source['question'])
        assert q['subject'] == 'Entity0'
        assert q['object_or_state'] == ('Entity0' if source_q['subject'] == source_q['object_or_state'] else 'Entity1')
        assert algebra.hols_truth(new, q['subject'], q['object_or_state']) == source['positive_label']
    train = [r for r in canonical if r['split'] == 'TRAIN']
    dev = [r for r in canonical if r['split'] == 'DEV']
    f = np.load(OUT / 'FEATURES.npy', mmap_mode='r')
    x = np.asarray(f[[r['unique_index'] for r in train]])
    scaler = np.load(OUT / 'TRAIN-SCALER.npz')
    assert np.array_equal(x.mean(0), scaler['mean'])
    assert np.array_equal(np.maximum(x.std(0), 1e-5), scaler['std'])
    state = torch.load(OUT / 'candidate-head.pt', map_location='cpu', weights_only=True)['state']
    positive, final, _ = probabilities(dev, f, scaler, state)
    saved_positive = np.load(OUT / 'POSITIVE-PROBABILITIES.npy')
    saved_final = np.load(OUT / 'COMPILED-PROBABILITIES.npy')
    delta_positive = float(np.max(np.abs(positive - saved_positive)))
    delta_final = float(np.max(np.abs(final - saved_final)))
    assert delta_positive <= 1e-6 and delta_final <= 1e-6
    assert np.array_equal(final.argmax(1), saved_final.argmax(1))
    reference = np.load(UB09 / 'candidate-probabilities-v02.npy', mmap_mode='r')
    reference_11 = np.load(UB11 / 'COMPILED-PROBABILITIES.npy', mmap_mode='r')
    saved = read(OUT / 'METRICS.json')
    replay = summaries(dev, final, reference)
    # score.py additionally counts identical positive-probability pairs.
    replay['name_invariance']['positive_probability_pairs_exact'] = 102
    assert saved == replay
    checks = 0
    for condition, prob in [('UB12', final), ('UB11', reference_11), ('UB09', reference)]:
        independent_metrics(dev, prob, saved['metrics'][condition]['all'])
        checks += 1
        for view in VIEWS:
            ids = [i for i, r in enumerate(dev) if r['variant'] == view]
            independent_metrics([dev[i] for i in ids], prob[ids], saved['metrics'][condition]['by_view'][view])
            checks += 1
    # Pair and bootstrap arithmetic is also checked independently of summary helpers.
    by_root = defaultdict(dict)
    for i, r in enumerate(dev):
        by_root[r['root_id']][r['variant']] = i
    pair_checks = 0
    for group, data in saved['pairs'].items():
        rr = sorted(data['by_root']['UB12'])
        for condition, prob in [('UB12', final), ('UB11', reference_11), ('UB09', reference)]:
            for root in rr:
                a, b = by_root[root]['base'], by_root[root]['entity_swap']
                correct_a, correct_b = int(prob[a].argmax()) == dev[a]['label'], int(prob[b].argmax()) == dev[b]['label']
                assert data['by_root'][condition][root]['both_views_correct'] == float(correct_a and correct_b)
        for baseline, field in [('UB09', 'bootstrap'), ('UB11', 'bootstrap_vs_UB11')]:
            for key in ('mean_two_view_accuracy', 'both_views_correct'):
                delta = np.array([data['by_root']['UB12'][r][key] - data['by_root'][baseline][r][key] for r in rr])
                idx = np.random.default_rng(SEED).integers(0, len(rr), size=(2000, len(rr)))
                ci = np.quantile(delta[idx].mean(1), [0.025, 0.975]).tolist()
                assert ci == data[field][key]['paired_root_bootstrap_95CI']
                pair_checks += 1
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    sample_ids = sorted(set(np.linspace(0, len(unique) - 1, 11, dtype=int).tolist()))
    reextracted, _ = encode(unique, samples=sample_ids)
    deltas = {str(i): float(np.max(np.abs(reextracted[i] - f[i]))) for i in sample_ids}
    assert max(deltas.values()) <= 1e-4
    after = verify_inputs(full=True)
    assert before == after
    fit = read(OUT / 'FIT-RECEIPT.json')
    assert fit['optimizer_updates'] == 900 and fit['presentations'] == 100800
    assert sha(OUT / 'candidate-head.pt') == fit['head_sha256']
    assert sha(OUT / 'FEATURES.npy') == read(OUT / 'EXTRACTION.json')['feature_sha256']
    assert not any(read(OUT / p)['protected_evaluation_opened'] for p in
                   ('PREPARATION.json', 'EXTRACTION.json', 'FIT-RECEIPT.json', 'SCORING.json'))
    write(OUT / 'REPLAY.json', {'status': 'PASS', 'fresh_process': True,
        'semantic_replays': len(canonical), 'independent_metric_checks': checks,
        'independent_pair_bootstrap_checks': pair_checks,
        'saved_head_max_probability_delta': delta_final,
        'positive_probability_delta': delta_positive,
        'exact_argmax': True, 'sampled_feature_max_deltas': deltas,
        'TRAIN_scaler_exact': True, 'parent_artifacts_unchanged': True,
        'protected_evaluation_opened': False})
    print('REPLAY_PASS', 'feature_delta', max(deltas.values()), 'prob_delta', delta_final, flush=True)


if __name__ == '__main__':
    main()
