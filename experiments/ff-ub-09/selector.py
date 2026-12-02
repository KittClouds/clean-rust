"""Input-only selection of HOLDS(_, item) evidence and a width-matched control."""
import hashlib
import re


class UnsupportedObservation(ValueError):
    pass


def _sentences(text):
    parts = re.split(r'(?<=\.) ', text)
    result = []
    cursor = 0
    for i, part in enumerate(parts):
        end = cursor + len(part)
        if not part.endswith('.'):
            raise UnsupportedObservation('observation is outside the frozen period-space sentence form')
        result.append({'text': part, 'start': cursor, 'end': end, 'sentence_index': i})
        cursor = end + (1 if i + 1 < len(parts) else 0)
    if ' '.join(x['text'] for x in result) != text:
        raise UnsupportedObservation('sentence splitting did not preserve source bytes')
    return result


_HOLDS_DIRECT = re.compile(r'^([A-Za-z][A-Za-z0-9]*) holds ([A-Za-z][A-Za-z0-9]*)\.$')
_HOLDS_PARA = re.compile(r'^([A-Za-z][A-Za-z0-9]*) is in the possession of ([A-Za-z][A-Za-z0-9]*)\.$')


def _holds_object(sentence):
    direct = _HOLDS_DIRECT.fullmatch(sentence)
    if direct:
        holder, item = direct.groups()
        return holder, item
    paraphrase = _HOLDS_PARA.fullmatch(sentence)
    if paraphrase:
        item, holder = paraphrase.groups()
        return holder, item
    return None


def _layout(text):
    sentences = _sentences(text)
    if len(sentences) < 5:
        raise UnsupportedObservation('observation is shorter than the frozen English form')
    intro = sentences[:2]
    if intro[0]['text'].startswith('These are the available reports.'):
        close_count = 5
        expected = 'Location and possession records are complete for these items:'
        if not sentences[-5]['text'].startswith(expected):
            raise UnsupportedObservation('original-English completeness block changed')
        closure = sentences[-5:]
        closure_ids = {closure[0]['sentence_index'], closure[2]['sentence_index'],
                       closure[4]['sentence_index']}
        style = 'original'
    elif intro[0]['text'].startswith('The following observations are available.'):
        close_count = 4
        expected = 'The complete location/holder inventories cover:'
        if not sentences[-4]['text'].startswith(expected):
            raise UnsupportedObservation('paraphrase completeness block changed')
        closure = sentences[-4:]
        closure_ids = {closure[0]['sentence_index'], closure[2]['sentence_index'],
                       closure[3]['sentence_index']}
        style = 'paraphrase'
    else:
        raise UnsupportedObservation('intro does not match a frozen public observation form')
    facts = sentences[2:-close_count]
    if not facts:
        raise UnsupportedObservation('factual sentence block is empty')
    closure_spans = [x for x in closure if x['sentence_index'] in closure_ids]
    return style, facts, closure_spans


def select_evidence(observation_text, displayed_item_name):
    """Choose candidate/control spans using only observation and displayed item."""
    if not isinstance(displayed_item_name, str) or not re.fullmatch(r'[A-Za-z][A-Za-z0-9]*', displayed_item_name):
        raise ValueError('displayed item must be one frozen English entity token')
    style, facts, closure = _layout(observation_text)
    parsed = [(i, _holds_object(x['text'])) for i, x in enumerate(facts)]
    candidate_local = [i for i, pair in parsed if pair is not None and pair[1] == displayed_item_name]
    candidate_set = set(candidate_local)
    unrelated_local = [i for i in range(len(facts)) if i not in candidate_set]
    target_count = len(candidate_local)
    # The control rule is fixed: SHA-256 rank all noncandidate factual sentences using
    # only observation bytes, item spelling, and sentence index; take the same count.
    ranked = sorted(unrelated_local, key=lambda i: hashlib.sha256(
        observation_text.encode('utf-8') + b'\x00' + displayed_item_name.encode('utf-8') +
        b'\x00' + str(i).encode('ascii')).digest())
    control_local = ranked[:target_count]
    shortage = len(control_local) < target_count

    def spans(indexes):
        return [{**facts[i], 'fact_local_index': i} for i in indexes]

    return {
        'status': 'SELECTED', 'style': style, 'displayed_item_name': displayed_item_name,
        'candidate_fact_spans': spans(candidate_local),
        'control_fact_spans': spans(control_local),
        'closure_spans': closure,
        'candidate_fact_count': len(candidate_local), 'control_fact_count': len(control_local),
        'available_unrelated_fact_count': len(unrelated_local),
        'control_shortage': bool(shortage),
        'selection_inputs': ['observation_text', 'displayed_item_name'],
        'uses_question_text_holder_label_root_or_entity_ids': False,
        'pooling_rule': 'half candidate/control fact-span token mean plus half shared public closure-span token mean; closure only if zero selected facts',
    }
