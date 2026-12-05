import unittest
import torch
from dag_readout import Readout, token_record, loss, decode, KINDS
from graph_v02 import validate
from test_readout import CharacterTokenizer
from test_amendment import fixture


class DAGReadoutTests(unittest.TestCase):
    def test_full_conjunction_targets_and_gradients_matched(self):
        row, ref = fixture('REPORT')
        record = token_record(CharacterTokenizer(), row, ref)
        target = record['targets'][0]
        self.assertEqual(target['kind'].count(KINDS.index('CONTENT')), 2)
        self.assertEqual(target['kind'].count(KINDS.index('AND')), 1)
        self.assertEqual(sum(v == 1 for group in target['members'] for v in group), 2)
        torch.manual_seed(101); flat = Readout('R1', hidden=32, width=16)
        torch.manual_seed(101); factored = Readout('R2', hidden=32, width=16)
        for name, value in flat.state_dict().items(): self.assertTrue(torch.equal(value, factored.state_dict()[name]), name)
        hidden = torch.randn(len(record['offsets']), 32)
        for head in (flat, factored):
            output = head(hidden, record); total, terms, counts = loss(output, record)
            self.assertTrue(torch.isfinite(total)); total.backward()
            self.assertEqual(counts['group_membership'], 12)
            self.assertEqual(counts['attachment'], 1)
            self.assertEqual(counts['ref_status'], 6)
            validate(row, decode(head, hidden, record))

    def test_knowledge_scope_is_teacher_target(self):
        row, ref = fixture('EXPLICIT_UNKNOWN'); record = token_record(CharacterTokenizer(), row, ref)
        target = record['targets'][0]
        self.assertNotEqual(target['ref_status'][0][4], -100)
        self.assertEqual(target['ref_entity'][0][4], next(i for i, e in enumerate(row['entities']) if e['id'] == 'r'))


if __name__ == '__main__':
    torch.set_num_threads(2)
    unittest.main()
