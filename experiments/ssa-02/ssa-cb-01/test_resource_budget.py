from __future__ import annotations

import json
import math
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent


class ResourceBudgetTests(unittest.TestCase):
    def test_final_budget_recomputes_four_fit_ceiling(self):
        receipt = json.loads((ROOT / "RESOURCE-BUDGET-FINAL-v01.json").read_text())
        bench = json.loads((ROOT / "RESOURCE-BENCHMARK-v03.json").read_text())
        budget = receipt["prospective_fit_budget"]
        p95 = bench["measurement"]["p95_step_seconds"]
        self.assertEqual(budget["conservative_total_updates_at_treatment_p95"], 4 * 512)
        self.assertEqual(budget["projected_seconds"], round(4 * 512 * p95, 4))
        self.assertEqual(budget["proposed_hard_total_wall_seconds"],
                         math.ceil(1.5 * budget["projected_seconds"] + 600))
        self.assertFalse(receipt["evaluation_or_prediction_files_read"])

    def test_treatment_is_bounded_and_no_fit_checkpoint_was_written(self):
        bench = json.loads((ROOT / "RESOURCE-BENCHMARK-v03.json").read_text())
        treatment = bench["treatment"]
        self.assertEqual(treatment["adapted_modules"], [
            "layers.10.self_attn.q_proj", "layers.10.self_attn.v_proj",
            "layers.12.self_attn.q_proj", "layers.12.self_attn.v_proj",
        ])
        self.assertEqual(treatment["lora_trainable_parameters"], 28672)
        self.assertEqual(treatment["readout_parameters"], 641)
        self.assertTrue(bench["no_model_or_optimizer_checkpoint_written"])


if __name__ == "__main__":
    unittest.main()
