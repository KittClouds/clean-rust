"""Cross only sealed UB15 public observation/question strings; no new worlds."""
import shutil
import unittest
from collections import Counter, defaultdict

from common import *

COMBOS = ('OO', 'OP', 'PO', 'PP')


def compile_row(original, paraphrase, combo):
    assert original['label'] == paraphrase['label']
    assert original['query'] == paraphrase['query']
    observation = original if combo[0] == 'O' else paraphrase
    question = original if combo[1] == 'O' else paraphrase
    # UB15 EVAL normalized its observation and text in-place, but preserved the
    # raw source question. Recreate raw observations from the sealed family below.
    raw_obs = observation['raw_observation_text']
    raw_q = question['raw_question']
    inp = frozen('normalize', UB12).normalize(raw_obs, raw_q)
    compiler = inp['compiled']
    public = public_clause().public_observation(raw_obs)
    raw_compiled = frozen('compiler', UB07).compile_question(raw_q)
    value = public_clause().hols_truth(public, raw_compiled['subject'], raw_compiled['object_or_state'])
    final = (1 - value if value < 2 else 2) if raw_compiled['operator_id'] == 'NOT' else value
    assert final == original['label']
    normalized_public = public_clause().public_observation(inp['observation_text'])
    positive = public_clause().hols_truth(normalized_public, compiler['subject'], compiler['object_or_state'])
    assert positive == value and inp['operator_id'] == 'IDENTITY'
    trace = inp['selection_trace']
    assert trace['candidate_fact_count'] == 1
    selected = [inp['observation_text'][s['start']:s['end']] for s in trace['candidate_fact_spans']]
    closure = [inp['observation_text'][s['start']:s['end']] for s in trace['closure_spans']]
    assert selected and closure
    selector = frozen('selector', UB09)
    selected_relations = set()
    for sentence in selected:
        direct = selector._HOLDS_DIRECT.fullmatch(sentence)
        para = selector._HOLDS_PARA.fullmatch(sentence)
        assert direct or para
        selected_relations.add(direct.groups() if direct else tuple(reversed(para.groups())))
    expected = {(inp['mapping'][holder], inp['mapping'][item])
                for holder, item in public['positive_holds'] if item == raw_compiled['object_or_state']}
    return {**inp,
        'case_id': original['family_id'] + ':' + original['kind'] + ':' + original['contract'] + ':' + combo,
        'pair_id': original['family_id'] + ':' + original['kind'] + ':' + combo,
        'family_id': original['family_id'], 'root_id': original['root_id'],
        'kind': original['kind'], 'contract': original['contract'], 'regions': original['regions'],
        'combo': combo, 'label': final, 'positive_label': positive,
        'raw_observation_text': raw_obs, 'raw_question': raw_q,
        'raw_text': 'Observation: ' + raw_obs + '\nQuestion: ' + raw_q,
        'parent_reference_case_id': observation['case_id'],
        'public_inventory_complete': raw_compiled['object_or_state'] in public['complete_items'],
        'selected_fact_texts': selected, 'selected_closure_texts': closure,
        'selector_relation_coverage_correct': selected_relations == expected,
        'selected_relation_pairs': sorted(selected_relations),
        'expected_relation_pairs': sorted(expected),
        'text_sha256': bytes_sha(inp['text'].encode()),
        'raw_text_sha256': bytes_sha(('Observation: ' + raw_obs + '\nQuestion: ' + raw_q).encode())}


