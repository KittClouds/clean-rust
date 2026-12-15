import importlib.util
from pathlib import Path
import unittest

MODULE_PATH = Path(__file__).with_name("second_pass_v02.py")
SPEC = importlib.util.spec_from_file_location("fpi_second_pass_v02_test", MODULE_PATH)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class MenuContractTests(unittest.TestCase):
    def test_pair_menu_is_deterministic_and_nonoverlapping(self):
        pairs = [(0, 0), (1, 1), (2, 2), (3, 3)]
        scores1 = [4.0, 3.0, 2.0, 1.0]
        scores2 = [1.0, 2.0, 3.0, 4.0]
        first = MODULE.candidate_menu(scores1, scores2, range(4), pairs)
        second = MODULE.candidate_menu(scores1, scores2, range(4), pairs)
        self.assertEqual(MODULE.canonical_json(first), MODULE.canonical_json(second))
        self.assertTrue(all(MODULE.nonoverlap(a, b) for _, a, b, *_ in first[1]))
        self.assertEqual(len({tuple(sorted((x[1], x[2]))) for x in first[1]}), len(first[1]))

    def test_score_ties_break_by_offsets(self):
        pairs = [(2, 2), (0, 0), (3, 3), (1, 1)]
        result, _ = MODULE.candidate_menu([1.0] * 4, [1.0] * 4, range(4), pairs)
        self.assertEqual(result[0][1:], ((0, 0), (1, 1), 0, 2.0, 2.0))

    def test_utf8_offsets_are_byte_exact_across_multibyte_and_crlf(self):
        text = "Åda\r\nBjörk	owns key-7."
        words = ["Åda", "Björk", "owns", "key-7", "."]
        offsets = MODULE.word_byte_offsets(text, words)
        self.assertEqual(text.encode("utf-8")[offsets[0][0]:offsets[0][1]].decode(), "Åda")
        key_span = MODULE.span_bytes((3, 3), offsets)
        self.assertEqual(text.encode("utf-8")[key_span[0]:key_span[1]].decode(), "key-7")

    def test_exact_citation_keeps_punctuation_omitted_by_tokens(self):
        text = "In Nordhelm , Spireloft carries mode safe."
        words = ["In", "Nordhelm", "Spireloft", "carries", "mode", "safe", "."]
        offsets = MODULE.word_byte_offsets(text, words)
        self.assertEqual(MODULE.exact_span_text((0, 2), text, offsets), "In Nordhelm , Spireloft")
        self.assertEqual(MODULE.span_text((0, 2), words), "In Nordhelm Spireloft")

    def test_observation_to_query_identity_mapping(self):
        self.assertEqual(MODULE.derive_correspondence("A", "B", "A", "B"), "MATCH")
        self.assertEqual(MODULE.derive_correspondence("A", "B", "B", "A"), "SWAP")
        self.assertEqual(MODULE.derive_correspondence("A", "B", "C", "D"), "MISMATCH")

    def test_reader_arms_have_identical_parameter_budgets(self):
        independent = MODULE.PairScorer(interaction=False)
        joint = MODULE.PairScorer(interaction=True)
        count = lambda model: sum(parameter.numel() for parameter in model.parameters())
        self.assertEqual(count(independent), count(joint))
        self.assertLessEqual(count(joint), 250_000)

    def test_unavailable_menu_slots_are_masked_but_abstention_remains(self):
        import torch
        model = MODULE.PairScorer(interaction=True)
        features = torch.zeros((2, 5, 5, 4096), dtype=torch.float16)
        logits = MODULE.scorer_logits(model, features, [0, 2])
        self.assertTrue(torch.isneginf(logits[0, :10]).all())
        self.assertTrue(torch.isfinite(logits[0, 10]))
        self.assertTrue(torch.isneginf(logits[1, 4:10]).all())


if __name__ == "__main__":
    unittest.main()
