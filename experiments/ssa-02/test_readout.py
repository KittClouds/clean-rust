import unittest
import torch
from readout import Readout, decode, loss, token_record, predicted_spans, unresolved_graph
from graph import validate
from test_graph import fixture


class CharacterTokenizer:
    def __call__(self, text, **kwargs):
        return dict(input_ids=[0, *range(1, len(text)+1), 0],
                    attention_mask=[1]*(len(text)+2),
                    offset_mapping=[(0, 0), *[(i, i+1) for i in range(len(text))], (0, 0)])


class ReadoutTests(unittest.TestCase):
    def test_flat_factored_equal_initialization_and_contract(self):
        torch.manual_seed(101); flat = Readout('R1', hidden=32, width=16)
        torch.manual_seed(101); factored = Readout('R2', hidden=32, width=16)
        self.assertEqual(set(flat.state_dict()), set(factored.state_dict()))
        for name, tensor in flat.state_dict().items():
            self.assertTrue(torch.equal(tensor, factored.state_dict()[name]), name)
        row, ref = fixture(('ASSERT', 'NEGATE', 'REPORT'))
        record = token_record(CharacterTokenizer(), row, ref)
        hidden = torch.randn(len(record['offsets']), 32)
        for head in (flat, factored):
            output = head(hidden, record)
            total, terms, denominators = loss(output, record)
            self.assertTrue(torch.isfinite(total)); total.backward()
            self.assertEqual(denominators['attachments'], 3)
            self.assertIn('sources', terms)
            validate(row, decode(head, hidden, record))

    def test_no_silent_operator_truncation(self):
        row, ref = fixture(('ASSERT', 'NEGATE', 'REPORT', 'QUOTE', 'HISTORICAL'))
        with self.assertRaisesRegex(ValueError, 'OVERFLOW'):
            token_record(CharacterTokenizer(), row, ref)

    def test_no_silent_token_truncation(self):
        row, _ = fixture(text='x'*193)
        with self.assertRaisesRegex(ValueError, 'OVERLENGTH'):
            token_record(CharacterTokenizer(), row)

    def test_public_metadata_not_tokenized(self):
        row, _ = fixture(); a = token_record(CharacterTokenizer(), row)
        row.update(operational_context={'answer': 'ACT'}, completeness={'answer': 'ACT'}, family='gold')
        b = token_record(CharacterTokenizer(), row)
        self.assertEqual(a['encoded'], b['encoded'])
        self.assertEqual(a['mentions'], b['mentions'])

    def test_ambiguous_alias_not_entity_evidence(self):
        row, _ = fixture(); row['entities'][0]['aliases'] = ['Inspector']
        row['text'] = 'Inspector consented.'; row['source_span'] = [0, len(row['text'])]
        record = token_record(CharacterTokenizer(), row)
        self.assertEqual(record['mentions'], [[], []])

    def test_decoder_cap_refuses(self):
        logits = torch.tensor([[0., 9., 0.]]*17)
        with self.assertRaisesRegex(ValueError, 'OVERFLOW'):
            predicted_spans(logits, [(i, i+1) for i in range(17)])

    def test_unresolved_retains_all_text(self):
        row, _ = fixture(); graph = unresolved_graph(row, 'OVER_CAPACITY')
        self.assertEqual(graph['acquisition_status'], 'UNRESOLVED')
        self.assertEqual(graph['constituents'][0]['span'], row['source_span'])


if __name__ == '__main__':
    torch.set_num_threads(2)
    unittest.main()
