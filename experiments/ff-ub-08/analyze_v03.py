from collections import defaultdict

import numpy as np

from common import *


def metric_block(rows_, probs):
    y = np.asarray([int(r['target_label']) for r in rows_], dtype=np.int64)
    pred = probs.argmax(1)
    conf = probs.max(1)
    cm = np.zeros((3, 3), dtype=np.int64)
    np.add.at(cm, (y, pred), 1)
    support = cm.sum(1)
    recall = np.divide(cm.diagonal(), support, out=np.zeros(3, dtype=float), where=support > 0)
    correct = pred == y
    return {
        'cases': int(len(y)), 'accuracy': float(correct.mean()) if len(y) else None,
        'confusion': cm.tolist(), 'support': support.tolist(), 'predicted_support': cm.sum(0).tolist(),
        'recall': {LABELS[k]: float(recall[k]) if support[k] else None for k in range(3)},
        'true_recall': float(recall[0]) if support[0] else None,
        'false_recall': float(recall[1]) if support[1] else None,
        'unknown_recall': float(recall[2]) if support[2] else None,
        'false_certainty_on_unknown': int(cm[2, :2].sum()),
        'mean_max_probability': float(conf.mean()) if len(y) else None,
        'confidence_correct': {
            'n': int(correct.sum()), 'mean': float(conf[correct].mean()) if correct.any() else None,
        },
        'confidence_incorrect': {
            'n': int((~correct).sum()), 'mean': float(conf[~correct].mean()) if (~correct).any() else None,
            'p90': float(np.quantile(conf[~correct], .9)) if (~correct).any() else None,
        },
    }


def bootstrap_delta(a, b, seed, draws=2000):
    a = np.asarray(a, dtype=np.float64); b = np.asarray(b, dtype=np.float64)
    assert a.shape == b.shape and a.ndim == 1 and len(a) > 0
    delta = b - a
    rng = np.random.default_rng(seed)
    sampled = rng.integers(0, len(a), size=(draws, len(a)))
    boot = delta[sampled].mean(1)
    return {'units': int(len(a)), 'draws': draws, 'seed': int(seed),
            'baseline_mean': float(a.mean()), 'intervention_mean': float(b.mean()),
            'delta': float(delta.mean()), 'paired_root_bootstrap_95CI': np.quantile(boot, [.025, .975]).tolist()}


def paired_root_values(by_root, condition, roots):
    accuracy, both_correct = [], []
    for root in roots:
        base = by_root[root]['base'][condition]
        swap = by_root[root]['entity_swap'][condition]
        accuracy.append((base['correct'] + swap['correct']) / 2.0)
        both_correct.append(float(base['correct'] and swap['correct']))
    return np.asarray(accuracy), np.asarray(both_correct)


def root_diagnostic(by_root, root, truth_changing, conditions):
    qbase = by_root[root]['base']; qswap = by_root[root]['entity_swap']
    entry = {'root_id': root, 'truth_changing': bool(truth_changing),
             'target_labels': {'base': qbase['REFERENCE']['label'], 'entity_swap': qswap['REFERENCE']['label']},
             'views': {}}
    for condition in conditions:
        base, swap = qbase[condition], qswap[condition]
        entry['views'][condition] = {
            'base_prediction': base['prediction'], 'entity_swap_prediction': swap['prediction'],
            'base_correct': bool(base['correct']), 'entity_swap_correct': bool(swap['correct']),
            'both_correct': bool(base['correct'] and swap['correct']),
            'predictions_unchanged': bool(base['prediction'] == swap['prediction']),
            'prediction_changed': bool(base['prediction'] != swap['prediction']),
            'truth_flip_match': bool(truth_changing and base['prediction'] != swap['prediction']
                                     and base['prediction'] == base['label'] and swap['prediction'] == swap['label']),
            'probability_max': {'base': float(base['probabilities'].max()),
                                'entity_swap': float(swap['probabilities'].max())},
        }
    return entry


def summarize_truth_pairs(by_root, roots, condition):
    both = 0; unchanged = 0; reversal_correct = 0; pairs = 0
    for root in roots:
        base = by_root[root]['base'][condition]
        swap = by_root[root]['entity_swap'][condition]
        if base['label'] == swap['label']:
            continue
        pairs += 1
        both += int(base['correct'] and swap['correct'])
        unchanged += int(base['prediction'] == swap['prediction'])
        reversal_correct += int(base['prediction'] == base['label'] and swap['prediction'] == swap['label'])
    return {'truth_changing_roots': pairs, 'both_correct': both,
            'unchanged_predictions': unchanged, 'both_predictions_match_truth_flip': reversal_correct,
            'prediction_changed': len(roots) - unchanged,
            'support_note': 'root pair has one base and one entity_swap question over the same observation'}


