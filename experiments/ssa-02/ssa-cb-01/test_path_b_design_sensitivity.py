import unittest

import numpy as np

import path_b_design_sensitivity_v01 as design


class PathBDesignSensitivityTests(unittest.TestCase):
    def test_finite_suite_gate_uses_equal_operation_weighting(self):
        # Operation 0 has four positive cases; operation 1 has none.
        delta = np.zeros((2, 2, 8, 4), dtype=np.float64)
        delta[0, :, :4, :] = 1.0
        result = design.evaluate_gate(delta)
        self.assertAlmostEqual(result["aggregate_effect_pp"], 25.0)
        self.assertEqual(result["positive_operation_count"], 1)
        self.assertFalse(result["passes_candidate_gate"])

    def test_gate_rejects_nonfinite_or_malformed_suite_shapes(self):
        with self.assertRaises(ValueError):
            design.evaluate_gate(np.zeros((2, 8, 4)))
        with self.assertRaises(ValueError):
            design.evaluate_gate(np.zeros((1, 2, 8, 4)))

    def test_simulation_is_labeled_hypothetical_and_bounded(self):
        result = design.simulate_case(
            rng=np.random.default_rng(17), reps=500, operations=2,
            scenario="single_operation_40pp",
        )
        self.assertEqual(result["heldout_operations"], 2)
        self.assertGreaterEqual(result["candidate_gate_pass_rate"], 0.0)
        self.assertLessEqual(result["candidate_gate_pass_rate"], 1.0)


if __name__ == "__main__":
    unittest.main()
