import itertools

import numpy as np

from common import *
from compiler import compile_question


def metrics(y, p):
    y = np.asarray(y, dtype=np.int64)
    p = np.asarray(p, dtype=np.float64)
    pred = p.argmax(axis=1)
    cm = np.zeros((3, 3), dtype=np.int64)
    for truth, guess in zip(y, pred):
        cm[int(truth), int(guess)] += 1
    recalls = [float(cm[i, i] / cm[i].sum()) if cm[i].sum() else None for i in range(3)]
    correct = pred == y
    confidence = p.max(axis=1)
    return {
        'n': int(len(y)), 'accuracy': float(correct.mean()), 'confusion': cm.tolist(),
        'recall': recalls, 'TRUE_recall': recalls[0],
        'mean_confidence_correct': float(confidence[correct].mean()) if correct.any() else None,
        'mean_confidence_incorrect': float(confidence[~correct].mean()) if (~correct).any() else None,
        'confidence_correct_n': int(correct.sum()), 'confidence_incorrect_n': int((~correct).sum()),
        'mean_probability_assigned_to_target': float(p[np.arange(len(y)), y].mean()),
    }


def paired(a_pred, b_pred, a_y, b_y, rng, draws=2000):
    a_ok = np.asarray(a_pred) == np.asarray(a_y)
    b_ok = np.asarray(b_pred) == np.asarray(b_y)
    delta = b_ok.astype(np.float64) - a_ok.astype(np.float64)
    indices = rng.integers(0, len(delta), size=(draws, len(delta)))
    ci = np.percentile(delta[indices].mean(axis=1), [2.5, 97.5])
    return {
        'paired_units': int(len(delta)), 'both_correct': int(np.sum(a_ok & b_ok)),
        'both_wrong': int(np.sum(~a_ok & ~b_ok)), 'a_only_correct': int(np.sum(a_ok & ~b_ok)),
        'b_only_correct': int(np.sum(~a_ok & b_ok)),
        'prediction_agreement': float(np.mean(np.asarray(a_pred) == np.asarray(b_pred))),
        'accuracy_delta_b_minus_a': float(delta.mean()),
        'paired_bootstrap_95_ci': [float(ci[0]), float(ci[1])],
    }


