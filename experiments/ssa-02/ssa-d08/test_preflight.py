"""Read-only algebraic regression for the proposed D08 treatment."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from preflight import audit


class D08EquivalencePreflightTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.receipt = audit()

    def test_frozen_d07_outputs_and_identity_verified(self) -> None:
        self.assertEqual(self.receipt['d07_identity'], 'SSA-D07-TWO-AXIS-BINDING-v01')
        self.assertEqual(self.receipt['d07_listed_output_count'], 86)

    def test_centered_antisymmetric_readout_is_exact_reparameterization(self) -> None:
        self.assertEqual(len(self.receipt['models']), 2)
        for model in self.receipt['models']:
            self.assertEqual(model['antisymmetric_centered_decisions_equal'], 512)
            self.assertEqual(model['antisymmetric_centered_softmax_max_abs_delta'], 0.0)

    def test_candidate_exchange_consistency_already_holds(self) -> None:
        for model in self.receipt['models']:
            self.assertTrue(model['candidate_swap_logits_exactly_exchange'])
            self.assertEqual(model['exact_tie_rows'], 0)
            self.assertEqual(model['candidate_swap_decisions_complement'], 512)

    def test_no_new_fit_or_panel_contact(self) -> None:
        self.assertTrue(self.receipt['no_fit_or_new_panel'])
        self.assertFalse(self.receipt['qualification_or_protected_material_accessed'])


if __name__ == '__main__':
    unittest.main(verbosity=2)
