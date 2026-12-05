"""Full-input tokenizer locks and a small, explicitly licensed synonym grammar."""
import re

import numpy as np

from common import *

LAYOUT = frozen('layout', UB17)
OLD = frozen('prepare', UB18)
NAME = r'([A-Za-z][A-Za-z0-9]*)'


def fact(text):
    for expression, predicate, reverse in (
        (rf'^At {NAME} is {NAME}\.$', 'AT', True),
        (rf'^{NAME} (?:possesses|has) {NAME}\.$', 'HOLDS', False),
        (rf'^Inside {NAME} is {NAME}\.$', 'CONTAINS', False),
        (rf'^{NAME} is within {NAME}\.$', 'CONTAINS', True)):
        match = re.fullmatch(expression, text)
        if match:
            args = match.groups()
            return [predicate, *(reversed(args) if reverse else args)]
    match = re.fullmatch(rf'^{NAME} is shut\.$', text)
    if match:
        return ['STATE', match[1], 'openness', 'closed']
    return OLD.fact(text)


def alternatives(text):
    """Fixed priority; no scores, hidden IDs, filler or target-dependent choice."""
    p, *a = fact(text)
    if p == 'AT':
        return [f'{a[1]} is where {a[0]} is located.', f'At {a[1]} is {a[0]}.']
    if p == 'HOLDS':
        return [f'{a[1]} is in the possession of {a[0]}.',
                f'{a[0]} possesses {a[1]}.', f'{a[0]} has {a[1]}.']
    if p == 'CONTAINS':
        return [f'{a[0]} contains {a[1]}.', f'Inside {a[0]} is {a[1]}.',
                f'{a[1]} is within {a[0]}.']
    entity, field, value = a
    result = [f'The {field} state of {entity} is {value}.']
    if value == 'closed':
        result.append(f'{entity} is shut.')
    return result


def tokenize(tokenizer, texts):
    return tokenizer(texts, truncation=False, return_offsets_mapping=True,
                     return_special_tokens_mask=True)


def sentence_slots(item, encoded):
    offsets = np.asarray(encoded['offset_mapping'])
    return [np.flatnonzero((offsets[:, 1] > len('Observation: ') + r['start']) &
                          (offsets[:, 0] < len('Observation: ') + r['end'])).tolist()
            for r in LAYOUT.SELECTOR._sentences(item['observation_text'])]


def components(item, encoded):
    offsets = np.asarray(encoded['offset_mapping'])
    valid = np.asarray(encoded['attention_mask'], bool) & ~np.asarray(encoded['special_tokens_mask'], bool)
    qstart = len('Observation: ' + item['observation_text'] + '\nQuestion: ')
    result = {'question': np.flatnonzero((offsets[:, 1] > qstart) & valid).tolist()}
    for key, spans in (('fact', item['selection_trace']['candidate_fact_spans']),
                       ('closure', item['selection_trace']['closure_spans'])):
        mask = np.zeros(len(offsets), bool)
        for span in spans:
            a, b = len('Observation: ') + span['start'], len('Observation: ') + span['end']
            mask |= (offsets[:, 1] > a) & (offsets[:, 0] < b)
        result[key] = np.flatnonzero(mask & valid).tolist()
    assert all(result.values())
    return result


def assert_lock(before, after, b, a, changed):
    assert before['canonical_question'] == after['canonical_question']
    assert len(b['input_ids']) == len(a['input_ids'])
    for key in ('attention_mask', 'special_tokens_mask', 'token_type_ids'):
        if key in b:
            assert b[key] == a[key], key
    bs, as_ = sentence_slots(before, b), sentence_slots(after, a)
    assert bs == as_, 'sentence token boundaries moved'
    bc, ac = components(before, b), components(after, a)
    assert bc == ac, 'pooling token positions moved'
    edited = set(i for s in changed for i in bs[s])
    assert edited
    for i, (x, y) in enumerate(zip(b['input_ids'], a['input_ids'])):
        assert i in edited or x == y, ('outside-edited token changed', i)
    for key, ids in bc.items():
        assert not edited.intersection(ids), key
        assert [b['input_ids'][i] for i in ids] == [a['input_ids'][i] for i in ids], key
    assert b['input_ids'] != a['input_ids'], 'no actual token rewrite'
    return {'length': len(b['input_ids']), 'component_positions': bc,
            'changed_sentence_indices': sorted(changed), 'edited_sentence_tokens': len(edited),
            'changed_token_ids': sum(x != y for x, y in zip(b['input_ids'], a['input_ids'])),
            'sentence_token_counts': [len(x) for x in bs]}
