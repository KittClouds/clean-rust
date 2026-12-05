"""Deterministic, locally stipulated D07 training and crossed audit panels."""
from __future__ import annotations

import json
import random
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROTOCOL = json.loads((HERE / 'PROTOCOL-v01.json').read_text(encoding='utf-8'))
REFERENCE_TIME = '2026-10-18T00:00:00Z'
CELLS = (('active', 0), ('active', 1), ('passive', 0), ('passive', 1))
TRAIN_IDS = tuple(frame['id'] for frame in PROTOCOL['frames']['training'])
LOW_IDS = tuple(PROTOCOL['treatment']['low_diversity']['family_ids'])
FAMILIAR_IDS = tuple(PROTOCOL['evaluation']['familiar_construction_families'])
HELDOUT_IDS = tuple(PROTOCOL['evaluation']['heldout_construction_families'])


def synthetic_name_pool(forbidden: set[str] | None = None) -> list[str]:
    """Use one balanced pseudo-name grammar; choose names independently of roles."""
    forbidden = {name.casefold() for name in (forbidden or set())}
    left = ('Aev', 'Brel', 'Cyr', 'Dov', 'Esh', 'Fyr', 'Grel', 'Hov',
            'Ith', 'Jel', 'Kyr', 'Leth', 'Mav', 'Nyr', 'Osk', 'Pev')
    right = ('dren', 'veth', 'mora', 'lian', 'sken', 'vara', 'thor', 'neth',
             'dessa', 'vorn', 'rith', 'mela', 'zari', 'orin', 'tali', 'vash')
    names = sorted({a + b for a in left for b in right})
    random.Random(PROTOCOL['training']['randomization']['name_pool_seed']).shuffle(names)
    return [name for name in names if name.casefold() not in forbidden]


def select_name_rosters(forbidden: set[str] | None = None) -> dict[str, list[list[str]]]:
    names = synthetic_name_pool(forbidden)
    if len(names) < 64:
        raise ValueError('D07_SYNTHETIC_NAME_POOL_EXHAUSTED')
    selected = names[:64]
    return {
        'training': [selected[i:i + 8] for i in range(0, 32, 8)],
        'fresh': [selected[i:i + 8] for i in range(32, 64, 8)],
    }


def _minimal_input(row_id: str, text: str, name_a: str, name_b: str) -> dict:
    return {
        'id': row_id,
        'text': text,
        'source_span': [0, len(text)],
        'reference_time': {'value': REFERENCE_TIME,
                           'provenance': 'PUBLIC_INPUT_METADATA'},
        'entities': [
            {'id': 'agent-a', 'name': name_a, 'type': 'agent', 'aliases': []},
            {'id': 'agent-b', 'name': name_b, 'type': 'agent', 'aliases': []},
        ],
        'completeness': {},
    }


def _frame_by_id(frame_id: str) -> dict:
    for frame in (*PROTOCOL['frames']['training'], *PROTOCOL['frames']['heldout']):
        if frame['id'] == frame_id:
            return frame
    raise KeyError('D07_UNKNOWN_FRAME:' + frame_id)


def _render(frame_id: str, voice: str, direction: int,
            names: list[str] | tuple[str, str]) -> tuple[str, str, str]:
    if voice not in {'active', 'passive'} or direction not in {0, 1}:
        raise ValueError('D07_BAD_CELL')
    agent, recipient = (names[direction], names[1 - direction])
    frame = _frame_by_id(frame_id)
    return frame[voice].format(agent=agent, recipient=recipient), agent, recipient


def _training_specs(rosters: list[list[str]]) -> list[dict]:
    specs = []
    for panel_i, roster in enumerate(rosters):
        for pair_i in range(4):
            a_i, b_i = pair_i * 2, pair_i * 2 + 1
            world_id = f'world-{panel_i:02d}-{pair_i:02d}'
            specs.append({'world_id': world_id, 'panel_index': panel_i,
                          'pair_index': pair_i, 'names': [roster[a_i], roster[b_i]]})
    if len(specs) != 16:
        raise ValueError('D07_TRAIN_WORLD_COUNT')
    return specs