def raw_sources():
    """Replay renderings only, from already-sealed public observation contracts."""
    english = frozen('english', BASE)
    parent_cases = {r['case_id']: r for r in rows(UB15 / 'EVAL.jsonl')
                    if r['variant'] in ('base', 'paraphrase')}
    result = defaultdict(dict)
    for world in rows(UB15 / 'FAMILIES.jsonl'):
        if world['partition'] != 'EVAL':
            continue
        for kind in ('unlisted_holder', 'positive_fact_control'):
            holder = world['wrong_holder'] if kind == 'unlisted_holder' else world['observed_holder']
            query = ('HOLDS', holder, world['item'])
            for contract in ('complete', 'partial'):
                for view in ('base', 'paraphrase'):
                    rendering = english.render(world['observations'][contract], query, False,
                                               world['root_id'], view)
                    cid = world['root_id'] + ':' + kind + ':' + contract + ':' + view
                    parent = parent_cases[cid]
                    assert rendering['question'] == parent['question']
                    norm = frozen('normalize', UB12).normalize(rendering['observation_text'], rendering['question'])
                    for key in ('text', 'compiled', 'mapping', 'selection_trace'):
                        assert norm[key] == parent[key], (cid, key)
                    result[(world['family_id'], kind, contract)][view] = {
                        **parent, 'raw_observation_text': rendering['observation_text'],
                        'raw_question': rendering['question']}
    assert len(result) == 480
    return result


def build():
    cases = []
    for key, pair in sorted(raw_sources().items()):
        for combo in COMBOS:
            cases.append(compile_row(pair['base'], pair['paraphrase'], combo))
    return cases


def audit(cases):
    by_key = defaultdict(dict)
    for r in cases:
        by_key[(r['family_id'], r['kind'], r['contract'])][r['combo']] = r
    identical = 0; selection_identity = 0
    for values in by_key.values():
        for a, b in (('OO', 'OP'), ('PO', 'PP')):
            x, y = values[a], values[b]
            assert x['raw_observation_text'] == y['raw_observation_text']
            assert x['raw_question'] != y['raw_question']
            assert x['text'] == y['text'] and x['canonical_question'] == y['canonical_question']
            assert x['mapping'] == y['mapping']
            assert x['selected_fact_texts'] == y['selected_fact_texts']
            assert x['selected_closure_texts'] == y['selected_closure_texts']
            assert x['selection_trace'] == y['selection_trace']
            identical += 1; selection_identity += 1
        po = public_clause().public_observation(values['OO']['raw_observation_text'])
        pp = public_clause().public_observation(values['PP']['raw_observation_text'])
        assert po['positive_holds'] == pp['positive_holds']
        assert po['complete_items'] == pp['complete_items']
        assert all(r['label'] == values['OO']['label'] for r in values.values())
    return {'quadruples': len(by_key), 'all_rows': len(cases),
        'independent_families': len({r['family_id'] for r in cases}),
        'question_only_encoder_input_identity_pairs': identical,
        'question_only_selection_identity_pairs': selection_identity,
        'public_relation_and_completeness_equivalence_checks': len(by_key),
        'raw_semantic_and_normalized_label_checks': len(cases) * 2,
        'selected_fact_count_histogram': dict(Counter(str(r['selection_trace']['candidate_fact_count']) for r in cases)),
        'selector_relation_coverage_correct_rows': sum(r['selector_relation_coverage_correct'] for r in cases),
        'compiler_source_forms': dict(Counter(r['compiled']['source_form'] for r in cases)),
        'operator_histogram': dict(Counter(r['operator_id'] for r in cases)),
        'repaired_selector_or_parser': False, 'protected_evaluation_opened': False}


class Tests(unittest.TestCase):
    def test_frozen_input_join(self):
        sources = raw_sources()
        self.assertEqual(len(sources), 480)
        pair = next(iter(sources.values()))
        quadruple = [compile_row(pair['base'], pair['paraphrase'], c) for c in COMBOS]
        receipt = audit(quadruple)
        self.assertEqual(receipt['question_only_encoder_input_identity_pairs'], 2)
        self.assertEqual(len({r['raw_text'] for r in quadruple}), 4)
        self.assertEqual(len({r['text'] for r in quadruple}), 2)


