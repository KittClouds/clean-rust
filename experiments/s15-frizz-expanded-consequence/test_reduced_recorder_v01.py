"""Synthetic recorder/endpoint controls only; no DEV scoring or corpus fits."""
import copy
import unittest
from unittest.mock import patch
import torch
from test_consequence_recorder import RecorderControls, fixture
from reduced_recorder_metrics_v01 import ReducedPanel, derived_utility, candidate_count_range
from record_reduced_v01 import require_two_endpoints, frozen_contract, compare_reduced_predictions, validate_arm
from reduced_rules_v01 import scheduler_decision


TOLERANCE = {'absolute': 2e-5, 'relative': 2e-5}


def endpoint_fixture():
    split = {'counts': {'fit_probe': {'roots': 400}, 'TRAIN_val': {'roots': 400},
                        'fit': {'roots': 2000, 'eligible_roots': 1800}}}
    assessments = {}
    for epoch in (0, 4):
        assessments[f'assessment-{epoch:02d}.json'] = {
            'epoch': epoch, 'contract_sha256': 'contract', 'checkpoint_sha256': 'checkpoint',
            'DEV_scored': False, 'protected_evaluation_opened': False,
            'roots': {'fit_probe': 400, 'TRAIN_val': 400},
            'fit_probe': {'goal/added': {'mean': 1., 'root_support': 400}},
            'TRAIN_val': {'goal/added': {'mean': 1., 'root_support': 400}}}
    completion = {'family': 'tiny', 'final_epoch': 4, 'contract_sha256': 'contract',
                  'status': 'ADAPTIVE_TRAIN_ENDPOINT_FIXED_NOT_SCORED_NOT_SEALED',
                  'checkpoint_sha256': 'checkpoint',
                  'decision': scheduler_decision(4, assessments['assessment-04.json'], assessments['assessment-00.json'])}
    values = {'FIT-COMPLETE.json': completion, **assessments}
    for epoch in range(1, 5):
        values[f'epoch-{epoch:02d}.record.json'] = {'epoch': epoch, 'contract_sha256': 'contract',
                                                 'roots': 2000, 'eligible_roots': 1800}
    return split, values