def _training_family_map(specs: list[dict]) -> dict[str, dict[str, str]]:
    by_world = {'low_diversity': {}, 'high_diversity': {}}
    rng = random.Random(PROTOCOL['training']['randomization']['family_assignment_seed'])
    low_assignments = []
    for _ in range(4):
        local = [LOW_IDS[0], LOW_IDS[0], LOW_IDS[1], LOW_IDS[1]]
        rng.shuffle(local)
        low_assignments.extend(local)
    high_assignments = list(TRAIN_IDS)
    rng.shuffle(high_assignments)
    for index, spec in enumerate(specs):
        by_world['low_diversity'][spec['world_id']] = low_assignments[index]
        by_world['high_diversity'][spec['world_id']] = high_assignments[index]
    return by_world


def build_training(rosters: list[list[str]], row_order_seed: int | None = None
                   ) -> tuple[list[dict], list[dict], dict]:
    specs = _training_specs(rosters)
    family_map = _training_family_map(specs)
    matched_cells = [(spec, voice, direction) for spec in specs
                     for voice, direction in CELLS]
    rng = random.Random(row_order_seed or
                        PROTOCOL['training']['randomization']['row_order_seed'])
    rng.shuffle(matched_cells)
    staged: list[tuple[str, dict, dict]] = []
    for spec, voice, direction in matched_cells:
        for arm in ('low_diversity', 'high_diversity'):
            family = family_map[arm][spec['world_id']]
            text, agent_name, recipient_name = _render(
                family, voice, direction, spec['names'])
            staged.append((arm, spec, {
                'family': family, 'voice': voice, 'direction': direction,
                'text': text, 'agent_name': agent_name,
                'recipient_name': recipient_name,
                'target_class': direction,
            }))
    id_slots = list(range(len(staged)))
    random.Random(PROTOCOL['training']['randomization']['opaque_id_seed']).shuffle(id_slots)
    inputs: list[dict] = []
    targets: list[dict] = []
    for (arm, spec, cell), id_slot in zip(staged, id_slots):
        row_id = f'd07-fit-{id_slot:03d}'
        row = _minimal_input(row_id, cell['text'], *spec['names'])
        inputs.append(row)
        targets.append({
            'id': row_id,
            'arm': arm,
            'world_id': spec['world_id'],
            'panel_index': spec['panel_index'],
            'construction_family': cell['family'],
            'voice': cell['voice'],
            'direction': cell['direction'],
            'relation': 'TRUSTS',
            'arguments': {'agent': 'agent-a' if cell['direction'] == 0 else 'agent-b',
                          'recipient': 'agent-b' if cell['direction'] == 0 else 'agent-a'},
            'target_class': cell['target_class'],
        })
    validate_training(inputs, targets, rosters)
    return inputs, targets, family_map


def _evaluation_specs(rosters: dict[str, list[list[str]]]) -> list[dict]:
    specs = []
    # This second perfect matching shares no edge with the training matching.
    eval_edges = ((0, 2), (1, 3), (4, 6), (5, 7))
    for name_status in ('familiar_names', 'new_names'):
        roster_key = 'training' if name_status == 'familiar_names' else 'fresh'
        for panel_i, roster in enumerate(rosters[roster_key]):
            for pair_i, (a_i, b_i) in enumerate(eval_edges):
                world_id = f'paired-world-{panel_i:02d}-{pair_i:02d}'
                specs.append({'name_status': name_status, 'panel_index': panel_i,
                              'world_id': world_id, 'pair_index': pair_i,
                              'names': [roster[a_i], roster[b_i]]})
    return specs


