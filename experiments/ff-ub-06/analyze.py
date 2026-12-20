import itertools

import numpy as np

from common import *


def bootstrap_ci(values, rng, draws=2000):
    values = np.asarray(values, dtype=np.float64)
    assert values.ndim == 1 and len(values) == 306
    samples = rng.integers(0, len(values), size=(draws, len(values)))
    means = values[samples].mean(axis=1)
    low, high = np.percentile(means, [2.5, 97.5])
    return [float(low), float(high)]


def pair_summary(a_pred, b_pred, a_true, b_true, family_ids, rng):
    a_ok = a_pred == a_true
    b_ok = b_pred == b_true
    difference = b_ok.astype(np.float64) - a_ok.astype(np.float64)
    return {
        'paired_units': len(family_ids), 'unique_family_ids': len(set(family_ids)),
        'prediction_agreement': float(np.mean(a_pred == b_pred)),
        'both_correct': int(np.sum(a_ok & b_ok)), 'both_wrong': int(np.sum(~a_ok & ~b_ok)),
        'a_only_correct': int(np.sum(a_ok & ~b_ok)), 'b_only_correct': int(np.sum(~a_ok & b_ok)),
        'accuracy_delta_b_minus_a': float(difference.mean()),
        'paired_bootstrap_95_ci': bootstrap_ci(difference, rng),
    }


