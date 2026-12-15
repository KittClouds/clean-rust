from collections import Counter
import re

import numpy as np

from common import *
from semantics import equivalent_class, factors, label_name, observable_clause, parse_status, target_for


def freeze(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'))


def semantic_key(row):
    return (row['root_id'], row['family_id'], freeze(row['query']), row['predicate'],
            freeze(row['entity_names']))


def pair_base_and_negated(dev):
    halves = {'base': {}, 'negated': {}}
    for row in dev:
        if row['variant'] not in halves:
            continue
        key = semantic_key(row)
        assert key not in halves[row['variant']], ('duplicate base semantic key', row['variant'], key)
        halves[row['variant']][key] = row
    assert set(halves['base']) == set(halves['negated'])
    pairs = [(halves['base'][key], halves['negated'][key]) for key in halves['base']]
    assert len(pairs) == 306
    assert len({a['root_id'] for a, _ in pairs}) == len(pairs)
    assert len({a['family_id'] for a, _ in pairs}) == len(pairs)
    for base, negated in pairs:
        assert semantic_key(base) == semantic_key(negated)
        assert bool(base['negative']) != bool(negated['negative'])
        assert base['label'] != negated['label'] or base['label'] == 2
        assert base['observation_text'] == negated['observation_text']
        assert base['entity_names'] == negated['entity_names']
        assert base['query'] == negated['query']
        assert base['predicate'] == negated['predicate']
    return pairs


def core(query, names, inner_negative):
    pred, *args = query
    if pred == 'AT':
        x, y = (names[item] for item in args)
        return f'{x} is {"not " if inner_negative else ""}at {y}'
    if pred == 'HOLDS':
        x, y = (names[item] for item in args)
        return f'{x} {"does not hold" if inner_negative else "holds"} {y}'
    if pred == 'STATE':
        x, _field, value = args
        return f'{names[x]} is {"not " if inner_negative else ""}{value}'
    raise AssertionError(('unsupported predicate in frozen question language', pred))


def question_for(condition, row, english):
    if condition == 'D_P':
        return english.question(row['query'], False, row['entity_names'], style=0)
    if condition == 'D_NOTP':
        return english.question(row['query'], True, row['entity_names'], style=0)
    op_true = condition.endswith('_TRUE')
    inner_negative = condition.startswith('E_NOTP_')
    return f'Is the claim that {core(row["query"], row["entity_names"], inner_negative)} {"true" if op_true else "false"}?'


def question_parse_roundtrip(text, row, english):
    names = row['entity_names']
    reverse = {value: key for key, value in names.items()}
    assert len(reverse) == len(names), 'display names must identify entities uniquely'
    query = row['query']
    predicate = query[0]
    embedded = text.startswith('Is the claim that ')
    if embedded:
        match = re.fullmatch(r'Is the claim that (.+) (true|false)\?', text)
        assert match, ('malformed embedded wrapper', text)
        body, outer = match.groups()
        if predicate == 'AT':
            core_match = re.fullmatch(r'(.+?) is (not )?at (.+)', body)
            assert core_match, ('malformed AT core', text)
            subject, inner, object_ = core_match.groups()
            parsed = (predicate, reverse.get(subject), reverse.get(object_))
        elif predicate == 'HOLDS':
            core_match = re.fullmatch(r'(.+?) (does not hold|holds) (.+)', body)
            assert core_match, ('malformed HOLDS core', text)
            subject, verb, object_ = core_match.groups()
            inner = 'not ' if verb == 'does not hold' else None
            parsed = (predicate, reverse.get(subject), reverse.get(object_))
        elif predicate == 'STATE':
            core_match = re.fullmatch(r'(.+?) is (not )?(.+)', body)
            assert core_match, ('malformed STATE core', text)
            subject, inner, value = core_match.groups()
            parsed = (predicate, reverse.get(subject), query[2], value)
        else:
            raise AssertionError(('unsupported embedded predicate', predicate))
        inner_negative = bool(inner)
        outer_true = outer == 'true'
        condition = ('E_NOTP_' if inner_negative else 'E_P_') + ('TRUE' if outer_true else 'FALSE')
    else:
        if predicate == 'AT':
            match = re.fullmatch(r'Is (.+?) (not )?at (.+)\?', text)
            assert match, ('malformed direct AT question', text)
            subject, inner, object_ = match.groups()
            parsed = (predicate, reverse.get(subject), reverse.get(object_))
        elif predicate == 'HOLDS':
            match = re.fullmatch(r'Does (.+?) (not )?hold (.+)\?', text)
            assert match, ('malformed direct HOLDS question', text)
            subject, inner, object_ = match.groups()
            parsed = (predicate, reverse.get(subject), reverse.get(object_))
        elif predicate == 'STATE':
            match = re.fullmatch(r'Is (.+?) (not )?(.+)\?', text)
            assert match, ('malformed direct STATE question', text)
            subject, inner, value = match.groups()
            parsed = (predicate, reverse.get(subject), query[2], value)
            assert value == query[-1], ('direct state value changed', value, query[-1])
        else:
            raise AssertionError(('unsupported direct predicate', predicate))
        condition = 'D_NOTP' if inner else 'D_P'
    assert tuple(parsed) == tuple(query), ('parsed question changed proposition/entities', text, parsed, query)
    return condition


def prepare():
    assert OUT.exists() and not any(OUT.iterdir()), 'refusing to overwrite a nonempty FF-UB-06 identity'
    verified = verify_inputs()
    dev = list(rows(BASE / 'DEV.jsonl'))
    assert len(dev) == 1836
    pairs = pair_base_and_negated(dev)
    public_obs, observation_audit = public_observations(verified['receipt'], verified['dev_manifest'])
    english = frozen('english', BASE)

    by_case_id = {row['case_id']: i for i, row in enumerate(dev)}
    assert len(by_case_id) == len(dev)
    base_features = np.load(BASE / 'features.npy', mmap_mode='r')
    base_index = read(BASE / 'FEATURES-INDEX.json')
    train_count = sum(1 for _ in rows(BASE / 'TRAIN.jsonl'))
    assert train_count == 1008 and base_features.shape == (2844, 768)
    assert len(base_index) == 2844
    ff05_features = np.load(UB05 / 'features.npy', mmap_mode='r')
    ff05_cases = list(rows(UB05 / 'CASES.jsonl'))
    ff05_pairing = read(UB05 / 'PAIRING.json')
    assert ff05_features.shape == (4, 306, 768) and len(ff05_cases) == 1224 and len(ff05_pairing) == 306
    op_cases = ff05_cases[306:612]
    op_by_family = {row['family_id']: (i, row) for i, row in enumerate(op_cases)}
    assert len(op_by_family) == 306
    cached_by_case = {item['case_id']: i for i, item in enumerate(base_index)}
    assert len(cached_by_case) == len(base_index)
    prepared = []
    feature_refs = {}
    source_rows = []
    for base, negated in pairs:
        assert base['root_id'] in public_obs, ('no allowlisted public observation for root', base['root_id'])
        public = public_obs[base['root_id']]
        obs = public['observation']
        p_label = parse_status(observable_clause(base['query'], False, obs))
        assert parse_status(observable_clause(base['query'], base['negative'], obs)) == base['label']
        assert parse_status(observable_clause(negated['query'], negated['negative'], obs)) == negated['label']
        assert base['label'] == target_for(p_label, 'D_P' if not base['negative'] else 'D_NOTP')
        assert negated['label'] == target_for(p_label, 'D_P' if not negated['negative'] else 'D_NOTP')

        direct_rows = {bool(row['negative']): row for row in (base, negated)}
        assert set(direct_rows) == {False, True}
        for negative, source in direct_rows.items():
            expect = english.question(source['query'], negative, source['entity_names'], style=0)
            assert source['question'] == expect
            assert source['observation_text'] == base['observation_text']
            cache_index = cached_by_case[source['case_id']]
            assert base_index[cache_index]['case_id'] == source['case_id']
            feature_refs[(base['family_id'], 'D_NOTP' if negative else 'D_P')] = {
                'kind': 'UB02_CACHE', 'index': cache_index,
                'source_case_id': source['case_id'], 'source_dev_index': by_case_id[source['case_id']]}

        op_index, op_row = op_by_family[base['family_id']]
        assert op_row['observation_source_variant'] == 'base'
        assert op_row['question_source_variant'] == 'paraphrase'
        assert op_row['observation_text'] == base['observation_text']
        assert op_row['observation_sha256'] == bytes_sha(base['observation_text'].encode('utf-8'))
        paraphrase_q = english.question(base['query'], bool(base['negative']), base['entity_names'], style=1)
        assert op_row['question'] == paraphrase_q
        op_condition = 'E_P_TRUE' if not base['negative'] else 'E_P_FALSE'
        assert question_for(op_condition, base, english) == paraphrase_q
        feature_refs[(base['family_id'], op_condition)] = {
            'kind': 'FFUB05_OP_CACHE', 'index': op_index,
            'source_case_id': op_row['case_id'], 'source_question_source_case_id': op_row['question_source_case_id']}

        outputs = []
        for condition in CONDITIONS:
            q = question_for(condition, base, english)
            recovered = question_parse_roundtrip(q, base, english)
            assert recovered == condition
            if condition.startswith('E_'):
                inner_negative = condition.startswith('E_NOTP_')
                outer_true = condition.endswith('_TRUE')
                parse_is_negative = recovered.startswith('E_NOTP_')
                parse_outer_true = recovered.endswith('_TRUE')
                assert parse_is_negative == inner_negative and parse_outer_true == outer_true
            target = target_for(p_label, condition)
            f = factors(condition)
            if condition.startswith('E_'):
                expected_neg = (condition.startswith('E_NOTP_')) ^ (not condition.endswith('_TRUE'))
                assert target == (p_label if not expected_neg else ({0: 1, 1: 0, 2: 2}[p_label]))
            row = {
                'case_id': f'FF-UB-06:{condition}:{base["family_id"]}',
                'split': 'DEV', 'condition': condition, 'root_id': base['root_id'],
                'family_id': base['family_id'], 'predicate': base['predicate'],
                'query': base['query'], 'entity_names': base['entity_names'],
                'observation_text': base['observation_text'], 'question': q,
                'text': 'Observation: ' + base['observation_text'] + '\nQuestion: ' + q,
                'observation_sha256': bytes_sha(base['observation_text'].encode('utf-8')),
                'public_observation_sha256': public['observation_sha256'],
                'source_case_ids': {'base': base['case_id'], 'negated': negated['case_id']},
                'source_row_sha256': {'base': canonical_sha(base), 'negated': canonical_sha(negated)},
                'semantic_pair_sha256': canonical_sha([base['root_id'], base['family_id'], base['query'], base['predicate'], base['entity_names']]),
                'p_label': p_label, 'p_label_name': label_name(p_label),
                'target_label': target, 'target_label_name': label_name(target),
                'equivalent_class': equivalent_class(condition), 'question_roundtrip': recovered,
                'observation_source_variant': 'base', **f,
            }
            outputs.append(row)
            if condition not in (op_condition, 'D_P', 'D_NOTP'):
                feature_refs[(base['family_id'], condition)] = {'kind': 'NEW_INFERENCE', 'index': None}
        assert len({row['observation_sha256'] for row in outputs}) == 1
        assert len({row['query'].__repr__() for row in outputs}) == 1
        assert len({row['entity_names'].__repr__() for row in outputs}) == 1
        for p_condition, notp_condition in (('D_P', 'D_NOTP'), ('E_P_TRUE', 'E_P_FALSE'),
                                            ('E_NOTP_TRUE', 'E_NOTP_FALSE')):
            expected = p_label == 2
            assert (target_for(p_label, p_condition) == 2) == expected
            assert (target_for(p_label, notp_condition) == 2) == expected
        if base['predicate'] == 'STATE':
            value = base['query'][2]
            if value in ('inactive', 'closed'):
                assert 'not ' + value in question_for('D_NOTP', base, english)
                assert 'not ' + value in question_for('E_NOTP_TRUE', base, english)
                assert value not in ('active', 'open')
        prepared.extend(outputs)
        source_rows.append({
            'root_id': base['root_id'], 'family_id': base['family_id'],
            'semantic_pair_sha256': outputs[0]['semantic_pair_sha256'],
            'source_case_ids': outputs[0]['source_case_ids'],
            'source_row_sha256': outputs[0]['source_row_sha256'],
            'p_label': p_label, 'base_negative': bool(base['negative']),
            'public_observation_sha256': public['observation_sha256'],
        })

    assert len(prepared) == 1836 and len(feature_refs) == 1836
    assert all(sum(row['condition'] == condition for row in prepared) == 306 for condition in CONDITIONS)
    assert sum(row['target_label'] == 2 for row in prepared if row['condition'] == 'D_P') == sum(r['p_label'] == 2 for r in source_rows)
    jsonl(OUT / 'CASES.jsonl', prepared)
    write(OUT / 'PAIRING.json', source_rows)
    write(OUT / 'FEATURE-REFERENCES.json', [
        {'family_id': family, 'condition': condition, **ref}
        for (family, condition), ref in sorted(feature_refs.items())])
    write(OUT / 'PREPARATION.json', {
        'identity': 'FF-UB-06', 'status': 'READY_FOR_INFERENCE', 'inference_only': True,
        'conditions': CONDITIONS, 'rows_per_condition': 306, 'total_rows': len(prepared),
        'unique_root_ids': len({r['root_id'] for r in source_rows}),
        'unique_family_ids': len({r['family_id'] for r in source_rows}),
        'label_counts_by_base_proposition': {LABELS[k]: v for k, v in sorted(Counter(r['p_label'] for r in source_rows).items())},
        'predicate_counts': dict(Counter(r['predicate'] for r in prepared if r['condition'] == 'D_P')),
        'feature_reuse': {'UB02_direct_rows': 612, 'FF_UB_05_OP_rows': 306,
                          'new_embedded_texts': 918, 'total_condition_rows': 1836},
        'public_observation_audit': observation_audit,
        'semantic_formula': 'three-valued NOT swaps TRUE/FALSE and leaves UNKNOWN unchanged; target is claim polarity after inner negation and outer true/false operator',
        'equivalent_groups': {'P': ['D_P', 'E_P_TRUE', 'E_NOTP_FALSE'],
                              'NOT_P': ['D_NOTP', 'E_P_FALSE', 'E_NOTP_TRUE']},
        'grammar_roundtrip': {'all_1836_questions_unique_and_recovered': True,
                              'question_texts_checked_against_actual_grammar': True,
                              'inactive_and_closed_values_preserved': True},
        'parents': {str(root): m['files'].get('DEV.jsonl') for root, m in verified['parents'].items()},
        'protected_evaluation_opened': False, 'training_or_calibration': False,
    })
    print('PREPARED', len(source_rows), 'paired families;', len(prepared), 'questions;',
          '918 new texts; semantic audit passed', flush=True)


if __name__ == '__main__':
    prepare()
