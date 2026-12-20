"""Bind existing HOLDS rows to input-only compiler and selector traces."""
from collections import Counter, defaultdict

from common import *
from selector import select_evidence


def _make_case(source, split, compiler):
    parsed = compiler.compile_question(source['question'])
    assert parsed['predicate_text_class'] == 'HOLDS'
    item = parsed['object_or_state']
    # Selector call is deliberately restricted to these two public input strings.
    trace = select_evidence(source['observation_text'], item)
    assert trace['selection_inputs'] == ['observation_text', 'displayed_item_name']
    # Metadata checks happen after the input-only selection call returns.
    assert item == source['entity_names'][source['query'][2]]
    assert parsed['subject'] == source['entity_names'][source['query'][1]]
    y = int(source['label'])
    positive_y = (1 - y if parsed['operator_id'] == 'NOT' and y in (0, 1) else y)
    text = 'Observation: ' + source['observation_text'] + '\nQuestion: ' + parsed['canonical_question']
    return {
        'case_id': source['case_id'], 'split': split, 'root_id': source['root_id'],
        'family_id': source['family_id'], 'variant': source['variant'],
        'predicate': source['predicate'], 'query': source['query'], 'negative': bool(source['negative']),
        'label': y, 'positive_label': positive_y, 'question': source['question'],
        'canonical_question': parsed['canonical_question'], 'operator_id': parsed['operator_id'],
        'compiler_trace': parsed, 'observation_text': source['observation_text'],
        'entity_names': source['entity_names'], 'source_row_sha256': canonical_sha(source),
        'text': text, 'text_sha256': bytes_sha(text.encode('utf-8')),
        'observation_sha256': bytes_sha(source['observation_text'].encode('utf-8')),
        'selection_trace': trace,
    }


def main():
    assert OUT.exists() and not any(OUT.iterdir()), 'refusing to overwrite a nonempty FF-UB-09 output identity'
    parents = verify_inputs(full=True)
    compiler = frozen('compiler', UB07)
    train = [r for r in rows(BASE / 'TRAIN.jsonl') if r['predicate'] == 'HOLDS']
    dev = [r for r in rows(BASE / 'DEV.jsonl') if r['predicate'] == 'HOLDS']
    assert len(train) == 336 and all(r['variant'] == 'base' for r in train)
    assert len(dev) == 612
    cases = [_make_case(r, 'TRAIN', compiler) for r in train]
    cases.extend(_make_case(r, 'DEV', compiler) for r in dev)
    by_root = defaultdict(dict)
    for row in cases:
        if row['split'] == 'DEV':
            by_root[row['root_id']][row['variant']] = row
    assert len(by_root) == 102 and all(set(x) == set(VIEWS) for x in by_root.values())
    assert sum(p['base']['label'] != p['entity_swap']['label'] for p in by_root.values()) == 34

    unique, index = [], {}
    for row in cases:
        text = row['text']
        if text not in index:
            index[text] = len(unique)
            unique.append({
                'unique_index': len(unique), 'text': text,
                'text_sha256': row['text_sha256'], 'observation_text': row['observation_text'],
                'canonical_question': row['canonical_question'],
                'observation_sha256': row['observation_sha256'],
            })
        row['unique_index'] = int(index[text])
    assert len({x['case_id'] for x in cases}) == len(cases)
    jsonl(OUT / 'CASES.jsonl', cases)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    write(OUT / 'PREPARATION.json', {
        'identity': 'FF-UB-09', 'status': 'PREPARED_NO_MODEL_SCORES',
        'training_rows': len(train), 'dev_rows': len(dev), 'dev_root_families': len(by_root),
        'truth_changing_base_entity_swap_roots': 34, 'unique_full_texts': len(unique),
        'dev_views': list(VIEWS), 'all_labels_joined_after_selector_return': True,
        'positive_label_rule': 'natural label is mapped through compiler operator; NOT swaps TRUE/FALSE and preserves UNKNOWN',
        'unique_split_counts': dict(Counter(x['split'] for x in cases)),
        'selection_code_sha256': sha(HERE / 'selector.py'),
        'preparation_code_sha256': sha(HERE / 'prepare.py'),
        'parents': {str(root): {'identity': manifests.get('identity', root.name),
                                'status': manifests['status'],
                                'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json')}
                    for root, manifests in parents.items()},
        'training_or_calibration': False, 'dev_neural_scoring': False,
        'new_worlds_generated': False, 'protected_evaluation_opened': False,
    })
    print('PREPARED_WITHOUT_SCORING', {'train': len(train), 'dev': len(dev),
                                       'roots': len(by_root), 'truth_changing': 34,
                                       'unique': len(unique)}, flush=True)


if __name__ == '__main__':
    main()
