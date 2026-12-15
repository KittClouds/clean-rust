"""Prospectively fixed nested support curriculum and final D06 panels."""
from __future__ import annotations

import json
import random
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROTOCOL = json.loads((HERE / 'PROTOCOL-v01.json').read_text(encoding='utf-8'))
REFERENCE_TIME = '2026-10-18T00:00:00Z'

SUPPORT32 = (
    ('relies_on', '{agent} relies on {recipient}.', '{recipient} is relied on by {agent}.'),
    ('depends_on', '{agent} depends on {recipient}.', '{recipient} is depended on by {agent}.'),
    ('has_faith_in', '{agent} has faith in {recipient}.', 'Faith in {recipient} is held by {agent}.'),
    ('vouches_for', '{agent} vouches for {recipient}.', '{recipient} is vouched for by {agent}.'),
    ('counts_on', '{agent} counts on {recipient}.', '{recipient} is counted on by {agent}.'),
    ('regards_dependable', '{agent} regards {recipient} as dependable.', '{recipient} is regarded as dependable by {agent}.'),
)
SUPPORT64 = (
    ('entrusts_task', '{agent} entrusts the task to {recipient}.', 'The task is entrusted to {recipient} by {agent}.'),
    ('benefit_of_doubt', '{agent} gives {recipient} the benefit of the doubt.', '{recipient} is given the benefit of the doubt by {agent}.'),
    ('takes_at_word', '{agent} takes {recipient} at their word.', '{recipient} is taken at their word by {agent}.'),
    ('leans_for_support', '{agent} leans on {recipient} for support.', '{recipient} is leaned on for support by {agent}.'),
    ('believes_in', '{agent} believes in {recipient}.', '{recipient} is believed in by {agent}.'),
    ('banks_on', '{agent} banks on {recipient}.', '{recipient} is banked on by {agent}.'),
    ('puts_trust_in', '{agent} puts trust in {recipient}.', 'Trust in {recipient} is placed by {agent}.'),
    ('looks_to', '{agent} looks to {recipient}.', '{recipient} is looked to by {agent}.'),
)


def _name_pairs(count: int, seed: int, prefix: str) -> list[tuple[str, str]]:
    rng = random.Random(seed)
    left = ('Aver', 'Bel', 'Cav', 'Dor', 'Esh', 'Fal', 'Gor', 'Hav', 'Ith', 'Jor', 'Kel', 'Lun', 'Mor', 'Ner', 'Oth', 'Pav')
    right = ('dren', 'veth', 'mora', 'lian', 'sken', 'vara', 'thor', 'neth', 'dessa', 'vorn', 'rith', 'mela', 'zari', 'ven', 'tali', 'orin')
    names = {f'{prefix}{a}{b}{i:02d}' for i, a in enumerate(left) for b in right}
    values = sorted(names)
    rng.shuffle(values)
    chosen = values[:count * 2]
    pairs = [(chosen[i * 2], chosen[i * 2 + 1]) for i in range(count)]
    if len({name.casefold() for pair in pairs for name in pair}) != count * 2:
        raise ValueError('D06_SYNTHETIC_NAME_COLLISION')
    return pairs


def build_training_specs(d05_examples: list[dict]) -> tuple[list[dict], dict]:
    base = [row for row in d05_examples if row['arm'] == 'binding_lesson']
    sources = sorted({row['source_id'] for row in base})
    if len(sources) != 8 or len({row['source_family'] for row in base}) != 6:
        raise ValueError('D06_D05_ANCHOR_SUPPORT')
    support32 = _generated_specs(SUPPORT32, 24, 321, 'support32')
    support64 = _generated_specs(SUPPORT64, 32, 641, 'support64')
    outputs = []
    for level, generated in ((8, []), (32, support32), (64, [*support32, *support64])):
        for arm in ('control', 'binding_lesson'):
            rows = [dict(row, support=level, arm=arm) for row in base if row['arm'] == arm]
            if arm == 'control':
                rows = [dict(row, support=level, arm=arm) for row in d05_examples
                        if row['arm'] == 'control' and row['source_id'] in sources]
            for spec in generated:
                rows.extend(_presentations(spec, arm, level))
            if len(rows) != level * 4:
                raise ValueError(f'D06_PRESENTATION_COUNT:{level}:{arm}:{len(rows)}')
            outputs.extend(rows)
    support_receipt = {
        'levels': {
            '8': {'source_examples': 8, 'source_family_count': 6, 'construction_family_count': 1},
            '32': {'source_examples': 32, 'source_family_count': 12, 'construction_family_count': 7},
            '64': {'source_examples': 64, 'source_family_count': 20, 'construction_family_count': 15},
        },
        'presentations_per_arm': {str(n): n * 4 for n in (8, 32, 64)},
        'nested': True,
        'source_ids_anchor': sources,
        'generated_support32_ids': sorted({row['source_id'] for row in support32}),
        'generated_support64_ids': sorted({row['source_id'] for row in support64}),
    }
    return outputs, support_receipt


