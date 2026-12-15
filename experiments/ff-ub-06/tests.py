from prepare import question_for, question_parse_roundtrip
from semantics import negate, target_for


class English:
    @staticmethod
    def question(query, negative, names, style=0):
        pred, *args = query
        if pred == 'AT':
            core = f'{names[args[0]]} is at {names[args[1]]}'
            return f'Is {names[args[0]]} {"not " if negative else ""}at {names[args[1]]}?'
        if pred == 'HOLDS':
            return f'Does {names[args[0]]} {"not " if negative else ""}hold {names[args[1]]}?'
        return f'Is {names[args[0]]} {"not " if negative else ""}{args[2]}?'


def expect_rejected(fn):
    try:
        fn()
    except (AssertionError, KeyError):
        return
    raise AssertionError('mutated question unexpectedly passed its semantic roundtrip')


def main():
    english = English()
    cases = [
        {'query': ['AT', 'e1', 'e2'], 'entity_names': {'e1': 'Mira', 'e2': 'Owen'}},
        {'query': ['HOLDS', 'e1', 'e2'], 'entity_names': {'e1': 'Mira', 'e2': 'Owen'}},
        {'query': ['STATE', 'e1', 'field', 'inactive'], 'entity_names': {'e1': 'Mira'}},
    ]
    conditions = ['D_P', 'D_NOTP', 'E_P_TRUE', 'E_P_FALSE', 'E_NOTP_TRUE', 'E_NOTP_FALSE']
    for row in cases:
        for condition in conditions:
            text = question_for(condition, row, english)
            assert question_parse_roundtrip(text, row, english) == condition
        if row['query'][0] == 'STATE':
            assert 'not inactive' in question_for('D_NOTP', row, english)
            assert 'not inactive' in question_for('E_NOTP_TRUE', row, english)
            assert 'not active' not in question_for('E_NOTP_TRUE', row, english)

    at = cases[0]
    p_text = question_for('E_P_TRUE', at, english)
    flipped = p_text[:-6] + ' false?'
    assert question_parse_roundtrip(flipped, at, english) == 'E_P_FALSE'
    assert target_for(0, 'E_P_TRUE') != target_for(0, question_parse_roundtrip(flipped, at, english))
    swapped = 'Is the claim that Owen is at Mira true?'
    expect_rejected(lambda: question_parse_roundtrip(swapped, at, english))
    assert negate(2) == 2 and negate(0) == 1 and negate(1) == 0
    print('FF-UB-06 semantic grammar tests passed')


if __name__ == '__main__':
    main()
