import unittest
import torch
from dag_readout_v03 import Readout, token_record, loss, decode
from graph_v03 import validate
from test_readout import CharacterTokenizer
from test_time_projection import fixture


class AcceptedABIReadoutTests(unittest.TestCase):
    def test_clock_is_public_context_and_offsets_stay_original(self):
        row, graph = fixture('REPORT'); record = token_record(CharacterTokenizer(), row, graph)
        self.assertEqual(record['offsets'][0], (0, 0))
        self.assertTrue(any(x == (0, 1) for x in record['offsets']))
        self.assertGreater(len(record['encoded']['input_ids']), len(row['text']))
        hidden = torch.randn(len(record['offsets']), 32)
        for arm in ('R1', 'R2'):
            torch.manual_seed(101); head = Readout(arm, hidden=32, width=16)
            total, _, _ = loss(head(hidden, record), record)
            self.assertTrue(torch.isfinite(total)); total.backward()
            validate(row, decode(head, hidden, record))


if __name__ == '__main__': unittest.main()
