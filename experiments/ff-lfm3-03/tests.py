"""Verification suite for FF-LFM3-03 splits, counterfactual swaps, and artifacts."""
import inspect
import math
import unittest

from common03 import ARTIFACTS_DIR, read_json
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02
import worlds_03 as w03


def _all_finite(obj) -> bool:
    if isinstance(obj, float):
        return math.isfinite(obj)
    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    return True


class FFLFM303Tests(unittest.TestCase):
    def test_03_splits_and_paired_swaps(self):
        prior = (
            set(w00.NAMES_TRAIN)
            | set(w00.NOVEL_NAMES)
            | set(w01.FRESH_TRAIN_NAMES)
            | set(w01.FRESH_OPAQUE_EVAL_NAMES)
            | set(w02.FRESH02_TRAIN_NAMES)
            | set(w02.FRESH02_EVAL_NAMES)
        )
        self.assertTrue(prior.isdisjoint(w03.FRESH03_EVAL_NAMES))

        a1, unk, swp = w03.build_03b_train_arms()
        for name, arm in [("A1", a1), ("UNK", unk), ("SWAP", swp)]:
            self.assertEqual(len(arm), 540, name)
            self.assertEqual(sum(r["view"] == "train_active_02" for r in arm), 270, name)
            self.assertEqual(sum(r["view"] == "train_passive_02" for r in arm), 270, name)

        # Verify exact 180/180/180 balance in A1 & SWAP, and extra UNKNOWN in UNK.
        self.assertEqual([sum(r["label"] == c for r in a1) for c in range(3)], [180, 180, 180])
        self.assertEqual([sum(r["label"] == c for r in swp) for c in range(3)], [180, 180, 180])
        self.assertEqual([sum(r["label"] == c for r in unk) for c in range(3)], [150, 150, 240])

        ev03 = w03.generate_03c_eval(80)
        self.assertEqual(len({r["family_id"] for r in ev03}), 80)
        self.assertTrue({r["family_id"] for r in a1}.isdisjoint({r["family_id"] for r in ev03}))

    def test_symbolic_oracle_03(self):
        self.assertEqual(
            list(inspect.signature(w03.select_item_conditioned).parameters),
            ["observation_text", "question_text"],
        )
        a1, unk, swp = w03.build_03b_train_arms()
        ev03 = w03.generate_03c_eval(20)
        for r in a1[:60] + unk[-90:] + swp[360:] + ev03:
            pred = w03.symbolic_parser_predict(r["observation_text"], r["question"], "all")
            if r.get("operator_id") == "NOT":
                pred = 1 if pred == 0 else (0 if pred == 1 else 2)
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")

    def test_artifacts_03(self):
        for fname in ("error_anatomy_03a.json", "results_03.json"):
            path = ARTIFACTS_DIR / fname
            self.assertTrue(path.exists(), f"Missing {path}")
            self.assertTrue(_all_finite(read_json(path)))


if __name__ == "__main__":
    unittest.main(verbosity=2)
