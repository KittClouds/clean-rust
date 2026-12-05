import unittest

from prepare import compose, pair_sources, semantic_key


def fixture(root, family, subject, label=0):
    query = ['AT', subject, 'e1']
    common = {
        'root_id': root, 'family_id': family, 'predicate': 'AT', 'query': query,
        'negative': False, 'entity_names': {'e0': subject, 'e1': 'Yara'}, 'label': label,
        'split': 'DEV',
    }
    base = {**common, 'case_id': root + ':base', 'variant': 'base',
            'observation_text': subject + ' is at Yara.', 'question': 'Is ' + subject + ' at Yara?'}
    para = {**common, 'case_id': root + ':paraphrase', 'variant': 'paraphrase',
            'observation_text': 'Reports place ' + subject + ' in Yara.', 'question': 'Does ' + subject + ' stay in Yara?'}
    for row in (base, para):
        row['text'] = 'Observation: ' + row['observation_text'] + '\nQuestion: ' + row['question']
    return base, para


class CrossoverIdentityTests(unittest.TestCase):
    def test_shared_root_does_not_collapse_distinct_semantics(self):
        a = fixture('root-shared', 'family-a', 'Mira')
        b = fixture('root-shared', 'family-b', 'Lena', label=1)
        pairs = pair_sources([a[0], b[0], a[1], b[1]], expected_count=2)
        self.assertEqual(len(pairs), 2)
        self.assertNotEqual(semantic_key(pairs[0][0]), semantic_key(pairs[1][0]))

    def test_cross_cells_copy_only_the_intended_halves(self):
        pair = fixture('root-one', 'family-one', 'Mira')
        oo, op, po, pp = [compose(pair, cell) for cell in ('OO', 'OP', 'PO', 'PP')]
        self.assertEqual(oo['observation_text'], op['observation_text'])
        self.assertEqual(oo['question'], po['question'])
        self.assertEqual(po['observation_text'], pp['observation_text'])
        self.assertEqual(op['question'], pp['question'])
        self.assertEqual(oo['observation_text'], pair[0]['observation_text'])
        self.assertEqual(oo['question'], pair[0]['question'])
        self.assertEqual(pp['observation_text'], pair[1]['observation_text'])
        self.assertEqual(pp['question'], pair[1]['question'])

    def test_semantics_stay_fixed_across_all_cells(self):
        pair = fixture('root-one', 'family-one', 'Mira')
        rows = [compose(pair, cell) for cell in ('OO', 'OP', 'PO', 'PP')]
        for row in rows:
            self.assertEqual(semantic_key(row), semantic_key(pair[0]))
            self.assertEqual(row['text'], 'Observation: ' + row['observation_text'] + '\nQuestion: ' + row['question'])
            self.assertEqual(row['observation_source_row_sha256'] is not None, True)
            self.assertEqual(row['question_source_row_sha256'] is not None, True)

    def test_duplicate_semantic_half_is_rejected(self):
        pair = fixture('root-one', 'family-one', 'Mira')
        with self.assertRaises(AssertionError):
            pair_sources([pair[0], dict(pair[0]), pair[1]], expected_count=1)


if __name__ == '__main__':
    unittest.main()
