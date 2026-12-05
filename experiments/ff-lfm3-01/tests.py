"""Verification suite for FF-LFM3-01 disjointness, input-only contracts, and artifacts."""
import inspect
import math
import unittest

from common01 import ARTIFACTS_DIR, read_json
import worlds_00ab as w00
import worlds_01 as w01


def _all_finite(obj) -> bool:
    if isinstance(obj, float):
        return math.isfinite(obj)
    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    return True


class FFLFM301Tests(unittest.TestCase):
    def test_cross_campaign_disjointness(self):
        names00 = set(w00.NAMES_TRAIN) | set(w00.NOVEL_NAMES)
        names01_tr = set(w01.FRESH_TRAIN_NAMES)
        names01_ev = set(w01.FRESH_OPAQUE_EVAL_NAMES)
        self.assertTrue(names00.isdisjoint(names01_tr))
        self.assertTrue(names00.isdisjoint(names01_ev))
        self.assertTrue(names01_tr.isdisjoint(names01_ev))

        ds00 = w00.generate_00ab_dataset(180, 60)
        ds01 = w01.generate_01_dataset(180, 80)
        fams00 = {r["family_id"] for r in ds00}
        fams01 = {r["family_id"] for r in ds01}
        self.assertTrue(fams00.isdisjoint(fams01))

        tr01 = [r for r in ds01 if r["split"] == "TRAIN"]
        ev01 = [r for r in ds01 if r["split"] == "EVAL"]
        self.assertEqual(len(tr01), 540)
        self.assertEqual(len({r["family_id"] for r in ev01}), 80)
        self.assertTrue({r["family_id"] for r in tr01}.isdisjoint({r["family_id"] for r in ev01}))

    def test_input_only_and_symbolic_consistency(self):
        self.assertEqual(list(inspect.signature(w01.compile_question).parameters), ["question_text"])
        self.assertEqual(
            list(inspect.signature(w01.select_item_conditioned).parameters),
            ["observation_text", "question_text"],
        )
        self.assertEqual(
            list(inspect.signature(w01.normalize_roles).parameters),
            ["observation_text", "question_text", "strip_non_holds"],
        )

        # Verify symbolic parser matches ground-truth labels on all FF-LFM3-01 rows.
        ds01 = w01.generate_01_dataset(20, 20)
        for r in ds01:
            pred = w01.symbolic_parser_predict(r["observation_text"], r["question"], train_grammar_only=False)
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")

    def test_results_01_artifact(self):
        path = ARTIFACTS_DIR / "results_01.json"
        self.assertTrue(path.exists(), f"Missing {path}")
        data = read_json(path)
        self.assertTrue(_all_finite(data))
        self.assertEqual(data["counts"]["ff01_eval_families"], 80)


if __name__ == "__main__":
    unittest.main(verbosity=2)
