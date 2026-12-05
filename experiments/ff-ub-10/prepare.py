"""Freeze four fixed TRAIN name renderings without loading the encoder or head."""
from collections import defaultdict
import re

import numpy as np

from common import *
from nameview import (LANE_SIZE, NAME_SEED, POOL_SIZE, inverse_mapping,
                      make_entity_mapping, make_name_pool, replace_names, text_mapping)


def main():
    parents = verify_inputs(full=True)
    assert not OUT.exists(), f'output identity already exists; preserve it and version repairs: {OUT}'
    OUT.mkdir(parents=True)
    cases = list(rows(UB09 / 'CASES-v02.jsonl'))
    train = [x for x in cases if x['split'] == 'TRAIN']
    dev = [x for x in cases if x['split'] == 'DEV']
    assert len(train) == 448 and len(dev) == 612
    assert len({x['family_id'] for x in train}) == 336
    assert not ({x['family_id'] for x in train} & {x['family_id'] for x in dev})
    assert len({x['case_id'] for x in train}) == len(train)
    assert len({x['root_id'] for x in train}) == 336
    assert all(x['predicate'] == 'HOLDS' for x in train)
    assert all(x['positive_label'] in (0, 1, 2) for x in train)

    # Held names are read only to construct an exclusion set; no DEV labels or
    # performance summaries are used to choose mappings or training schedule.
    held_renamed = [x for x in dev if x['variant'] == 'renamed']
    assert len(held_renamed) == 102
    held_names = set()
    for row in held_renamed:
        held_names.update(str(v) for v in row['entity_names'].values())
        held_names.add(row['compiler_trace']['subject'])
        held_names.add(row['compiler_trace']['object_or_state'])
        held_names.add(row['selection_trace']['displayed_item_name'])
    train_names = {str(v) for row in train for v in row['entity_names'].values()}
    excluded = held_names | train_names
    pool = make_name_pool(excluded, seed=NAME_SEED, pool_size=POOL_SIZE)
    assert len(pool) == POOL_SIZE and len({x.casefold() for x in pool}) == POOL_SIZE
    assert not ({x.casefold() for x in pool} & {x.casefold() for x in excluded})

    compiler = frozen('compiler', UB07)
    selector = frozen('selector', UB09)
    public = public_clause()
    by_family = defaultdict(list)
    for row in train:
        by_family[row['family_id']].append(row)
    family_ids = sorted(by_family)
    assert len(family_ids) == 336
    mappings = {}
    mapping_rows = []
    entity_counts = []
    for family in family_ids:
        group = by_family[family]
        entity_names = group[0]['entity_names']
        assert all(r['entity_names'] == entity_names for r in group), (family, 'entity map mismatch')
        entity_counts.append(len(entity_names))
        for view in range(4):
            id_map = (dict(entity_names) if view == 0 else
                      make_entity_mapping(entity_names, family, view, pool))
            by_id_text = text_mapping(entity_names, id_map)
            mappings[(family, view)] = by_id_text
            mapping_rows.append({
                'family_id': family, 'root_id': group[0]['root_id'],
                'rendering_id': view,
                'rendering_kind': 'original_names' if view == 0 else f'rename_{view}',
                'entity_id_to_display_name': id_map,
                'original_display_to_rendered_name': by_id_text,
                'source_case_ids': sorted(r['case_id'] for r in group),
            })

    unique = []
    unique_index = {}
    rendering_rows = []
    for row in train:
        family = row['family_id']
        for view in range(4):
            mapping = mappings[(family, view)]
            observation = replace_names(row['observation_text'], mapping)
            question = replace_names(row['canonical_question'], mapping)
            parsed = compiler.compile_question(question)
            assert parsed['status'] == 'COMPILED' and parsed['predicate_text_class'] == 'HOLDS'
            assert parsed['operator_id'] == 'IDENTITY'
            assert parsed['subject'] == mapping[row['compiler_trace']['subject']]
            assert parsed['object_or_state'] == mapping[row['compiler_trace']['object_or_state']]
            text = 'Observation: ' + observation + '\nQuestion: ' + parsed['canonical_question']
            original_parsed = compiler.compile_question(row['canonical_question'])
            assert parsed['canonical_question'] == replace_names(original_parsed['canonical_question'], mapping)
            inverse = inverse_mapping(mapping)
            assert replace_names(observation, inverse) == row['observation_text'], (row['case_id'], view, 'observation inverse')
            assert replace_names(question, inverse) == row['canonical_question'], (row['case_id'], view, 'question inverse')

            trace = selector.select_evidence(observation, parsed['object_or_state'])
            source_trace = row['selection_trace']
            assert trace['candidate_fact_count'] == source_trace['candidate_fact_count'], (row['case_id'], view, 'selected count')
            assert not trace['control_shortage']
            recovered = [replace_names(s['text'], inverse) for s in trace['candidate_fact_spans']]
            expected = [s['text'] for s in source_trace['candidate_fact_spans']]
            assert recovered == expected, (row['case_id'], view, 'candidate evidence semantics')
            recovered_closure = [replace_names(s['text'], inverse) for s in trace['closure_spans']]
            expected_closure = [s['text'] for s in source_trace['closure_spans']]
            assert recovered_closure == expected_closure, (row['case_id'], view, 'closure semantics')

            pub = public.public_observation(observation)
            replay_label = public.hols_truth(pub, parsed['subject'], parsed['object_or_state'])
            assert replay_label == int(row['positive_label']), (row['case_id'], view, 'public label changed')
            digest = bytes_sha(text.encode('utf-8'))
            if text not in unique_index:
                unique_index[text] = len(unique)
                unique.append({'unique_index': len(unique), 'text': text,
                               'text_sha256': digest, 'observation_text': observation,
                               'canonical_question': parsed['canonical_question'],
                               'family_id': family, 'rendering_id': view})
            else:
                assert unique[unique_index[text]]['text_sha256'] == digest
            rendering_rows.append({
                'case_id': row['case_id'], 'source_case_sha256': canonical_sha(row),
                'source_positive_label': int(row['positive_label']),
                'family_id': family, 'root_id': row['root_id'],
                'variant': row['variant'], 'rendering_id': view,
                'rendering_kind': 'original_names' if view == 0 else f'rename_{view}',
                'operator_id': row['operator_id'], 'compiled_operator_id': parsed['operator_id'],
                'question': parsed['canonical_question'], 'observation_text': observation,
                'text': text, 'text_sha256': digest,
                'unique_index': unique_index[text], 'selection_trace': trace,
                'public_label_replay': replay_label,
            })

    assert len(rendering_rows) == 448 * 4 == 1792
    assert len(unique) >= 448
    assert all(unique[i]['text'] == next(r['text'] for r in rendering_rows if r['unique_index'] == i)
               for i in range(len(unique)))
    # The original-name rendering must be a byte-for-byte exact FF-UB-09 input.
    parent_features = np.load(UB09 / 'candidate-features-v02.npy', mmap_mode='r')
    for row in rendering_rows:
        if row['rendering_id'] == 0:
            parent = next(x for x in train if x['case_id'] == row['case_id'])
            assert row['text'] == parent['text'] and row['text_sha256'] == parent['text_sha256']
    assert parent_features.shape == (958, 1536)

    schedule = np.random.default_rng(SAMPLER_SEED).integers(
        0, 4, size=(EPOCHS, len(family_ids)), dtype=np.uint8)
    assert schedule.shape == (225, 336)
    save_npy(OUT / 'SAMPLING-SCHEDULE.npy', schedule)
    jsonl(OUT / 'SAMPLING-ROOTS.jsonl', ({
        'schedule_index': i, 'family_id': family,
        'root_id': by_family[family][0]['root_id'],
    } for i, family in enumerate(family_ids)))
    jsonl(OUT / 'NAME-MAPPINGS.jsonl', mapping_rows)
    jsonl(OUT / 'TRAIN-RENDERINGS.jsonl', rendering_rows)
    jsonl(OUT / 'UNIQUE-TRAIN-TEXTS.jsonl', unique)
    write(OUT / 'NAME-POOL.json', {
        'identity': 'FF-UB-10', 'seed': NAME_SEED, 'generator': 'phonotactically varied one/two-syllable onset-vowel-coda templates',
        'names': pool, 'pool_size': len(pool), 'lane_size': LANE_SIZE,
        'lanes_are_disjoint': True,
        'excluded_held_renamed_dev_names_count': len(held_names),
        'excluded_held_renamed_dev_names_sha256': canonical_sha(sorted(x.casefold() for x in held_names)),
        'excluded_original_train_names_count': len(train_names),
        'excluded_original_train_names_sha256': canonical_sha(sorted(x.casefold() for x in train_names)),
        'case_insensitive_disjoint_from_exclusions': True,
        'name_pool_sha256': canonical_sha(pool),
    })
    schedule_hist = np.bincount(schedule.reshape(-1), minlength=4).tolist()
    write(OUT / 'PREPARATION.json', {
        'identity': 'FF-UB-10', 'status': 'PREPARED_NO_ENCODER_OR_HEAD_SCORING',
        'parent': str(UB09), 'parent_manifest_sha256': sha(UB09 / 'RUN-MANIFEST.json'),
        'train_rows': len(train), 'train_families': len(family_ids),
        'dev_rows': len(dev), 'dev_families': len({x['family_id'] for x in dev}),
        'train_dev_family_overlap': 0, 'renderings_per_family': 4,
        'rendering_count': len(rendering_rows), 'unique_train_texts': len(unique),
        'new_unique_renamed_train_texts': len(unique) - 448,
        'min_entities_per_family': min(entity_counts), 'max_entities_per_family': max(entity_counts),
        'renamed_dev_names_exclusion_count': len(held_names),
        'name_pool_size': len(pool), 'per_view_name_lanes': LANE_SIZE,
        'sampling_schedule_shape': list(schedule.shape), 'sampling_seed': SAMPLER_SEED,
        'schedule_rendering_counts': schedule_hist,
        'each_root_epoch_draw_shared_by_original_and_contrast': True,
        'original_rendering_exact_text_reuse': True,
        'label_changes': 0, 'public_clause_label_replays': len(rendering_rows),
        'new_worlds_generated': False, 'dev_performance_used_for_design': False,
        'encoder_loaded': False, 'head_loaded_or_trained': False,
        'protected_evaluation_opened': False,
        'training_source_rows': 'sealed FF-UB-09 v02 448 HOLDS rows; same 336 families including its 112 public wrong-holder contrasts',
    })
    print('PREPARED_NO_NEURAL_ACCESS', {
        'train_rows': len(train), 'families': len(family_ids), 'renderings': len(rendering_rows),
        'unique_texts': len(unique), 'new_renamed_texts': len(unique) - 448,
        'held_names_excluded': len(held_names), 'schedule_draws': schedule_hist,
    }, flush=True)


if __name__ == '__main__':
    main()
