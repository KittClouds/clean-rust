"""Mask edge cases supplement the CUDA/model/optimizer qualification."""
import copy
import unittest
import torch
from losses import consequence_loss as reference
from planned_losses import plan_loss, device_plan, consequence_loss as planned


def fixture():
    torch.manual_seed(0)
    out = {'state': torch.randn(3, 4), 'effects': torch.randn(3, 2, 4),
           'goal': torch.randn(3, 3), 'reach': torch.randn(3, 3), 'numeric': torch.randn(3, 3),
           'distance': torch.randn(3, 9), 'environment_cost': torch.randn(3, 25),
           'policy_cost': torch.randn(3, 25), 'utility': torch.randn(3)}
    target = {'legal_successor_mask': torch.tensor([True, True, False]),
              'effects': torch.randint(0, 2, (3, 2, 4)).float(),
              'goal': torch.randint(0, 2, (3, 3)).float(), 'reach': torch.randint(0, 2, (3, 3)).float(),
              'numeric': torch.tensor([[2., 4., 4.], [3., 5., 5.], [1000., 1000., 1000.]]),
              'numeric_mask': torch.tensor([[True, True, True], [True, False, True], [True, True, True]])}
    return out, target


class LossControls(unittest.TestCase):
    def check(self, out, target):
        old = {k: x.clone().requires_grad_() for k, x in out.items()}
        new = {k: x.clone().requires_grad_() for k, x in out.items()}
        active = ('effects', 'goal', 'numeric', 'ordering')
        a, aa = reference(old, target, active)
        b, bb = planned(new, target, active, device_plan(plan_loss(target), 'cpu'))
        self.assertTrue(torch.equal(a, b))
        self.assertEqual(aa.keys(), bb.keys())
        for key in aa:
            self.assertTrue(torch.equal(aa[key], bb[key]), key)
        a.backward()
        b.backward()
        for key in old:
            self.assertEqual(old[key].grad is None, new[key].grad is None, key)
            if old[key].grad is not None:
                self.assertTrue(torch.equal(old[key].grad, new[key].grad), key)

    def test_masked_out_of_range_labels(self):
        self.check(*fixture())

    def test_unavailable_successors(self):
        out, target = fixture()
        target['legal_successor_mask'].zero_()
        self.check(out, target)

    def test_certified_null_numeric_fields(self):
        out, target = fixture()
        target['numeric_mask'].zero_()
        self.check(out, target)

    def test_empty_positive_and_negative_effect_fields(self):
        out, target = fixture()
        target['effects'][..., :2] = 0
        target['effects'][..., 2:] = 1
        self.check(out, target)

    def test_distance_ties(self):
        out, target = fixture()
        target['numeric'][1, 0] = target['numeric'][0, 0]
        self.check(out, target)


if __name__ == '__main__':
    unittest.main()
