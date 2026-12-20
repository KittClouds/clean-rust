"""Unittest wrapper verifying Python twin, Rust release binary parity, and schema invariants."""
import json
from pathlib import Path
import sys
import unittest

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import fabrique_runtime as rt  # noqa: E402


class TestFabriqueRuntime00(unittest.TestCase):
    def test_01_compiler_and_prompt_spans(self):
        c1 = rt.compile_negation_and_modality("Is it disproven by Alice that Bob holds Key?")
        self.assertEqual(c1["normalized_question"], "Is it shown by Alice that Bob holds Key?")
        self.assertEqual(c1["operator_id"], "NOT")
        c2 = rt.compile_negation_and_modality("Do filings verify whether Bob does not hold Key?")
        self.assertEqual(c2["normalized_question"], "Do filings verify that Bob holds Key?")
        self.assertEqual(c2["operator_id"], "NOT")
        bp = rt.build_prompt_with_sentence_spans(
            "Bob holds Key. Inventories cover: Bob, Key. Unlisted items remain unverified.",
            c2["normalized_question"],
        )
        self.assertEqual(len(bp["cand_sentences"]), 1)
        qws = rt.word_spans(bp["text"], *bp["q_span"])
        self.assertEqual(len(qws), 7)

    def test_02_twin_parity_report_verified(self):
        rep_p = HERE / "artifacts" / "twin_parity_report.json"
        self.assertTrue(rep_p.exists(), f"Missing {rep_p}; run verify_twins.py first")
        rep = json.loads(rep_p.read_text(encoding="utf-8"))
        self.assertEqual(rep["compiler_parity_22320"]["exact_matches"], 22320)
        self.assertEqual(rep["compiler_parity_22320"]["mismatches"], 0)
        for m in ("voice", "hybrid_full", "hybrid_checked"):
            md = rep["modes"][m]
            self.assertEqual(md["episodes_matched"], "138/138")
            self.assertEqual(md["premises_matched"], "558/558")
            self.assertLess(md["max_prob_diff"], 1e-5)
            self.assertLess(md["max_margin_diff"], 1e-5)
        self.assertTrue(rep["modes"]["hybrid_checked"]["f000_false_app"].startswith("0/"))
        self.assertTrue(rep["modes"]["hybrid_checked"]["f000_false_blk"].startswith("0/"))


if __name__ == "__main__":
    unittest.main()
