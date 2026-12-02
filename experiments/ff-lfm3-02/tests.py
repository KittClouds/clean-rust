"""Verification suite for FF-LFM3-02 world disjointness, symbolic oracle, and artifacts."""
import inspect
import math
import unittest

from common02 import ARTIFACTS_DIR, read_json
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02


def _all_finite(obj) -> bool:
    if isinstance(obj, float):
        return math.isfinite(obj)
    if isinstance(obj, dict):
        return all(_all_finite(v) for v in obj.values())
    if isinstance(obj, list):
        return all(_all_finite(v) for v in obj)
    return True


class FFLFM302Tests(unittest.TestCase):
    def test_disjointness_and_balanced_budget(self):
        prior = (
            set(w00.NAMES_TRAIN)
            | set(w00.NOVEL_NAMES)
            | set(w01.FRESH_TRAIN_NAMES)
            | set(w01.FRESH_OPAQUE_EVAL_NAMES)
        )
        self.assertTrue(prior.isdisjoint(w02.FRESH02_TRAIN_NAMES))
        self.assertTrue(prior.isdisjoint(w02.FRESH02_EVAL_NAMES))
        self.assertTrue(set(w02.FRESH02_TRAIN_NAMES).isdisjoint(w02.FRESH02_EVAL_NAMES))

        tr_a, tr_b, ev = w02.generate_02_dataset(180, 80)
        self.assertEqual(len(tr_a), 540)
        self.assertEqual(len(tr_b), 540)
        self.assertEqual(len({r["family_id"] for r in ev}), 80)
        self.assertTrue({r["family_id"] for r in tr_a}.isdisjoint({r["family_id"] for r in ev}))

        # Balanced 50/50 active vs passive in TRAIN_BALANCED, orthogonal to completeness
        self.assertEqual(sum(r["view"] == "train_active_02" for r in tr_b), 270)
        self.assertEqual(sum(r["view"] == "train_passive_02" for r in tr_b), 270)
        for vname in ("train_active_02", "train_passive_02"):
            supp_comp = [r["completeness_bit"] for r in tr_b if r["view"] == vname and r["base_state"] == 0]
            self.assertEqual(sum(supp_comp), 45, f"Completeness confounded with {vname}")

    def test_input_only_and_symbolic_oracle(self):
        self.assertEqual(list(inspect.signature(w02.compile_question).parameters), ["question_text"])
        self.assertEqual(
            list(inspect.signature(w02.select_item_conditioned).parameters),
            ["observation_text", "question_text"],
        )
        self.assertEqual(
            list(inspect.signature(w02.normalize_roles).parameters),
            ["observation_text", "question_text", "strip_non_holds"],
        )

        tr_a, tr_b, ev = w02.generate_02_dataset(20, 20)
        for r in tr_a + tr_b + ev:
            pred = w02.symbolic_parser_predict(r["observation_text"], r["question"], allowed_styles="all")
            self.assertEqual(pred, r["label"], f"Oracle mismatch on {r['case_id']}")

    def test_results_02_artifact(self):
        path = ARTIFACTS_DIR / "results_02.json"
        self.assertTrue(path.exists(), f"Missing {path}")
        data = read_json(path)
        self.assertTrue(_all_finite(data))
        self.assertEqual(data["collision_audit"]["ub09_only"]["neural_target_collisions"], 0)
        self.assertEqual(data["collision_audit"]["ub09_ub12"]["neural_target_collisions"], 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
