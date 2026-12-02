"""Public identifier surfaces and fixed pointwise packet construction."""
import re
from functools import lru_cache
from common import *
from runtime import coordinates, language

ENTITY = re.compile(r'\bEntity([0-9]+)\b')


def packet(c, n, form, direction, q=None, goal=1):
    child, parent = (c, n) if direction == 'OUT' else (n, c)
    rendered = language().render(child, parent, form)
    q = c if q is None else q
    rendered['question'] = f'Which premise gives the immediate container of Entity{q}? The goal is Entity{goal}.'
    rendered['text'] = 'Premise: ' + rendered['fact'] + '\nQuestion: ' + rendered['question']
    return rendered


def signature(tokenizer, packet):
    encoded = tokenizer(packet['text'], truncation=False, return_offsets_mapping=True)
    pieces = []
    for match in re.finditer(r'Entity\d+', packet['text']):
        positions = [i for i, (a, z) in enumerate(encoded['offset_mapping'])
                     if z > match.start() and a < match.end()]
        pieces.append(dict(identifier=match.group(), char_span=list(match.span()), positions=positions))
    assert len(encoded['input_ids']) <= 2048
    return dict(token_ids=encoded['input_ids'], offsets=[list(o) for o in encoded['offset_mapping']],
                length=len(encoded['input_ids']), identifiers=pieces,
                signature=[len(encoded['input_ids']), [len(p['positions']) for p in pieces]], truncation=False)


@lru_cache(maxsize=1)
def aliases():
    return read(OUT / 'ALIAS-SELECTION.json')


def pairs(selection=None):
    selected = aliases() if selection is None else selection
    return [(current, neighbor) for current in selected['currents'] for neighbor in selected['neighbors']]


def key(current, neighbor):
    return 'C' + str(current) + '_N' + str(neighbor)


def mapping(row, current, surface, selection=None):
    if surface == 'LEGACY':
        return coordinates(row, current)
    selected = aliases() if selection is None else selection
    current_alias, neighbor_alias = map(int, re.findall(r'\d+', surface))
    partner = row['paired_entity'] if current != row['paired_entity'] else row['start']
    assert current != row['goal'] and partner not in (current, row['goal'])
    other = [v for v in range(40) if v not in (current, partner, row['goal'])]
    rotation = stable([NAMESPACE, 'background', row['family_id']]) % 37
    names = selected['background_aliases'][rotation:] + selected['background_aliases'][:rotation]
    result = {current: 'Entity' + str(current_alias), partner: 'Entity' + str(neighbor_alias),
              row['goal']: 'Entity1'}
    result.update({entity: 'Entity' + str(alias) for entity, alias in zip(other, names)})
    assert len(result) == len(set(result.values())) == 40
    return result


def packets(row, current, surface, condition, selection=None):
    aliases_by_entity = mapping(row, current, surface, selection)
    current_alias = int(aliases_by_entity[current][6:])
    forms = row['public_statement_forms'] if condition == 'mixed' else [condition] * len(row['facts'])
    result = []
    for fact, form in zip(row['facts'], forms):
        rendered = language().render(int(aliases_by_entity[fact['child']][6:]),
                                     int(aliases_by_entity[fact['parent']][6:]), form)
        rendered['question'] = (f'Which premise gives the immediate container of Entity{current_alias}? '
                                'The goal is Entity1.')
        rendered['text'] = 'Premise: ' + rendered['fact'] + '\nQuestion: ' + rendered['question']
        result.append(dict(premise_id=fact['premise_id'], form=form, **rendered))
    return result


def neutral_goal(row, current, surface, selection=None):
    """Choose one label-blind neutral ID outside every alias used by this menu."""
    aliases_by_entity = mapping(row, current, surface, selection)
    occupied = {int(name[6:]) for name in aliases_by_entity.values()}
    reserved = set((aliases() if selection is None else selection)['currents'])
    reserved.update((aliases() if selection is None else selection)['neighbors'])
    reserved.update((0, 1))
    candidates = list(range(2, 128))
    assert len(occupied) == 40
    start = stable([NAMESPACE, 'neutral-goal', row['family_id'], surface]) % len(candidates)
    for offset in range(len(candidates)):
        candidate = candidates[(start + offset) % len(candidates)]
        if candidate not in occupied and candidate not in reserved:
            return candidate
    raise AssertionError('NEUTRAL_GOAL_EXHAUSTED')


def replace_goal(packet, goal):
    old = ' The goal is Entity1.'
    assert packet['question'].endswith(old)
    question = packet['question'][:-len(old)] + f' The goal is Entity{goal}.'
    return dict(packet, question=question,
                text='Premise: ' + packet['fact'] + '\nQuestion: ' + question)


def roundtrip(row, current, surface, selection):
    aliases_by_entity = mapping(row, current, surface, selection)
    reverse = {int(value[6:]): entity for entity, value in aliases_by_entity.items()}
    checks = 0
    for form in FORMS:
        for fact, rendered in zip(row['facts'], packets(row, current, surface, form, selection)):
            child, parent = map(int, re.findall(r'Entity(\d+)', rendered['fact']))
            if form == 'contains':
                child, parent = parent, child
            assert (reverse[child], reverse[parent]) == (fact['child'], fact['parent'])
            checks += 1
    return checks
