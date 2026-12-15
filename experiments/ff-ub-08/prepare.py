from collections import Counter

from common import *
from spotlight import build_interventions


def main():
    assert OUT.exists() and not any(OUT.iterdir()), 'refusing to overwrite a nonempty FF-UB-08 output identity'
    parents = verify_inputs(full=True)
    dev = list(rows(BASE / 'DEV.jsonl'))
    by_root = {}
    for row in dev:
        if row['predicate'] == 'HOLDS' and row['variant'] in VIEWS:
            by_root.setdefault(row['root_id'], {})[row['variant']] = row
    assert len(by_root) == 102 and all(set(x) == set(VIEWS) for x in by_root.values())
    assert all(x['base']['observation_text'] == x['entity_swap']['observation_text'] for x in by_root.values())
    assert all(x['base']['family_id'] == x['entity_swap']['family_id'] for x in by_root.values())

    queries, cases = [], []
    for root in sorted(by_root):
        pair = by_root[root]
        base = pair['base']
        # Each intervention call receives only the public observation string and actual question text.
        for view in VIEWS:
            source = pair[view]
            trace = build_interventions(base['observation_text'], source['question'])
            qtrace = trace['parsed_question']
            assert qtrace['predicate_text_class'] == 'HOLDS'
            query_id = f'{root}:{view}'
            qrow = {
                'query_id': query_id, 'root_id': root, 'family_id': base['family_id'],
                'query_view': view, 'source_case_id': source['case_id'],
                'source_row_sha256': canonical_sha(source),
                'observation_source_case_id': base['case_id'],
                'observation_source_row_sha256': canonical_sha(base),
                'observation_text': base['observation_text'], 'observation_sha256': bytes_sha(base['observation_text'].encode('utf-8')),
                'question_text': source['question'], 'question_sha256': bytes_sha(source['question'].encode('utf-8')),
                'compiled_positive_question': qtrace['canonical_question'],
                'operator_id': qtrace['operator_id'], 'compiler_trace': qtrace,
                'label': int(source['label']), 'negative': bool(source['negative']),
                'query': source['query'], 'entity_names': source['entity_names'],
                'eligibility': trace['control_count_matched_eligible'],
                'n_relevant': trace['relevant_sentence_count'], 'n_unrelated': trace['unrelated_sentence_count'],
                'spotlight_noop': trace['spotlight_noop'], 'control_noop': trace['control_noop'],
                'spotlight_actual_positions_changed': trace['spotlight_movement']['actual_positions_changed'],
                'control_actual_positions_changed': trace['control_movement']['actual_positions_changed'],
                'transform_trace': trace,
            }
            queries.append(qrow)
            condition_obs = {'REFERENCE': trace['observation_reference'],
                             'SPOTLIGHT': trace['observation_spotlight'],
                             'CONTROL': trace['observation_control']}
            for condition in CONDITIONS:
                observation = condition_obs[condition]
                positive_text = 'Observation: ' + observation + '\nQuestion: ' + qtrace['canonical_question']
                case_id = f'FF-UB-08:{condition}:{view}:{root}'
                cases.append({
                    'case_id': case_id, 'query_id': query_id, 'root_id': root,
                    'family_id': base['family_id'], 'query_view': view, 'condition': condition,
                    'predicate': 'HOLDS', 'query': source['query'], 'entity_names': source['entity_names'],
                    'target_label': int(source['label']), 'negative': bool(source['negative']),
                    'source_case_id': source['case_id'], 'source_row_sha256': canonical_sha(source),
                    'observation_text': observation, 'observation_sha256': bytes_sha(observation.encode('utf-8')),
                    'source_observation_sha256': bytes_sha(base['observation_text'].encode('utf-8')),
                    'question_text': source['question'], 'question_sha256': bytes_sha(source['question'].encode('utf-8')),
                    'compiled_positive_question': qtrace['canonical_question'],
                    'operator_id': qtrace['operator_id'], 'compiler_trace': qtrace,
                    'text': positive_text, 'text_sha256': bytes_sha(positive_text.encode('utf-8')),
                    'transform_trace': trace,
                    'control_eligible': bool(trace['control_count_matched_eligible']),
                    'control_unmatched_reason': trace['unsupported_or_unmatched_control'],
                })

    assert len(queries) == 204 and len(cases) == 612
    query_by_root = {}
    for q in queries:
        query_by_root.setdefault(q['root_id'], {})[q['query_view']] = q
    truth_changing = {root for root, pair in by_root.items()
                      if int(pair['base']['label']) != int(pair['entity_swap']['label'])}
    assert len(truth_changing) == 34
    eligible_roots = {root for root, pair in query_by_root.items()
                      if all(pair[view]['eligibility'] for view in VIEWS)}
    eligible_truth_roots = eligible_roots & truth_changing
    census = {
        'queries': 204, 'root_family_units': 102, 'truth_changing_pairs': len(truth_changing),
        'matched_control_eligible_query_count': sum(bool(q['eligibility']) for q in queries),
        'matched_control_unmatched_query_count': sum(not q['eligibility'] for q in queries),
        'roots_both_queries_eligible': len(eligible_roots),
        'truth_changing_roots_both_queries_eligible': len(eligible_truth_roots),
        'eligible_query_noops': {
            'spotlight': sum(q['eligibility'] and q['spotlight_noop'] for q in queries),
            'control': sum(q['eligibility'] and q['control_noop'] for q in queries),
        },
        'all_query_noops': {
            'spotlight': sum(q['spotlight_noop'] for q in queries),
            'control': sum(q['control_noop'] for q in queries),
        },
        'no_relevant_facts': sum(q['n_relevant'] == 0 for q in queries),
        'insufficient_unrelated_facts': sum(q['n_relevant'] > 0 and q['n_unrelated'] < q['n_relevant'] for q in queries),
        'by_query_view': {},
        'selection_is_label_and_identity_blind': True,
    }
    for view in VIEWS:
        items = [q for q in queries if q['query_view'] == view]
        census['by_query_view'][view] = {
            'queries': len(items), 'eligible': sum(bool(x['eligibility']) for x in items),
            'spotlight_noop': sum(x['spotlight_noop'] for x in items),
            'control_noop': sum(x['control_noop'] for x in items),
            'mean_relevant_fact_sentences': sum(x['n_relevant'] for x in items) / len(items),
            'mean_unrelated_fact_sentences': sum(x['n_unrelated'] for x in items) / len(items),
        }

    jsonl(OUT / 'QUERY-CASES.jsonl', queries)
    jsonl(OUT / 'CASES.jsonl', cases)
    write(OUT / 'ELIGIBILITY-CENSUS.json', census)
    write(OUT / 'PREPARATION.json', {
        'identity': 'FF-UB-08', 'inference_only': True,
        'scope': 'existing HOLDS DEV families, original base observation, base and entity_swap question texts',
        'rows': len(cases), 'queries': len(queries), 'root_family_units': len(by_root),
        'conditions': list(CONDITIONS), 'eligibility_census': census,
        'labels_joined_after_intervention_selection': True,
        'truth_changing_denominator': len(truth_changing),
        'spotlight_rule': 'stable partition all fact-block sentences mentioning either display name as a whole token to the fact-block tail',
        'control_rule': 'stable partition exactly the same count of unrelated fact sentences, selected by SHA-256 of observation text, canonical question, and fact index; if insufficient count, no-op and excluded from matched-control contrast',
        'strict_eligibility': 'n_relevant > 0 and n_unrelated >= n_relevant; pair-level support requires both query views eligible',
        'fact_and_completeness_policy': 'all original fact sentences preserved as an exact multiset; intro and five-sentence completeness block remain in exact original byte positions',
        'intervention_selection_inputs': ['observation_text', 'question_text'],
        'compiler_identity': 'FF-UB-07 finite text-only compiler; no query metadata passed to selection function',
        'all_reference_and_spotlight_cases_retained': True,
        'unmatched_control_policy': 'reference-text no-op placeholder retained with explicit ineligible reason; never used as a matched control',
        'scoring_started': False,
        'training_or_calibration': False, 'new_worlds_generated': False,
        'protected_evaluation_opened': False, 'threshold_selection': False,
        'parents': {str(root): {'identity': manifest.get('identity', root.name),
                                'status': manifest['status'],
                                'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json')}
                    for root, manifest in parents.items()},
    })
    # A prospective freeze exists before any model scoring begins.
    freeze = {
        'identity': 'FF-UB-08', 'status': 'INTERVENTION_FROZEN_BEFORE_SCORING',
        'source_implementation_sha256': sha(HERE / 'spotlight.py'),
        'query_cases_sha256': sha(OUT / 'QUERY-CASES.jsonl'),
        'cases_sha256': sha(OUT / 'CASES.jsonl'),
        'eligibility_census_sha256': sha(OUT / 'ELIGIBILITY-CENSUS.json'),
        'eligibility_census': census,
        'selection_fields': ['observation_text', 'question_text'],
        'metadata_or_label_in_selection': False,
        'conditions': list(CONDITIONS),
        'no_new_conditions_after_freeze': True,
        'scoring_started': False,
    }
    write(OUT / 'INTERVENTION-FREEZE.json', freeze)
    print('INTERVENTION_FROZEN', census, flush=True)


if __name__ == '__main__':
    main()