def main():
    verify_quick_inputs()
    fit = frozen('fit', BASE)
    cases = list(rows(OUT / 'CASES.jsonl'))
    features = np.load(OUT / 'features.npy', mmap_mode='r')
    probabilities = {
        'UB02': np.load(OUT / 'UB02-probabilities.npy'),
        'UB04': np.load(OUT / 'UB04-probabilities.npy'),
    }
    assert len(cases) == 1836 and features.shape == (6, 306, 768)
    assert all(p.shape == (6, 306, 3) and np.isfinite(p).all() for p in probabilities.values())
    case_by_key = {(row['condition'], row['family_id']): row for row in cases}
    assert len(case_by_key) == len(cases)
    pairing = read(OUT / 'PAIRING.json')
    family_ids = [item['family_id'] for item in pairing]
    root_ids = [item['root_id'] for item in pairing]
    assert len(set(family_ids)) == len(family_ids) == 306
    assert len(set(root_ids)) == 306
    position = {family: i for i, family in enumerate(family_ids)}
    ci = {condition: i for i, condition in enumerate(CONDITIONS)}
    labels = np.empty((6, 306), dtype=np.int64)
    preds = {}
    conf = {}
    pred_rows, error_rows = [], []
    metrics = {'identity': 'FF-UB-06', 'exploratory_DEV_only': True,
               'paired_bootstrap_unit': 'unique family_id; each family maps to one root_id',
               'paired_units': 306, 'bootstrap_draws': 2000, 'bootstrap_seed': SEED,
               'condition_semantics': {
                   'D_P': 'direct positive proposition P', 'D_NOTP': 'direct negative proposition not-P',
                   'E_P_TRUE': 'embedded P with outer true', 'E_P_FALSE': 'embedded P with outer false',
                   'E_NOTP_TRUE': 'embedded not-P with outer true', 'E_NOTP_FALSE': 'embedded not-P with outer false'},
               'heads': {}}
    for condition in CONDITIONS:
        for family in family_ids:
            labels[ci[condition], position[family]] = case_by_key[(condition, family)]['target_label']
    for head, prob in probabilities.items():
        head_result = {}
        for condition in CONDITIONS:
            i = ci[condition]
            y = labels[i]
            p = prob[i]
            pred = p.argmax(axis=1)
            confidence = p.max(axis=1)
            correct = pred == y
            preds[(head, condition)] = pred
            conf[(head, condition)] = confidence
            report = fit.metrics(y, pred)
            report.update({
                'condition': condition,
                'TRUE_recall': float(report['recall'][0]),
                'mean_confidence_correct': float(confidence[correct].mean()) if correct.any() else None,
                'mean_confidence_incorrect': float(confidence[~correct].mean()) if (~correct).any() else None,
                'mean_probability_assigned_to_target': float(p[np.arange(len(y)), y].mean()),
                'confidence_correct_n': int(correct.sum()),
                'confidence_incorrect_n': int((~correct).sum()),
            })
            head_result[condition] = report
            for j, family in enumerate(family_ids):
                case = case_by_key[(condition, family)]
                record = {
                    'head': head, 'condition': condition, 'case_id': case['case_id'],
                    'root_id': case['root_id'], 'family_id': family,
                    'p_label': case['p_label'], 'target_label': int(y[j]),
                    'prediction': int(pred[j]), 'correct': bool(correct[j]),
                    'confidence': float(confidence[j]), 'probabilities': [float(x) for x in p[j]],
                    'equivalent_class': case['equivalent_class'],
                    'wrapper': case['wrapper'], 'inner_negation': case['inner_negation'],
                    'outer_truth': case['outer_truth'],
                    'question_sha256': bytes_sha(case['question'].encode('utf-8')),
                    'public_observation_sha256': case['public_observation_sha256'],
                }
                pred_rows.append(record)
                if not correct[j]:
                    error_rows.append(record)
        metrics['heads'][head] = head_result

    rng = np.random.default_rng(SEED)
    equivalent_groups = {
        'P': ['D_P', 'E_P_TRUE', 'E_NOTP_FALSE'],
        'NOT_P': ['D_NOTP', 'E_P_FALSE', 'E_NOTP_TRUE'],
    }
    paired = {'identity': 'FF-UB-06', 'paired_units': 306, 'unique_family_ids': len(set(family_ids)),
              'unique_root_ids': len(set(root_ids)), 'bootstrap_draws': 2000,
              'bootstrap_unit': 'resampled whole family; descriptive exploratory intervals only', 'heads': {}}
    root_records = []
    for head in probabilities:
        hdiag = {'equivalent_question_pairs': {}, 'equivalent_question_trios': {},
                 'truth_changing_pairs': {}, 'factorial_accuracy_contrasts': {}}
        for group, conditions in equivalent_groups.items():
            for a, b in itertools.combinations(conditions, 2):
                hdiag['equivalent_question_pairs'][f'{group}:{a}__{b}'] = pair_summary(
                    preds[(head, a)], preds[(head, b)], labels[ci[a]], labels[ci[b]], family_ids, rng)
            a, b, c = conditions
            pa, pb, pc = (preds[(head, x)] for x in conditions)
            ya, yb, yc = (labels[ci[x]] for x in conditions)
            hdiag['equivalent_question_trios'][group] = {
                'paired_units': 306, 'all_predictions_agree': int(np.sum((pa == pb) & (pb == pc))),
                'all_three_correct': int(np.sum((pa == ya) & (pb == yb) & (pc == yc))),
                'all_three_wrong': int(np.sum((pa != ya) & (pb != yb) & (pc != yc))),
                'at_least_one_prediction_differs': int(np.sum((pa != pb) | (pb != pc))),
            }

        truth_pairs = [('D_P', 'D_NOTP'), ('E_P_TRUE', 'E_P_FALSE'), ('E_NOTP_TRUE', 'E_NOTP_FALSE')]
        p_labels = np.asarray([item['p_label'] for item in pairing], dtype=np.int64)
        known = p_labels != 2
        unknown = p_labels == 2
        for a, b in truth_pairs:
            pa, pb = preds[(head, a)], preds[(head, b)]
            ya, yb = labels[ci[a]], labels[ci[b]]
            known_correct = (pa[known] == ya[known]) & (pb[known] == yb[known])
            exact_complement = (pa[known] <= 1) & (pb[known] <= 1) & (pb[known] == 1 - pa[known])
            unknown_stable = pa[unknown] == pb[unknown]
            hdiag['truth_changing_pairs'][f'{a}__{b}'] = {
                'known_truth_pairs': int(known.sum()),
                'known_target_labels_are_opposites': bool(np.all(yb[known] == 1 - ya[known])),
                'known_exact_TF_prediction_complement': int(exact_complement.sum()),
                'known_both_correct': int(known_correct.sum()),
                'unknown_pairs': int(unknown.sum()),
                'unknown_targets_stay_UNKNOWN': bool(np.all(ya[unknown] == 2) and np.all(yb[unknown] == 2)),
                'unknown_prediction_stability': int(unknown_stable.sum()),
                'unknown_both_predicted_UNKNOWN': int(np.sum((pa[unknown] == 2) & (pb[unknown] == 2))),
                'unknown_both_correct': int(np.sum((pa[unknown] == 2) & (pb[unknown] == 2))),
            }

        factorial = [
            ('outer_P', 'E_P_FALSE', 'E_P_TRUE'),
            ('outer_NOTP', 'E_NOTP_FALSE', 'E_NOTP_TRUE'),
            ('inner_outer_true', 'E_P_TRUE', 'E_NOTP_TRUE'),
            ('inner_outer_false', 'E_P_FALSE', 'E_NOTP_FALSE'),
            ('direct_vs_embedded_P_core_true', 'D_P', 'E_P_TRUE'),
            ('direct_vs_embedded_NOTP', 'D_NOTP', 'E_NOTP_TRUE'),
            ('equivalent_P_alternative_wrapper', 'D_P', 'E_NOTP_FALSE'),
            ('equivalent_NOTP_alternative_wrapper', 'D_NOTP', 'E_P_FALSE'),
        ]
        for name, a, b in factorial:
            summary = pair_summary(preds[(head, a)], preds[(head, b)],
                                   labels[ci[a]], labels[ci[b]], family_ids, rng)
            summary['a'] = a
            summary['b'] = b
            hdiag['factorial_accuracy_contrasts'][name] = summary
        e_p_true = (preds[(head, 'E_P_TRUE')] == labels[ci['E_P_TRUE']]).astype(float)
        e_p_false = (preds[(head, 'E_P_FALSE')] == labels[ci['E_P_FALSE']]).astype(float)
        e_notp_true = (preds[(head, 'E_NOTP_TRUE')] == labels[ci['E_NOTP_TRUE']]).astype(float)
        e_notp_false = (preds[(head, 'E_NOTP_FALSE')] == labels[ci['E_NOTP_FALSE']]).astype(float)
        interaction = (e_notp_true - e_notp_false) - (e_p_true - e_p_false)
        hdiag['factorial_accuracy_contrasts']['interaction_difference_in_differences'] = {
            'definition': '(E_NOTP_TRUE correct - E_NOTP_FALSE correct) - (E_P_TRUE correct - E_P_FALSE correct)',
            'paired_units': 306, 'mean': float(interaction.mean()),
            'paired_bootstrap_95_ci': bootstrap_ci(interaction, rng),
        }
        paired['heads'][head] = hdiag

        for i, family in enumerate(family_ids):
            record = {'family_id': family, 'root_id': root_ids[i], 'p_label': int(p_labels[i]), 'head': head,
                      'conditions': {}}
            for condition in CONDITIONS:
                prediction = int(preds[(head, condition)][i])
                target = int(labels[ci[condition]][i])
                record['conditions'][condition] = {
                    'target': target, 'prediction': prediction,
                    'correct': prediction == target,
                    'confidence': float(conf[(head, condition)][i]),
                }
            root_records.append(record)

    jsonl(OUT / 'PREDICTIONS.jsonl', pred_rows)
    jsonl(OUT / 'ERRORS.jsonl', error_rows)
    jsonl(OUT / 'ROOT-DIAGNOSTICS.jsonl', root_records)
    write(OUT / 'METRICS.json', metrics)
    write(OUT / 'PAIRED-DIAGNOSTICS.json', paired)
    print('ANALYSIS_COMPLETE', {h: {c: round(metrics['heads'][h][c]['accuracy'], 4)
                                   for c in CONDITIONS} for h in probabilities}, flush=True)


if __name__ == '__main__':
    main()
