"""Synthetic closeout controls; no model or protected-data access."""
import copy
import unittest
from pathlib import Path
from package_reduced_acquisition_v01 import (
    ARMS, CACHE, make_matrix, safe_member, finite_tree, validate_result)
from verify_reduced_acquisition_package_v01 import matrix_check


def synthetic_result(arm='tiny', replay=False):
    cell = {'mean': .5, 'support': 24}
    fields = ('actual_facts_added', 'actual_facts_removed')
    goals = ('goal_added', 'goal_removed', 'goal_progressing')
    reaches = ('dead_end', 'policy_unreachable', 'terminal')
    numeric = ('distance', 'environment_cost', 'policy_cost')
    groups = ('all', 'same_type', 'cross_type', 'WAIT_vs_progress')
    panel = {'roots': 6900, 'eligible_roots': 6300, 'legal_candidates': 22790,
             'unscored_candidates': 71112,
             'effects': {key: {'micro': {'F1': .4}} for key in fields},
             'goal': {key: {'balanced_accuracy': .6} for key in goals},
             'reachability': {key: {'balanced_accuracy': .7} for key in reaches},
             'numeric': {key: {'regression_MAE': dict(cell),
                               'regression_MAE_by_range': {g: dict(cell) for g in ('0', '1-3', '4-6', '7+')}}
                         for key in numeric},
             'ordering': {'regression_distance': {g: {'pair_accuracy': dict(cell)} for g in groups}}}
    cf = {'binary_fields': {key: {'family_average_changed_direction_accuracy': dict(cell)}
                            for key in (*fields, *goals, *reaches)},
          'numeric_fields': {key: {'regression': {'family_average_changed_direction_accuracy': dict(cell)}} for key in numeric}}
    return {'arm': arm, 'roots': 6900, 'families': 3450, 'final_epoch': 16,
            'checkpoint_sha256': 'checkpoint', 'spec_sha256': 'spec', 'contract_sha256': 'contract',
            'protected_evaluation_opened': False, 'fresh_process_replay': replay,
            'status': 'PASS_EXECUTION_NOT_SCIENTIFIC_SEAL', 'metric_replay_status': 'PASS',
            'maximum_replay_absolute_error': 0.0,
            'panels': {'all/paired_mean': panel}, 'counterfactuals': {'all': cf},
            'prediction_cache_bindings': {str(CACHE / 'reduced-consequence-predictions-v01' / arm / 'DEV' / f'{first:06d}.pt'): 'h'
                                          for first in range(0, 6900, 32)}}


class PackageControls(unittest.TestCase):
    def setUp(self):
        self.result = synthetic_result()
        self.results = {arm: synthetic_result(arm) for arm in ARMS}

    def validate(self, value, replay=False):
        return validate_result(value, 'tiny', 'checkpoint', 'spec', 'contract', replay)

    def test_complete_fixed_identity(self):
        self.validate(self.result)

    def test_full_replay_zero_error(self):
        self.validate(synthetic_result(replay=True), True)

    def test_nonzero_replay_rejected(self):
        value = synthetic_result(replay=True)
        value['maximum_replay_absolute_error'] = .001
        with self.assertRaises(ValueError): self.validate(value, True)

    def test_changed_endpoint_rejected(self):
        self.result['final_epoch'] = 12
        with self.assertRaises(ValueError): self.validate(self.result)

    def test_protected_access_flag_rejected(self):
        self.result['protected_evaluation_opened'] = True
        with self.assertRaises(ValueError): self.validate(self.result)

    def test_inapplicable_not_zero_population(self):
        self.result['panels']['all/paired_mean']['unscored_candidates'] = 0
        with self.assertRaises(ValueError): self.validate(self.result)

    def test_missing_prediction_rejected(self):
        self.result['prediction_cache_bindings'].pop(next(iter(self.result['prediction_cache_bindings'])))
        with self.assertRaises(ValueError): self.validate(self.result)

    def test_wrong_prediction_namespace_rejected(self):
        bindings = self.result['prediction_cache_bindings']
        old = next(iter(bindings));bindings[str(CACHE / 'other' / '000000.pt')] = bindings.pop(old)
        with self.assertRaises(ValueError): self.validate(self.result)

    def test_nan_rejected_but_null_retained(self):
        finite_tree({'unsupported': None, 'support': 0})
        with self.assertRaises(ValueError): finite_tree({'value': float('nan')})

    def test_protected_path_denied(self):
        with self.assertRaises(ValueError): safe_member(CACHE / 'protected' / 'rows.json')

    def test_non_allowlisted_release_path_denied(self):
        with self.assertRaises(ValueError): safe_member(Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02/TRAIN/rows.json'))

    def test_matrix_has_no_invented_downstream_score(self):
        matrix = make_matrix(self.results)
        self.assertEqual(len(matrix_check(matrix, self.results)), 19)
        self.assertIsNone(matrix['composite_score'])

    def test_matrix_drift_rejected(self):
        matrix = make_matrix(self.results)
        matrix['rows'][0]['main']['value'] += .1
        with self.assertRaises(ValueError): matrix_check(matrix, self.results)

    def test_counterfactual_support_drift_rejected(self):
        matrix = copy.deepcopy(make_matrix(self.results))
        matrix['rows'][0]['counterfactual']['main']['support'] = 300
        with self.assertRaises(ValueError): matrix_check(matrix, self.results)

    def test_no_range_counterfactual_fabrication(self):
        matrix = make_matrix(self.results)
        row = next(r for r in matrix['rows'] if r['capability'] == 'distance 1-3')
        row['counterfactual']['main']['status'] = 'PASS'
        with self.assertRaises(ValueError): matrix_check(matrix, self.results)

    def test_no_final_choice_promotion(self):
        matrix = make_matrix(self.results)
        matrix['rows'][0]['downstream_impact'] = 'PASS'
        with self.assertRaises(ValueError): matrix_check(matrix, self.results)


if __name__ == '__main__':
    unittest.main()
