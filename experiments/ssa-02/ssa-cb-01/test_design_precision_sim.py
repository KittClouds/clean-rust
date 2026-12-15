from __future__ import annotations

import unittest

import numpy as np

from design_precision_sim import _cluster_bootstrap, _effects, simulate_case


class PrecisionSimulationTests(unittest.TestCase):
    def test_cluster_bootstrap_keeps_zero_effect_at_zero(self):
        deltas = np.zeros((40, 16, 2), dtype=np.float64)
        low, high = _cluster_bootstrap(deltas, np.random.default_rng(7), 199)
        self.assertTrue(np.all(low == 0.0))
        self.assertTrue(np.all(high == 0.0))

    def test_sparse_effect_is_concentrated_in_few_families(self):
        effects = _effects(np.random.default_rng(9), 10, 16, "sparse_15pp")
        self.assertTrue(np.all((effects > 0.0).sum(axis=1) == 4))
        self.assertTrue(np.allclose(effects.mean(axis=1), 0.15))

    def test_simulation_reports_family_not_row_breadth(self):
        result = simulate_case(
            scenario="distributed_20pp", families=16, worlds_per_family=8,
            name_renderings_per_world=2, reps=250, bootstraps=199,
            rng=np.random.default_rng(11))
        self.assertEqual(result["observations_per_seed_per_family"], 16)
        self.assertEqual(result["breadth_rule"],
                         "positive mean paired effect in >= 12/16 families")
        self.assertIn("probability_all_proposed_success_gates", result)


if __name__ == "__main__":
    unittest.main()
