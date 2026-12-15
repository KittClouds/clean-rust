"""Controlled-English entity coordinates. The sole runtime inputs are two strings."""
import re

from common import UB07, UB09, frozen

NAME = r'[A-Za-z][A-Za-z0-9]*'
PATTERNS = [re.compile(p) for p in (
    rf'^({NAME}) is at ({NAME})\.$',
    rf'^({NAME}) holds ({NAME})\.$',
    rf'^({NAME}) is inside ({NAME})\.$',
    rf'^({NAME}) is (?:active|inactive|open|closed)\.$',
    rf'^({NAME}) is where ({NAME}) is located\.$',
    rf'^({NAME}) is in the possession of ({NAME})\.$',
    rf'^({NAME}) contains ({NAME})\.$',
    rf'^The (?:activation|openness) state of ({NAME}) is (?:active|inactive|open|closed)\.$',
    rf'^A route leads from ({NAME}) to ({NAME})\.$',
)]
NUISANCE = {'The report was copied onto a gray clipboard.',
            'A heading on the page reads: routine inventory.'}


def parsed(observation):
    selector = frozen('selector', UB09)
    style, facts, _ = selector._layout(observation)
    sentences = selector._sentences(observation)
    close_count = 5 if style == 'original' else 4
    closure = sentences[-close_count:]
    mentions = []
    for row in facts:
        for pattern in PATTERNS:
            match = pattern.fullmatch(row['text'])
            if match:
                mentions.extend((row['start'] + match.start(i), match.group(i))
                                for i in range(1, len(match.groups()) + 1))
                break
        else:
            if row['text'] not in NUISANCE:
                raise ValueError(('unsupported factual sentence', row['text']))
    inventories = []
    for row in closure[:2]:
        prefix, entries = row['text'][:-1].split(': ', 1)
        items = [] if entries == 'none' else entries.split(', ')
        for item in items:
            pattern = rf'({NAME})' if row is closure[0] else rf"({NAME})'s (?:activation|openness)"
            match = re.fullmatch(pattern, item)
            if not match:
                raise ValueError(('unsupported inventory entry', item))
            start = row['start'] + len(prefix) + 2 + entries.index(item)
            mentions.append((start, match.group(1)))
        inventories.append((row, prefix, items))
    return sorted(mentions), inventories


def normalize(observation_text, question_text):
    compiler = frozen('compiler', UB07)
    cq = compiler.compile_question(question_text)
    assert cq['predicate_text_class'] == 'HOLDS'
    mentions, inventories = parsed(observation_text)
    # Query roles are assigned first; identity equality overrides role position.
    names = list(dict.fromkeys((cq['subject'], cq['object_or_state'])))
    for _, name in mentions:
        if name not in names:
            names.append(name)
    if any(re.fullmatch(r'Entity\d+', name) for name in names):
        raise ValueError('reserved coordinate spelling in source input')
    mapping = {name: f'Entity{i}' for i, name in enumerate(names)}
    pattern = re.compile(r'(?<![A-Za-z0-9])(?:' + '|'.join(
        re.escape(x) for x in sorted(names, key=len, reverse=True)) + r')(?![A-Za-z0-9])')

    def replace(text):
        return pattern.sub(lambda m: mapping[m.group()], text)

    obs = replace(observation_text)
    # The source renderer sorts inventories by surface spelling. Lists are sets;
    # sort their coordinate spellings to remove that incidental name ordering.
    for row, prefix, items in inventories:
        canonical_items = sorted((replace(x) for x in items), key=lambda x: (
            int(re.match(r'Entity(\d+)', x).group(1)), x))
        new = prefix + ': ' + (', '.join(canonical_items) or 'none') + '.'
        obs = obs.replace(replace(row['text']), new)
    question = replace(cq['canonical_question'])
    compiled = compiler.compile_question(question)
    assert compiled['operator_id'] == 'IDENTITY'
    selection = frozen('selector', UB09).select_evidence(obs, compiled['object_or_state'])
    return {'observation_text': obs, 'canonical_question': question,
            'text': 'Observation: ' + obs + '\nQuestion: ' + question,
            'operator_id': cq['operator_id'], 'mapping': mapping,
            'compiled': compiled, 'selection_trace': selection,
            'inventory_reordering': 'numeric entity coordinate; public inventories are sets',
            'mapping_order': 'queried holder, queried item unless identical, remaining entities by first observation occurrence',
            'runtime_inputs': ['observation_text', 'question_text']}
