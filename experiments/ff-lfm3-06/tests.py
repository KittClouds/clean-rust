"""Unit tests for FF-LFM3-06 Prospective Replication and Substrate Attribution."""
import inspect
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from common06 import ARTIFACTS_DIR, read_json  # noqa: E402
import worlds_05 as w05  # noqa: E402
import worlds_06 as w06  # noqa: E402


def _all_finite(obj) -> bool:
    import math

    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    if isinstance(obj, float):
        return math.isfinite(obj)
    return True


class FFLFM306Tests(unittest.TestCase):
    def test_06_splits_disjoint_and_oracle(self):
        self.assertEqual(
            list(inspect.signature(w06.select_item_conditioned_06).parameters),
            ["observation_text", "question_text"],
        )
        tr05 = w05.build_05_train_matched()
        ev06a = w06.generate_06a_prospective(12)
        ev06c = w06.generate_06c_role_stress(12)
        self.assertTrue({r["family_id"] for r in tr05}.isdisjoint({r["family_id"] for r in ev06a}))
        self.assertTrue({r["family_id"] for r in tr05}.isdisjoint({r["family_id"] for r in ev06c}))
        self.assertFalse(any(r.get("holds_count") in (6, 10) for r in tr05))

        for r in ev06a + ev06c:
            pred = w06.symbolic_parser_predict_06(r["observation_text"], r["question"])
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")
            sel = w06.select_item_conditioned_06(r["observation_text"], r["question"])
            built = w05.build_prompt_with_sentence_spans(sel, r["question"])
            for k in ("q", "inv", "clo"):
                s, e = built["spans"][k]
                self.assertGreater(e, s)

    def test_06_artifacts(self):
        self.assertTrue((ARTIFACTS_DIR / "frozen_ff05_systemc.pt").exists())
        fp = read_json(ARTIFACTS_DIR / "freeze_parity.json")
        self.assertTrue(_all_finite(fp))
        self.assertLessEqual(fp["ff03_parity_max_acc_delta"], 1e-6)

        for fname in ("results_06a.json", "results_06b.json", "results_06c.json"):
            path = ARTIFACTS_DIR / fname
            self.assertTrue(path.exists(), f"Missing {path}")
            self.assertTrue(_all_finite(read_json(path)))

        r06a = read_json(ARTIFACTS_DIR / "results_06a.json")
        self.assertEqual(r06a["baselines"]["symbolic_full_grammar"]["ladder06_active_k10"]["accuracy"], 1.0)
        self.assertEqual(r06a["baselines"]["symbolic_full_grammar"]["unseen06_steward_k8"]["accuracy"], 1.0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