def main():
    verify_inputs(full=True)
    preparation = read(OUT / 'PREPARATION.json')
    assert preparation['scoring_started'] is False
    cases = list(rows(OUT / 'CASES.jsonl'))
    queries = list(rows(OUT / 'QUERY-CASES.jsonl'))
    probs = np.load(OUT / 'COMPILED-probabilities.npy')
    assert probs.shape == (len(cases), 3) and len(cases) == 612
    assert np.isfinite(probs).all() and np.allclose(probs.sum(1), 1, atol=1e-5)

    condition_rows = {condition: [] for condition in CONDITIONS}
    matched_rows = {condition: [] for condition in CONDITIONS}
    case_records = []
    lookup = {}
    by_root = defaultdict(lambda: defaultdict(dict))
    for i, case in enumerate(cases):
        p = probs[i]
        prediction = int(p.argmax())
        rec = dict(case)
        rec.update({'probabilities': [float(x) for x in p], 'prediction': prediction,
                    'prediction_name': LABELS[prediction], 'correct': prediction == int(case['target_label']),
                    'max_probability': float(p.max())})
        case_records.append(rec)
        key = (case['root_id'], case['query_view'], case['condition'])
        assert key not in lookup
        lookup[key] = rec
        by_root[case['root_id']][case['query_view']][case['condition']] = {
            'label': int(case['target_label']), 'prediction': prediction, 'correct': prediction == int(case['target_label']),
            'probabilities': p.copy(),
        }
        condition_rows[case['condition']].append((case, p))
        if case['control_eligible']:
            matched_rows[case['condition']].append((case, p))

    metrics = {'identity': 'FF-UB-08', 'label_order': list(LABELS), 'condition_metrics': {},
               'strict_matched_control_metrics': {}, 'scoring_rows': len(cases),
               'descriptive_only_existing_DEV': True, 'protected_evaluation_opened': False}
    for condition in CONDITIONS:
        all_rows = condition_rows[condition]
        metrics['condition_metrics'][condition] = {
            'all_204_query_rows': metric_block([r for r, _ in all_rows], np.stack([p for _, p in all_rows])),
            'by_query_view': {},
        }
        for view in VIEWS:
            selected = [(r, p) for r, p in all_rows if r['query_view'] == view]
            metrics['condition_metrics'][condition]['by_query_view'][view] = metric_block(
                [r for r, _ in selected], np.stack([p for _, p in selected]))
        matched = matched_rows[condition]
        metrics['strict_matched_control_metrics'][condition] = metric_block(
            [r for r, _ in matched], np.stack([p for _, p in matched]))
        metrics['strict_matched_control_metrics'][condition]['by_query_view'] = {}
        for view in VIEWS:
            selected = [(r, p) for r, p in matched if r['query_view'] == view]
            metrics['strict_matched_control_metrics'][condition]['by_query_view'][view] = metric_block(
                [r for r, _ in selected], np.stack([p for _, p in selected]))

    truth_changing = {root for root in by_root
                      if by_root[root]['base']['REFERENCE']['label'] != by_root[root]['entity_swap']['REFERENCE']['label']}
    eligible = {q['root_id'] for q in queries if q['eligibility']}
    by_q = defaultdict(dict)
    for q in queries:
        by_q[q['root_id']][q['query_view']] = q
    matched_roots = {root for root in by_q if all(by_q[root][view]['eligibility'] for view in VIEWS)}
    matched_truth_roots = matched_roots & truth_changing
    assert len(truth_changing) == 34 and len(matched_roots) == 80 and len(matched_truth_roots) == 31
    diagnostics = {}
    for label, roots in [('all_102_roots', sorted(by_root)),
                         ('truth_changing_34', sorted(truth_changing)),
                         ('strict_matched_80', sorted(matched_roots)),
                         ('strict_matched_truth_changing_31', sorted(matched_truth_roots))]:
        diagnostics[label] = {'root_units': len(roots), 'conditions': {}}
        available_conditions = CONDITIONS if label.startswith('strict_matched') else ('REFERENCE', 'SPOTLIGHT')
        for condition in available_conditions:
            av, both = paired_root_values(by_root, condition, roots)
            diagnostics[label]['conditions'][condition] = {
                'mean_two_view_accuracy_per_root': float(av.mean()),
                'both_base_and_swap_correct_roots': int(both.sum()),
                'both_correct_rate': float(both.mean()),
                'truth_pair_diagnostic': summarize_truth_pairs(by_root, roots, condition),
            }

    paired = {'root_unit': 'root_id (one family per root; base/entity_swap views remain paired)',
              'bootstrap_draws': 2000, 'seed': SEED, 'comparisons': {}}
    for label, roots in [('all_102_roots', sorted(by_root)),
                         ('truth_changing_34', sorted(truth_changing)),
                         ('strict_matched_80', sorted(matched_roots)),
                         ('strict_matched_truth_changing_31', sorted(matched_truth_roots))]:
        view = {}
        for score_name, selector in [('mean_two_view_accuracy_per_root', 0), ('both_views_correct', 1)]:
            refs, spots, controls = [], [], []
            available_conditions = CONDITIONS if label.startswith('strict_matched') else ('REFERENCE', 'SPOTLIGHT')
            for condition, dest in [('REFERENCE', refs), ('SPOTLIGHT', spots), ('CONTROL', controls)]:
                if condition not in available_conditions:
                    continue
                values = paired_root_values(by_root, condition, roots)[selector]
                dest.extend(values.tolist())
            view[score_name] = {'SPOTLIGHT_minus_REFERENCE': bootstrap_delta(refs, spots, SEED)}
            if 'CONTROL' in available_conditions:
                view[score_name]['SPOTLIGHT_minus_CONTROL'] = bootstrap_delta(controls, spots, SEED + 1)
        paired['comparisons'][label] = view

    root_items = []
    for root in sorted(by_root):
        selected_conditions = CONDITIONS if root in matched_roots else ('REFERENCE', 'SPOTLIGHT')
        root_items.append(root_diagnostic(by_root, root, root in truth_changing, selected_conditions))
    truth_cond = {
        'all_34_reference_and_spotlight': {
            condition: summarize_truth_pairs(by_root, sorted(truth_changing), condition)
            for condition in ('REFERENCE', 'SPOTLIGHT')},
        'strict_matched_31_all_conditions': {
            condition: summarize_truth_pairs(by_root, sorted(matched_truth_roots), condition)
            for condition in CONDITIONS},
    }
    # Exact movement summary separates selected candidates from sentence positions that changed.
    movement = {'queries': len(queries), 'by_query_view': {}}
    for view in VIEWS:
        items = [q for q in queries if q['query_view'] == view]
        movement['by_query_view'][view] = {}
        for condition_name, trace_name, selected_name in [
            ('SPOTLIGHT', 'spotlight_movement', 'spotlight_selected_sentence_count'),
            ('CONTROL', 'control_movement', 'control_selected_sentence_count')]:
            traces = [q['transform_trace'] for q in items]
            selected = np.asarray([t[selected_name] for t in traces], dtype=int)
            moved = np.asarray([t[trace_name]['actual_positions_changed'] for t in traces], dtype=int)
            tail_distances = []
            original_relevant_positions = []
            for t in traces:
                movement_trace = t[trace_name]
                candidates = (t['relevant_fact_indexes'] if condition_name == 'SPOTLIGHT'
                              else t['control_selected_unrelated_indexes'])
                facts_n = len(t['fact_sentences'])
                positions = movement_trace['original_to_new_sentence_indexes']
                tail_distances.extend([facts_n - 1 - positions[index] for index in candidates])
                if t['relevant_fact_indexes']:
                    original_relevant_positions.append(float(np.mean(t['relevant_fact_indexes'])))
            movement['by_query_view'][view][condition_name] = {
                'selected_fact_sentence_count_total': int(selected.sum()),
                'actual_sentence_positions_changed_total': int(moved.sum()),
                'actual_position_change_noops': int((moved == 0).sum()),
                'mean_selected_count_per_query': float(selected.mean()),
                'mean_positions_changed_per_query': float(moved.mean()),
                'mean_absolute_sentence_displacement_over_queries': float(np.mean([
                    t[trace_name]['mean_absolute_sentence_displacement'] for t in traces])),
                'max_absolute_sentence_displacement': int(max(t[trace_name]['max_absolute_sentence_displacement'] for t in traces)),
                'mean_selected_sentence_distance_from_fact_block_tail': (
                    float(np.mean(tail_distances)) if tail_distances else None),
                'max_selected_sentence_distance_from_fact_block_tail': (
                    int(max(tail_distances)) if tail_distances else None),
                'mean_relevant_original_fact_index': float(np.mean([
                    np.mean(t['relevant_fact_indexes']) for t in traces if t['relevant_fact_indexes']]))
                    if original_relevant_positions else None,
            }
    movement['fact_block_tail_policy'] = 'relevant selected facts are at the end of the fact block; the five-sentence completeness block remains after them'
    movement['ineligible_control_noops'] = sum(not q['eligibility'] for q in queries)

    sentence_traces = []
    for query in queries:
        trace = query['transform_trace']
        row = {'query_id': query['query_id'], 'root_id': query['root_id'], 'query_view': query['query_view'],
               'control_eligible': query['eligibility'], 'selected_relevant_count': query['n_relevant'],
               'selected_control_count': trace['control_selected_sentence_count'],
               'spotlight_noop': query['spotlight_noop'], 'control_noop': query['control_noop'],
               'spotlight_actual_positions_changed': query['spotlight_actual_positions_changed'],
               'control_actual_positions_changed': query['control_actual_positions_changed'],
               'index_convention': 'full observation sentence indexes, zero-based; fact-block indexes plus two intro sentences',
               'original_relevant_sentence_indexes': [i + 2 for i in trace['relevant_fact_indexes']],
               'spotlight_new_relevant_sentence_indexes': [
                   trace['spotlight_movement']['original_to_new_sentence_indexes'][i] + 2
                   for i in trace['relevant_fact_indexes']],
               'control_selected_original_sentence_indexes': [i + 2 for i in trace['control_selected_unrelated_indexes']],
               'control_selected_new_sentence_indexes': [
                   trace['control_movement']['original_to_new_sentence_indexes'][i] + 2
                   for i in trace['control_selected_unrelated_indexes']],
               'spotlight_movement_trace': trace['spotlight_movement'],
               'control_movement_trace': trace['control_movement']}
        sentence_traces.append(row)

    # Confidence and errors for every scored row, plus compact causal pair summaries.
    errors = [r for r in case_records if not r['correct']]
    pred_rows = [{k: r[k] for k in ('case_id', 'root_id', 'query_view', 'condition', 'target_label',
                                     'prediction', 'prediction_name', 'probabilities', 'max_probability',
                                     'correct', 'control_eligible', 'control_unmatched_reason',
                                     'observation_sha256', 'text_sha256')}
                 for r in case_records]
    jsonl(OUT / 'PREDICTIONS.jsonl', pred_rows)
    jsonl(OUT / 'ERRORS.jsonl', [{k: r[k] for k in ('case_id', 'root_id', 'query_view', 'condition',
                  'target_label', 'prediction', 'prediction_name', 'probabilities', 'max_probability',
                  'control_eligible', 'control_unmatched_reason', 'observation_sha256', 'text_sha256')}
                 for r in errors])
    jsonl(OUT / 'ROOT-DIAGNOSTICS.jsonl', root_items)
    jsonl(OUT / 'SENTENCE-MOVEMENT-TRACE.jsonl', sentence_traces)
    write(OUT / 'METRICS.json', metrics)
    write(OUT / 'PAIRED-DIAGNOSTICS.json', {
        'identity': 'FF-UB-08', 'estimand_note': 'descriptive existing-DEV paired contrasts only; no generalization claim',
        'truth_changing_root_count': len(truth_changing), 'strict_matched_root_count': len(matched_roots),
        'strict_matched_truth_changing_root_count': len(matched_truth_roots),
        'truth_changing_pairs_by_condition': truth_cond,
        'support_by_root_subset': diagnostics, 'paired_bootstrap': paired,
        'paired_bootstrap_unit': 'independent root_id/family; each draw resamples roots and retains both views',
        'movement': movement,
    })
    print('ANALYSIS_COMPLETE', {'truth_changed': truth_cond,
          'matchedbothcorrect': diagnostics['strict_matched_truth_changing_31']['conditions']}, flush=True)


if __name__ == '__main__':
    main()
