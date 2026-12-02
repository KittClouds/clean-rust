"""Input-only preflight and prospective design freeze before any model contact."""
from collections import defaultdict
import unittest

from common import *
from normalize import normalize, parsed


class NormalizerTests(unittest.TestCase):
    def fixture(self):
        return next(rows(UB09 / 'CASES-v02.jsonl'))

    def test_input_only_signature(self):
        import inspect
        self.assertEqual(list(inspect.signature(normalize).parameters),
                         ['observation_text', 'question_text'])

    def test_roles_and_negation(self):
        x = self.fixture()
        a = normalize(x['observation_text'], 'Does Finn hold Reid?')
        b = normalize(x['observation_text'], 'Does Reid hold Finn?')
        c = normalize(x['observation_text'], 'Is the claim that Finn holds Reid false?')
        self.assertNotEqual(a['text'], b['text'])
        self.assertEqual(a['text'], c['text'])
        self.assertEqual(c['operator_id'], 'NOT')
        self.assertEqual(a['mapping']['Finn'], 'Entity0')
        self.assertEqual(a['mapping']['Reid'], 'Entity1')
        self.assertEqual(b['mapping']['Reid'], 'Entity0')
        self.assertEqual(b['mapping']['Finn'], 'Entity1')

    def test_equal_roles_are_one_entity(self):
        x = self.fixture()
        a = normalize(x['observation_text'], 'Does Reid hold Reid?')
        self.assertEqual(a['canonical_question'], 'Does Entity0 hold Entity0?')
        self.assertEqual(len(set(a['mapping'].values())), len(a['mapping']))
        self.assertEqual(a['compiled']['subject'], a['compiled']['object_or_state'])

    def test_unmentioned_roles_anchor_first(self):
        x = self.fixture()
        a = normalize(x['observation_text'], 'Does Velora hold Kethrin?')
        self.assertEqual(a['mapping']['Velora'], 'Entity0')
        self.assertEqual(a['mapping']['Kethrin'], 'Entity1')
        self.assertEqual(a['canonical_question'], 'Does Entity0 hold Entity1?')

    def test_whole_names_and_inverse(self):
        x = self.fixture()
        a = normalize(x['observation_text'], x['question'])
        inverse = {v: k for k, v in a['mapping'].items()}
        import re
        restored = re.sub(r'Entity\d+', lambda m: inverse[m.group()], a['canonical_question'])
        self.assertEqual(restored, x['canonical_question'])
        self.assertNotIn('Entity', x['observation_text'])

    def test_closed_grammar(self):
        with self.assertRaises(ValueError):
            normalize('Guess the hidden world.', 'Does X hold Y?')

    def test_inventory_sets(self):
        x = self.fixture()
        a = normalize(x['observation_text'], x['question'])
        algebra = public_clause()
        old = algebra.public_observation(x['observation_text'])
        new = algebra.public_observation(a['observation_text'])
        self.assertEqual({a['mapping'][n] for n in old['complete_items']}, new['complete_items'])
        self.assertEqual({(a['mapping'][h], a['mapping'][i]) for h, i in old['positive_holds']},
                         new['positive_holds'])