def main():
    assert sha(UB15 / 'RUN-MANIFEST.json') == UB15_MANIFEST
    parent = read(UB15 / 'RUN-MANIFEST.json')
    assert parent['status'] == 'COMPLETE_AND_REPLAYED'
    for name, digest in parent['files'].items():
        assert sha(UB15 / name) == digest, name
    ancestors = verify_inputs(full=True)
    result = unittest.TextTestRunner(verbosity=2).run(
        unittest.defaultTestLoader.loadTestsFromTestCase(Tests))
    assert result.wasSuccessful() and not OUT.exists()
    cases = build(); receipt = audit(cases)
    prior_unique = list(rows(UB15 / 'UNIQUE-TEXTS.jsonl'))
    lookup = {r['text']: i for i, r in enumerate(prior_unique)}
    unique, new_index = [], {}
    for r in cases:
        assert r['text'] in lookup, 'new model input would require an explicitly bound encoder pass'
        if r['text'] not in new_index:
            uid = len(unique); parent_index = lookup[r['text']]
            new_index[r['text']] = uid
            unique.append({'unique_index': uid, 'parent_unique_index': parent_index,
                           'text_sha256': r['text_sha256'], 'text': r['text'],
                           'observation_text': r['observation_text'],
                           'canonical_question': r['canonical_question'],
                           'selection_trace': r['selection_trace']})
        r['unique_index'] = new_index[r['text']]
        r['parent_unique_index'] = lookup[r['text']]
    assert len(cases) == 1920 and receipt['independent_families'] == 120
    assert len({r['raw_text'] for r in cases if r['combo'] in ('OP', 'PO')}) == 960
    labels = defaultdict(set)
    for r in cases:
        labels[r['text']].add(r['label'])
    assert all(len(v) == 1 for v in labels.values())
    OUT.mkdir(); (OUT / 'source').mkdir()
    for p in HERE.glob('*.py'):
        shutil.copy2(p, OUT / 'source' / p.name)
    jsonl(OUT / 'CASES.jsonl', cases)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    receipt.update({'new_raw_crossover_rows': 960, 'existing_raw_reference_rows': 960,
                    'unique_model_inputs': len(unique), 'new_encoder_inputs': 0,
                    'features_reused_exactly_from_UB15': True, 'canonical_label_conflicts': 0,
                    'tests_passed': result.testsRun})
    write(OUT / 'INPUT-AUDIT.json', receipt)
    inputs = {p.name: sha(p) for p in OUT.iterdir() if p.is_file()}
    ancestors[UB15] = parent
    write(OUT / 'DESIGN-FREEZE.json', {
        'identity': 'FF-UB-16', 'status': 'FROZEN_BEFORE_DIAGNOSTIC_INFERENCE',
        'source_sha256': {p.name: sha(p) for p in HERE.glob('*.py')},
        'input_sha256': inputs,
        'parent_manifest_sha256': {str(p): sha(p / 'RUN-MANIFEST.json') for p in ancestors},
        'model_revision': REVISION, 'families': 120, 'rows': 1920,
        'arms': ['CONTROL', 'TEACHING'], 'combos': list(COMBOS),
        'input_construction': 'Only recombine original and paraphrase observations/questions over sealed120 EVAL families, four fixed contract/query-role strata each. Raw rendering replayed from sealed public observations; no world generation.',
        'ABI': 'Exact UB12 compiler, query-role normalization, item-conditioned evidence selection, pooling; exact UB15 head/scaler bytes',
        'question_control': 'Compiler maps direct and embedded positive questions to identical canonical input. OO=OP and PO=PP predictions are mechanical checks, not neural question-transfer evidence.',
        'features': 'Reuse hash-bound UB15 FEATURES.npy by exact normalized-text join; zero new model texts; no new feature extraction required',
        'primary': 'Per-combo class accuracy/recall including UNKNOWN; base-equivalent120 FALSE/UNKNOWN both-correct and120 TRUE controls; family-paired observation/question/interaction contrasts',
        'secondary': 'Confusion, confidence, exact evidence spans, per-family transitions and error records; compiler identity and parent prediction parity',
        'bootstrap': {'unit': 'family', 'replicates': 5000, 'seed': 20261015},
        'limits': 'Inspected UB15 EVAL families: exploratory diagnosis, not fresh generalization. Observation change bundles fact wording, completeness wording and sentence order; do not attribute uniquely to one.',
        'no_training_thresholds_or_selection': True, 'protected_evaluation_opened': False,
        'replay_tolerances': {'probabilities': 1e-6}})
    print('CROSSOVER_FROZEN', len(cases), 'rows', len(unique), 'reused model inputs; zero new encoder inputs', flush=True)


if __name__ == '__main__':
    main()
