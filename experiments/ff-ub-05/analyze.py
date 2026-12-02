import numpy as np

from common import *


CONTRASTS = {
    'observation_given_original_question': ('PO', 'OO'),
    'observation_given_paraphrase_question': ('PP', 'OP'),
    'question_given_original_observation': ('OP', 'OO'),
    'question_given_paraphrase_observation': ('PP', 'PO'),
    'interaction_question_effect_at_paraphrase_observation_minus_original_observation': ('PP-PO', 'OP-OO'),
}


def bootstrap_interval(per_unit, sampled):
    point = float(per_unit.mean())
    draws = per_unit[sampled].mean(axis=1)
    lo, hi = np.quantile(draws, [0.025, 0.975])
    return {'estimate': point, 'paired_root_bootstrap_95CI': [float(lo), float(hi)]}


def contrast_values(correct, probs, sampled):
    result = {}
    per_cell = {cell: correct[i].astype(np.float64) for i, cell in enumerate(CELLS)}
    per_prob = {cell: probs[i].astype(np.float64) for i, cell in enumerate(CELLS)}
    simple = {
        'observation_given_original_question': per_cell['PO'] - per_cell['OO'],
        'observation_given_paraphrase_question': per_cell['PP'] - per_cell['OP'],
        'question_given_original_observation': per_cell['OP'] - per_cell['OO'],
        'question_given_paraphrase_observation': per_cell['PP'] - per_cell['PO'],
        'interaction_question_effect_at_paraphrase_observation_minus_original_observation':
            (per_cell['PP'] - per_cell['PO']) - (per_cell['OP'] - per_cell['OO']),
    }
    true_probability = {
        'observation_given_original_question': per_prob['PO'][:, 0] - per_prob['OO'][:, 0],
        'observation_given_paraphrase_question': per_prob['PP'][:, 0] - per_prob['OP'][:, 0],
        'question_given_original_observation': per_prob['OP'][:, 0] - per_prob['OO'][:, 0],
        'question_given_paraphrase_observation': per_prob['PP'][:, 0] - per_prob['PO'][:, 0],
        'interaction_question_effect_at_paraphrase_observation_minus_original_observation':
            (per_prob['PP'][:, 0] - per_prob['PO'][:, 0]) - (per_prob['OP'][:, 0] - per_prob['OO'][:, 0]),
    }
    for name, units in simple.items():
        result[name] = bootstrap_interval(units, sampled)
        result[name]['mean_TRUE_probability_contrast'] = float(true_probability[name].mean())
    return result


def transitions(predictions, labels, before_i, after_i):
    before = predictions[before_i]
    after = predictions[after_i]
    before_correct = before == labels
    after_correct = after == labels
    return {
        'pairs': int(len(labels)),
        'prediction_changed': int((before != after).sum()),
        'prediction_unchanged': int((before == after).sum()),
        'both_correct': int((before_correct & after_correct).sum()),
        'improved_wrong_to_correct': int((~before_correct & after_correct).sum()),
        'regressed_correct_to_wrong': int((before_correct & ~after_correct).sum()),
        'both_wrong': int((~before_correct & ~after_correct).sum()),
    }


