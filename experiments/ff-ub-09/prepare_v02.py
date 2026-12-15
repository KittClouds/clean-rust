"""Versioned 448-row TRAIN contrast set over the same 336 frozen TRAIN families."""
from collections import defaultdict

from common import *
from selector import select_evidence


def main():
    parents = verify_inputs(full=True)
    assert read(OUT / 'PRE-FIT-AUDIT.json')['status'] == 'PRE_FIT_PUBLIC_CLAUSE_AUDIT_PASS'
    compiler = frozen('compiler', UB07)
    base_cases = list(rows(OUT / 'CASES.jsonl'))
    train_base = [x for x in base_cases if x['split'] == 'TRAIN']
    dev = [x for x in base_cases if x['split'] == 'DEV']
    contrasts = list(rows(OUT / 'TRAIN-HOLDER-CONTRASTS.jsonl'))
    assert len(train_base) == 336 and len(contrasts) == 112 and len(dev) == 612
    by_source = {x['case_id']: x for x in train_base}
    train_alt = []
    for item in contrasts:
        source = by_source[item['source_case_id']]
        parsed = compiler.compile_question(item['canonical_question'])
        assert parsed['predicate_text_class'] == 'HOLDS' and parsed['operator_id'] == 'IDENTITY'
        assert parsed['subject'] == item['selected_alternative_holder']
        assert parsed['object_or_state'] == source['selection_trace']['displayed_item_name']
        trace = select_evidence(source['observation_text'], parsed['object_or_state'])
        assert trace == source['selection_trace']
        text = 'Observation: ' + source['observation_text'] + '\nQuestion: ' + parsed['canonical_question']
        train_alt.append({
            'case_id': source['case_id'] + ':ff09-alternate-holder',
            'split': 'TRAIN', 'root_id': source['root_id'], 'family_id': source['family_id'],
            'variant': 'train_alternate_holder', 'predicate': 'HOLDS',
            'query': ['HOLDS', parsed['subject'], parsed['object_or_state']],
            'label': int(item['positive_label']), 'positive_label': int(item['positive_label']),
            'question': item['canonical_question'], 'canonical_question': parsed['canonical_question'],
            'operator_id': 'IDENTITY', 'compiler_trace': parsed,
            'observation_text': source['observation_text'], 'entity_names': source['entity_names'],
            'source_case_id': source['case_id'], 'source_row_sha256': source['source_row_sha256'],
            'derived_query_from_public_observation': True,
            'public_clause_rule': item['public_rule'],
            'selected_alternative_holder': item['selected_alternative_holder'],
            'observation_sha256': source['observation_sha256'],
            'text': text, 'text_sha256': bytes_sha(text.encode('utf-8')),
            'selection_trace': trace,
        })

    cases = [*train_base, *train_alt, *dev]
    train = [x for x in cases if x['split'] == 'TRAIN']
    assert len(train) == 448 and len({x['family_id'] for x in train}) == 336
    train_families = {x['family_id'] for x in train}
    dev_families = {x['family_id'] for x in dev}
    assert not train_families & dev_families, 'TRAIN/DEV family leak'
    unique, index = [], {}
    for row in cases:
        if row['text'] not in index:
            index[row['text']] = len(unique)
            unique.append({'unique_index': len(unique), 'text': row['text'],
                           'text_sha256': row['text_sha256'],
                           'observation_text': row['observation_text'],
                           'canonical_question': row['canonical_question'],
                           'observation_sha256': row['observation_sha256']})
        row['unique_index'] = index[row['text']]
    assert len(unique) == 958
    jsonl(OUT / 'CASES-v02.jsonl', cases)
    jsonl(OUT / 'UNIQUE-TEXTS-v02.jsonl', unique)
    write(OUT / 'PREPARATION-v02.json', {
        'identity': 'FF-UB-09', 'version': 2, 'status': 'PREPARED_NO_MODEL_SCORES',
        'original_train_rows_retained': len(train_base), 'derived_alternate_holder_rows': len(train_alt),
        'train_rows': len(train), 'train_families': len(train_families),
        'dev_rows': len(dev), 'dev_root_families': len(dev_families),
        'train_dev_family_overlap': 0, 'unique_full_texts': len(unique),
        'dev_views': list(VIEWS), 'augmentation': 'one public-clause wrong-holder query for each TRAIN row with selected HOLDS evidence; same observation and item, alternate holder chosen from visible public-fact names excluding item and every observed holder of the item',
        'augmentation_label_source': 'independent public-English HOLDS fact/completeness rule; verified against all 336 existing TRAIN positive targets before augmentation',
        'labels_and_ids_joined_after_selector_return': True,
        'selector_receives_only': ['observation_text', 'displayed_item_name'],
        'training_or_calibration': False, 'dev_neural_scoring': False,
        'new_worlds_generated': False, 'protected_evaluation_opened': False,
        'supersedes': 'PREPARATION.json and DESIGN-FREEZE.json; those 336-row/300-epoch design artifacts are retained as NOT_RUN and were never scored or fit',
        'parents': {str(root): {'identity': manifest.get('identity', root.name),
                                'status': manifest['status'],
                                'run_manifest_sha256': sha(root / 'RUN-MANIFEST.json')}
                    for root, manifest in parents.items()},
    })
    print('PREPARED_V02_NO_SCORING', {'train_rows': len(train), 'train_families': len(train_families),
                                     'alternate_queries': len(train_alt), 'dev': len(dev),
                                     'unique': len(unique), 'family_overlap': 0}, flush=True)


if __name__ == '__main__':
    main()
