"""Synthetic split, scheduler, masking, gradient and learnable-control tests."""
import copy
import io
import unittest
from unittest.mock import patch
from reduced_rules_v01 import *
from reduced_fit_v01 import fit_stream, make_model
from planned_losses import plan_loss, device_plan, consequence_loss
from test_consequence_recorder import fixture, RecorderControls


def loss_assessment(value=1., support=400):
    return {key: {'effects/add': {'mean': value, 'root_support': support}}
            for key in ('fit_probe', 'TRAIN_val')}


def inputs():
    return {'candidate': torch.randn(3, 1024), 'goal': torch.randn(1024),
            'global': torch.randn(1024), 'world': torch.randn(5, 1024),
            'world_kind': torch.zeros(5, dtype=torch.long),
            'argument': torch.randn(3, 4, 1024), 'argument_role': torch.ones(3, 4, dtype=torch.long),
            'argument_presence': torch.ones(3, 4, dtype=torch.bool),
            'action_type': torch.ones(3, dtype=torch.long),
            'fact_entity': torch.randn(2, 4, 1024), 'fact_presence': torch.ones(2, 4, dtype=torch.bool),
            'fact_predicate': torch.ones(2, dtype=torch.long)}


VOCAB = {'argument_roles': ['actor'], 'action_types': ['MOVE'], 'predicates': ['AT']}


class ReducedControls(unittest.TestCase):
    def test_deterministic_family_split(self):
        self.assertEqual(family_bucket('sibling-family'), family_bucket('sibling-family'))
        self.assertTrue(0 <= family_bucket('sibling-family') < 20)

    def test_no_holdout_feature_preparation(self):
        rows = [(None, {'family_id': 'train-family'}), (None, {'family_id': 'val-family'})]
        split = {'fit_families': ['train-family']}
        with patch('reduced_fit_v01.raw_roots', return_value=iter(rows)), \
             patch('reduced_fit_v01.prepared_views', return_value='qualified') as prepare:
            selected = list(fit_stream({}, split, 1))
        self.assertEqual(len(selected), 1)
        self.assertEqual(selected[0][1]['family_id'], 'train-family')
        self.assertEqual(prepare.call_count, 1)

    def test_paired_task_improvement_earns_block(self):
        self.assertTrue(scheduler_decision(4, loss_assessment(.95), loss_assessment())['continue'])

    def test_train_only_gain_does_not_earn_block(self):
        current = loss_assessment()
        current['fit_probe']['effects/add']['mean'] = .5
        self.assertFalse(scheduler_decision(4, current, loss_assessment())['continue'])

    def test_holdout_only_gain_does_not_earn_block(self):
        current = loss_assessment()
        current['TRAIN_val']['effects/add']['mean'] = .5
        self.assertFalse(scheduler_decision(4, current, loss_assessment())['continue'])

    def test_plateau_stops_without_capability_claim(self):
        decision = scheduler_decision(8, loss_assessment(), loss_assessment())
        self.assertFalse(decision['continue'])
        self.assertIn('NOT_CAPABILITY_CEILING', decision['reason'])

    def test_insufficient_support_is_visible(self):
        decision = scheduler_decision(4, loss_assessment(.5, 10), loss_assessment(1., 10))
        self.assertEqual(decision['reason'], 'INSUFFICIENT_TRAIN_HOLDOUT_SUPPORT')

    def test_maximum_is_hard_ceiling(self):
        self.assertFalse(scheduler_decision(16, loss_assessment(.01), loss_assessment())['continue'])

    def test_no_intermediate_epoch_selection(self):
        with self.assertRaises(ValueError):
            scheduler_decision(5, loss_assessment(), loss_assessment())

    def test_nonfinite_adequacy_is_instrument_failure(self):
        with self.assertRaises(ValueError):
            scheduler_decision(4, loss_assessment(float('nan')), loss_assessment())

    def test_known_solvable_field_control(self):
        teachers, prediction = fixture()
        losses = field_losses(prediction, teachers)
        self.assertEqual(len(losses), 19)
        self.assertTrue(all(value < .001 for value in losses.values()))

    def test_null_is_not_numeric_zero(self):
        teachers, prediction = fixture()
        teachers['numeric_mask'][:, 0] = False
        prediction['numeric'][:, 0] = 1e6
        losses = field_losses(prediction, teachers)
        self.assertTrue(all(not key.startswith('distance/') for key in losses))

    def test_unavailable_successor_is_unscored(self):
        teachers, prediction = fixture()
        teachers['legal_successor_mask'].zero_()
        self.assertEqual(field_losses(prediction, teachers), {})

    def test_only_two_architectures(self):
        with self.assertRaises(ValueError):
            make_model(VOCAB, 'cross')

    def test_gradients_and_solvable_fit_control(self):
        torch.manual_seed(0)
        torch.set_num_threads(4)
        teachers, _ = fixture()
        x = inputs()
        model = make_model(VOCAB, 'tiny')
        optimizer = torch.optim.AdamW((p for p in model.parameters() if p.requires_grad), lr=.003)
        plan = device_plan(plan_loss(teachers), 'cpu')
        values = []
        for _ in range(12):
            optimizer.zero_grad(set_to_none=True)
            loss, parts = consequence_loss(model(x), teachers, ACTIVE, plan)
            self.assertNotIn('ordering', parts)
            loss.backward()
            self.assertIsNone(model.utility.weight.grad)
            self.assertTrue(any(parameter.grad is not None for parameter in model.parameters()))
            optimizer.step()
            values.append(float(loss.detach()))
        self.assertLess(values[-1], values[0] * .9)

    def test_structured_main_backward_smoke(self):
        torch.manual_seed(0)
        torch.set_num_threads(4)
        teachers, _ = fixture()
        model = make_model(VOCAB, 'main')
        loss, _ = consequence_loss(model(inputs()), teachers, ACTIVE, device_plan(plan_loss(teachers), 'cpu'))
        loss.backward()
        self.assertTrue(torch.isfinite(loss))
        self.assertTrue(all(parameter.grad is None or torch.isfinite(parameter.grad).all()
                            for parameter in model.parameters()))


def run_controls():
    suite = unittest.TestSuite((unittest.defaultTestLoader.loadTestsFromTestCase(ReducedControls),
                               unittest.defaultTestLoader.loadTestsFromTestCase(RecorderControls)))
    output = io.StringIO()
    result = unittest.TextTestRunner(stream=output, verbosity=1).run(suite)
    if not result.wasSuccessful():
        raise ValueError('reduced controls failed: ' + output.getvalue())
    return {'status': 'PASS_SYNTHETIC_ONLY', 'tests_passed': result.testsRun,
            'known_solvable_control': True, 'candidate_and_null_masks_verified': True,
            'gradient_and_bounded_fit_control': True, 'no_DEV_contact': True,
            'protected_evaluation_opened': False}


if __name__ == '__main__':
    print(canonical(run_controls()))
