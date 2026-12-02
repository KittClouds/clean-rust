"""SSA-D04 frozen commuting-square panel; synthetic development only."""
from __future__ import annotations

import sys
from pathlib import Path

PARENT = Path(__file__).resolve().parent.parent
if str(PARENT) not in sys.path:
    sys.path.insert(0, str(PARENT))

from graph_v04 import assemble, operator, validate

NAME_PAIRS = (
    ('Avenor', 'Belqis'), ('Cireth', 'Dalmor'), ('Eshka', 'Fyrven'),
    ('Gorali', 'Hesketh'), ('Iverna', 'Jorvik'), ('Kelmor', 'Luthai'),
    ('Mavren', 'Noreth'), ('Othira', 'Pelvek'),
)

# Active/passive pairings are fixed in PROTOCOL-v01 before frozen inference.
FRAMES = (
    ('trust_active_confidence', 'active', '{agent} places confidence in {recipient}.'),
    ('trust_active_regard', 'active', '{agent} regards {recipient} as dependable.'),
    ('trust_active_count', 'active', '{agent} can count on {recipient}.'),
    ('trust_active_deem', 'active', '{agent} deems {recipient} trustworthy.'),
    ('trust_passive_confidence', 'passive', 'Confidence is placed in {recipient} by {agent}.'),
    ('trust_passive_regard', 'passive', '{recipient} is regarded as dependable by {agent}.'),
    ('trust_passive_count', 'passive', '{recipient} can be counted on by {agent}.'),
    ('trust_passive_deem', 'passive', '{recipient} is deemed trustworthy by {agent}.'),
)
REFERENCE_TIME = '2026-10-18T00:00:00Z'


def build_panel() -> tuple[list[dict], list[dict]]:
    rows: list[dict] = []
    references: list[dict] = []
    for frame_id, voice, template in FRAMES:
        for pair_i, (name_a, name_b) in enumerate(NAME_PAIRS):
            for direction in (0, 1):
                agent, recipient = ((name_a, name_b) if direction == 0 else (name_b, name_a))
                text = template.format(agent=agent, recipient=recipient)
                a_id, b_id = f'agent-{pair_i}-a', f'agent-{pair_i}-b'
                row_id = f'd04-{frame_id}-pair-{pair_i:02d}-dir-{direction}'
                family_id = frame_id.rsplit('_', 1)[-1]
                row = dict(
                    id=row_id, family=f'd04-{family_id}-name-pair-{pair_i:02d}',
                    text=text, source_span=[0, len(text)],
                    reference_time=dict(value=REFERENCE_TIME, provenance='PUBLIC_INPUT_METADATA'),
                    entities=[dict(id=a_id, name=name_a, type='agent', aliases=[]),
                              dict(id=b_id, name=name_b, type='agent', aliases=[])],
                    completeness={},
                    d04=dict(construction=frame_id, construction_family=family_id,
                             relation='TRUSTS', pair_index=pair_i,
                             direction=direction, voice=voice),
                )
                agent_id = a_id if agent == name_a else b_id
                recipient_id = b_id if recipient == name_b else a_id
                content = dict(id='content', relation='TRUSTS',
                    arguments=dict(agent=agent_id, recipient=recipient_id), value=None,
                    evidence_intervals=[[0, len(text.rstrip('.'))]])
                assertion = operator('assertion', 'ASSERT', 'content', [[0, len(text)]],
                    operator_time='PRESENT', proposition_time='PRESENT')
                graph = assemble(row, [content], [assertion], ['assertion'], [dict(
                    id='constituent', span=[0, len(text)], root_ids=['assertion'],
                    status='ACCOUNTED', reason=None)])
                validate(row, graph)
                rows.append(row)
                references.append(graph)
    return rows, references


def protocol_frames() -> list[dict]:
    return [dict(family=family, voice=voice, text=template)
            for family, voice, template in FRAMES]


def square_groups(rows: list[dict], metadata: list[dict] | None = None) -> list[dict]:
    meta = metadata if metadata is not None else [row['d04'] for row in rows]
    indexes = {(m['construction_family'], m['pair_index'], m['voice'], m['direction']): i
               for i, m in enumerate(meta)}
    return [dict(family=family, pair_index=pair,
        active_forward=indexes[(family, pair, 'active', 0)],
        active_reverse=indexes[(family, pair, 'active', 1)],
        passive_forward=indexes[(family, pair, 'passive', 0)],
        passive_reverse=indexes[(family, pair, 'passive', 1)])
        for family in ('confidence', 'regard', 'count', 'deem')
        for pair in range(len(NAME_PAIRS))]


def reversal_groups(rows: list[dict], metadata: list[dict] | None = None) -> list[dict]:
    return [dict(family=g['family'], pair_index=g['pair_index'], voice=voice,
                 indexes=[g[f'{voice}_forward'], g[f'{voice}_reverse']])
            for g in square_groups(rows, metadata) for voice in ('active', 'passive')]


def equivalence_groups(rows: list[dict], metadata: list[dict] | None = None) -> list[dict]:
    return [dict(family=g['family'], pair_index=g['pair_index'], direction=direction,
                 active_index=g[f'active_{direction}'], passive_index=g[f'passive_{direction}'])
            for g in square_groups(rows, metadata) for direction in ('forward', 'reverse')]

