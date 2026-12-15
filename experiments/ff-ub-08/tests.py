import inspect

from spotlight import build_interventions


def main():
    assert list(inspect.signature(build_interventions).parameters) == ['observation_text', 'question_text']
    observation = ('These are the available reports. Activity reports use the labels active and inactive; openness reports use open and closed. '
                   'Iris is at Mira. IrisVale is at Zara. Zara holds Iris. Mira holds IrisVale. '
                   'Noel is at Faye. Pax holds Rhea. Lena is active. '
                   'Location and possession records are complete for these items: Mira, Zara. '
                   'State records are complete for: Iris. '
                   'For a complete item record, an unlisted location or holder is ruled out. For a complete state record, an unlisted state is ruled out. Other records are incomplete; an unreported claim about them remains unknown.')
    q = 'Does Iris hold Zara?'
    one = build_interventions(observation, q)
    two = build_interventions(observation, q)
    assert one == two, 'selection must depend only on text inputs'
    assert one['control_count_matched_eligible'] and one['relevant_sentence_count'] == 3
    assert 'Iris is at Mira.' in [one['fact_sentences'][i] for i in one['relevant_fact_indexes']]
    assert 'IrisVale is at Zara.' in [one['fact_sentences'][i] for i in one['relevant_fact_indexes']]
    assert 'Zara holds Iris.' in [one['fact_sentences'][i] for i in one['relevant_fact_indexes']]
    assert 'Mira holds IrisVale.' in [one['fact_sentences'][i] for i in one['unrelated_fact_indexes']]
    assert one['observation_spotlight'].startswith('These are the available reports. Activity reports')
    assert one['observation_spotlight'].endswith('Other records are incomplete; an unreported claim about them remains unknown.')
    swapped_roles = build_interventions(observation, 'Does IrisVale hold Iris?')
    assert swapped_roles['parsed_question']['subject'] == 'IrisVale'
    assert swapped_roles['parsed_question']['object_or_state'] == 'Iris'

    no_relevant = build_interventions(observation, 'Does Blake hold Quinn?')
    assert no_relevant['relevant_sentence_count'] == 0
    assert no_relevant['unsupported_or_unmatched_control'] == 'NO_RELEVANT_FACTS'
    assert no_relevant['observation_control'] == observation

    too_few_unrelated = ('These are the available reports. Activity reports use the labels active and inactive; openness reports use open and closed. '
                         'Zara holds Halix. Zara is at Halix. Halix is at Zara. '
                         'Location and possession records are complete for these items: Zara, Halix. '
                         'State records are complete for: Zara. '
                         'For a complete item record, an unlisted location or holder is ruled out. For a complete state record, an unlisted state is ruled out. Other records are incomplete; an unreported claim about them remains unknown.')
    short = build_interventions(too_few_unrelated, 'Does Zara hold Halix?')
    assert short['relevant_sentence_count'] == 3 and short['unrelated_sentence_count'] == 0
    assert not short['control_count_matched_eligible']
    assert short['unsupported_or_unmatched_control'] == 'INSUFFICIENT_UNRELATED_FACTS'
    assert short['observation_control'] == too_few_unrelated
    print('FF-UB-08 spotlight tests PASS')


if __name__ == '__main__':
    main()