def main():
    parents = verify_inputs(full=True)
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(NormalizerTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    assert result.wasSuccessful()
    original = list(rows(UB09 / 'CASES-v02.jsonl'))
    algebra = public_clause()
    records, unique, index = [], [], {}
    by_root = defaultdict(dict)
    for source in original:
        n = normalize(source['observation_text'], source['question'])
        q = n['compiled']
        p = algebra.public_observation(n['observation_text'])
        positive = algebra.hols_truth(p, q['subject'], q['object_or_state'])
        assert positive == source['positive_label']
        assert n['operator_id'] == source['operator_id']
        assert q['subject'] == 'Entity0'
        original_q = frozen('compiler', UB07).compile_question(source['question'])
        expected_item = 'Entity0' if original_q['subject'] == original_q['object_or_state'] else 'Entity1'
        assert q['object_or_state'] == expected_item
        assert n['selection_trace']['candidate_fact_count'] == source['selection_trace']['candidate_fact_count']
        if n['text'] not in index:
            index[n['text']] = len(unique)
            unique.append({'unique_index': len(unique), 'text': n['text'],
                           'observation_text': n['observation_text'],
                           'canonical_question': n['canonical_question'],
                           'selection_trace': n['selection_trace'],
                           'text_sha256': bytes_sha(n['text'].encode())})
        row = {**n, 'case_id': source['case_id'], 'root_id': source['root_id'],
               'family_id': source['family_id'], 'split': source['split'],
               'variant': source['variant'], 'label': source['label'],
               'positive_label': source['positive_label'], 'unique_index': index[n['text']],
               'source_text_sha256': source['text_sha256']}
        records.append(row)
        if row['split'] == 'DEV':
            by_root[row['root_id']][row['variant']] = row
    assert len(records) == 1060
    train = [x for x in records if x['split'] == 'TRAIN']
    dev = [x for x in records if x['split'] == 'DEV']
    assert len(train) == 448 and len(dev) == 612
    assert len({x['family_id'] for x in train}) == 336
    assert not {x['family_id'] for x in train} & {x['family_id'] for x in dev}
    renamed = sum(v['base']['text'] == v['renamed']['text'] for v in by_root.values())
    assert renamed == len(by_root) == 102
    changing = [v for v in by_root.values() if v['base']['label'] != v['entity_swap']['label']]
    assert len(changing) == 34
    assert all(v['base']['text'] != v['entity_swap']['text'] for v in changing)
    train_texts, dev_texts = {x['text'] for x in train}, {x['text'] for x in dev}
    # Coordinate normalization may expose semantic duplicates; never conceal them.
    overlaps = train_texts & dev_texts
    overlap_dev = [r for r in dev if r['text'] in overlaps]
    overlap_families = sorted({r['root_id'] for r in overlap_dev})
    conflicting = []
    labels_by_text = defaultdict(set)
    for row in records:
        labels_by_text[row['text']].add(row['positive_label'])
    for text, labels in labels_by_text.items():
        if len(labels) > 1:
            conflicting.append(bytes_sha(text.encode()))
    assert not conflicting, 'canonicalization merged distinct public truth conditions'
    OUT.mkdir(exist_ok=False, parents=True)
    jsonl(OUT / 'CASES.jsonl', records)
    jsonl(OUT / 'UNIQUE-TEXTS.jsonl', unique)
    write(OUT / 'PREPARATION.json', {
        'tests_passed': result.testsRun, 'semantic_replays': len(records),
        'train_cases': len(train), 'dev_cases': len(dev), 'train_families': 336,
        'dev_families': len(by_root), 'unique_texts': len(unique),
        'base_renamed_byte_identical_pairs': renamed,
        'truth_changing_pairs_remain_distinct': len(changing),
        'cross_split_exact_canonical_text_collisions': len(overlaps),
        'cross_split_collision_hashes': sorted(bytes_sha(x.encode()) for x in overlaps),
        'overlapping_dev_rows': len(overlap_dev), 'overlapping_dev_root_ids': overlap_families,
        'equal_role_rows_by_split': {s: sum(r['compiled']['subject'] == r['compiled']['object_or_state']
            for r in records if r['split'] == s) for s in ('TRAIN', 'DEV')},
        'conflicting_positive_labels_per_canonical_text': conflicting,
        'protected_evaluation_opened': False})
    files = {p.name: sha(p) for p in HERE.glob('*.py')}
    write(OUT / 'DESIGN-FREEZE.json', {
        'identity': 'FF-UB-12', 'status': 'FROZEN_BEFORE_MODEL_CONTACT',
        'implementation_sha256': files,
        'parent_manifest_hashes': {str(p): sha(p / 'RUN-MANIFEST.json') for p in parents},
        'inputs_sha256': {n: sha(OUT / n) for n in ('CASES.jsonl', 'UNIQUE-TEXTS.jsonl', 'PREPARATION.json')},
        'normalization': 'finite public English grammar; queried holder first, queried item second unless same entity; remaining entities by first observation occurrence; Entity0..EntityN; simultaneous token substitution; public inventories sorted by coordinate',
        'no_hidden_ids_or_labels_in_normalizer': True,
        'readout': 'question mean 768 plus item-selected evidence 768; frozen UB09 selector/pooling',
        'head': '1536 -> 64 GELU dropout0.1 -> 3; 98563 parameters',
        'training': '448 original TRAIN cases; 225 epochs; batch128; 900 updates; 100800 presentations; AdamW lr0.001 weight_decay0.01',
        'seed': SEED, 'selection': 'fixed final epoch; no DEV selection',
        'scaler': 'canonical TRAIN only; std floor1e-5; intervention includes scaler refit',
        'encoder': 'same frozen revision FP32 SDPA TF32 off; batch4 length sorted; no truncation',
        'replay_tolerances': {'features': 1e-4, 'probabilities': 1e-6},
        'comparator': 'exact sealed UB09 candidate and UB11 observation-first predictions on unchanged DEV identities',
        'collision_sensitivity': 'Always report canonical-text-novel and whole-overlapping-family-excluded slices for UB12, UB11 and UB09. No changes to primary fixed DEV panel or training.',
        'protected_evaluation_opened': False, 'new_worlds_generated': False})
    print('PREPARED', len(unique), 'unique inputs; renamed identity', renamed, 'collisions', len(overlaps), flush=True)


if __name__ == '__main__':
    main()
