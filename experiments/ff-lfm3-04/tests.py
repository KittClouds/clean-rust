"""Unit tests for FF-LFM3-04 Evidence-Set Interference."""
import inspect
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from common04 import ARTIFACTS_DIR, read_json  # noqa: E402
import worlds_03 as w03  # noqa: E402
import worlds_04 as w04  # noqa: E402


def _all_finite(obj) -> bool:
    import math

    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    if isinstance(obj, float):
        return math.isfinite(obj)
    return True


class FFLFM304Tests(unittest.TestCase):
    def test_04_worlds_and_symbolic_oracle(self):
        self.assertEqual(
            list(inspect.signature(w03.select_item_conditioned).parameters),
            ["observation_text", "question_text"],
        )
        ev04 = w04.generate_04_diag(n_families=12)
        self.assertEqual(len({r["family_id"] for r in ev04}), 12)
        for r in ev04:
            pred = w03.symbolic_parser_predict(r["observation_text"], r["question"], "all")
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")
            text, spans = w04.select_input_surface(r)
            s, e = spans["q"]
            self.assertIn(text[s:e], r["question"])

        # Check paired E_1 -> E_8 monotonicity (same label, increasing holds count).
        by_key = {(r["view"], r["family_id"], r["base_state"]): r for r in ev04}
        for f in {r["family_id"] for r in ev04}:
            for s in range(3):
                base = by_key[("ladder_active_k1", f, s)]
                for k_sz in (2, 3, 5, 8):
                    nxt = by_key[(f"ladder_active_k{k_sz}", f, s)]
                    self.assertEqual(base["label"], nxt["label"])
                    self.assertEqual(nxt["holds_count"], k_sz)

    def test_04ab_artifacts(self):
        path = ARTIFACTS_DIR / "results_04ab.json"
        self.assertTrue(path.exists(), f"Missing {path}")
        data = read_json(path)
        self.assertTrue(_all_finite(data))
        for arm in ("A1_reference", "Query_swap_paired"):
            self.assertLessEqual(data["heads"][arm]["ff03_parity_max_acc_delta"], 0.01)
        self.assertEqual(
            data["baselines"]["symbolic_full_grammar"]["views"]["ladder_active_k8"]["accuracy"],
            1.0,
        )

    def test_04c_splits_and_artifacts(self):
        import run_04c as r04c

        arm_int = r04c.build_04c_interference_arm()
        self.assertEqual(len(arm_int), 540)
        self.assertEqual([sum(r["label"] == c for r in arm_int) for c in range(3)], [180, 180, 180])
        self.assertEqual(sum(r["view"] == "train_active_02" for r in arm_int), 270)
        self.assertEqual(sum(r["view"] == "train_passive_02" for r in arm_int), 270)
        ev04 = w04.generate_04_diag(60)
        self.assertTrue({r["family_id"] for r in arm_int}.isdisjoint({r["family_id"] for r in ev04}))
        for r in arm_int:
            pred = w03.symbolic_parser_predict(r["observation_text"], r["question"], "all")
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")
        path = ARTIFACTS_DIR / "results_04c.json"
        self.assertTrue(path.exists(), f"Missing {path}")
        self.assertTrue(_all_finite(read_json(path)))


if __name__ == "__main__":
    unittest.main(verbosity=2)
