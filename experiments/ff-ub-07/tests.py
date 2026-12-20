from compiler import UnsupportedQuestion, apply_operator, compile_question
import numpy as np


def main():
    checks = [
        ('Is Zara at Halix?', 'AT', 'Zara', 'Halix', False),
        ('Is Zara not at Halix?', 'AT', 'Zara', 'Halix', True),
        ('Does Zara hold Halix?', 'HOLDS', 'Zara', 'Halix', False),
        ('Does Zara not hold Halix?', 'HOLDS', 'Zara', 'Halix', True),
        ('Is Zara inactive?', 'STATE', 'Zara', 'inactive', False),
        ('Is Zara not inactive?', 'STATE', 'Zara', 'inactive', True),
        ('Is the claim that Zara is at Halix true?', 'AT', 'Zara', 'Halix', False),
        ('Is the claim that Zara is at Halix false?', 'AT', 'Zara', 'Halix', True),
        ('Is the claim that Zara does not hold Halix true?', 'HOLDS', 'Zara', 'Halix', True),
        ('Is the claim that Zara does not hold Halix false?', 'HOLDS', 'Zara', 'Halix', False),
        ('Is the claim that Zara is closed false?', 'STATE', 'Zara', 'closed', True),
    ]
    for text, pred, subject, obj, neg in checks:
        result = compile_question(text)
        assert result['predicate_text_class'] == pred and result['subject'] == subject
        assert result['object_or_state'] == obj and result['effective_not'] is neg
        direct = result['canonical_question']
        assert compile_question(direct)['operator_id'] == 'IDENTITY'
    assert compile_question('Is the claim that Zara is inactive false?')['canonical_question'] == 'Is Zara inactive?'
    assert compile_question('Does Halix hold Zara?')['canonical_question'] == 'Does Halix hold Zara?'
    try:
        compile_question('Is the claim that Zara owns Halix false?')
    except UnsupportedQuestion:
        pass
    else:
        raise AssertionError('unsupported grammar did not fail closed')
    try:
        compile_question('Is the claim that Zara is active?')
    except UnsupportedQuestion:
        pass
    else:
        raise AssertionError('malformed wrapper accepted')
    expected_holds = compile_question('Does Zara hold Halix?')
    flipped_holds = compile_question('Does Zara not hold Halix?')
    swapped_holds = compile_question('Does Halix hold Zara?')
    assert (expected_holds['subject'], expected_holds['object_or_state'], expected_holds['operator_id']) == ('Zara', 'Halix', 'IDENTITY')
    assert (flipped_holds['subject'], flipped_holds['object_or_state'], flipped_holds['operator_id']) != ('Zara', 'Halix', 'IDENTITY')
    assert (swapped_holds['subject'], swapped_holds['object_or_state'], swapped_holds['operator_id']) != ('Zara', 'Halix', 'IDENTITY')
    p = np.asarray([0.17, 0.31, 0.52])
    assert apply_operator(p, 'IDENTITY') is p
    assert np.array_equal(apply_operator(p, 'NOT'), [0.31, 0.17, 0.52])
    print('FF-UB-07 compiler tests PASS', len(checks), 'fixed grammar cases')


if __name__ == '__main__':
    main()
