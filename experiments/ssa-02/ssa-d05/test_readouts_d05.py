"""Fast contract tests for the D05 joint ordered-pair readout."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

import torch

HERE = Path(__file__).resolve().parent
SSA = HERE.parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(SSA))

from readouts_d05 import (FEATURE_WIDTH, fit_epochs, make_projections, new_model,
                          ordered_pair_features, pair_scores, predict_classes)


class ReadoutTests(unittest.TestCase):
    def test_pair_feature_shape_and_role_order(self) -> None:
        torch.manual_seed(77)
        hidden = torch.randn(6, 1024)
        record = {'mentions': [[1], [4]], 'offsets': [(0, 0), (0, 1), (1, 2), (0, 0), (3, 4), (0, 0)]}
        projections = make_projections()
        context = hidden[[1, 2, 4]].mean(0)
        forward = ordered_pair_features(context, hidden, record, projections)
        reverse = ordered_pair_features(context, hidden, record, projections, 1, 0)
        self.assertEqual(tuple(forward.shape), (2, FEATURE_WIDTH))
        self.assertTrue(torch.equal(forward[0], reverse[1]))
        self.assertTrue(torch.equal(forward[1], reverse[0]))
        self.assertFalse(torch.equal(forward[0], forward[1]))

    def test_matched_seed_initialization_is_reproducible(self) -> None:
        first = new_model(101).state_dict()
        second = new_model(101).state_dict()
        other = new_model(211).state_dict()
        self.assertTrue(all(torch.equal(first[key], second[key]) for key in first))
        self.assertTrue(any(not torch.equal(first[key], other[key]) for key in first))

    def test_tiny_fit_and_prediction_contract(self) -> None:
        torch.set_num_threads(1)
        torch.manual_seed(31)
        features = torch.randn(16, 2, FEATURE_WIDTH)
        targets = torch.tensor([0, 1] * 8)
        model = new_model(101)
        history = fit_epochs(model, features, targets, epochs=2)
        self.assertEqual(len(history), 2)
        self.assertTrue(all(row['train_loss'] >= 0 for row in history))
        self.assertEqual(len(predict_classes(model, features)), 16)
        self.assertEqual(tuple(pair_scores(model, features).shape), (16, 2))


if __name__ == '__main__':
    unittest.main()
