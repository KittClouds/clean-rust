"""Synthetic known-solvable controls; no corpus scoring or model training."""
import copy
import unittest
from unittest.mock import patch
import torch
from consequence_metrics import Panel, Binary
from counterfactual_metrics import Counterfactual, Renderer
from record_consequences import compare_predictions, compare_metrics, frozen_contract


def fixture():
    t = {'legal_successor_mask': torch.tensor([True, True, False]),
         'effects': torch.zeros(3, 2, 4), 'goal': torch.zeros(3, 3),
         'reach': torch.zeros(3, 3), 'numeric': torch.tensor([[1., 2., 2.], [3., 4., 4.], [0., 0., 0.]]),
         'numeric_mask': torch.tensor([[True] * 3, [True] * 3, [False] * 3])}
    t['effects'][0, 0, [0, 2]] = 1
    t['effects'][1, 1, 0] = 1  # Timed WAIT changes actual facts; operator is empty.
    t['effects'][2] = 1        # Poisoned unavailable successor must remain unscored.
    t['goal'][0, [0, 2]] = 1
    p = {'effects': t['effects'] * 16 - 8, 'goal': t['goal'] * 16 - 8,
         'reach': t['reach'] * 16 - 8,
         'numeric': t['numeric'] / torch.tensor([8., 24., 24.]),
         'utility': -t['numeric'][:, 0], 'state': torch.ones(3, 4)}
    for k, (name, n) in enumerate(zip(('distance', 'environment_cost', 'policy_cost'), (9, 25, 25))):
        x = torch.full((3, n), -20.)
        x.scatter_(1, t['numeric'][:, k].long()[:, None], 20.)
        p[name] = x
    return t, p


def entry(root='left'):
    t, p = fixture()
    return {'root_id': root, 'family_id': 'family', 'candidate_ids': ['move', 'wait', 'illegal'],
            'actions': {'move': ('MOVE', 'x'), 'wait': ('WAIT', 'x'), 'illegal': ('MOVE', 'z')},
            'fact_keys': [('AT', 'a'), ('STATE', 'b')], 'teachers': t, 'prediction': p}


