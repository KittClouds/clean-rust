"""Build D08-B's local, target-separated synthetic panel."""
from __future__ import annotations

import json
import random
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROTOCOL = json.loads((HERE / 'PROTOCOL-v01.json').read_text(encoding='utf-8'))
REFERENCE_TIME = '2026-10-18T00:00:00Z'
CELLS = (('active', 0), ('active', 1), ('passive', 0), ('passive', 1))
NEW_FRAMES = (
    {'id': 'that_clause',
     'active': 'That {agent} trusts {recipient} is established.',
     'passive': 'That {recipient} is trusted by {agent} is established.',
     'predicate': ('trusts', 'trusted')},
    {'id': 'relative_role',
     'active': 'The person who trusts {recipient} is {agent}.',
     'passive': 'The person trusted by {agent} is {recipient}.',
     'predicate': ('trusts', 'trusted')},
    {'id': 'interrogative_echo',
     'active': 'Who trusts {recipient}? {agent} does.',
     'passive': 'Who is trusted by {agent}? {recipient} is.',
     'predicate': ('trusts', 'trusted')},
    {'id': 'recipient_cleft',
     'active': 'It is {recipient} that {agent} genuinely trusts.',
     'passive': 'It is {recipient} that is genuinely trusted by {agent}.',
     'predicate': ('trusts', 'trusted')},
    {'id': 'nominal_source',
     'active': 'The trust that {agent} places in {recipient} is genuine.',
     'passive': 'The trust received by {recipient} from {agent} is genuine.',
     'predicate': ('trust', 'trust')},
    {'id': 'trust_direction',
     'active': 'Trust runs from {agent} toward {recipient}.',
     'passive': 'Trust is directed toward {recipient} from {agent}.',
     'predicate': ('Trust', 'Trust')},
    {'id': 'relative_nominal',
     'active': 'The trust held by {agent} is trust in {recipient}.',
     'passive': 'The trust in {recipient} is held by {agent}.',
     'predicate': ('trust', 'trust')},
    {'id': 'fronted_topic',
     'active': 'Regarding {recipient}, {agent} is the one who trusts them.',
     'passive': 'Regarding {agent}, {recipient} is the one trusted by them.',
     'predicate': ('trusts', 'trusted')},
)


def _norm_template(template: str) -> str:
    return re.sub(r'\s+', ' ', template.casefold()).strip()


def verify_frame_disjointness(d07_protocol: dict) -> None:
    old = [frame[voice] for section in ('training', 'heldout')
           for frame in d07_protocol['frames'][section]
           for voice in ('active', 'passive')]
    old_norm = {_norm_template(text) for text in old}
    for frame in NEW_FRAMES:
        for voice in ('active', 'passive'):
            if _norm_template(frame[voice]) in old_norm:
                raise ValueError('D08B_TEMPLATE_OVERLAP:' + frame['id'] + ':' + voice)


def _render(template: str, predicate_form: str, names: tuple[str, str],
            agent_i: int, predicate_casefold: str) -> tuple[str, dict]:
    agent = names[agent_i]
    recipient = names[1 - agent_i]
    values = {'agent': agent, 'recipient': recipient}
    spans_by_role = {}
    pieces = []
    cursor = 0
    length = 0
    for match in re.finditer(r'\{(agent|recipient)\}', template):
        prefix = template[cursor:match.start()]
        pieces.append(prefix)
        length += len(prefix)
        marker = match.group(1)
        value = values[marker]
        spans_by_role[marker] = [length, length + len(value)]
        pieces.append(value)
        length += len(value)
        cursor = match.end()
    pieces.append(template[cursor:])
    text = ''.join(pieces)
    if set(spans_by_role) != {'agent', 'recipient'}:
        raise ValueError('D08B_TEMPLATE_REPEATED_OR_MISSING')
    agent_span = spans_by_role['agent']
    recipient_span = spans_by_role['recipient']
    predicate_match = re.search(r'(?<!\w)' + re.escape(predicate_form) + r'(?!\w)',
                                text, flags=re.IGNORECASE)
    if predicate_match is None or predicate_match.group(0).casefold() != predicate_casefold.casefold():
        raise ValueError('D08B_PREDICATE_SPAN_NOT_FOUND')
    return text, {'predicate_span': [predicate_match.start(), predicate_match.end()],
                  'entity_spans': {'e0': [agent_span] if agent_i == 0 else [recipient_span],
                                   'e1': [recipient_span] if agent_i == 0 else [agent_span]}}


def _row(row_id: str, text: str, names: tuple[str, str]) -> dict:
    return {
        'id': row_id,
        'text': text,
        'source_span': [0, len(text)],
        'reference_time': {'value': REFERENCE_TIME,
                           'provenance': 'PUBLIC_INPUT_METADATA'},
        'entities': [
            {'id': 'e0', 'name': names[0], 'type': 'agent', 'aliases': []},
            {'id': 'e1', 'name': names[1], 'type': 'agent', 'aliases': []},
        ],
        'completeness': {},
    }


def _spans_match_names(row: dict, spans: dict) -> bool:
    text = row['text']
    if set(spans) != {'predicate_span', 'entity_spans'}:
        return False
    if set(spans['entity_spans']) != {'e0', 'e1'}:
        return False
    for entity, key in zip(row['entities'], ('e0', 'e1')):
        intervals = spans['entity_spans'][key]
        if not intervals:
            return False
        for a, b in intervals:
            if text[a:b] != entity['name']:
                return False
    a, b = spans['predicate_span']
    return 0 <= a < b <= len(text) and re.search(r'trust', text[a:b], re.I) is not None


