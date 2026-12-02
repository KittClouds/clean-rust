"""Synthetic TRAIN census controls; no corpus/model/scoring contact."""
import copy
import unittest
from unittest.mock import patch
import torch
from decision_train_census import Census, Moments, run_census


def fixture(root='r0', family='f0'):
    row = {'root_id': root, 'family_id': family, 'candidate_ids': ['a', 'b', 'w'],
        'by_run': {'synthetic': {'views': [torch.tensor([[0., 0.], [2., 0.], [4., 0.]]),
                                         torch.tensor([[2., 0.], [4., 0.], [6., 0.]])],
                                'paired_mean_raw': torch.tensor([[1., 0.], [3., 0.], [5., 0.]])}}}
    view = {'actions': [{'id': 'a', 'type': 'MOVE'}, {'id': 'b', 'type': 'MOVE'},
                        {'id': 'w', 'type': 'WAIT'}], 'goal': {'predicate': 'AT', 'args': ['x', 'y']}}
    target = {'root_id': root, 'family_id': family, 'candidate_ids': row['candidate_ids'],
        'public_views': [view, copy.deepcopy(view)], 'teachers': {
            'observable_legality': ['CERTAIN_LEGAL', 'CERTAIN_LEGAL', 'UNRESOLVED'],
            'permission': torch.tensor([True, True, True]),
            'legal_successor_mask': torch.tensor([True, True, False]),
            'numeric_mask': torch.tensor([[True, True, True], [True, False, True], [False, False, False]]),
            'numeric': torch.tensor([[1., 1., 1.], [2., 0., 3.], [0., 0., 0.]]),
            'edge_cost': torch.ones(3)}}
    return row, target


class CensusControls(unittest.TestCase):
    def test_candidate_rich_roots_do_not_dominate_moments(self):
        m = Moments(1)
        m.add(torch.zeros(100, 1))
        m.add(torch.tensor([[10.]]))
        self.assertEqual(m.report()['mean'], [5.])
        self.assertEqual(m.report()['root_view_run_contributions'], 2)

    def test_pair_panels_and_constant_coordinates_remain_distinct(self):
        c = Census(2, ('synthetic',))
        c.add(*fixture())
        panels = c.report()['per_run_panels']['synthetic']
        self.assertEqual([panels[p]['mean'][0] for p in panels], [2., 4., 3.])
        self.assertEqual(panels['view-0']['constant_coordinates'], [1])
        self.assertEqual(c.report()['common_all_run_both_renderings']['mean'], [3., 0.])

    def test_unresolved_retained_but_uncertified_candidate_has_no_order_target(self):
        c = Census(2, ('synthetic',))
        c.add(*fixture())
        counts = c.report()['supports']
        self.assertEqual(counts['retained_public_candidates'], 3)
        self.assertEqual(counts['strict_cost_pairs'], 1)
        self.assertEqual(counts['same_type_strict_cost_pairs'], 1)
        self.assertEqual(counts['WAIT_strict_cost_pairs'], 0)

    def test_null_cost_does_not_turn_into_zero(self):
        c = Census(2, ('synthetic',))
        c.add(*fixture())
        counts = c.report()['supports']
        self.assertEqual(counts['environment_cost_finite_candidates'], 1)
        self.assertEqual(counts['environment_cost_null_available_candidates'], 1)

    def test_candidate_and_root_identity_errors_abort(self):
        c = Census(2, ('synthetic',))
        row, target = fixture()
        c.add(row, target)
        with self.assertRaisesRegex(ValueError, 'duplicate TRAIN root'):
            c.add(row, target)
        row, target = fixture('r1')
        target['candidate_ids'] = ['b', 'a', 'w']
        with self.assertRaisesRegex(ValueError, 'join candidate_ids'):
            c.add(row, target)

    def test_extra_teacher_or_latent_input_is_rejected(self):
        c = Census(2, ('synthetic',))
        row, target = fixture()
        row['selected_action_id'] = 'a'
        with self.assertRaisesRegex(ValueError, 'unexpected feature'):
            c.add(row, target)

    def test_nonfinite_or_wrong_precision_features_abort(self):
        for value in (float('nan'), float('inf')):
            row, target = fixture()
            row['by_run']['synthetic']['views'][0][0, 0] = value
            with self.assertRaisesRegex(ValueError, 'finite contract'):
                Census(2, ('synthetic',)).add(row, target)
        row, target = fixture()
        row['by_run']['synthetic']['views'][0] = row['by_run']['synthetic']['views'][0].double()
        with self.assertRaisesRegex(ValueError, 'Float32'):
            Census(2, ('synthetic',)).add(row, target)

    def test_whole_fixed_run_panel_required(self):
        with self.assertRaisesRegex(ValueError, 'all-six'):
            Census(2, ('synthetic', 'missing')).add(*fixture())

    def test_stage_guard_precedes_all_cache_or_model_contact(self):
        with patch('decision_train_census.read', return_value={'status': 'WAITING'}) as reader, \
             patch('decision_train_census.load') as loader:
            with self.assertRaisesRegex(ValueError, 'complete TRAIN features'):
                run_census()
            self.assertEqual(reader.call_count, 1)
            loader.assert_not_called()


if __name__ == '__main__':
    unittest.main()
