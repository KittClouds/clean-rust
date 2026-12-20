from collections import Counter, defaultdict

import numpy as np

from common import *
from compiler import compile_question


def main():
    assert OUT.exists() and not any(OUT.iterdir()), 'refusing to reuse a nonempty FF-UB-07 output identity'
    verified = verify_inputs(full=True)
    dev = list(rows(BASE / 'DEV.jsonl'))
    assert len(dev) == 1836
    variants = Counter(row['variant'] for row in dev)
    assert variants == Counter({variant: 306 for variant in VARIANTS}), variants
    by_root = defaultdict(dict)
    for row in dev:
        assert row['variant'] not in by_root[row['root_id']]
        by_root[row['root_id']][row['variant']] = row
    assert len(by_root) == 306 and all(set(x) == set(VARIANTS) for x in by_root.values())
    assert len({r['family_id'] for r in dev}) == 306

    english = frozen('english', BASE)
    base_index = read(BASE / 'FEATURES-INDEX.json')
    ub02_index = read(UB02 / 'FEATURES-INDEX.json')
    assert len(base_index) == len(ub02_index) == 2844
    assert [x['case_id'] for x in base_index] == [x['case_id'] for x in ub02_index]
    train_count = sum(1 for _ in rows(BASE / 'TRAIN.jsonl'))
    assert train_count == 1008
    cached_by_text = defaultdict(list)
    for i, row in enumerate(rows(BASE / 'TRAIN.jsonl')):
        cached_by_text[row['text']].append(i)
    for j, row in enumerate(dev):
        cached_by_text[row['text']].append(train_count + j)

    cases = []
    unique = {}
    meta_by_id = {}
    for dev_i, row in enumerate(dev):
        compiled = compile_question(row['question'])  # text-only runtime boundary
        query = row['query']  # metadata checks begin only after compilation returned
        names = row['entity_names']
        pred = query[0]
        expected_pred = {'AT': 'AT', 'HOLDS': 'HOLDS', 'STATE': 'STATE'}[pred]
        expected_names = (names[query[1]], names[query[2]]) if pred in ('AT', 'HOLDS') else (names[query[1]],)
        assert compiled['predicate_text_class'] == expected_pred
        assert compiled['subject'] == expected_names[0]
        if pred in ('AT', 'HOLDS'):
            assert compiled['object_or_state'] == expected_names[1], ('argument direction changed', row['question'])
        else:
            assert compiled['object_or_state'] == query[3], ('literal state value changed', row['question'])
        expected_question = english.question(query, False, names, style=0)
        assert compiled['canonical_question'] == expected_question, ('canonicalization mismatch', row['question'])
        assert compiled['effective_not'] is bool(row['negative']), ('operator disagrees with target polarity', row['case_id'])
        assert row['text'] == 'Observation: ' + row['observation_text'] + '\nQuestion: ' + row['question']
        normalized_text = 'Observation: ' + row['observation_text'] + '\nQuestion: ' + compiled['canonical_question']
        text_hash = bytes_sha(normalized_text.encode('utf-8'))
        entry = unique.get(normalized_text)
        if entry is None:
            source_indices = cached_by_text.get(normalized_text, [])
            entry = {'unique_index': len(unique), 'text': normalized_text,
                     'text_sha256': text_hash, 'observation_sha256': bytes_sha(row['observation_text'].encode('utf-8')),
                     'question': compiled['canonical_question'], 'question_sha256': bytes_sha(compiled['canonical_question'].encode('utf-8')),
                     'case_ids': [], 'source_cache_indices': source_indices,
                     'feature_source': 'UB02_CACHE' if source_indices else 'NEW_INFERENCE'}
            unique[normalized_text] = entry
        else:
            assert entry['text_sha256'] == text_hash
        entry['case_ids'].append(row['case_id'])
        case = {
            'dev_index': dev_i, 'case_id': row['case_id'], 'root_id': row['root_id'],
            'family_id': row['family_id'], 'variant': row['variant'],
            'predicate': row['predicate'], 'query': row['query'], 'entity_names': row['entity_names'],
            'negative': bool(row['negative']), 'target_label': int(row['label']),
            'observation_text': row['observation_text'], 'observation_sha256': bytes_sha(row['observation_text'].encode('utf-8')),
            'native_question': row['question'], 'native_text': row['text'],
            'native_question_sha256': bytes_sha(row['question'].encode('utf-8')),
            'compiled_question': compiled['canonical_question'], 'compiled_text': normalized_text,
            'compiled_text_sha256': text_hash, 'compiled_question_sha256': entry['question_sha256'],
            'unique_index': entry['unique_index'], 'feature_source': entry['feature_source'],
            'operator_id': compiled['operator_id'], 'operator_trace': compiled,
            'source_row_sha256': canonical_sha(row),
        }
        cases.append(case)
        meta_by_id[row['case_id']] = case

    unique_rows = sorted(unique.values(), key=lambda x: x['unique_index'])
    assert len(unique_rows) <= len(cases) and len({x['text'] for x in unique_rows}) == len(unique_rows)
    for item in unique_rows:
        if item['source_cache_indices']:
            item['source_cache_case_ids'] = [base_index[i]['case_id'] for i in item['source_cache_indices']]
            item['source_cache_vectors_expected_equal'] = len(item['source_cache_indices']) > 1
        else:
            item['source_cache_case_ids'] = []

    # Cross-check the assembled compiler on FF-UB-06's six already-scored constructions.
    ff06_cases = list(rows(UB06 / 'CASES.jsonl'))
    ff06_features = np.load(UB06 / 'features.npy', mmap_mode='r')
    ff06_prob = np.load(UB06 / 'UB02-probabilities.npy', mmap_mode='r')
    ff06_pairing = read(UB06 / 'PAIRING.json')
    ff06_conditions = ('D_P', 'D_NOTP', 'E_P_TRUE', 'E_P_FALSE', 'E_NOTP_TRUE', 'E_NOTP_FALSE')
    assert len(ff06_cases) == 1836 and ff06_features.shape == (6, 306, 768)
    assert ff06_prob.shape == (6, 306, 3) and len(ff06_pairing) == 306
    ff06_by_key = {(r['condition'], r['family_id']): r for r in ff06_cases}
    assert len(ff06_by_key) == 1836
    audit = []
    condition_operator = {'D_P': 'IDENTITY', 'D_NOTP': 'NOT', 'E_P_TRUE': 'IDENTITY',
                          'E_P_FALSE': 'NOT', 'E_NOTP_TRUE': 'NOT', 'E_NOTP_FALSE': 'IDENTITY'}
    for pi, pair in enumerate(ff06_pairing):
        dp = ff06_by_key[('D_P', pair['family_id'])]
        dpc = compile_question(dp['question'])
        assert dpc['operator_id'] == 'IDENTITY'
        for ci, condition in enumerate(ff06_conditions):
            source = ff06_by_key[(condition, pair['family_id'])]
            parsed = compile_question(source['question'])
            assert parsed['canonical_question'] == dpc['canonical_question']
            assert parsed['operator_id'] == condition_operator[condition]
            assert source['observation_text'] == dp['observation_text']
            assert source['text'] == 'Observation: ' + source['observation_text'] + '\nQuestion: ' + source['question']
        audit.append({'family_id': pair['family_id'], 'root_id': pair['root_id'],
                      'canonical_positive_question': dpc['canonical_question'],
                      'source_d_p_feature_sha256': bytes_sha(ff06_features[0, pi].tobytes()),
                      'source_d_p_probability': [float(x) for x in ff06_prob[0, pi]],
                      'compiled_condition_operators': condition_operator})

    jsonl(OUT / 'CASES.jsonl', cases)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique_rows)
    write(OUT / 'FF06-COMPILER-AUDIT.json', {
        'identity': 'FF-UB-07', 'source_identity': 'FF-UB-06', 'rows_checked': len(ff06_cases),
        'families': 306, 'same_positive_source_text_for_all_six': True,
        'native_D_NOTP_equivalence_claimed': False,
        'operator_semantics': condition_operator, 'families_detail': audit,
    })
    write(OUT / 'PREPARATION.json', {
        'identity': 'FF-UB-07', 'inference_only': True,
        'scope': 'existing FF-UB-01 DEV six-view rows; no new worlds or labels',
        'rows': len(cases), 'families': len(by_root), 'unique_positive_texts': len(unique_rows),
        'exact_UB02_cache_texts': sum(bool(x['source_cache_indices']) for x in unique_rows),
        'unique_new_texts_to_encode': sum(not x['source_cache_indices'] for x in unique_rows),
        'cached_exact_input_rows': sum(len(x['case_ids']) for x in unique_rows if x['source_cache_indices']),
        'operator_policy': 'normalize all grammatical negation to positive direct proposition plus deterministic NOT; UNKNOWN fixed',
        'compiler_input_fields': ['question_text'], 'compiler_metadata_access': False,
        'metadata_use': 'independent post-compile verification of predicate, argument order, literal state, and operator against existing public DEV rows',
        'all_view_observations_preserved': True, 'protected_evaluation_opened': False,
        'training_or_calibration': False, 'new_worlds_generated': False, 'threshold_selection': False,
        'parents': {str(root): {'status': manifest['status'], 'identity': manifest.get('identity', root.name),
                                'manifest_sha256': sha(root / 'RUN-MANIFEST.json')}
                    for root, manifest in verified['parents'].items()},
    })
    write(OUT / 'PAIRING.json', [
        {'root_id': root, 'family_id': by_root[root]['base']['family_id'],
         'case_ids': {variant: by_root[root][variant]['case_id'] for variant in VARIANTS},
         'labels': {variant: int(by_root[root][variant]['label']) for variant in VARIANTS}}
        for root in sorted(by_root)
    ])
    print('PREPARATION_COMPLETE', len(cases), 'rows', len(unique_rows), 'unique canonical texts',
          'new', sum(not x['source_cache_indices'] for x in unique_rows), flush=True)


if __name__ == '__main__':
    main()
