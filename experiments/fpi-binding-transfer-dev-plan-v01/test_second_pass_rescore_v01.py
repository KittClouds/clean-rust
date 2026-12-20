import importlib.util
from pathlib import Path
import unittest

MODULE_PATH = Path(__file__).with_name("second_pass_rescore_v01.py")
SPEC = importlib.util.spec_from_file_location("fpi_second_pass_rescore_v01_test", MODULE_PATH)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class CorrectedOrientationNullTests(unittest.TestCase):
    def test_orientation_shuffle_changes_direction_within_four_variant_family(self):
        variants = ["MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"]
        labels = [{"id": f"row-{i}", "role_scorable": True,
                   "gold_ordered_label": i % 2, "family_id": "family-A",
                   "slice": "CORE", "role_variant": variant,
                   "gold_pair_rank": 1, "menu_candidate_count": 5}
                  for i, variant in enumerate(variants)]
        menus = [{"cluster_id": "cluster-A"} for _ in variants]
        predictions = [{"class": label["gold_ordered_label"]} for label in labels]

        family_null = MODULE.orientation_null(predictions, labels, menus, "within_family",
            repeats=2000, seed=18)
        stratum_null = MODULE.orientation_null(predictions, labels, menus,
            "compatible_construction_stratum", repeats=2000, seed=19)
        broad_null = MODULE.orientation_null(predictions, labels, menus,
            "cross_cluster_slice_rank", repeats=2000, seed=20)

        self.assertEqual(family_null["observed_correct"], 4)
        self.assertLess(family_null["null_mean_correct"], 4)
        self.assertLess(family_null["empirical_upper_tail_p"], 1.0)
        self.assertEqual(stratum_null["permutable_rows"], 4)
        self.assertLess(stratum_null["null_95pct"], 4.01)
        self.assertLess(broad_null["null_mean_correct"], 4)
        self.assertLess(broad_null["empirical_upper_tail_p"], 1.0)


if __name__ == "__main__":
    unittest.main()
