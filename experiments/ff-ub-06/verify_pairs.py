import itertools

import numpy as np

from common import *


def ci(values, rng):
    values = np.asarray(values, dtype=np.float64)
    sampled = rng.integers(0, len(values), size=(2000, len(values)))
    return [float(x) for x in np.percentile(values[sampled].mean(1), [2.5, 97.5])]


def pair_summary(a_pred, b_pred, a_true, b_true, rng):
    a_ok, b_ok = a_pred == a_true, b_pred == b_true
    delta = b_ok.astype(np.float64) - a_ok.astype(np.float64)
    return {
        'paired_units': len(a_pred), 'unique_family_ids': 306,
        'prediction_agreement': float(np.mean(a_pred == b_pred)),
        'both_correct': int(np.sum(a_ok & b_ok)), 'both_wrong': int(np.sum(~a_ok & ~b_ok)),
        'a_only_correct': int(np.sum(a_ok & ~b_ok)), 'b_only_correct': int(np.sum(~a_ok & b_ok)),
        'accuracy_delta_b_minus_a': float(delta.mean()),
        'paired_bootstrap_95_ci': ci(delta, rng),
    }


def assert_close(actual, expected, path, checks):
    if isinstance(expected, float):
        assert abs(float(actual) - expected) < 1e-12, (path, actual, expected)
    else:
        assert actual == expected, (path, actual, expected)
    checks.append(path)


