"""Frozen synthetic commuting-square panel for SSA-D05."""
from __future__ import annotations

import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROTOCOL = json.loads((HERE / 'PROTOCOL-v01.json').read_text(encoding='utf-8'))
REFERENCE_TIME = '2026-10-18T00:00:00Z'


def build_panel() -> tuple[list[dict], list[dict]]:
    rows: list[dict] = []
    targets: list[dict] = []
    index = 0
    for family_i, frame in enumerate(PROTOCOL['evaluation_panel']['frames_fixed']):
        for pair_i, names in enumerate(PROTOCOL['evaluation_panel']['names_fixed']):
            square_id = f'd05-square-{family_i:02d}-{pair_i:02d}'
            for voice, key in (('active', 'active'), ('passive', 'passive')):
                for direction in (0, 1):
                    agent, recipient = names if direction == 0 else names[::-1]
                    text = frame[key].format(agent=agent, recipient=recipient)
                    row_id = f'd05-case-{index:03d}'
                    rows.append(dict(
                        id=row_id,
                        text=text,
                        source_span=[0, len(text)],
                        reference_time={'value': REFERENCE_TIME,
                                        'provenance': 'PUBLIC_INPUT_METADATA'},
                        entities=[
                            {'id': 'agent-a', 'name': names[0], 'type': 'agent', 'aliases': []},
                            {'id': 'agent-b', 'name': names[1], 'type': 'agent', 'aliases': []},
                        ],
                        completeness={},
                    ))
                    targets.append(dict(
                        id=row_id,
                        square_id=square_id,
                        construction=frame['family'],
                        name_pair_index=pair_i,
                        voice=voice,
                        direction=direction,
                        relation='TRUSTS',
                        arguments={'agent': 'agent-a' if direction == 0 else 'agent-b',
                                   'recipient': 'agent-b' if direction == 0 else 'agent-a'},
                    ))
                    index += 1
    return rows, targets


def canonical_template(text: str, names: tuple[str, str]) -> str:
    for name in sorted(names, key=len, reverse=True):
        text = re.sub(r'(?<!\w)' + re.escape(name) + r'(?!\w)', '<AGENT>', text,
                      flags=re.IGNORECASE)
    text = re.sub(r'[^\w<>]+', ' ', text.lower(), flags=re.UNICODE)
    return re.sub(r'\s+', ' ', text).strip()


def panel_templates() -> set[str]:
    result = set()
    for frame in PROTOCOL['evaluation_panel']['frames_fixed']:
        for key in ('active', 'passive'):
            text = frame[key].format(agent='NAME_A', recipient='NAME_B')
            result.add(canonical_template(text, ('NAME_A', 'NAME_B')))
    return result


def verify_panel_shape(rows: list[dict], targets: list[dict]) -> None:
    expected = PROTOCOL['evaluation_panel']
    if len(rows) != expected['sentences'] or len(targets) != len(rows):
        raise ValueError('D05_PANEL_CARDINALITY')
    if len({row['id'] for row in rows}) != len(rows):
        raise ValueError('D05_DUPLICATE_ROW_ID')
    if any('family' in row or 'direction' in row for row in rows):
        raise ValueError('D05_TARGET_METADATA_IN_INPUT')
    if len(panel_templates()) != 8:
        raise ValueError('D05_TEMPLATE_CARDINALITY')
    by_id = {row['id']: row for row in rows}
    by_square: dict[str, list[dict]] = {}
    for target in targets:
        row = by_id[target['id']]
        if [entity['id'] for entity in row['entities']] != ['agent-a', 'agent-b']:
            raise ValueError('D05_CANDIDATE_ORDER')
        by_square.setdefault(target['square_id'], []).append(target)
        if target['relation'] != 'TRUSTS' or target['arguments']['agent'] == target['arguments']['recipient']:
            raise ValueError('D05_INVALID_TYPED_TARGET')
    if len(by_square) != expected['commuting_squares']:
        raise ValueError('D05_SQUARE_CARDINALITY')
    for cells in by_square.values():
        if len(cells) != 4:
            raise ValueError('D05_SQUARE_CELL_COUNT')
        signatures = {(cell['voice'], cell['direction']) for cell in cells}
        if signatures != {('active', 0), ('active', 1), ('passive', 0), ('passive', 1)}:
            raise ValueError('D05_INCOMPLETE_COMMUTING_SQUARE')
        for direction in (0, 1):
            active = next(c for c in cells if c['voice'] == 'active' and c['direction'] == direction)
            passive = next(c for c in cells if c['voice'] == 'passive' and c['direction'] == direction)
            if active['arguments'] != passive['arguments']:
                raise ValueError('D05_VOICE_MEANING_MISMATCH')
        forward = next(c for c in cells if c['direction'] == 0)
        reverse = next(c for c in cells if c['direction'] == 1)
        if forward['arguments']['agent'] != reverse['arguments']['recipient']:
            raise ValueError('D05_ROLE_REVERSAL_AGENT')
        if forward['arguments']['recipient'] != reverse['arguments']['agent']:
            raise ValueError('D05_ROLE_REVERSAL_RECIPIENT')
