import json
from collections import Counter

from common import *


def freeze(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':'))


def semantic_key(row):
    return (row['root_id'], row['family_id'], freeze(row['query']), bool(row['negative']),
            row['predicate'], freeze(row['entity_names']), int(row['label']))


def pair_sources(dev_rows, expected_count=306):
    halves = {'base': {}, 'paraphrase': {}}
    for row in dev_rows:
        if row['variant'] not in halves:
            continue
        key = semantic_key(row)
        assert key not in halves[row['variant']], ('duplicate semantic half', row['variant'], key)
        halves[row['variant']][key] = row
    assert set(halves['base']) == set(halves['paraphrase'])
    pairs = [(halves['base'][key], halves['paraphrase'][key]) for key in halves['base']]
    assert len(pairs) == expected_count
    family_ids = [base['family_id'] for base, _ in pairs]
    assert len(set(family_ids)) == len(pairs), 'bootstrap units must be unique family IDs'
    for base, para in pairs:
        assert semantic_key(base) == semantic_key(para)
        assert base['observation_text'] != para['observation_text']
        assert base['question'] != para['question']
        assert base['text'] == 'Observation: ' + base['observation_text'] + '\nQuestion: ' + base['question']
        assert para['text'] == 'Observation: ' + para['observation_text'] + '\nQuestion: ' + para['question']
    return pairs


def source_digest(row):
    return canonical_sha(row)


def compose(pair, cell):
    base, para = pair
    obs_variant, question_variant = CELL_HALVES[cell]
    obs_source = base if obs_variant == 'base' else para
    question_source = base if question_variant == 'base' else para
    row = {key: base[key] for key in ('root_id', *SEMANTIC_FIELDS)}
    row.update({
        'case_id': 'FF-UB-05:' + cell + ':' + base['family_id'],
        'split': 'DEV',
        'variant': cell,
        'observation_text': obs_source['observation_text'],
        'question': question_source['question'],
        'text': 'Observation: ' + obs_source['observation_text'] + '\nQuestion: ' + question_source['question'],
        'observation_source_variant': obs_variant,
        'question_source_variant': question_variant,
        'observation_source_case_id': obs_source['case_id'],
        'question_source_case_id': question_source['case_id'],
        'observation_source_row_sha256': source_digest(obs_source),
        'question_source_row_sha256': source_digest(question_source),
        'observation_sha256': bytes_sha(obs_source['observation_text'].encode('utf-8')),
        'question_sha256': bytes_sha(question_source['question'].encode('utf-8')),
        'semantic_pair_sha256': canonical_sha(list(semantic_key(base))),
    })
    assert all(row[field] == base[field] == para[field] for field in SEMANTIC_FIELDS)
    assert row['root_id'] == base['root_id'] == para['root_id']
    return row


def prepare():
    manifests = verify_inputs()
    assert not OUT.exists(), 'refusing to overwrite the FF-UB-05 identity'
    OUT.mkdir(parents=True)
    dev = list(rows(BASE / 'DEV.jsonl'))
    assert len(dev) == 1836
    pairs = pair_sources(dev)
    by_id = {row['case_id']: index for index, row in enumerate(dev)}
    assert len(by_id) == len(dev)
    prepared = {cell: [compose(pair, cell) for pair in pairs] for cell in CELLS}
    assert all(len(prepared[cell]) == 306 for cell in CELLS)
    assert all(prepared['OO'][i]['case_id'] != prepared['PP'][i]['case_id'] for i in range(306))
    jsonl(OUT / 'CASES.jsonl', (row for cell in CELLS for row in prepared[cell]))
    pairing = []
    for (base, para), cells in zip(pairs, zip(*(prepared[cell] for cell in CELLS))):
        pairing.append({
            'root_id': base['root_id'],
            'family_id': base['family_id'],
            'semantic_pair_sha256': cells[0]['semantic_pair_sha256'],
            'source_case_ids': {'base': base['case_id'], 'paraphrase': para['case_id']},
            'source_row_sha256': {'base': source_digest(base), 'paraphrase': source_digest(para)},
            'source_dev_indices': {'base': by_id[base['case_id']], 'paraphrase': by_id[para['case_id']]},
            'label': base['label'],
        })
    write(OUT / 'PAIRING.json', pairing)
    write(OUT / 'PREPARATION.json', {
        'identity': 'FF-UB-05',
        'status': 'READY_FOR_INFERENCE',
        'inference_only': True,
        'new_texts_to_encode': 612,
        'existing_texts_reused': 612,
        'cells': CELLS,
        'rows_per_cell': 306,
        'paired_units': len(pairs),
        'unique_root_ids': len({base['root_id'] for base, _ in pairs}),
        'unique_family_ids': len({base['family_id'] for base, _ in pairs}),
        'label_counts': {LABELS[label]: count for label, count in sorted(Counter(base['label'] for base, _ in pairs).items())},
        'predicate_counts': dict(Counter(base['predicate'] for base, _ in pairs)),
        'semantic_fields_verified': list(SEMANTIC_FIELDS),
        'base_observations_differ_from_paraphrase': all(base['observation_text'] != para['observation_text'] for base, para in pairs),
        'base_questions_differ_from_paraphrase': all(base['question'] != para['question'] for base, para in pairs),
        'parents': {str(root): manifests[root]['files'].get('DEV.jsonl') for root in (BASE, UB02, UB04)},
        'protected_evaluation_opened': False,
    })
    print('PREPARED', len(pairs), 'paired semantic cases; 612 new texts', flush=True)


if __name__ == '__main__':
    prepare()