def main():
    cases = list(rows(OUT / 'CASES.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    saved = read(OUT / 'PAIRED-DIAGNOSTICS.json')
    predictions = list(rows(OUT / 'PREDICTIONS.jsonl'))
    case_by_key = {(row['condition'], row['family_id']): row for row in cases}
    family_ids = [item['family_id'] for item in pairing]
    assert len(case_by_key) == 1836 and len(set(family_ids)) == 306
    pred_by_key = {(row['head'], row['condition'], row['family_id']): row for row in predictions}
    assert len(pred_by_key) == 3672
    preds, targets = {}, {}
    for head in ('UB02', 'UB04'):
        for condition in CONDITIONS:
            preds[(head, condition)] = np.asarray([
                pred_by_key[(head, condition, family)]['prediction'] for family in family_ids], dtype=np.int64)
            targets[(condition)] = np.asarray([
                case_by_key[(condition, family)]['target_label'] for family in family_ids], dtype=np.int64)
    rng = np.random.default_rng(SEED)
    checks = []
    direct_names = [('outer_P', 'D_P', 'E_P_TRUE'), ('outer_NOTP', 'D_NOTP', 'E_NOTP_TRUE')]
    for head in ('UB02', 'UB04'):
        head_saved = saved['heads'][head]
        for group, conditions in (('P', ['D_P', 'E_P_TRUE', 'E_NOTP_FALSE']),
                                  ('NOT_P', ['D_NOTP', 'E_P_FALSE', 'E_NOTP_TRUE'])):
            for a, b in itertools.combinations(conditions, 2):
                actual = pair_summary(preds[(head, a)], preds[(head, b)], targets[a], targets[b], rng)
                stored = head_saved['equivalent_question_pairs'][f'{group}:{a}__{b}']
                for key, value in actual.items():
                    assert_close(stored[key], value, f'{head}/equivalent/{group}/{a}/{b}/{key}', checks)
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
        computed = {}
        for name, a, b in factorial:
            actual = pair_summary(preds[(head, a)], preds[(head, b)], targets[a], targets[b], rng)
            computed[name] = (actual, a, b)
            stored = head_saved['factorial_accuracy_contrasts'][name]
            for key, value in actual.items():
                assert_close(stored[key], value, f'{head}/factorial/{name}/{key}', checks)
            assert_close(stored['a'], a, f'{head}/factorial/{name}/a', checks)
            assert_close(stored['b'], b, f'{head}/factorial/{name}/b', checks)
        p_true = (preds[(head, 'E_P_TRUE')] == targets['E_P_TRUE']).astype(float)
        p_false = (preds[(head, 'E_P_FALSE')] == targets['E_P_FALSE']).astype(float)
        n_true = (preds[(head, 'E_NOTP_TRUE')] == targets['E_NOTP_TRUE']).astype(float)
        n_false = (preds[(head, 'E_NOTP_FALSE')] == targets['E_NOTP_FALSE']).astype(float)
        interaction = (n_true - n_false) - (p_true - p_false)
        interaction_summary = {'mean': float(interaction.mean()), 'paired_bootstrap_95_ci': ci(interaction, rng)}
        stored_interaction = head_saved['factorial_accuracy_contrasts']['interaction_difference_in_differences']
        for key, value in interaction_summary.items():
            if key == 'paired_bootstrap_95_ci':
                assert np.allclose(stored_interaction[key], value, atol=1e-12, rtol=0)
                checks.append(f'{head}/interaction/{key}')
            else:
                assert_close(stored_interaction[key], value, f'{head}/interaction/{key}', checks)

    p_label = np.asarray([row['p_label'] for row in pairing], dtype=np.int64)
    known, unknown = p_label != 2, p_label == 2
    truth_checks = {}
    for head in ('UB02', 'UB04'):
        truth_checks[head] = {}
        for a, b in (('D_P', 'D_NOTP'), ('E_P_TRUE', 'E_P_FALSE'), ('E_NOTP_TRUE', 'E_NOTP_FALSE')):
            pa, pb = preds[(head, a)], preds[(head, b)]
            ya, yb = targets[a], targets[b]
            exact = (pa[known] <= 1) & (pb[known] <= 1) & (pb[known] == 1 - pa[known])
            both = (pa[known] == ya[known]) & (pb[known] == yb[known])
            stable = pa[unknown] == pb[unknown]
            entry = {
                'known_truth_pairs': int(known.sum()),
                'known_target_labels_are_opposites': bool(np.all(yb[known] == 1 - ya[known])),
                'known_exact_TF_prediction_complement': int(exact.sum()),
                'known_both_correct': int(both.sum()),
                'unknown_pairs': int(unknown.sum()),
                'unknown_targets_stay_UNKNOWN': bool(np.all(ya[unknown] == 2) and np.all(yb[unknown] == 2)),
                'unknown_prediction_stability': int(stable.sum()),
                'unknown_both_predicted_UNKNOWN': int(np.sum((pa[unknown] == 2) & (pb[unknown] == 2))),
                'unknown_both_correct': int(np.sum((pa[unknown] == 2) & (pb[unknown] == 2))),
            }
            stored = saved['heads'][head]['truth_changing_pairs'][f'{a}__{b}']
            for key, value in entry.items():
                assert_close(stored[key], value, f'{head}/truth/{a}/{b}/{key}', checks)
            truth_checks[head][f'{a}__{b}'] = entry
    wrapper = {}
    for head in ('UB02', 'UB04'):
        wrapper[head] = {}
        for name, a, b in direct_names:
            wrapper[head][name] = head_saved = saved['heads'][head]['factorial_accuracy_contrasts'][
                'direct_vs_embedded_P_core_true' if name == 'outer_P' else 'direct_vs_embedded_NOTP']
            wrapper[head][name] = {'a': a, 'b': b,
                                   'accuracy_delta_b_minus_a': head_saved['accuracy_delta_b_minus_a'],
                                   'paired_bootstrap_95_ci': head_saved['paired_bootstrap_95_ci'],
                                   'a_only_correct': head_saved['a_only_correct'],
                                   'b_only_correct': head_saved['b_only_correct']}
    write(OUT / 'PAIRED-REPLAY.json', {
        'identity': 'FF-UB-06', 'status': 'PASS', 'fresh_process': True,
        'source': 'saved 3,672 predictions and 1,836 semantic case rows',
        'paired_summary_fields_replayed': len(checks),
        'all_pair_bootstrap_intervals_recomputed': True,
        'known_flip_and_unknown_invariance_replayed': truth_checks,
        'direct_to_embedded_primary_contrasts': wrapper,
        'unique_family_units': 306,
        'bootstrap_draws': 2000, 'bootstrap_seed': SEED,
        'protected_evaluation_opened': False, 'training_or_calibration': False,
    })
    print('PAIRED_REPLAY_PASS', len(checks), 'summary fields; wrapper contrasts', wrapper, flush=True)


if __name__ == '__main__':
    main()
