import copy
import unittest
from score import aggregate, case, pair
from test_graph import fixture


class ScoreTests(unittest.TestCase):
    def test_scope_attachment_not_label_bag(self):
        row, truth = fixture(('REPORT', 'NEGATE'))
        prediction = fixture(('NEGATE', 'REPORT'))[1]
        result = case(row, truth, prediction)
        self.assertEqual(result['content']['correct'], 1)
        self.assertEqual(result['operator_attachment']['correct'], 0)
        self.assertEqual(result['joint']['correct'], 0)

    def test_report_promoted_false(self):
        row, truth = fixture(('REPORT',))
        result = case(row, truth, fixture()[1])
        self.assertEqual(result['false_operative_promotions'], 1)

    def test_missing_remains_denominator(self):
        row, truth = fixture(); prediction = copy.deepcopy(truth)
        prediction['operators'] = []; prediction['contents'] = []; prediction['roots'] = []
        prediction['constituents'][0].update(root_ids=[], status='UNRESOLVED', reason='NOT_ACQUIRED')
        prediction['acquisition_status'] = 'UNRESOLVED'
        result = aggregate([case(row, truth, prediction)])
        self.assertEqual(result['metrics']['joint']['expected'], 1)
        self.assertEqual(result['metrics']['joint']['recall'], 0)
        self.assertIsNone(result['metrics']['joint']['precision'])

    def test_evidence_is_strict(self):
        row, truth = fixture(); prediction = copy.deepcopy(truth)
        prediction['contents'][0]['evidence_intervals'] = [[0, 3]]
        result = case(row, truth, prediction)
        self.assertTrue(result['meaning_exact']); self.assertFalse(result['graph_exact'])

    def test_renamed_node_identity(self):
        row, truth = fixture(); prediction = copy.deepcopy(truth)
        prediction['contents'][0]['id'] = 'different'
        prediction['operators'][0]['target'] = 'different'
        self.assertTrue(case(row, truth, prediction)['graph_exact'])

    def test_epistemic_contrast(self):
        row, truth = fixture(('UNCERTAIN',))
        result = case(row, truth, fixture(('NOT_STATED',))[1])
        self.assertEqual(result['content']['correct'], 1)
        self.assertFalse(result['meaning_exact'])

    def test_pair_does_not_credit_same_wrong_answer(self):
        row, a = fixture(('REPORT',)); b = fixture()[1]
        result = pair([row, row], [a, b], [b, b], {'a': 'a', 's': 's'})
        self.assertFalse(result['pair_exact']); self.assertFalse(result['semantic_delta_exact'])


if __name__ == '__main__':
    unittest.main()
