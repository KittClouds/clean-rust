"""Finite, text-only compiler for the frozen UB English question templates."""
import re

NAME = r'[A-Za-z][A-Za-z0-9]*'
STATE = r'(?:active|inactive|open|closed)'
DIRECT = (
    ('AT', re.compile(rf'^Is ({NAME}) (not )?at ({NAME})\?$')),
    ('HOLDS', re.compile(rf'^Does ({NAME}) (not )?hold ({NAME})\?$')),
    ('STATE', re.compile(rf'^Is ({NAME}) (not )?({STATE})\?$')),
)
EMBEDDED = (
    ('AT', re.compile(rf'^({NAME}) is (not )?at ({NAME})$')),
    ('HOLDS', re.compile(rf'^({NAME}) (does not hold|holds) ({NAME})$')),
    ('STATE', re.compile(rf'^({NAME}) is (not )?({STATE})$')),
)
WRAPPER = re.compile(r'^Is the claim that (.+) (true|false)\?$')


class UnsupportedQuestion(ValueError):
    pass


def _canonical(predicate, subject, object_or_state):
    if predicate == 'AT':
        return f'Is {subject} at {object_or_state}?'
    if predicate == 'HOLDS':
        return f'Does {subject} hold {object_or_state}?'
    if predicate == 'STATE':
        return f'Is {subject} {object_or_state}?'
    raise AssertionError(predicate)


def compile_question(question):
    """Compile one exact source question. Does not accept metadata or labels."""
    if not isinstance(question, str):
        raise UnsupportedQuestion('question must be text')
    wrapper = WRAPPER.fullmatch(question)
    if wrapper:
        body, outer = wrapper.groups()
        for predicate, pattern in EMBEDDED:
            match = pattern.fullmatch(body)
            if not match:
                continue
            groups = match.groups()
            if predicate == 'HOLDS':
                subject, verb, obj = groups
                inner_not = verb == 'does not hold'
            else:
                subject, inner, obj = groups
                inner_not = bool(inner)
            effective_not = inner_not ^ (outer == 'false')
            return {
                'status': 'COMPILED', 'source_form': 'embedded',
                'predicate_text_class': predicate, 'subject': subject,
                'object_or_state': obj, 'inner_not': inner_not,
                'outer_false': outer == 'false', 'effective_not': effective_not,
                'operator_id': 'NOT' if effective_not else 'IDENTITY',
                'canonical_question': _canonical(predicate, subject, obj),
                'trace': {'wrapper': 'claim', 'inner_operator': 'NOT' if inner_not else 'IDENTITY',
                          'outer_operator': 'NOT' if outer == 'false' else 'IDENTITY',
                          'composition': 'xor', 'normalization': 'positive direct proposition'},
            }
        raise UnsupportedQuestion('embedded body is outside the finite AT/HOLDS/STATE grammar')

    for predicate, pattern in DIRECT:
        match = pattern.fullmatch(question)
        if not match:
            continue
        subject, negative, obj = match.groups()
        effective_not = bool(negative)
        return {
            'status': 'COMPILED', 'source_form': 'direct',
            'predicate_text_class': predicate, 'subject': subject,
            'object_or_state': obj, 'inner_not': effective_not,
            'outer_false': False, 'effective_not': effective_not,
            'operator_id': 'NOT' if effective_not else 'IDENTITY',
            'canonical_question': _canonical(predicate, subject, obj),
            'trace': {'wrapper': 'none', 'inner_operator': 'NOT' if effective_not else 'IDENTITY',
                      'outer_operator': 'IDENTITY', 'composition': 'xor',
                      'normalization': 'positive direct proposition'},
        }
    raise UnsupportedQuestion('question is outside the finite direct/embedded AT/HOLDS/STATE grammar')


def apply_operator(probabilities, operator_id):
    """Three-valued probability action; UNKNOWN is invariant under NOT."""
    if operator_id == 'IDENTITY':
        return probabilities
    if operator_id == 'NOT':
        return probabilities[..., (1, 0, 2)]
    raise ValueError(f'unsupported operator: {operator_id}')
