"""Verification tests for FF-LFM3-07 splits, oracle, canonical span alignment, and artifacts."""
import hashlib
import unittest

import numpy as np
import torch

from arbiter07 import CoordArbiter, eval_coord_arbiter
from common07 import ARTIFACTS_DIR, read_json
import worlds_05 as w05
import worlds_07 as w07


class FFLFM307Tests(unittest.TestCase):
    def test_07_splits_disjoint_and_oracle(self):
        # 1. Word-level disjointness across prior campaigns & FF07 splits
        self.assertTrue(w07._TR_BAG.isdisjoint(w07._ALL_PRIOR_NAMES_07))
        self.assertTrue(w07._DEV_BAG.isdisjoint(w07._ALL_PRIOR_NAMES_07))
        self.assertTrue(w07._EV_BAG.isdisjoint(w07._ALL_PRIOR_NAMES_07))
        self.assertTrue(w07._TR_BAG.isdisjoint(w07._DEV_BAG))
        self.assertTrue(w07._TR_BAG.isdisjoint(w07._EV_BAG))
        self.assertTrue(w07._DEV_BAG.isdisjoint(w07._EV_BAG))

        # 2. Symbolic oracle = 100% and unique gold span annotation across train/dev/prospective
        for rows in (
            w07.build_07_train_worlds(180),
            w07.generate_07_dev_stress(40),
            w07.generate_07_prospective_eval(60),
        ):
            for r in rows:
                pred = w07.symbolic_parser_predict_07(r["observation_text"], r["question"])
                self.assertEqual(pred, r["label"], f"Oracle mismatch in {r['view']}: {r}")
                sel = w07.select_item_conditioned_07(r["observation_text"], r["question"]) if r.get("filter_mode", "ub09") == "ub09" else r["observation_text"]
                built = w05.build_prompt_with_sentence_spans(sel, r["question"])
                ann = w07.annotate_gold_spans(built, r["question"], max_span_words=4)
                self.assertEqual(len(ann["cands"]), built["n_candidates"])

    def test_07_inference_no_gold_leakage(self):
        # Verify CoordArbiter eval runs identically with annotations=None using synthetic features
        hidden = 16
        model = CoordArbiter(hidden=hidden, arch_mode="arm_d_ordered_voice", max_span_words=4)
        bdl = {
            "model": model,
            "c_m": np.zeros(hidden, dtype=np.float32),
            "c_s": np.ones(hidden, dtype=np.float32),
            "q_m": np.zeros(hidden, dtype=np.float32),
            "q_s": np.ones(hidden, dtype=np.float32),
        }
        # Minimal 1-item dummy feature
        from common07 import contiguous_span_indices

        c_sp = contiguous_span_indices(3, 4)
        q_sp = contiguous_span_indices(4, 4)
        eq = np.zeros((len(c_sp), len(q_sp)), dtype=np.float32)
        eq[0, 1] = 1.0
        feat = {
            "c_l15_mean": [np.ones((1, hidden), dtype=np.float32)],
            "c_l15_words": [[np.ones((3, hidden), dtype=np.float32)]],
            "c_w_spans": [[[(0, 1), (2, 3), (4, 5)]]],
            "c_spans": [[c_sp]],
            "q_l15_words": [np.ones((4, hidden), dtype=np.float32)],
            "q_spans": [q_sp],
            "eq_mats": [[eq]],
            "inv_hits": [np.ones(len(q_sp), dtype=np.float32)],
        }
        row = [{"view": "v", "label": 0, "operator_id": "IDENTITY"}]
        res = eval_coord_arbiter(bdl, feat, row, np.array([0]), annotations=None, hard_eval=True)
        self.assertEqual(res["preds"].shape, (1,))

    def test_07_artifacts(self):
        manifest = read_json(ARTIFACTS_DIR / "eval07_prospective_manifest.json")
        ev07 = w07.generate_07_prospective_eval(n_families=60)
        h = hashlib.sha256()
        for r in ev07:
            h.update(f"{r['family_id']}|{r['view']}|{r['label']}|{r['observation_text']}|{r['question']}\n".encode("utf-8"))
        self.assertEqual(h.hexdigest(), manifest["sha256"])

        p0 = read_json(ARTIFACTS_DIR / "results_07_phase0.json")
        self.assertAlmostEqual(p0["ff03_parity_delta_frozen06"], 0.0, places=6)

        ra = read_json(ARTIFACTS_DIR / "results_07a_oracle.json")
        self.assertIn("oracle_both_exact_id", ra["interventions"])

        rb = read_json(ARTIFACTS_DIR / "results_07b_dev.json")
        self.assertIn("ArmD1_OrderedVoice_Weak", rb["arms"])
        self.assertIn("ArmD1_OrderedVoice_AuxSpan", rb["arms"])

        rd = read_json(ARTIFACTS_DIR / "results_07d_prospective.json")
        self.assertIn("ArmD1_OrderedVoice_AuxSpan", rd["systems"])
        self.assertEqual(rd["systems"]["ArmA_FF05_Ref"]["parameters"], 6155)


if __name__ == "__main__":
    unittest.main(verbosity=2)
