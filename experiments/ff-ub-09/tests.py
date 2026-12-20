"""Boundary checks for the frozen input-only evidence selector."""
from selector import select_evidence
from public_clause import hols_truth, public_observation

ORIGINAL = (
    'These are the available reports. Activity reports use the labels active and inactive; openness reports use open and closed. '
    'Mira holds Bag. Bag holds Mira. Mira is at Room. Mira is inactive. '
    'Location and possession records are complete for these items: Room. '
    'State records are complete for: Mira\'s openness. '
    'For a complete item record, an unlisted location or holder is ruled out. '
    'For a complete state record, an unlisted state is ruled out. '
    'Other records are incomplete; an unreported claim about them remains unknown.'
)
PARAPHRASE = (
    'The following observations are available. Activity reports may describe active or inactive states, and openness reports may describe open or closed states. '
    'Bag is in the possession of Mira. Room is where Mira is located. '
    'The complete location/holder inventories cover: Room. '
    'The complete state inventories cover: Mira\'s openness. '
    'No unlisted location, holder, or state holds in its complete inventory. '
    'Inventories not listed as complete are partial: absence of a report there does not establish falsity.'
)


def main():
    direct = select_evidence(ORIGINAL, 'Bag')
    assert [x['text'] for x in direct['candidate_fact_spans']] == ['Mira holds Bag.']
    assert len(direct['control_fact_spans']) == 1
    assert all(x['text'] != 'Mira holds Bag.' for x in direct['control_fact_spans'])
    # Item-as-holder is unrelated to HOLDS(_, item).
    assert direct['candidate_fact_count'] == 1
    assert len(direct['closure_spans']) == 3
    para = select_evidence(PARAPHRASE, 'Bag')
    assert [x['text'] for x in para['candidate_fact_spans']] == ['Bag is in the possession of Mira.']
    assert para['candidate_fact_count'] == para['control_fact_count'] == 1
    assert select_evidence(ORIGINAL, 'Bag') == direct
    absent = select_evidence(ORIGINAL, 'Missing')
    assert absent['candidate_fact_count'] == absent['control_fact_count'] == 0
    assert absent['closure_spans'] and not absent['control_shortage']
    # The API has no proposed-holder or metadata parameter.
    assert direct['selection_inputs'] == ['observation_text', 'displayed_item_name']
    public = public_observation(ORIGINAL)
    assert hols_truth(public, 'Mira', 'Bag') == 0
    assert hols_truth(public, 'Nora', 'Bag') == 2
    closed = ORIGINAL.replace('these items: Room.', 'these items: Room, Bag.')
    assert hols_truth(public_observation(closed), 'Nora', 'Bag') == 1
    print('FF09_SELECTOR_TESTS_PASS')


if __name__ == '__main__':
    main()
