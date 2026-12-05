"""Change only nonselected fact wording, after the sealed identity mapping."""
import re
import shutil
import unittest
from collections import Counter, defaultdict

from common import *

NAME = r'([A-Za-z][A-Za-z0-9]*)'
LAYOUT = frozen('layout', UB17)


def fact(text):
    pair = LAYOUT.SELECTOR._holds_object(text)
    if pair is not None:
        return ['HOLDS', *pair]
    for expression, predicate, reverse in (
        (rf'^{NAME} is at {NAME}\.$', 'AT', False),
        (rf'^{NAME} is where {NAME} is located\.$', 'AT', True),
        (rf'^{NAME} is inside {NAME}\.$', 'CONTAINS', True),
        (rf'^{NAME} contains {NAME}\.$', 'CONTAINS', False)):
        match = re.fullmatch(expression, text)
        if match:
            args = list(match.groups())
            return [predicate, *(reversed(args) if reverse else args)]
    direct = re.fullmatch(rf'^{NAME} is (active|inactive|open|closed)\.$', text)
    if direct:
        entity, value = direct.groups()
        field = 'activation' if value in ('active', 'inactive') else 'openness'
        return ['STATE', entity, field, value]
    para = re.fullmatch(rf'^The (activation|openness) state of {NAME} is (active|inactive|open|closed)\.$', text)
    if para:
        field, entity, value = para.groups()
        assert (field == 'activation') == (value in ('active', 'inactive'))
        return ['STATE', entity, field, value]
    raise ValueError(('unqualified public factual sentence', text))


def paraphrase(text):
    predicate, *args = fact(text)
    if predicate == 'HOLDS':
        return f'{args[1]} is in the possession of {args[0]}.'
    if predicate == 'AT':
        return f'{args[1]} is where {args[0]} is located.'
    if predicate == 'CONTAINS':
        return f'{args[0]} contains {args[1]}.'
    entity, field, value = args
    return f'The {field} state of {entity} is {value}.'


def sources():
    return [r for r in rows(UB17 / 'CASES.jsonl') if r['condition'] == 'D']


def build_one(source, condition):
    LAYOUT.install()
    before = source['observation_text']; question = source['canonical_question']
    cq = frozen('compiler', UB07).compile_question(question)
    assert cq['operator_id'] == source['operator_id'] == 'IDENTITY'
    _, old_facts, _ = LAYOUT.hybrid_layout(before)
    sentences = LAYOUT.SELECTOR._sentences(before)
    new_fact_texts, changed = [], []
    for row in old_facts:
        semantic = fact(row['text'])
        selected = semantic[0] == 'HOLDS' and semantic[2] == cq['object_or_state']
        text = paraphrase(row['text']) if condition == 'E' and not selected else row['text']
        if text != row['text']:
            changed.append({'sentence_index': row['sentence_index'], 'predicate': semantic[0],
                            'before': row['text'], 'after': text})
        assert fact(text) == semantic
        new_fact_texts.append(text)
    after = ' '.join([r['text'] for r in sentences[:2]] + new_fact_texts +
                     [r['text'] for r in sentences[-4:]])
    trace = LAYOUT.SELECTOR.select_evidence(after, cq['object_or_state'])
    selected = [after[r['start']:r['end']] for r in trace['candidate_fact_spans']]
    closure = [after[r['start']:r['end']] for r in trace['closure_spans']]
    assert selected == source['selected_fact_texts']
    assert closure == source['selected_closure_texts']
    assert trace['candidate_fact_count'] == 1
    before_public = public_clause().public_observation(before)
    after_public = public_clause().public_observation(after)
    assert before_public['positive_holds'] == after_public['positive_holds']
    assert before_public['complete_items'] == after_public['complete_items']
    label = public_clause().hols_truth(after_public, cq['subject'], cq['object_or_state'])
    assert label == source['label']
    full_text = 'Observation: ' + after + '\nQuestion: ' + question
    if condition == 'D':
        assert full_text == source['text'] and trace == source['selection_trace'] and not changed
    else:
        assert changed and full_text != source['text']
    _, new_facts, _ = LAYOUT.hybrid_layout(after)
    assert [fact(r['text']) for r in old_facts] == [fact(r['text']) for r in new_facts]
    new_sentences = LAYOUT.SELECTOR._sentences(after)
    assert [r['text'] for r in sentences[:2]] == [r['text'] for r in new_sentences[:2]]
    assert [r['text'] for r in sentences[-4:]] == [r['text'] for r in new_sentences[-4:]]
    assert Counter(re.findall(r'\bEntity\d+\b', before)) == Counter(re.findall(r'\bEntity\d+\b', after))
    # Every identity token and all inventory text remain under the already-earned
    # reference mapping. Do NOT call first-occurrence normalization again.
    fields = {k: source[k] for k in ('family_id', 'root_id', 'kind', 'contract', 'regions', 'mapping')}
    return {**fields, 'condition': condition,
        'case_id': 'UB18:' + source['case_id'] + ':' + condition,
        'pair_id': source['family_id'] + ':' + source['kind'] + ':' + condition,
        'parent_reference_case_id': source['case_id'],
        'observation_text': after, 'canonical_question': question, 'text': full_text,
        'compiled': cq, 'operator_id': source['operator_id'], 'label': label,
        'selection_trace': trace, 'selected_fact_texts': selected, 'selected_closure_texts': closure,
        'text_sha256': bytes_sha(full_text.encode()), 'changed_nonselected_facts': changed,
        'ordered_public_facts': [fact(r['text']) for r in new_facts],
        'normalizer_rerun': False, 'intervention_boundary': 'after sealed reference entity coordinates',
        'unchanged': ['selected_fact_bytes', 'closure_bytes', 'intro_bytes', 'question_bytes',
                      'fact_order', 'public_relations', 'inventories', 'identity_mapping', 'target']}