def build_evaluation(rosters: dict[str, list[list[str]]], row_order_seed: int | None = None
                     ) -> tuple[list[dict], list[dict]]:
    staged: list[tuple[dict, str, str, int, str, str, str]] = []
    for spec in _evaluation_specs(rosters):
        for construction_status, family_ids in (
                ('familiar_construction', FAMILIAR_IDS),
                ('heldout_construction', HELDOUT_IDS)):
            for family_index, family in enumerate(family_ids):
                for voice, direction in CELLS:
                    text, agent_name, recipient_name = _render(
                        family, voice, direction, spec['names'])
                    staged.append((spec, construction_status, family,
                                   family_index, voice, direction, text))
    rng = random.Random(row_order_seed or
                        (PROTOCOL['training']['randomization']['row_order_seed'] + 1))
    rng.shuffle(staged)
    inputs: list[dict] = []
    targets: list[dict] = []
    for index, (spec, construction_status, family, family_index,
                voice, direction, text) in enumerate(staged):
        row_id = f'd07-audit-{index:03d}'
        row = _minimal_input(row_id, text, *spec['names'])
        inputs.append(row)
        targets.append({
            'id': row_id,
            'square_id': f"{spec['name_status']}|{construction_status}|{spec['panel_index']:02d}|{spec['pair_index']:02d}|{family_index}",
            'world_id': spec['world_id'],
            'name_status': spec['name_status'],
            'construction_status': construction_status,
            'panel_index': spec['panel_index'],
            'pair_index': spec['pair_index'],
            'family_index': family_index,
            'construction_family': family,
            'voice': voice,
            'direction': direction,
            'relation': 'TRUSTS',
            'arguments': {'agent': 'agent-a' if direction == 0 else 'agent-b',
                          'recipient': 'agent-b' if direction == 0 else 'agent-a'},
            'target_class': direction,
        })
    validate_evaluation(inputs, targets, rosters)
    return inputs, targets


def validate_training(inputs: list[dict], targets: list[dict],
                      rosters: list[list[str]]) -> None:
    if len(inputs) != 128 or len(targets) != 128:
        raise ValueError('D07_MATCHED_FIT_ROW_COUNT')
    if len({row['id'] for row in inputs}) != 128:
        raise ValueError('D07_FIT_DUPLICATE_ID')
    if any(set(row) != {'id', 'text', 'source_span', 'reference_time',
                        'entities', 'completeness'} for row in inputs):
        raise ValueError('D07_FIT_INPUT_TARGET_LEAKAGE')
    rows_by_arm: dict[str, list[dict]] = {'low_diversity': [], 'high_diversity': []}
    groups: dict[tuple[str, str], list[dict]] = {}
    by_id = {row['id']: row for row in inputs}
    for target in targets:
        if target['arm'] not in rows_by_arm:
            raise ValueError('D07_UNKNOWN_TRAIN_TREATMENT')
        row = by_id[target['id']]
        rows_by_arm[target['arm']].append(target)
        groups.setdefault((target['arm'], target['world_id']), []).append(target)
        if target['relation'] != 'TRUSTS' or target['target_class'] != target['direction']:
            raise ValueError('D07_BAD_TRAIN_TARGET')
        if target['arguments'] != {'agent': 'agent-a' if target['direction'] == 0 else 'agent-b',
                                   'recipient': 'agent-b' if target['direction'] == 0 else 'agent-a'}:
            raise ValueError('D07_BAD_ORDERED_ROLES')
        if len(row['entities']) != 2 or [e['id'] for e in row['entities']] != ['agent-a', 'agent-b']:
            raise ValueError('D07_CANDIDATE_ORDER')
    for arm, arm_targets in rows_by_arm.items():
        if len(arm_targets) != 64:
            raise ValueError('D07_TREATMENT_DOSE:' + arm)
        families = {target['construction_family'] for target in arm_targets}
        expected = set(LOW_IDS) if arm == 'low_diversity' else set(TRAIN_IDS)
        if families != expected:
            raise ValueError('D07_FAMILY_DIVERSITY:' + arm)
        counts = {family: sum(t['construction_family'] == family for t in arm_targets)
                  for family in families}
        expected_count = 32 if arm == 'low_diversity' else 4
        if set(counts.values()) != {expected_count}:
            raise ValueError('D07_FAMILY_BALANCE:' + arm)
    if len(groups) != 32 or any(len(cells) != 4 for cells in groups.values()):
        raise ValueError('D07_TRAIN_SQUARE_LAYOUT')
    expected_cells = {(voice, direction) for voice, direction in CELLS}
    for cells in groups.values():
        if {(x['voice'], x['direction']) for x in cells} != expected_cells:
            raise ValueError('D07_TRAIN_SQUARE_INCOMPLETE')
    if len(rosters) != 4 or any(len(roster) != 8 for roster in rosters):
        raise ValueError('D07_TRAIN_ROSTER_SHAPE')


