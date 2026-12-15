"""Input-only invariants for whole-token name augmentation and frozen semantics."""
from collections import defaultdict

import numpy as np

from common import *
from nameview import LANE_SIZE, inverse_mapping, replace_names


def main():
    # Simultaneous mapping must not cascade when an alias is another source name.
    assert replace_names("Mira holds Sana. Mira's state is inactive.",
                         {'Mira': 'Sana', 'Sana': 'Mira'}) == \
           "Sana holds Mira. Sana's state is inactive."
    # Whole-token boundaries distinguish names with a shared prefix.
    assert replace_names('Ann holds Anna. Ann2 is inactive.',
                         {'Ann': 'Riva', 'Anna': 'Toren'}) == \
           'Riva holds Toren. Ann2 is inactive.'

    frozen_names = read(OUT / 'NAME-POOL.json')
    pool = frozen_names['names']
    assert len(pool) == 3072 and len({x.casefold() for x in pool}) == len(pool)
    assert len(set(pool[:LANE_SIZE]) & set(pool[LANE_SIZE:2 * LANE_SIZE])) == 0
    assert len(set(pool[:LANE_SIZE]) & set(pool[2 * LANE_SIZE:])) == 0
    assert len(set(pool[LANE_SIZE:2 * LANE_SIZE]) & set(pool[2 * LANE_SIZE:])) == 0

    cases = list(rows(UB09 / 'CASES-v02.jsonl'))
    train = [x for x in cases if x['split'] == 'TRAIN']
    dev_renamed = [x for x in cases if x['split'] == 'DEV' and x['variant'] == 'renamed']
    held = {str(v).casefold() for r in dev_renamed for v in r['entity_names'].values()}
    original = {str(v).casefold() for r in train for v in r['entity_names'].values()}
    aliases = {x.casefold() for x in pool}
    assert aliases.isdisjoint(held) and aliases.isdisjoint(original)

    mappings = list(rows(OUT / 'NAME-MAPPINGS.jsonl'))
    renderings = list(rows(OUT / 'TRAIN-RENDERINGS.jsonl'))
    assert len(mappings) == 336 * 4 and len(renderings) == 448 * 4
    by_mapping = {(x['family_id'], x['rendering_id']): x for x in mappings}
    groups = defaultdict(list)
    for row in renderings:
        groups[row['case_id']].append(row)
    assert len(groups) == 448
    for case_id, items in groups.items():
        assert {x['rendering_id'] for x in items} == {0, 1, 2, 3}, case_id
        items.sort(key=lambda x: x['rendering_id'])
        assert items[0]['text'] == next(x['text'] for x in train if x['case_id'] == case_id)
        for item in items:
            mapping_row = by_mapping[(item['family_id'], item['rendering_id'])]
            text_map = mapping_row['original_display_to_rendered_name']
            inverse = inverse_mapping(text_map)
            assert replace_names(item['observation_text'], inverse) == \
                   next(x['observation_text'] for x in train if x['case_id'] == case_id)
            assert replace_names(item['question'], inverse) == \
                   next(x['canonical_question'] for x in train if x['case_id'] == case_id)
            assert item['source_positive_label'] == item['public_label_replay']
    # Same family rendering is shared across the retained positive and derived contrast rows.
    for family in {x['family_id'] for x in train}:
        family_cases = {x['case_id'] for x in train if x['family_id'] == family}
        family_maps = [by_mapping[(family, view)] for view in range(4)]
        assert len(family_maps) == 4
        for case_id in family_cases:
            assert {x['rendering_id'] for x in groups[case_id]} == {0, 1, 2, 3}

    schedule = np.load(OUT / 'SAMPLING-SCHEDULE.npy', allow_pickle=False)
    assert schedule.shape == (225, 336) and schedule.dtype == np.uint8
    assert set(np.unique(schedule).tolist()) == {0, 1, 2, 3}
    result = {
        'identity': 'FF-UB-10', 'status': 'PASS',
        'whole_token_simultaneous_replacement_tests': 2,
        'pool_exclusion_and_lane_tests': 4,
        'rendering_inverse_roundtrips': len(renderings),
        'shared_family_map_checks': len(train),
        'public_label_equalities': len(renderings),
        'schedule_shape': list(schedule.shape),
        'dev_scores_read': False, 'encoder_loaded': False,
    }
    write(OUT / 'TESTS.json', result)
    print('FF10_INPUT_ONLY_TESTS_PASS', result, flush=True)


if __name__ == '__main__':
    main()