class ReducedRecorderControls(unittest.TestCase):
    def test_unused_utility_is_not_an_acquired_result(self):
        teachers, prediction = fixture()
        prediction['utility'] = torch.tensor([100., 200., 300.])
        output = derived_utility(prediction)
        self.assertTrue(torch.equal(output['utility'], -teachers['numeric'][:, 0]))
        self.assertEqual(prediction['utility'][0], 100.)
        panel = ReducedPanel()
        panel.add(output, teachers, ['MOVE', 'WAIT', 'MOVE'])
        self.assertNotIn('utility', panel.report()['ordering'])

    def test_both_costs_have_known_solvable_ordering(self):
        teachers, output = fixture()
        panel = ReducedPanel()
        panel.add(output, teachers, ['MOVE', 'WAIT', 'MOVE'])
        result = panel.report()
        for name in ('environment_cost', 'policy_cost'):
            for view in ('regression', 'expected_classification'):
                for kind in ('all', 'cross_type', 'WAIT_vs_progress'):
                    cell = result['cost_ordering'][name][view][kind]
                    self.assertEqual(cell['pair_accuracy'], {'mean': 1., 'support': 1})
                    self.assertEqual(cell['root_average_accuracy']['support'], 1)
                self.assertEqual(result['cost_ordering'][name][view]['same_type']['pair_accuracy']['support'], 0)

    def test_cost_null_is_not_numeric_zero(self):
        teachers, output = fixture()
        teachers['numeric_mask'][1, 1] = False
        panel = ReducedPanel()
        panel.add(output, teachers, ['MOVE', 'MOVE', 'MOVE'])
        result = panel.report()['cost_ordering']
        self.assertEqual(result['environment_cost']['regression']['all']['pair_accuracy']['support'], 0)
        self.assertEqual(result['policy_cost']['regression']['same_type']['pair_accuracy']['support'], 1)

    def test_cost_true_ties_excluded_prediction_ties_fail(self):
        teachers, output = fixture()
        teachers['numeric'][1, 1] = teachers['numeric'][0, 1]
        output['numeric'][:, 2].zero_()
        panel = ReducedPanel()
        panel.add(output, teachers, ['MOVE', 'MOVE', 'MOVE'])
        result = panel.report()
        self.assertEqual(result['true_cost_tie_pairs']['environment_cost'], 1)
        self.assertEqual(result['cost_ordering']['environment_cost']['regression']['all']['pair_accuracy']['support'], 0)
        cell = result['cost_ordering']['policy_cost']['regression']['same_type']
        self.assertEqual(cell['predicted_ties'], 1)
        self.assertEqual(cell['pair_accuracy']['mean'], 0.)

    def test_candidate_count_boundaries(self):
        counts = (1, 8, 9, 16, 17, 32, 33, 64, 65, 83)
        expected = ('1-8', '1-8', '9-16', '9-16', '17-32', '17-32', '33-64', '33-64', '65+', '65+')
        self.assertEqual(tuple(candidate_count_range(count) for count in counts), expected)
        with self.assertRaisesRegex(ValueError, 'empty'):
            candidate_count_range(0)

    def test_no_endpoint_no_contact(self):
        with patch('pathlib.Path.exists', return_value=False), patch('record_reduced_v01.read') as reader:
            with self.assertRaisesRegex(ValueError, 'both reduced TRAIN endpoints'):
                require_two_endpoints()
            reader.assert_not_called()

    def test_wrong_endpoint_receipt_rejected(self):
        with patch('pathlib.Path.exists', return_value=True), patch('record_reduced_v01.read', return_value={'status': 'NOT_DONE'}):
            with self.assertRaisesRegex(ValueError, 'endpoint identity'):
                require_two_endpoints()

    def test_legacy_arm_not_permitted(self):
        with patch('record_reduced_v01.guard_reduced') as guard:
            with self.assertRaisesRegex(ValueError, 'undeclared reduced recorder'):
                frozen_contract('linear-mixed')
            guard.assert_not_called()

    def test_nonfinite_output_is_instrument_failure(self):
        _, output = fixture()
        output['numeric'][0, 0] = float('nan')
        with self.assertRaisesRegex(ValueError, 'nonfinite'):
            derived_utility(output)

    def test_fresh_replay_checks_strict_numeric_order(self):
        _, output = fixture()
        self.assertEqual(compare_reduced_predictions([output, output], [output, output], TOLERANCE), 0.)
        old, new = copy.deepcopy(output), copy.deepcopy(output)
        old['numeric'][:, 0] = torch.tensor([0., 1e-7, 1.])
        new['numeric'][:, 0] = torch.tensor([1e-7, 0., 1.])
        with self.assertRaisesRegex(ValueError, 'strict ordering'):
            compare_reduced_predictions([old, old], [new, new], TOLERANCE)

    def test_cost_order_support_is_root_not_render_count(self):
        teachers, output = fixture()
        panel = ReducedPanel()
        panel.add(output, teachers, ['MOVE', 'MOVE', 'MOVE'])
        cell = panel.report()['cost_ordering']['environment_cost']['regression']['same_type']
        self.assertEqual(cell['root_average_accuracy']['support'], 1)

    def validate_fixture(self, split, values):
        with patch('record_reduced_v01.read', side_effect=lambda path: values[path.name]), \
                patch('record_reduced_v01.sha', return_value='checkpoint'), \
                patch('record_reduced_v01.load_prefix', return_value={'epoch': 4}):
            return validate_arm('tiny', split, 'contract')

    def test_valid_adaptive_plateau_endpoint(self):
        split, values = endpoint_fixture()
        self.assertEqual(self.validate_fixture(split, values)[2]['final_epoch'], 4)

    def test_cannot_stop_early_while_train_rule_requires_more(self):
        split, values = endpoint_fixture()
        for population in ('fit_probe', 'TRAIN_val'):
            values['assessment-04.json'][population]['goal/added']['mean'] = .5
        with self.assertRaisesRegex(ValueError, 'frozen TRAIN rule'):
            self.validate_fixture(split, values)

    def test_no_dev_selected_assessment(self):
        split, values = endpoint_fixture()
        values['assessment-04.json']['DEV_scored'] = True
        with self.assertRaisesRegex(ValueError, 'TRAIN-only assessment'):
            self.validate_fixture(split, values)

    def test_changed_optimizer_population_is_rejected(self):
        split, values = endpoint_fixture()
        values['epoch-02.record.json']['eligible_roots'] += 1
        with self.assertRaisesRegex(ValueError, 'optimization support'):
            self.validate_fixture(split, values)


if __name__ == '__main__':
    torch.set_num_threads(2)
    unittest.main()
