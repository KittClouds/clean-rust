"""Frozen SSA-D03 panel construction and semantic reference checks."""
from __future__ import annotations

import sys
from pathlib import Path

PARENT = Path(__file__).resolve().parent.parent
if str(PARENT) not in sys.path:
    sys.path.insert(0, str(PARENT))

from graph_v04 import assemble, operator, validate

NAME_PAIRS = (
    ('Qelvor', 'Mireth'), ('Tavren', 'Oskai'), ('Yelka', 'Dromin'),
    ('Pavri', 'Kethal'), ('Voren', 'Suleth'), ('Nymra', 'Calveth'),
    ('Eldrin', 'Jasvek'), ('Orlena', 'Feskir'),
)

# Each predicate has two matched active/passive construction pairs.
FRAMES = (
    ('trust_active_placed', 'TRUSTS', 'placed-trust', 'active', '{agent} places trust in {recipient}.'),
    ('trust_passive_placed', 'TRUSTS', 'placed-trust', 'passive', 'Trust is placed in {recipient} by {agent}.'),
    ('trust_active_rely', 'TRUSTS', 'rely', 'active', '{agent} relies on {recipient}.'),
    ('trust_passive_rely', 'TRUSTS', 'rely', 'passive', '{recipient} is relied upon by {agent}.'),
    ('advise_active_give', 'ADVISES', 'give-advice', 'active', '{agent} gives advice to {recipient}.'),
    ('advise_passive_give', 'ADVISES', 'give-advice', 'passive', 'Advice is given to {recipient} by {agent}.'),
    ('advise_active_counsel', 'ADVISES', 'counsel', 'active', '{agent} counsels {recipient}.'),
    ('advise_passive_counsel', 'ADVISES', 'counsel', 'passive', '{recipient} is counseled by {agent}.'),
)
REFERENCE_TIME = '2026-10-18T00:00:00Z'


def build_panel() -> tuple[list[dict], list[dict]]:
    rows: list[dict] = []
    references: list[dict] = []
    for frame_id, relation, pair_style, voice, template in FRAMES:
        for pair_i, (name_a, name_b) in enumerate(NAME_PAIRS):
            for direction in (0, 1):
                agent, recipient = ((name_a, name_b) if direction == 0 else (name_b, name_a))
                text = template.format(agent=agent, recipient=recipient)
                a_id, b_id = f'agent-{pair_i}-a', f'agent-{pair_i}-b'
                row_id = f'd03-{frame_id}-pair-{pair_i:02d}-dir-{direction}'
                row = dict(
                    id=row_id, family=f'd03-name-pair-{pair_i:02d}', text=text,
                    source_span=[0, len(text)],
                    reference_time=dict(value=REFERENCE_TIME, provenance='PUBLIC_INPUT_METADATA'),
                    entities=[dict(id=a_id, name=name_a, type='agent', aliases=[]),
                              dict(id=b_id, name=name_b, type='agent', aliases=[])],
                    completeness={},
                    d03=dict(construction=frame_id, relation=relation, pair_index=pair_i,
                             direction=direction, pair_style=pair_style, voice=voice),
                )
                agent_id = a_id if agent == name_a else b_id
                recipient_id = b_id if recipient == name_b else a_id
                content = dict(id='content', relation=relation,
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


def _metadata(rows: list[dict], metadata: list[dict] | None) -> list[dict]:
    return metadata if metadata is not None else [row['d03'] for row in rows]


def reversal_groups(rows: list[dict], metadata: list[dict] | None = None) -> list[dict]:
    groups: dict[tuple[str, int], list[int]] = {}
    for i, item in enumerate(_metadata(rows, metadata)):
        key = (item['construction'], item['pair_index'])
        groups.setdefault(key, []).append(i)
    return [dict(construction=key[0], pair_index=key[1], indexes=sorted(indexes))
            for key, indexes in sorted(groups.items())]


def equivalence_groups(rows: list[dict], metadata: list[dict] | None = None) -> list[dict]:
    index = {(item['construction'], item['pair_index'], item['direction']): i
             for i, item in enumerate(_metadata(rows, metadata))}
    result = []
    for relation, prefix, styles in (
        ('TRUSTS', 'trust', ('placed', 'rely')),
        ('ADVISES', 'advise', ('give', 'counsel')),
    ):
        for pair_i in range(len(NAME_PAIRS)):
            for direction in (0, 1):
                for style in styles:
                    active = f'{prefix}_active_{style}'
                    passive = f'{prefix}_passive_{style}'
                    result.append(dict(relation=relation, pair_index=pair_i, direction=direction,
                        pair_style=style, active_index=index[(active, pair_i, direction)],
                        passive_index=index[(passive, pair_i, direction)]))
    return result
