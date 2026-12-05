from __future__ import annotations

import unittest

from audit_training_support import audit


class TrainingSupportAuditTests(unittest.TestCase):
    def test_historical_support_is_below_proposed_floor(self):
        result = audit()
        prior = result["D07_high_diversity"]
        self.assertEqual(prior["rows"], 64)
        self.assertEqual(prior["construction_family_count"], 16)
        self.assertEqual(prior["family_world_combinations"], 16)
        self.assertEqual(prior["worlds_per_family"], [1])
        self.assertEqual(result["proposed_floor_comparison"]["required_family_world_combinations"], 192)
        self.assertFalse(result["evaluation_inputs_or_predictions_opened"])

    def test_d08b_reuses_exact_d07_high_div_train_text(self):
        result = audit()
        self.assertTrue(result["D08B_training"]["same_ids_and_text_as_D07_high_diversity"])
        self.assertTrue(result["D08B_training"]["TRAIN_only_files_read"])


if __name__ == "__main__":
    unittest.main()