def validate_evaluation(inputs: list[dict], targets: list[dict],
                        rosters: dict[str, list[list[str]]]) -> None:
    if len(inputs) != 512 or len(targets) != 512:
        raise ValueError('D07_AUDIT_ROW_COUNT')
    if len({row['id'] for row in inputs}) != len(inputs):
        raise ValueError('D07_AUDIT_DUPLICATE_ID')
    if any(set(row) != {'id', 'text', 'source_span', 'reference_time',
                        'entities', 'completeness'} for row in inputs):
        raise ValueError('D07_AUDIT_INPUT_TARGET_LEAKAGE')
    by_id = {row['id']: row for row in inputs}
    matrix_groups: dict[tuple[str, str], list[dict]] = {}
    square_groups: dict[str, list[dict]] = {}
    for target in targets:
        row = by_id[target['id']]
        matrix = (target['name_status'], target['construction_status'])
        matrix_groups.setdefault(matrix, []).append(target)
        square_groups.setdefault(target['square_id'], []).append(target)
        if target['target_class'] != target['direction'] or target['relation'] != 'TRUSTS':
            raise ValueError('D07_AUDIT_BAD_TARGET')
        if len(row['entities']) != 2 or [e['id'] for e in row['entities']] != ['agent-a', 'agent-b']:
            raise ValueError('D07_AUDIT_CANDIDATE_ORDER')
    if len(matrix_groups) != 4:
        raise ValueError('D07_MATRIX_CELL_COUNT')
    if any(len(rows) != 128 for rows in matrix_groups.values()):
        raise ValueError('D07_MATRIX_CELL_SUPPORT')
    if len(square_groups) != 128 or any(len(rows) != 4 for rows in square_groups.values()):
        raise ValueError('D07_SQUARE_SUPPORT')
    expected_cells = {(voice, direction) for voice, direction in CELLS}
    if any({(x['voice'], x['direction']) for x in rows} != expected_cells
           for rows in square_groups.values()):
        raise ValueError('D07_SQUARE_INCOMPLETE')
    names = {status: {name.casefold() for roster in rosters[key] for name in roster}
             for status, key in (('familiar_names', 'training'), ('new_names', 'fresh'))}
    if names['familiar_names'] & names['new_names']:
        raise ValueError('D07_NAME_STATUS_OVERLAP')
    if any({e['name'].casefold() for e in row['entities']} !=
           names[target['name_status']] & {e['name'].casefold() for e in row['entities']}
           for target in targets for row in [by_id[target['id']]]):
        raise ValueError('D07_NAME_STATUS_MEMBERSHIP')


def anonymized_template(text: str, names: tuple[str, str]) -> str:
    for name in sorted(names, key=len, reverse=True):
        text = re.sub(r'(?<!\w)' + re.escape(name) + r'(?!\w)', '<ENTITY>', text,
                      flags=re.IGNORECASE)
    text = re.sub(r'[^\w<>]+', ' ', text.lower(), flags=re.UNICODE)
    return re.sub(r'\s+', ' ', text).strip()