def build():
    return [build_one(r, c) for r in sources() for c in ('D', 'E')]


class Tests(unittest.TestCase):
    def test_grammar_equivalence(self):
        for text in ('Entity2 is at Entity3.', 'Entity2 holds Entity3.',
                     'Entity2 is inside Entity3.', 'Entity2 is active.',
                     'Entity2 is inactive.', 'Entity2 is open.', 'Entity2 is closed.'):
            self.assertEqual(fact(text), fact(paraphrase(text)))

    def test_fixed_evidence_and_coordinates(self):
        source = sources()[0]
        a, b = build_one(source, 'D'), build_one(source, 'E')
        for key in ('mapping', 'canonical_question', 'label', 'selected_fact_texts',
                    'selected_closure_texts', 'ordered_public_facts'):
            self.assertEqual(a[key], b[key])
        self.assertNotEqual(a['text'], b['text'])
        self.assertEqual(a['text'], source['text'])


def main():
    for root, expected in ((UB15, UB15_MANIFEST), (UB17, UB17_MANIFEST)):
        assert sha(root / 'RUN-MANIFEST.json') == expected
        for name, digest in read(root / 'RUN-MANIFEST.json')['files'].items():
            assert sha(root / name) == digest, (root, name)
    ancestors = verify_inputs(full=True)
    result = unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful() and not OUT.exists()
    cases = build(); assert len(cases) == 960
    parent_texts = {r['text']: i for i, r in enumerate(rows(UB17 / 'UNIQUE-TEXTS.jsonl'))}
    unique, index = [], {}
    for r in cases:
        if r['text'] not in index:
            uid = len(unique); index[r['text']] = uid
            unique.append({k: r[k] for k in ('text', 'observation_text', 'canonical_question',
                                            'selection_trace', 'text_sha256')})
            unique[-1].update({'unique_index': uid, 'parent_unique_index': parent_texts.get(r['text'])})
        r['unique_index'] = index[r['text']]
    assert all(unique[r['unique_index']]['parent_unique_index'] is not None
               for r in cases if r['condition'] == 'D')
    changed_counts = Counter(x['predicate'] for r in cases if r['condition'] == 'E'
                             for x in r['changed_nonselected_facts'])
    OUT.mkdir(); (OUT / 'source').mkdir()
    for p in HERE.glob('*.py'):
        shutil.copy2(p, OUT / 'source' / p.name)
    jsonl(OUT / 'CASES.jsonl', cases); jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    write(OUT / 'INPUT-AUDIT.json', {'families': 120, 'rows': 960, 'rows_per_condition': 480,
        'unique_model_inputs': len(unique),
        'new_encoder_inputs': sum(r['parent_unique_index'] is None for r in unique),
        'copied_parent_inputs': sum(r['parent_unique_index'] is not None for r in unique),
        'unchanged_selected_fact_closure_question_mapping_checks': len(cases),
        'ordered_full_public_fact_semantics_checks': len(cases),
        'changed_fact_predicate_counts_rendered_rows_not_independent': dict(changed_counts),
        'tests_passed': result.testsRun, 'protected_evaluation_opened': False})
    inputs = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    ancestors[UB15] = read(UB15 / 'RUN-MANIFEST.json'); ancestors[UB17] = read(UB17 / 'RUN-MANIFEST.json')
    write(OUT / 'DESIGN-FREEZE.json', {
        'identity': 'FF-UB-18', 'status': 'FROZEN_BEFORE_ENCODER_OR_HEAD_INFERENCE',
        'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')}, 'input_sha256': inputs,
        'parent_manifest_sha256': {str(p): sha(p / 'RUN-MANIFEST.json') for p in ancestors},
        'model_revision': REVISION, 'conditions': {'D': 'sealed UB17 D reference',
            'E': 'same D with only nonselected factual sentences rewritten to existing paraphrase forms'},
        'coordinate_policy': 'Intervene after sealed public-text-derived reference mapping. No first-occurrence normalization rerun; all EntityN bindings are fixed. This is a diagnostic boundary, not a learned normalization repair.',
        'fixed': 'selected fact, complete closure block, intro, positive direct question, ordered semantic facts, mapping, targets, head/scaler/encoder/selector/pooling',
        'transform': 'Public finite grammar rewrites nonselected AT/HOLDS/CONTAINS/STATE sentences only, with per-sentence semantic replay and unchanged sentence positions',
        'primary': 'Family-paired E-D accuracy difference; no numerical success/promotion gate',
        'secondary': 'TRUE/FALSE/UNKNOWN recall; FALSE/UNKNOWN pair joint correctness; TRUE controls; per-class and pair family CIs; prediction transitions, confidence and probability changes',
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed': 20261015},
        'scope': '120 already-inspected EVAL families only; no new worlds or generalization claim; no fitting, threshold or checkpoint selection',
        'limits': 'Text wording edits may change token lengths/positions and contextual states globally; this localizes text intervention influence, not a unique neural mechanism. Introduction and sentence order remain untested.',
        'replay_tolerances': {'features': 1e-4, 'probabilities': 1e-6},
        'protected_evaluation_opened': False})
    print('CONTEXT_PANEL_FROZEN', len(cases), 'rows', len(unique), 'unique texts', flush=True)


if __name__ == '__main__':
    main()