def _generated_specs(frames: tuple, count: int, seed: int, block: str) -> list[dict]:
    if count % len(frames):
        raise ValueError('D06_FRAME_ALLOCATION')
    pairs = _name_pairs(count, seed, block)
    per_frame = count // len(frames)
    specs = []
    for frame_i, (family, active, passive) in enumerate(frames):
        for pair_i in range(per_frame):
            name_a, name_b = pairs[frame_i * per_frame + pair_i]
            specs.append(dict(source_id=f'{block}-{family}-{pair_i:02d}',
                source_family=f'{block}-{family}', construction=family,
                name_a=name_a, name_b=name_b, active=active, passive=passive))
    return specs


def _minimal_input(row_id: str, text: str, name_a: str, name_b: str) -> dict:
    return {'id': row_id, 'text': text, 'source_span': [0, len(text)],
        'reference_time': {'value': REFERENCE_TIME, 'provenance': 'PUBLIC_INPUT_METADATA'},
        'entities': [
            {'id': 'agent-a', 'name': name_a, 'type': 'agent', 'aliases': []},
            {'id': 'agent-b', 'name': name_b, 'type': 'agent', 'aliases': []},
        ], 'completeness': {}}


def _presentations(spec: dict, arm: str, support: int) -> list[dict]:
    texts = []
    for voice, template in (('active', spec['active']), ('passive', spec['passive'])):
        for direction in (0, 1):
            agent, recipient = ((spec['name_a'], spec['name_b']) if direction == 0
                                else (spec['name_b'], spec['name_a']))
            text = template.format(agent=agent, recipient=recipient)
            texts.append((voice, direction, text))
    wanted = texts if arm == 'binding_lesson' else [texts[0], texts[1], texts[0], texts[1]]
    return [dict(id=f"d06-{arm}-{support}-{spec['source_id']}-{i}", support=support, arm=arm,
        source_id=spec['source_id'], source_family=spec['source_family'],
        construction=spec['construction'], form=voice, direction=direction,
        target_class=direction, text=text,
        input=_minimal_input(f"d06-{arm}-{support}-{spec['source_id']}-{i}", text,
                             spec['name_a'], spec['name_b']))
        for i, (voice, direction, text) in enumerate(wanted)]


def build_final_panels() -> tuple[list[dict], list[dict]]:
    pairs = PROTOCOL['final_audit']['fresh_name_pairs']
    rows, targets = [], []
    strata = (
        ('construction_held_out', 'The person whom {agent} trusts is {recipient}.',
         '{recipient} is the person trusted by {agent}.'),
        ('lexical_family_held_out', '{agent} places confidence in {recipient}.',
         'Confidence is placed in {recipient} by {agent}.'),
    )
    index = 0
    for stratum, active, passive in strata:
        for pair_i, (name_a, name_b) in enumerate(pairs[:8] if stratum == 'construction_held_out' else pairs[8:]):
            square = f'd06-{stratum}-square-{pair_i:02d}'
            for voice, template in (('active', active), ('passive', passive)):
                for direction in (0, 1):
                    agent, recipient = ((name_a, name_b) if direction == 0 else (name_b, name_a))
                    text = template.format(agent=agent, recipient=recipient)
                    row_id = f'd06-final-{index:03d}'
                    rows.append(_minimal_input(row_id, text, name_a, name_b))
                    targets.append({'id': row_id, 'square_id': square, 'stratum': stratum,
                        'voice': voice, 'direction': direction, 'relation': 'TRUSTS',
                        'arguments': {'agent': 'agent-a' if direction == 0 else 'agent-b',
                                      'recipient': 'agent-b' if direction == 0 else 'agent-a'}})
                    index += 1
    verify_final_panels(rows, targets)
    return rows, targets


def verify_final_panels(rows: list[dict], targets: list[dict]) -> None:
    if len(rows) != 64 or len(targets) != 64 or len({r['id'] for r in rows}) != 64:
        raise ValueError('D06_FINAL_CARDINALITY')
    if any(any(k in row for k in ('family', 'direction', 'stratum', 'square_id', 'target'))
           for row in rows):
        raise ValueError('D06_FINAL_TARGET_LEAKAGE')
    groups: dict[str, list[dict]] = {}
    for target in targets:
        groups.setdefault(target['square_id'], []).append(target)
    if len(groups) != 16:
        raise ValueError('D06_FINAL_SQUARE_COUNT')
    for cells in groups.values():
        if {(c['voice'], c['direction']) for c in cells} != {
                ('active', 0), ('active', 1), ('passive', 0), ('passive', 1)}:
            raise ValueError('D06_FINAL_SQUARE_INCOMPLETE')