def _fresh_name_rosters(forbidden: set[str]) -> list[list[str]]:
    prefixes = ('Zal', 'Zem', 'Zor', 'Vek', 'Vim', 'Vul', 'Qar', 'Qel',
                'Qor', 'Rav', 'Rex', 'Ril', 'Ruv', 'Saz', 'Siv', 'Sok',
                'Tav', 'Tek', 'Tir', 'Tuv', 'Xan', 'Xel', 'Xor', 'Xuv')
    suffixes = ('bren', 'dali', 'fex', 'gorn', 'havi', 'julen', 'keth', 'lumo',
                'mire', 'nax', 'pavo', 'qiri', 'ruth', 'selo', 'tav', 'vex',
                'wren', 'yori', 'zeth', 'mav')
    pool = [a + b for a in prefixes for b in suffixes
            if (a + b).casefold() not in {v.casefold() for v in forbidden}]
    random.Random(2026101808).shuffle(pool)
    unique: list[str] = []
    seen = {v.casefold() for v in forbidden}
    for value in pool:
        if value.casefold() not in seen:
            unique.append(value)
            seen.add(value.casefold())
        if len(unique) >= 32:
            break
    if len(unique) != 32:
        raise ValueError('D08B_FRESH_NAME_POOL_SHORT')
    return [unique[i:i + 8] for i in range(0, 32, 8)]


def build_panel(training_rows: list[dict], training_examples: list[dict],
                d07_names: dict, d07_protocol: dict,
                forbidden_names: set[str] | None = None) -> dict:
    verify_frame_disjointness(d07_protocol)
    if len(training_rows) != len(training_examples):
        raise ValueError('D08B_D07_TRAIN_ALIGNMENT')
    fit_inputs = []
    fit_targets = []
    for row, target in zip(training_rows, training_examples):
        if target['arm'] != 'high_diversity':
            continue
        # Normalize only the public candidate IDs; preserve name order and text.
        normalized = dict(row)
        normalized['entities'] = [dict(entity, id=f'e{index}')
                                  for index, entity in enumerate(row['entities'])]
        fit_inputs.append(normalized)
        fit_targets.append({'id': row['id'], 'target_class': target['target_class']})
    if len(fit_inputs) != 64 or len(fit_targets) != 64:
        raise ValueError('D08B_EXPECTED_64_D07_HIGH_DIV_ROWS')

    familiar_rosters = d07_names['training']
    prior_names = {name.casefold() for roster in d07_names.values()
                   for panel in roster for name in panel}
    prior_names.update(name.casefold() for name in (forbidden_names or set()))
    fresh_rosters = _fresh_name_rosters(prior_names)
    eval_rows: list[dict] = []
    eval_spans: list[dict] = []
    eval_targets: list[dict] = []
    eval_groups: list[dict] = []
    specs = []
    for name_status, rosters in (('familiar_names', familiar_rosters),
                                 ('new_names', fresh_rosters)):
        for panel_i, roster in enumerate(rosters):
            for pair_i, (a_i, b_i) in enumerate(((0, 3), (1, 2), (4, 7), (5, 6))):
                names = (roster[a_i], roster[b_i])
                specs.append((name_status, panel_i, pair_i, names))

    d07_frames = {f['id']: f for section in ('training', 'heldout')
                  for f in d07_protocol['frames'][section]}
    staged = []
    for name_status, panel_i, pair_i, names in specs:
        for family in ('canonical', 'it_is_true', *(f['id'] for f in NEW_FRAMES)):
            if family in d07_frames:
                frame = d07_frames[family]
                forms = {'active': (frame['active'], 'trusts'),
                         'passive': (frame['passive'], 'trusted')}
            else:
                frame = next(f for f in NEW_FRAMES if f['id'] == family)
                forms = {voice: (frame[voice], frame['predicate'][i])
                         for i, voice in enumerate(('active', 'passive'))}
            for voice, direction in CELLS:
                template, predicate_form = forms[voice]
                agent_i = direction
                text, span = _render(template, predicate_form, names,
                                     agent_i, predicate_form)
                if not _spans_match_names(_row('temporary', text, names), span):
                    raise ValueError('D08B_SPAN_CHECK')
                staged.append((name_status, panel_i, pair_i, names,
                               family, voice, direction, text, span))

    rng = random.Random(2026101811)
    rng.shuffle(staged)
    for index, item in enumerate(staged):
        name_status, panel_i, pair_i, names, family, voice, direction, text, span = item
        row_id = f'd08b-row-{index:04d}'
        row = _row(row_id, text, names)
        group_id = f'{name_status}-p{panel_i}-w{pair_i}-{family}'
        eval_rows.append(row)
        eval_spans.append({'id': row_id, **span})
        eval_targets.append({'id': row_id, 'target_class': direction,
                             'arguments': {'agent': f'e{direction}',
                                           'recipient': f'e{1-direction}'}})
        eval_groups.append({'id': row_id, 'square_id': group_id,
                            'name_status': name_status, 'panel': panel_i,
                            'pair_index': pair_i, 'construction_family': family,
                            'construction_status': ('familiar_construction' if family in d07_frames
                                                    else 'new_construction'),
                            'voice': voice, 'direction': direction})
    if len(eval_rows) != 1280 or len({r['id'] for r in eval_rows}) != 1280:
        raise ValueError('D08B_EVALUATION_CARDINALITY')
    if len({n.casefold() for roster in fresh_rosters for n in roster} & prior_names):
        raise ValueError('D08B_FRESH_NAMES_OVERLAP')
    return {'train_inputs': fit_inputs, 'train_targets': fit_targets,
            'eval_inputs': eval_rows, 'eval_spans': eval_spans,
            'eval_targets': eval_targets, 'eval_groups': eval_groups,
            'train_spans': [], 'fresh_names': fresh_rosters,
            'familiar_names': familiar_rosters}
