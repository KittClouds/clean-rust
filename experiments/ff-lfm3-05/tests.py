"""Unit tests for FF-LFM3-05 Relational Arbitration."""
import inspect
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from common05 import ARTIFACTS_DIR, read_json  # noqa: E402
import worlds_05 as w05  # noqa: E402


def _all_finite(obj) -> bool:
    import math

    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    if isinstance(obj, float):
        return math.isfinite(obj)
    return True


class FFLFM305Tests(unittest.TestCase):
    def test_05_splits_spans_and_symbolic_oracle(self):
        self.assertEqual(
            list(inspect.signature(w05.select_item_conditioned_05).parameters),
            ["observation_text", "question_text"],
        )
        tr05 = w05.build_05_train_matched()
        ev05a = w05.generate_05a_oracle_diag(12)
        ev05c = w05.generate_05c_eval(12)
        self.assertEqual(len(tr05), 720)
        self.assertEqual([sum(r["label"] == c for r in tr05) for c in range(3)], [240, 240, 240])
        self.assertTrue({r["family_id"] for r in tr05}.isdisjoint({r["family_id"] for r in ev05c}))
        # K=4 is strictly absent from TRAIN_05.
        self.assertFalse(any(r.get("holds_count") == 4 for r in tr05))

        for r in tr05 + ev05a + ev05c:
            pred = w05.symbolic_parser_predict_05(r["observation_text"], r["question"])
            if r.get("operator_id") == "NOT":
                pred = 1 if pred == 0 else (0 if pred == 1 else 2)
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")

            sel = w05.select_item_conditioned_05(r["observation_text"], r["question"])
            built = w05.build_prompt_with_sentence_spans(sel, r["question"])
            txt = built["text"]
            for k in ("q", "inv", "clo"):
                s, e = built["spans"][k]
                self.assertGreater(e, s)
                self.assertEqual(len(txt[s:e]), e - s)
            for j, cs in enumerate(built["cand_sentences"]):
                s, e = built["spans"][f"c{j}"]
                self.assertEqual(txt[s:e], cs)

    def test_05_artifacts(self):
        for fname in ("results_05a.json", "results_05bc.json"):
            path = ARTIFACTS_DIR / fname
            self.assertTrue(path.exists(), f"Missing {path}")
            data = read_json(path)
            self.assertTrue(_all_finite(data))
        res_a = read_json(ARTIFACTS_DIR / "results_05a.json")
        self.assertLessEqual(res_a["ff03_parity_max_acc_delta"], 0.01)
        res_bc = read_json(ARTIFACTS_DIR / "results_05bc.json")
        self.assertEqual(res_bc["baselines"]["symbolic_full_grammar"]["ladder_active_k8"]["accuracy"], 1.0)
        self.assertEqual(res_bc["baselines"]["symbolic_full_grammar"]["unseen_assigned_k5"]["accuracy"], 1.0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
