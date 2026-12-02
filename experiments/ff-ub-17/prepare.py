"""Public-text-only factorial interventions; preserve the original fact order."""
import shutil
import unittest
from collections import Counter, defaultdict

from common import *
import layout

CONDITIONS = ('A', 'B', 'C', 'D')


def sources():
    return [r for r in rows(UB16 / 'CASES.jsonl') if r['combo'] == 'OO']


def transform(observation, question, condition):
    _, facts, _ = layout.ORIGINAL_LAYOUT(observation)
    sentences = layout.SELECTOR._sentences(observation)
    cq = frozen('compiler', UB07).compile_question(question)
    item = cq['object_or_state']
    rendered_facts, changed = [], []
    for row in facts:
        text = row['text']; pair = layout.SELECTOR._holds_object(text)
        if pair is not None and pair[1] == item and condition in ('B', 'D'):
            text = f'{pair[1]} is in the possession of {pair[0]}.'
            changed.append(row['fact_local_index'] if 'fact_local_index' in row else row['sentence_index'])
        rendered_facts.append(text)
    tail = [r['text'] for r in sentences[-5:]]
    if condition in ('C', 'D'):
        location_items = tail[0].split(': ', 1)[1]
        state_items = tail[1].split(': ', 1)[1]
        tail = ['The complete location/holder inventories cover: ' + location_items,
                'The complete state inventories cover: ' + state_items, *layout.PARA_RULES]
    output = ' '.join([r['text'] for r in sentences[:2]] + rendered_facts + tail)
    return output, changed


def build_one(source, condition):
    original = source['raw_observation_text']; question = source['raw_question']
    observation, changed = transform(original, question, condition)
    layout.install()
    normalizer = frozen('normalize', UB12)
    inp = normalizer.normalize(observation, question)
    public = public_clause().public_observation(observation)
    original_public = public_clause().public_observation(original)
    cq = frozen('compiler', UB07).compile_question(question)
    assert public['positive_holds'] == original_public['positive_holds']
    assert public['complete_items'] == original_public['complete_items']
    label = public_clause().hols_truth(public, cq['subject'], cq['object_or_state'])
    assert label == source['label'] and inp['operator_id'] == 'IDENTITY'
    # The role frame is held fixed, not merely the semantic entities.
    assert inp['mapping'] == source['mapping']
    if condition == 'A':
        for field in ('text', 'mapping', 'selection_trace'):
            assert inp[field] == source[field], field
        assert observation == original
    _, original_facts, _ = layout.ORIGINAL_LAYOUT(original)
    _, hybrid_facts, _ = layout.hybrid_layout(observation)
    assert len(original_facts) == len(hybrid_facts)
    for a, b in zip(original_facts, hybrid_facts):
        pair = layout.SELECTOR._holds_object(a['text'])
        if pair and pair[1] == cq['object_or_state']:
            assert layout.SELECTOR._holds_object(b['text']) == pair
        else:
            assert a['text'] == b['text']
    selected = layout.selected_pairs(inp['observation_text'], inp['selection_trace']['candidate_fact_spans'])
    expected = sorted([inp['mapping'][h], inp['mapping'][o]] for h, o in public['positive_holds']
                      if o == cq['object_or_state'])
    assert selected == expected and len(selected) == 1
    fields = {k: source[k] for k in ('family_id', 'root_id', 'kind', 'contract', 'regions', 'label')}
    return {**inp, **fields,
        'case_id': source['family_id'] + ':' + source['kind'] + ':' + source['contract'] + ':' + condition,
        'pair_id': source['family_id'] + ':' + source['kind'] + ':' + condition,
        'condition': condition, 'raw_observation_text': observation, 'raw_question': question,
        'positive_label': label, 'text_sha256': bytes_sha(inp['text'].encode()),
        'parent_reference_case_id': source['parent_reference_case_id'],
        'fact_wording': 'paraphrase' if condition in ('B', 'D') else 'original',
        'closure_wording': 'paraphrase' if condition in ('C', 'D') else 'original',
        'changed_factual_sentence_indices': changed,
        'fact_order_unchanged': True, 'nonselected_fact_bytes_unchanged': True,
        'entity_coordinates_unchanged': True, 'selected_relation_pairs': selected,
        'selected_fact_texts': [inp['observation_text'][r['start']:r['end']]
                              for r in inp['selection_trace']['candidate_fact_spans']],
        'selected_closure_texts': [inp['observation_text'][r['start']:r['end']]
                                 for r in inp['selection_trace']['closure_spans']]}


def build():
    return [build_one(r, c) for r in sources() for c in CONDITIONS]


def legacy_parity():
    count = 0
    normalizer = frozen('normalize', UB12)
    for row in rows(UB16 / 'CASES.jsonl'):
        if row['combo'] not in ('OO', 'PP'):
            continue
        layout.restore()
        before = normalizer.normalize(row['raw_observation_text'], row['raw_question'])
        layout.install()
        after = normalizer.normalize(row['raw_observation_text'], row['raw_question'])
        assert before == after
        assert after['text'] == row['text']
        assert after['selection_trace'] == row['selection_trace']
        count += 1
    return count