def main():
    verify_inputs(full=False)
    fit = frozen('fit', BASE)
    cases = list(rows(OUT / 'CASES.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    compiled = np.load(OUT / 'COMPILED-probabilities.npy')
    native = np.load(OUT / 'NATIVE-probabilities.npy')
    positive = np.load(OUT / 'positive-probabilities.npy')
    assert len(cases) == 1836 and len(pairing) == 306
    assert compiled.shape == native.shape == (1836, 3) and positive.shape == (1530, 3)
    by_key = {(case['variant'], case['root_id']): i for i, case in enumerate(cases)}
    assert len(by_key) == 1836
    roots = [r['root_id'] for r in pairing]
    families = [r['family_id'] for r in pairing]
    assert len(set(roots)) == len(set(families)) == 306
    labels = np.asarray([int(c['target_label']) for c in cases], dtype=np.int64)
    compiled_pred = compiled.argmax(axis=1)
    native_pred = native.argmax(axis=1)
    rng = np.random.default_rng(SEED)

    summary = {'identity': 'FF-UB-07', 'exploratory_DEV_only': True,
               'variants': list(VARIANTS), 'paired_bootstrap_unit': 'root_id, one unique family per root',
               'paired_units': 306, 'bootstrap_draws': 2000, 'bootstrap_seed': SEED,
               'heads': {'UB02': {'compiled': {}, 'native': {}}}}
    pred_rows, error_rows = [], []
    case_position = {case['case_id']: i for i, case in enumerate(cases)}
    for system, probs, predictions in (('compiled', compiled, compiled_pred), ('native', native, native_pred)):
        target = summary['heads']['UB02'][system]
        for variant in VARIANTS:
            indices = [i for i, c in enumerate(cases) if c['variant'] == variant]
            y = labels[indices]
            target[variant] = metrics(y, probs[indices])
            by_predicate = {}
            for predicate in ('AT', 'HOLDS', 'STATE'):
                sub = [i for i in indices if cases[i]['predicate'] == predicate]
                by_predicate[predicate] = metrics(labels[sub], probs[sub])
            target[variant]['by_predicate'] = by_predicate
        target['all_views_pooled'] = metrics(labels, probs)
    for i, case in enumerate(cases):
        for system, probs, predictions in (('compiled', compiled, compiled_pred), ('native', native, native_pred)):
            prediction = int(predictions[i]); target = int(labels[i]); correct = prediction == target
            record = {'system': system, 'case_id': case['case_id'], 'root_id': case['root_id'],
                      'family_id': case['family_id'], 'variant': case['variant'],
                      'predicate': case['predicate'], 'target_label': target,
                      'prediction': prediction, 'correct': bool(correct),
                      'confidence': float(probs[i].max()), 'probabilities': [float(x) for x in probs[i]],
                      'operator_id': case['operator_id'], 'question': case['native_question'],
                      'compiled_question': case['compiled_question'], 'operator_trace': case['operator_trace'],
                      'native_question_sha256': case['native_question_sha256'],
                      'compiled_text_sha256': case['compiled_text_sha256']}
            pred_rows.append(record)
            if not correct:
                error_rows.append(record)

    per_variant_pair = {}
    for variant in VARIANTS:
        indexes = [by_key[(variant, root)] for root in roots]
        per_variant_pair[variant] = paired(native_pred[indexes], compiled_pred[indexes],
                                            labels[indexes], labels[indexes], rng)
    family_delta = []
    for root in roots:
        indices = [by_key[(variant, root)] for variant in VARIANTS]
        family_delta.append(float(np.mean((compiled_pred[indices] == labels[indices]).astype(float) -
                                          (native_pred[indices] == labels[indices]).astype(float))))
    family_delta = np.asarray(family_delta)
    bootstrap_indices = rng.integers(0, len(roots), size=(2000, len(roots)))
    family_ci = np.percentile(family_delta[bootstrap_indices].mean(axis=1), [2.5, 97.5])
    overall_pair = {
        'paired_roots': 306, 'unique_families': len(set(families)),
        'accuracy_delta_compiled_minus_native_mean_across_six_views': float(family_delta.mean()),
        'paired_bootstrap_95_ci': [float(family_ci[0]), float(family_ci[1])],
        'bootstrap_draws': 2000, 'bootstrap_seed': SEED,
        'per_variant': per_variant_pair,
    }

    # Negated view is the same proposition and observation with opposite question polarity.
    negation = {'paired_roots': 306, 'known_roots': 0, 'unknown_roots': 0,
                'compiled_probability_permutation_exact': True, 'compiled_prediction_permutation_exact': True,
                'systems': {}}
    for system, probs, predictions in (('compiled', compiled, compiled_pred), ('native', native, native_pred)):
        same_text_pairs = 0; both_correct_known = 0; unknown_stable = 0; unknown_both_unknown = 0
        known_complement = 0; pair_count_known = 0
        for root in roots:
            a = by_key[('base', root)]; b = by_key[('negated', root)]
            ca, cb = cases[a], cases[b]
            assert ca['compiled_question'] == cb['compiled_question']
            assert ca['observation_text'] == cb['observation_text']
            assert ca['negative'] != cb['negative']
            if system == 'compiled':
                assert np.array_equal(probs[b], probs[a, (1, 0, 2)])
                assert predictions[b] == int([1, 0, 2][int(predictions[a])])
            if int(labels[a]) == 2:
                assert int(labels[b]) == 2
                unknown_stable += int(predictions[a] == predictions[b])
                unknown_both_unknown += int(predictions[a] == predictions[b] == 2)
            else:
                assert int(labels[b]) == 1 - int(labels[a])
                pair_count_known += 1
                known_complement += int(int(predictions[b]) == 1 - int(predictions[a]))
                both_correct_known += int(predictions[a] == labels[a] and predictions[b] == labels[b])
            same_text_pairs += 1
        negation['known_roots'] = pair_count_known
        negation['unknown_roots'] = 306 - pair_count_known
        negation['systems'][system] = {
            'same_positive_text_pairs': same_text_pairs,
            'known_exact_TRUE_FALSE_prediction_complement': known_complement,
            'known_both_correct': both_correct_known,
            'UNKNOWN_prediction_stability': unknown_stable,
            'UNKNOWN_both_predicted_UNKNOWN': unknown_both_unknown,
        }

    # Entity substitution changes one binding. Compare both label changes and errors by predicate.
    entity = {'paired_roots': 306, 'target_transition_counts': {}, 'systems': {}}
    target_transitions = {}
    entity_rows = []
    for root in roots:
        a = by_key[('base', root)]; b = by_key[('entity_swap', root)]
        ca, cb = cases[a], cases[b]
        assert ca['predicate'] == cb['predicate']
        key = f'{ca["predicate"]}:{int(labels[a])}->{int(labels[b])}'
        target_transitions[key] = target_transitions.get(key, 0) + 1
        entity_rows.append({'root_id': root, 'family_id': ca['family_id'], 'predicate': ca['predicate'],
                            'base_target': int(labels[a]), 'entity_swap_target': int(labels[b]),
                            'base_question': ca['native_question'], 'entity_swap_question': cb['native_question'],
                            'base_compiled_prediction': int(compiled_pred[a]),
                            'entity_swap_compiled_prediction': int(compiled_pred[b]),
                            'base_native_prediction': int(native_pred[a]),
                            'entity_swap_native_prediction': int(native_pred[b]),
                            'base_compiled_correct': bool(compiled_pred[a] == labels[a]),
                            'entity_swap_compiled_correct': bool(compiled_pred[b] == labels[b]),
                            'base_native_correct': bool(native_pred[a] == labels[a]),
                            'entity_swap_native_correct': bool(native_pred[b] == labels[b])})
    entity['target_transition_counts'] = target_transitions
    changed_roots = [root for root in roots
                     if labels[by_key[('base', root)]] != labels[by_key[('entity_swap', root)]]]
    assert len(changed_roots) == 204, len(changed_roots)
    entity['truth_changing_subset'] = {'paired_roots': len(changed_roots), 'systems': {}}
    for system, predictions in (('compiled', compiled_pred), ('native', native_pred)):
        systems = {}
        for predicate in ('AT', 'HOLDS', 'STATE'):
            indexes_a = [by_key[('base', root)] for root in roots if cases[by_key[('base', root)]]['predicate'] == predicate]
            indexes_b = [by_key[('entity_swap', root)] for root in roots if cases[by_key[('base', root)]]['predicate'] == predicate]
            systems[predicate] = paired(predictions[indexes_a], predictions[indexes_b],
                                        labels[indexes_a], labels[indexes_b], rng)
            errors = []
            for root in roots:
                ia, ib = by_key[('base', root)], by_key[('entity_swap', root)]
                if cases[ia]['predicate'] == predicate and predictions[ib] != labels[ib]:
                    errors.append({'root_id': root, 'target': int(labels[ib]), 'prediction': int(predictions[ib])})
            systems[predicate]['entity_swap_errors_by_target_prediction'] = {
                f'{x["target"]}->{x["prediction"]}': sum(y['target'] == x['target'] and y['prediction'] == x['prediction'] for y in errors)
                for x in errors}
        entity['systems'][system] = systems
        changed = {}
        for predicate in ('AT', 'HOLDS', 'STATE'):
            subset = [root for root in changed_roots
                      if cases[by_key[('base', root)]]['predicate'] == predicate]
            a = [by_key[('base', root)] for root in subset]
            b = [by_key[('entity_swap', root)] for root in subset]
            result = paired(predictions[a], predictions[b], labels[a], labels[b], rng)
            result['prediction_unchanged'] = int(np.sum(predictions[a] == predictions[b]))
            result['prediction_changed'] = int(len(a) - result['prediction_unchanged'])
            changed[predicate] = result
        a = [by_key[('base', root)] for root in changed_roots]
        b = [by_key[('entity_swap', root)] for root in changed_roots]
        total = paired(predictions[a], predictions[b], labels[a], labels[b], rng)
        total['prediction_unchanged'] = int(np.sum(predictions[a] == predictions[b]))
        total['prediction_changed'] = int(len(a) - total['prediction_unchanged'])
        entity['truth_changing_subset']['systems'][system] = {'all_predicates': total, 'by_predicate': changed}
    entity['systems']['label_interpretation'] = '0 TRUE, 1 FALSE, 2 UNKNOWN; transitions include FALSE/UNKNOWN changes'

    jsonl(OUT / 'PREDICTIONS.jsonl', pred_rows)
    jsonl(OUT / 'ERRORS.jsonl', error_rows)
    jsonl(OUT / 'ENTITY-SWAP-DIAGNOSTICS.jsonl', entity_rows)
    root_records = []
    for root in roots:
        items = {}
        for variant in VARIANTS:
            i = by_key[(variant, root)]
            items[variant] = {'case_id': cases[i]['case_id'], 'family_id': cases[i]['family_id'],
                              'predicate': cases[i]['predicate'], 'label': int(labels[i]),
                              'compiled_prediction': int(compiled_pred[i]), 'native_prediction': int(native_pred[i]),
                              'compiled_correct': bool(compiled_pred[i] == labels[i]),
                              'native_correct': bool(native_pred[i] == labels[i]),
                              'operator_id': cases[i]['operator_id'],
                              'compiled_probability': [float(x) for x in compiled[i]],
                              'native_probability': [float(x) for x in native[i]]}
        root_records.append({'root_id': root, 'family_id': items['base']['family_id'], 'views': items})
    jsonl(OUT / 'ROOT-DIAGNOSTICS.jsonl', root_records)
    write(OUT / 'METRICS.json', summary)
    write(OUT / 'PAIRED-DIAGNOSTICS.json', {
        'identity': 'FF-UB-07', 'paired_units': 306, 'unique_root_ids': 306,
        'unique_family_ids': 306, 'bootstrap_unit': 'whole root/family; descriptive only',
        'paired_compiled_vs_native': overall_pair, 'base_vs_negated': negation,
        'base_vs_entity_swap': entity,
        'mechanical_logic_scope': 'compiled negation consistency is guaranteed by fixed output permutation and is not acquired model capability',
    })
    print('ANALYSIS_COMPLETE', len(pred_rows), 'prediction rows', len(error_rows), 'errors', flush=True)


if __name__ == '__main__':
    main()
