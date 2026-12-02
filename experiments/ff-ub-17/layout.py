"""Prospective v01 adapter: decouple the two EXISTING public text layouts."""
from common import *

SELECTOR = frozen('selector', UB09)
ORIGINAL_LAYOUT = SELECTOR._layout
ORIGINAL_RULES = (
    'For a complete item record, an unlisted location or holder is ruled out.',
    'For a complete state record, an unlisted state is ruled out.',
    'Other records are incomplete; an unreported claim about them remains unknown.')
PARA_RULES = (
    'No unlisted location, holder, or state holds in its complete inventory.',
    'Inventories not listed as complete are partial: absence of a report there does not establish falsity.')


def hybrid_layout(text):
    sentences = SELECTOR._sentences(text)
    if len(sentences) < 7 or sentences[0]['text'] not in (
            'These are the available reports.', 'The following observations are available.'):
        raise SELECTOR.UnsupportedObservation('unqualified hybrid introduction')
    if sentences[-5]['text'].startswith('Location and possession records are complete for these items:'):
        count, style, ids = 5, 'original', (0, 2, 4)
        if tuple(x['text'] for x in sentences[-3:]) != ORIGINAL_RULES:
            raise SELECTOR.UnsupportedObservation('original rules changed')
        state_prefix = 'State records are complete for:'
    elif sentences[-4]['text'].startswith('The complete location/holder inventories cover:'):
        count, style, ids = 4, 'paraphrase', (0, 2, 3)
        if tuple(x['text'] for x in sentences[-2:]) != PARA_RULES:
            raise SELECTOR.UnsupportedObservation('paraphrase rules changed')
        state_prefix = 'The complete state inventories cover:'
    else:
        raise SELECTOR.UnsupportedObservation('unqualified hybrid closure')
    tail = sentences[-count:]
    if not tail[1]['text'].startswith(state_prefix):
        raise SELECTOR.UnsupportedObservation('state inventory changed')
    facts = sentences[2:-count]
    if not facts:
        raise SELECTOR.UnsupportedObservation('empty fact block')
    return style, facts, [tail[i] for i in ids]


def install():
    SELECTOR._layout = hybrid_layout
    sys.modules['selector'] = SELECTOR
    public_clause()._layout = hybrid_layout


def restore():
    SELECTOR._layout = ORIGINAL_LAYOUT
    sys.modules['selector'] = SELECTOR
    public_clause()._layout = ORIGINAL_LAYOUT


def selected_pairs(observation, spans):
    pairs = []
    for row in spans:
        sentence = observation[row['start']:row['end']]
        pair = SELECTOR._holds_object(sentence)
        assert pair is not None
        pairs.append(list(pair))
    return sorted(pairs)
