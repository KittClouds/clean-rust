"""Tokenizer-only support census and prospective pool freeze; never loads encoder."""
from collections import Counter, defaultdict

import numpy as np
from transformers import AutoTokenizer

from common import *


PREFIX = 'Observation: '


def count_span_tokens(offsets, start, end):
    return sum(1 for a, b in offsets if b > a and a < end and b > start)


def main():
    verify_inputs(full=True)
    cases = list(rows(OUT / 'CASES.jsonl'))
    unique = list(rows(OUT / 'UNIQUE-TEXTS.jsonl'))
    tokenizer = AutoTokenizer.from_pretrained(str(MODEL), local_files_only=True,
                                               trust_remote_code=True, use_fast=True)
    by_index = {}
    for item in unique:
        encoded = tokenizer(item['text'], add_special_tokens=True, truncation=False,
                            return_offsets_mapping=True)
        offsets = encoded['offset_mapping']
        if isinstance(offsets[0], list):
            offsets = offsets[0]
        n = len(encoded['input_ids'])
        assert n <= 2048, (item['unique_index'], n)
        obs_shift = len(PREFIX)
        question_start = len(PREFIX + item['observation_text'] + '\nQuestion: ')
        question_count = count_span_tokens(offsets, question_start, len(item['text']))
        # Pick the canonical input-only trace for any case sharing this exact full text.
        case = next(x for x in cases if x['unique_index'] == item['unique_index'])
        trace = case['selection_trace']
        def nspans(key):
            return sum(count_span_tokens(offsets, obs_shift + span['start'], obs_shift + span['end'])
                       for span in trace[key])
        counts = {
            'token_count': n, 'question_tokens': question_count,
            'candidate_fact_tokens': nspans('candidate_fact_spans'),
            'control_fact_tokens': nspans('control_fact_spans'),
            'closure_tokens': nspans('closure_spans'),
            'candidate_fact_count': trace['candidate_fact_count'],
            'control_fact_count': trace['control_fact_count'],
            'control_shortage': trace['control_shortage'],
            'candidate_fact_token_to_closure_token_ratio': (
                nspans('candidate_fact_spans') / max(1, nspans('closure_spans'))),
        }
        assert counts['closure_tokens'] > 0 and counts['question_tokens'] > 0
        by_index[int(item['unique_index'])] = counts

    def scope(rows_):
        c = [by_index[int(row['unique_index'])] for row in rows_]
        return {
            'cases': len(rows_), 'unique_texts': len({int(x['unique_index']) for x in rows_}),
            'control_shortage_cases': sum(x['control_shortage'] for x in c),
            'zero_candidate_fact_cases': sum(x['candidate_fact_count'] == 0 for x in c),
            'mean_candidate_fact_sentences': float(np.mean([x['candidate_fact_count'] for x in c])),
            'mean_question_tokens': float(np.mean([x['question_tokens'] for x in c])),
            'mean_candidate_fact_tokens_when_present': float(np.mean(
                [x['candidate_fact_tokens'] for x in c if x['candidate_fact_count']])) if any(x['candidate_fact_count'] for x in c) else None,
            'mean_control_fact_tokens_when_present': float(np.mean(
                [x['control_fact_tokens'] for x in c if x['control_fact_count']])) if any(x['control_fact_count'] for x in c) else None,
            'mean_shared_closure_tokens': float(np.mean([x['closure_tokens'] for x in c])),
            'mean_fact_to_closure_token_ratio_when_present': float(np.mean(
                [x['candidate_fact_token_to_closure_token_ratio'] for x in c if x['candidate_fact_count']])) if any(x['candidate_fact_count'] for x in c) else None,
        }

    roots = defaultdict(dict)
    dev = [x for x in cases if x['split'] == 'DEV']
    for x in dev:
        if x['variant'] in ('base', 'entity_swap'):
            roots[x['root_id']][x['variant']] = x
    assert len(roots) == 102 and all(set(v) == {'base', 'entity_swap'} for v in roots.values())
    truth_roots = sorted(r for r, p in roots.items() if p['base']['label'] != p['entity_swap']['label'])
    exact_roots = sorted(r for r, p in roots.items() if all(
        not p[v]['selection_trace']['control_shortage'] for v in ('base', 'entity_swap')))
    truth_exact = sorted(set(truth_roots) & set(exact_roots))
    by_view = {v: scope([x for x in dev if x['variant'] == v]) for v in VIEWS}
    census = {
        'identity': 'FF-UB-09', 'status': 'TOKENIZER_ONLY_CENSUS_COMPLETE_NO_NEURAL_SCORES',
        'training': scope([x for x in cases if x['split'] == 'TRAIN']),
        'dev_all_six_views': scope(dev), 'dev_by_view': by_view,
        'dev_root_pairs': 102, 'truth_changing_base_entity_swap_pairs': len(truth_roots),
        'base_entity_swap_exact_count_control_pairs': len(exact_roots),
        'truth_changing_exact_count_control_pairs': len(truth_exact),
        'truth_changing_exact_root_ids': truth_exact,
        'all_34_truth_changing_rows_retained': True,
        'selection_received_no_identity_or_label': True,
        'encoder_hidden_states_or_neural_probabilities_loaded': False,
    }
    jsonl(OUT / 'TOKEN-CENSUS-ROWS.jsonl', ({'unique_index': i, **v} for i, v in sorted(by_index.items())))
    write(OUT / 'TOKEN-CENSUS.json', census)
    freeze = {
        'identity': 'FF-UB-09', 'status': 'DESIGN_FROZEN_BEFORE_TRAINING_OR_DEV_SCORING',
        'arms': ['CANDIDATE', 'WIDTH_CONTROL'],
        'pooling': '768 question-span mean concatenated with 768 group-balanced evidence mean; evidence is 0.5 mean over all selected fact tokens and 0.5 mean over the same selected public closure tokens; closure-only when zero selected fact sentences',
        'candidate_selector': 'all parsed HOLDS facts whose object/second argument exactly equals the question compiler displayed item',
        'control_selector': 'SHA-256 rank over every factual sentence outside candidate set using only observation bytes and item token; request same candidate count; select all available and mark shortage if fewer',
        'shared_closure': 'location-holder inventory plus public item-completeness and partial/unknown rules; state inventory excluded; exact source sentences preserved',
        'shortcut_guards': ['no proposed holder passed to selector', 'no full question passed to selector',
                            'no label/root/family/canonical entity ID passed to selector',
                            'no fabrication or row dropping on shortages',
                            'no candidate/control selection based on truth or metadata'],
        'census': census,
        'selector_sha256': sha(HERE / 'selector.py'), 'prepare_sha256': sha(HERE / 'prepare.py'),
        'cases_sha256': sha(OUT / 'CASES.jsonl'), 'token_census_sha256': sha(OUT / 'TOKEN-CENSUS.json'),
        'scoring_started': False, 'training_started': False,
        'model_revision': REVISION, 'frozen_parents': {
            str(root): {'identity': manifest.get('identity', root.name),
                        'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json')}
            for root, manifest in verify_inputs(full=False).items()},
    }
    write(OUT / 'DESIGN-FREEZE.json', freeze)
    print('TOKEN_CENSUS_AND_DESIGN_FROZEN', {
        'train': census['training'], 'dev': census['dev_all_six_views'],
        'all_pairs': len(exact_roots), 'truth_pairs': len(truth_roots),
        'truth_exact_control_pairs': len(truth_exact),
    }, flush=True)


if __name__ == '__main__':
    main()