def build_result():
    examples = list(rows(OUT / 'CASES.jsonl'))
    pairing = read(OUT / 'PAIRING.json')
    labels = np.asarray([pair['label'] for pair in pairing], dtype=np.int64)
    assert len(examples) == 4 * len(pairing) == 1224
    assert [examples[i * 306]['variant'] for i in range(4)] == CELLS
    primary = np.load(OUT / 'UB02-probabilities.npy')
    secondary = np.load(OUT / 'UB04-probabilities.npy')
    assert primary.shape == secondary.shape == (4, 306, 3)
    assert np.isfinite(primary).all() and np.isfinite(secondary).all()
    sampled = np.random.default_rng(SEED).integers(0, len(pairing), size=(2000, len(pairing)))
    fit = frozen('fit', BASE)
    result = {
        'identity': 'FF-UB-05',
        'scope': 'exploratory DEV crossover; existing 306 families; no new generalization claim or threshold',
        'paired_unit': 'family_id; one exact semantic case per family',
        'unique_paired_units': len({pair['family_id'] for pair in pairing}),
        'unique_root_ids': len({pair['root_id'] for pair in pairing}),
        'resampling': {'method': 'paired percentile bootstrap over family IDs', 'replicates': 2000,
                       'seed': SEED, 'units_per_resample': len(pairing)},
        'label_order': LABELS,
        'heads': {},
    }
    root_rows = []
    prediction_rows = [None] * len(examples)
    errors = []
    for head_name, probabilities in (('UB02', primary), ('UB04', secondary)):
        predicted = probabilities.argmax(axis=2)
        correct = predicted == labels[None, :]
        head_result = {'cells': {}, 'accuracy_contrasts': contrast_values(correct, probabilities, sampled),
                       'paired_transitions': {}}
        for cell_i, cell in enumerate(CELLS):
            metrics = fit.metrics(labels, predicted[cell_i])
            head_result['cells'][cell] = metrics
        transitions_by_name = {
            'observation_original_question_OO_to_PO': (0, 2),
            'observation_paraphrase_question_OP_to_PP': (1, 3),
            'question_original_observation_OO_to_OP': (0, 1),
            'question_paraphrase_observation_PO_to_PP': (2, 3),
        }
        head_result['paired_transitions'] = {
            name: transitions(predicted, labels, before, after)
            for name, (before, after) in transitions_by_name.items()
        }
        result['heads'][head_name] = head_result

    for unit_i, pair in enumerate(pairing):
        diagnostic = {
            'root_id': pair['root_id'], 'family_id': pair['family_id'],
            'semantic_pair_sha256': pair['semantic_pair_sha256'],
            'label': pair['label'], 'label_name': LABELS[pair['label']], 'heads': {},
        }
        for head_name, probabilities in (('UB02', primary), ('UB04', secondary)):
            predicted = probabilities[:, unit_i].argmax(axis=1)
            cells = {}
            for cell_i, cell in enumerate(CELLS):
                case = examples[cell_i * 306 + unit_i]
                record = {
                    'prediction': int(predicted[cell_i]),
                    'prediction_name': LABELS[int(predicted[cell_i])],
                    'correct': bool(predicted[cell_i] == pair['label']),
                    'probabilities': [float(v) for v in probabilities[cell_i, unit_i]],
                }
                cells[cell] = record
                row_index = cell_i * 306 + unit_i
                if prediction_rows[row_index] is None:
                    prediction_rows[row_index] = dict(case)
                prediction_rows[row_index][head_name + '_prediction'] = record['prediction']
                prediction_rows[row_index][head_name + '_prediction_name'] = record['prediction_name']
                prediction_rows[row_index][head_name + '_probabilities'] = record['probabilities']
                if not record['correct']:
                    errors.append({'head': head_name, 'cell': cell, 'case_id': case['case_id'],
                                   'root_id': pair['root_id'], 'family_id': pair['family_id'],
                                   'label': pair['label'], 'label_name': LABELS[pair['label']],
                                   'prediction': record['prediction'],
                                   'prediction_name': record['prediction_name'],
                                   'probabilities': record['probabilities']})
            diagnostic['heads'][head_name] = cells
        root_rows.append(diagnostic)

    write(OUT / 'RESULT.json', result)
    jsonl(OUT / 'ROOT-DIAGNOSTICS.jsonl', root_rows)
    assert all(row is not None for row in prediction_rows)
    jsonl(OUT / 'PREDICTIONS.jsonl', prediction_rows)
    jsonl(OUT / 'ERRORS.jsonl', errors)
    print('ANALYSIS_COMPLETE', {
        name: {cell: {'accuracy': data['cells'][cell]['accuracy'],
                      'TRUE_recall': data['cells'][cell]['recall'][0],
                      'confusion': data['cells'][cell]['confusion']}
               for cell in CELLS}
        for name, data in result['heads'].items()
    }, flush=True)
    return result


def main():
    verify_inputs()
    build_result()


if __name__ == '__main__':
    main()