class RecorderControls(unittest.TestCase):
    def test_positive_control_and_masked_poison(self):
        t, p = fixture()
        panel = Panel()
        panel.add(p, t, ['MOVE', 'WAIT', 'MOVE'])
        r = panel.report()
        self.assertEqual(r['legal_candidates'], 2)
        self.assertEqual(r['unscored_candidates'], 1)
        self.assertEqual(r['numeric']['distance']['support'], 2)
        self.assertEqual(r['numeric']['distance']['regression_MAE']['mean'], 0.)
        self.assertEqual(r['goal']['goal_progressing']['balanced_accuracy'], 1.)
        for field in r['effects'].values():
            self.assertEqual(field['exact_root_sets']['mean'], 1.)
            self.assertEqual(field['exact_candidate_sets']['support'], 2)
        self.assertEqual(r['ordering']['utility']['all']['pair_accuracy']['mean'], 1.)
        self.assertEqual(r['WAIT']['operator_zero']['mean'], 1.)
        self.assertEqual(r['WAIT']['actual_exact']['mean'], 1.)
        self.assertEqual(r['WAIT']['actual_zero_exact']['support'], 0)

    def test_unknown_population_has_no_fabricated_scores(self):
        t, p = fixture()
        t['legal_successor_mask'].zero_()
        panel = Panel()
        panel.add(p, t, ['MOVE', 'WAIT', 'MOVE'])
        r = panel.report()
        self.assertEqual(r['eligible_roots'], 0)
        self.assertIsNone(r['numeric']['distance']['accuracy'])
        self.assertIsNone(r['goal']['goal_progressing']['balanced_accuracy'])

    def test_null_numeric_target_is_excluded(self):
        t, p = fixture()
        t['numeric_mask'][1, 0] = False
        p['numeric'][1, 0] = 1000.
        panel = Panel()
        panel.add(p, t, ['MOVE', 'WAIT', 'MOVE'])
        self.assertEqual(panel.report()['numeric']['distance']['support'], 1)
        self.assertEqual(panel.report()['ordering']['utility']['all']['pair_accuracy']['support'], 0)

    def test_true_ties_are_not_strict_pairs(self):
        t, p = fixture()
        t['numeric'][1, 0] = 1.
        panel = Panel()
        panel.add(p, t, ['MOVE', 'MOVE', 'MOVE'])
        r = panel.report()
        self.assertEqual(r['true_distance_tie_pairs'], 1)
        self.assertEqual(r['ordering']['utility']['all']['pair_accuracy']['support'], 0)

    def test_predicted_tie_does_not_pass_strict_order(self):
        t, p = fixture()
        p['utility'].zero_()
        panel = Panel()
        panel.add(p, t, ['MOVE', 'MOVE', 'MOVE'])
        r = panel.report()['ordering']['utility']['same_type']
        self.assertEqual(r['predicted_ties'], 1)
        self.assertEqual(r['pair_accuracy']['mean'], 0.)

    def test_single_class_binary_support_is_visible(self):
        metric = Binary()
        metric.add(torch.zeros(3), torch.zeros(3))
        r = metric.report()
        self.assertEqual(r['classes_present'], 1)
        self.assertIsNone(r['recall'])
        self.assertIsNone(r['F1'])

    def test_repeated_candidates_do_not_multiply_root_class_support(self):
        t, p = fixture()
        t['numeric'][1, 0] = 1.
        panel = Panel()
        panel.add(p, t, ['MOVE', 'MOVE', 'MOVE'])
        r = panel.report()['numeric']['distance']
        self.assertEqual(r['class_supports'][1], 2)
        self.assertEqual(r['root_class_supports'][1], 1)

    def test_endpoint_guard_precedes_corpus_or_model_contact(self):
        with patch('record_consequences.read', return_value={'status': 'NOT_FITTED'}):
            with self.assertRaisesRegex(ValueError, 'all declared TRAIN fits'):
                frozen_contract('linear-mixed')

    def test_counterfactual_joins_ids_and_fact_keys(self):
        left, right = entry(), entry('right')
        order = torch.tensor([1, 0, 2])
        right['candidate_ids'] = [right['candidate_ids'][i] for i in order]
        right['fact_keys'].reverse()
        for key in right['teachers']:
            right['teachers'][key] = right['teachers'][key][order]
        for key in right['prediction']:
            right['prediction'][key] = right['prediction'][key][order]
        right['teachers']['effects'] = right['teachers']['effects'][:, [1, 0]]
        right['prediction']['effects'] = right['prediction']['effects'][:, [1, 0]]
        metric = Counterfactual()
        metric.add(left, right)
        r = metric.report()
        self.assertEqual(r['shared_candidate_identities'], 3)
        for field in r['binary_fields'].values():
            self.assertEqual(field['unchanged_prediction_stability']['mean'], 1.)
            self.assertEqual(field['changed_direction_accuracy']['support'], 0)

    def test_counterfactual_known_distance_change(self):
        left, right = entry(), entry('right')
        right['teachers']['numeric'][0, 0] = 0
        right['prediction']['numeric'][0, 0] = 0
        right['prediction']['distance'][0].fill_(-20)
        right['prediction']['distance'][0, 0] = 20
        metric = Counterfactual()
        metric.add(left, right)
        r = metric.report()['numeric_fields']['distance']
        self.assertEqual(r['regression']['changed_direction_accuracy']['mean'], 1.)
        self.assertEqual(r['classification']['changed_direction_accuracy']['mean'], 1.)

    def test_changed_action_binding_is_not_false_correspondence(self):
        left, right = entry(), entry('right')
        right['actions']['move'] = ('MOVE', 'other arguments')
        metric = Counterfactual()
        metric.add(left, right)
        r = metric.report()
        self.assertEqual(r['shared_ids_with_changed_action_bindings'], 1)
        self.assertEqual(r['shared_candidate_identities'], 2)

    def test_renderer_identity_positive_control(self):
        t, p = fixture()
        metric = Renderer()
        metric.add(p, p, t)
        r = metric.report()
        self.assertEqual(r['candidate_state_cosine']['mean'], 1.)
        self.assertTrue(all(x['mean'] == 0. for x in r['binary_disagreement'].values()))

    def test_replay_requires_threshold_and_classification_parity(self):
        _, p = fixture()
        tolerance = {'absolute': 2e-5, 'relative': 2e-5}
        self.assertEqual(compare_predictions([p], [p], tolerance), 0.)
        q = copy.deepcopy(p)
        p['goal'][0, 0] = -1e-7
        q['goal'][0, 0] = 1e-7
        with self.assertRaisesRegex(ValueError, 'threshold mismatch'):
            compare_predictions([p], [q], tolerance)

    def test_metric_replay_checks_denominators(self):
        tolerance = {'absolute': 2e-5, 'relative': 2e-5}
        compare_metrics({'support': 2, 'MAE': .1}, {'support': 2, 'MAE': .100001}, tolerance)
        with self.assertRaisesRegex(ValueError, 'denominator'):
            compare_metrics({'support': 2}, {'support': 3}, tolerance)


if __name__ == '__main__':
    unittest.main()
