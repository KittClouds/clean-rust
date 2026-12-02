"""Fresh-name, locally stipulated lexical challenge for frozen SSA-D05 heads."""
from __future__ import annotations

import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROTOCOL = json.loads((HERE / 'PROTOCOL-v01.json').read_text(encoding='utf-8'))
REFERENCE_TIME = '2026-10-18T00:00:00Z'


def build_panel() -> tuple[list[dict], list[dict]]:
    rows, targets = [], []
    for pair_i, (name_a, name_b) in enumerate(PROTOCOL['panel']['fresh_name_pairs']):
        square_id = f'lex-square-{pair_i:02d}'
        for voice in ('active', 'passive'):
            for direction in (0, 1):
                agent, recipient = ((name_a, name_b) if direction == 0 else (name_b, name_a))
                if voice == 'active':
                    text = f'{agent} places confidence in {recipient}.'
                else:
                    text = f'Confidence is placed in {recipient} by {agent}.'
                row_id = f'lex-row-{len(rows):03d}'
                rows.append({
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
                })
                targets.append({
                    'id': row_id,
                    'square_id': square_id,
                    'voice': voice,
                    'direction': direction,
                    'relation': 'TRUSTS',
                    'arguments': {
                        'agent': 'agent-a' if direction == 0 else 'agent-b',
                        'recipient': 'agent-b' if direction == 0 else 'agent-a',
                    },
                })
    verify_panel(rows, targets)
    return rows, targets


def verify_panel(rows: list[dict], targets: list[dict]) -> None:
    if len(rows) != 32 or len(targets) != 32 or len({r['id'] for r in rows}) != 32:
        raise ValueError('D05LEX_CARDINALITY_OR_IDS')
    if any(any(key in row for key in ('family', 'direction', 'square_id', 'relation', 'target'))
           for row in rows):
        raise ValueError('D05LEX_TARGET_LEAKAGE')
    row_ids = {row['id'] for row in rows}
    if {target['id'] for target in targets} != row_ids:
        raise ValueError('D05LEX_TARGET_ID_SET')
    groups: dict[str, list[dict]] = {}
    for target in targets:
        if target['relation'] != 'TRUSTS':
            raise ValueError('D05LEX_RELATION')
        groups.setdefault(target['square_id'], []).append(target)
    if len(groups) != 8:
        raise ValueError('D05LEX_SQUARES')
    for cells in groups.values():
        if {(c['voice'], c['direction']) for c in cells} != {
                ('active', 0), ('active', 1), ('passive', 0), ('passive', 1)}:
            raise ValueError('D05LEX_INCOMPLETE_SQUARE')
        for direction in (0, 1):
            active = next(c for c in cells if c['voice'] == 'active' and c['direction'] == direction)
            passive = next(c for c in cells if c['voice'] == 'passive' and c['direction'] == direction)
            if active['arguments'] != passive['arguments']:
                raise ValueError('D05LEX_VOICE_TARGET_MISMATCH')
        forward = next(c for c in cells if c['direction'] == 0)
        reverse = next(c for c in cells if c['direction'] == 1)
        if (forward['arguments']['agent'] != reverse['arguments']['recipient'] or
                forward['arguments']['recipient'] != reverse['arguments']['agent']):
            raise ValueError('D05LEX_REVERSAL_TARGET_MISMATCH')