class Tests(unittest.TestCase):
    def test_one_factorial_family(self):
        source = sources()[0]
        rr = [build_one(source, c) for c in CONDITIONS]
        self.assertEqual(len({r['text'] for r in rr}), 4)
        self.assertEqual(len({r['raw_question'] for r in rr}), 1)
        self.assertEqual([r['label'] for r in rr], [source['label']] * 4)
        self.assertEqual([len(r['changed_factual_sentence_indices']) for r in rr], [0, 1, 0, 1])

    def test_reject_unqualified_rules(self):
        source = sources()[0]
        altered, _ = transform(source['raw_observation_text'], source['raw_question'], 'C')
        with self.assertRaises(layout.SELECTOR.UnsupportedObservation):
            layout.hybrid_layout(altered.replace(layout.PARA_RULES[-1], 'All absent claims are false.'))

    def test_legacy_parser_coupling(self):
        source = sources()[0]
        hybrid, _ = transform(source['raw_observation_text'], source['raw_question'], 'C')
        with self.assertRaises(layout.SELECTOR.UnsupportedObservation):
            layout.ORIGINAL_LAYOUT(hybrid)
        self.assertEqual(layout.hybrid_layout(hybrid)[0], 'paraphrase')

    def test_legacy_parity(self):
        self.assertEqual(legacy_parity(), 960)


def main():
    for root, expected in ((UB15, UB15_MANIFEST), (UB16, UB16_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        for name, digest in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / name) == digest, (root, name)
    ancestors = verify_inputs(full=True)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful() and not OUT.exists()
    cases = build(); assert len(cases) == 1920
    unique, index = [], {}
    old = {r['text']: i for i, r in enumerate(rows(UB15 / 'UNIQUE-TEXTS.jsonl'))}
    labels = defaultdict(set)
    for r in cases:
        if r['text'] not in index:
            uid = len(unique); index[r['text']] = uid
            unique.append({'unique_index': uid, 'text': r['text'],
                'text_sha256': r['text_sha256'], 'observation_text': r['observation_text'],
                'canonical_question': r['canonical_question'], 'selection_trace': r['selection_trace'],
                'parent_unique_index': old.get(r['text'])})
        r['unique_index'] = index[r['text']]
        labels[r['text']].add(r['label'])
    assert all(len(v) == 1 for v in labels.values())
    assert all(unique[r['unique_index']]['parent_unique_index'] is not None for r in cases if r['condition'] == 'A')
    OUT.mkdir(); (OUT / 'source').mkdir()
    for p in HERE.glob('*.py'):
        shutil.copy2(p, OUT / 'source' / p.name)
    jsonl(OUT / 'CASES.jsonl', cases); jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    write(OUT / 'INPUT-AUDIT.json', {
        'rows': 1920, 'families': 120, 'rows_per_condition': dict(Counter(r['condition'] for r in cases)),
        'unique_texts': len(unique), 'reused_unique_texts': sum(r['parent_unique_index'] is not None for r in unique),
        'new_unique_texts': sum(r['parent_unique_index'] is None for r in unique),
        'legacy_layout_normalizer_selector_exact_parity_rows': 960,
        'selected_relation_semantic_checks': len(cases),
        'original_fact_order_and_nonselected_fact_byte_checks': len(cases),
        'identical_role_coordinate_checks': len(cases),
        'canonical_label_conflicts': 0, 'source_family_population_unchanged': True,
        'tests_passed': result.testsRun, 'protected_evaluation_opened': False})
    inputs = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    ancestors[UB15] = read(UB15 / 'RUN-MANIFEST.json'); ancestors[UB16] = read(UB16 / 'RUN-MANIFEST.json')
    write(OUT / 'DESIGN-FREEZE.json', {
        'identity': 'FF-UB-17', 'status': 'FROZEN_BEFORE_ENCODER_OR_HEAD_INFERENCE',
        'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')}, 'input_sha256': inputs,
        'parent_manifest_sha256': {str(p): sha(p / 'RUN-MANIFEST.json') for p in ancestors},
        'model_revision': REVISION, 'conditions': {
            'A': 'original selected possession facts + original complete block',
            'B': 'passive selected possession facts + original complete block',
            'C': 'original selected possession facts + paraphrased complete block',
            'D': 'passive selected possession facts + paraphrased complete block'},
        'selected_fact_scope': 'Only public HOLDS(_,queried item), one sentence/root/query, is rewritten. Other possession statements and all unrelated facts retain exact bytes and original positions.',
        'fixed': 'Question, intro, nonselected facts, fact sentence order, role-coordinate mapping, visible relations/inventory sets, targets, head/scaler/encoder/pooling',
        'parser_adapter': 'Text-only prospective layout-v01 decouples existing closure grammar from intro style; exact parity verified on960 legacy original/full-paraphrase inputs. No truth or evidence-selection algebra change.',
        'families': 120, 'rows': 1920, 'arm': 'sealed UB15 TEACHING only',
        'features': 'Reuse exact parent-cache A inputs; encode new B/C/D inputs through unchanged UB12 FP32 final q/e kernel; no truncation',
        'primary': 'Per-condition TRUE/FALSE/UNKNOWN recall;120 wrong-holder FALSE/UNKNOWN both-correct pairs;120 TRUE/TRUE controls; family-paired fact, closure and interaction effects',
        'secondary': 'Confusion, probability/class changes, confidence, original full-paraphrase historical reference; no additional scored intervention',
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed': 20261015},
        'limits': 'Exploratory on inspected families. Text interventions change contextual states throughout input. They localize triggers, not neural causes. D is not full UB16 paraphrase because surrounding text and order stay original.',
        'no_training_tuning_or_selection': True, 'protected_evaluation_opened': False,
        'replay_tolerances': {'features': 1e-4, 'probabilities': 1e-6}})
    print('FACTORIAL_FROZEN', len(cases), 'rows', len(unique), 'unique inputs', flush=True)


if __name__ == '__main__':
    main()
