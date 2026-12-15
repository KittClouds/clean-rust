"""Minimal public-English HOLDS clause algebra used only for TRAIN contrasts."""
import re

from selector import _HOLDS_DIRECT, _HOLDS_PARA, _layout


def public_observation(observation_text):
    style, facts, closure = _layout(observation_text)
    positive = set()
    names = set()
    for row in facts:
        direct = _HOLDS_DIRECT.fullmatch(row['text'])
        para = _HOLDS_PARA.fullmatch(row['text'])
        if direct:
            holder, item = direct.groups()
            positive.add((holder, item))
            names.update((holder, item))
            continue
        if para:
            item, holder = para.groups()
            positive.add((holder, item))
            names.update((holder, item))
            continue
        for pattern in (
            re.compile(r'^([A-Za-z][A-Za-z0-9]*) is at ([A-Za-z][A-Za-z0-9]*)\.$'),
            re.compile(r'^([A-Za-z][A-Za-z0-9]*) is inside ([A-Za-z][A-Za-z0-9]*)\.$'),
        ):
            match = pattern.fullmatch(row['text'])
            if match:
                names.update(match.groups())
                break
        else:
            state = re.fullmatch(r'^([A-Za-z][A-Za-z0-9]*) is (?:active|inactive|open|closed)\.$', row['text'])
            if state:
                names.add(state.group(1))
    inventory = closure[0]['text'].split(':', 1)[1][:-1].strip()
    complete_items = set() if inventory.lower() == 'none' else {x.strip() for x in inventory.split(',')}
    return {'style': style, 'positive_holds': positive, 'complete_items': complete_items,
            'visible_names': names}


def hols_truth(public, holder, item):
    if (holder, item) in public['positive_holds']:
        return 0
    if item in public['complete_items']:
        return 1
    return 2
