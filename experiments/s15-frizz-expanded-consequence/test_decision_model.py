"""Synthetic unary-ordering and TRAIN-only normalization instrument controls."""
import unittest
import torch
from decision_model import UnaryDecoder, RootNormalizer, certified_cost_order, ordering_loss, ordering_metrics


def teacher():
    return {'legal_successor_mask': torch.tensor([True, True, True, False]),
            'numeric_mask': torch.tensor([[True] * 3, [True] * 3, [True, True, False], [False] * 3]),
            'numeric': torch.tensor([[0., 0., 3.], [0., 0., 1.], [0., 0., 0.], [float('nan')] * 3])}


class DecoderControls(unittest.TestCase):
    def test_root_normalization_does_not_weight_large_menus(self):
        stats = RootNormalizer(1)
        stats.add(torch.zeros(100, 1), 'TRAIN')
        stats.add(torch.tensor([[2.]]), 'TRAIN')
        result = stats.finish()
        self.assertEqual(result['mean'].item(), 1.)
        self.assertEqual(result['scale'].item(), 1.)
        self.assertEqual(result['root_view_run_contributions'], 2)

    def test_dev_cannot_fit_normalization(self):
        with self.assertRaisesRegex(ValueError, 'TRAIN-only'):
            RootNormalizer(1).add(torch.ones(2, 1), 'DEV')

    def test_constant_coordinate_is_finite_after_normalization(self):
        stats = RootNormalizer(1)
        stats.add(torch.ones(2, 1), 'TRAIN')
        result = stats.finish()
        x = (torch.ones(2, 1) - result['mean']) / result['scale']
        self.assertTrue(torch.equal(x, torch.zeros_like(x)))

    def test_cost_order_uses_immediate_cost_not_remaining_cost_alone(self):
        # Candidate 0: 3+1 = 4; candidate 1: 1+5 = 6.
        plan = certified_cost_order(teacher(), torch.ones(4, dtype=torch.bool), [1., 5., 1., 1.])
        self.assertEqual(plan.ids.tolist(), [0, 1])
        self.assertEqual(plan.shorter.tolist(), [0])
        self.assertEqual(plan.longer.tolist(), [1])

    def test_unknown_and_illegal_never_become_zero_cost_targets(self):
        plan = certified_cost_order(teacher(), torch.ones(4, dtype=torch.bool), [1.] * 4)
        self.assertEqual(plan.ids.tolist(), [0, 1])
        self.assertEqual(plan.pairs, 1)

    def test_public_filter_is_respected_without_gold_cardinality(self):
        plan = certified_cost_order(teacher(), torch.tensor([True, False, True, True]), [1.] * 4)
        self.assertEqual(plan.ids.tolist(), [0])
        self.assertEqual(plan.pairs, 0)

    def test_tied_costs_supply_no_strict_order(self):
        plan = certified_cost_order(teacher(), torch.ones(4, dtype=torch.bool), [1., 3., 1., 1.])
        self.assertEqual(plan.pairs, 0)
        scores = torch.zeros(4, requires_grad=True)
        loss = ordering_loss(scores, plan)
        loss.backward()
        self.assertEqual(loss.item(), 0.)
        self.assertTrue(torch.equal(scores.grad, torch.zeros_like(scores)))

    def test_predicted_ties_are_not_correct_orders(self):
        plan = certified_cost_order(teacher(), torch.ones(4, dtype=torch.bool), [1.] * 4)
        result = ordering_metrics(torch.zeros(4), plan)
        self.assertEqual(result, {'strict_pairs': 1, 'correct': 0, 'predicted_ties': 1})

    def test_unary_scorer_has_no_candidate_coupling(self):
        torch.manual_seed(0)
        model = UnaryDecoder(3).eval()
        x = torch.randn(4, 3)
        with torch.inference_mode():
            whole = model(x)
            individual = torch.cat([model(row[None]) for row in x])
        self.assertTrue(torch.allclose(whole, individual, atol=1e-7, rtol=1e-7))

    def test_known_solvable_positive_control_acquires_cost_order(self):
        torch.manual_seed(0)
        model = UnaryDecoder(1)
        optimizer = torch.optim.AdamW(model.parameters(), lr=.02, weight_decay=0.)
        costs = torch.arange(6, dtype=torch.float32)
        truth = {'legal_successor_mask': torch.ones(6, dtype=torch.bool),
                 'numeric_mask': torch.ones(6, 3, dtype=torch.bool),
                 'numeric': costs[:, None].expand(-1, 3)}
        plan = certified_cost_order(truth, torch.ones(6, dtype=torch.bool), [1.] * 6)
        for _ in range(40):
            optimizer.zero_grad(set_to_none=True)
            loss = ordering_loss(model(costs[:, None] / 6), plan)
            loss.backward()
            optimizer.step()
        result = ordering_metrics(model(costs[:, None] / 6), plan)
        self.assertEqual(result['correct'], result['strict_pairs'])


if __name__ == '__main__':
    unittest.main()
