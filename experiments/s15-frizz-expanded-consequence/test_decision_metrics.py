"""Synthetic decision-recorder controls; no corpus or checkpoint contact."""
import unittest
import torch
from decision_metrics import observable_menu, rank_menu, Ranking, DecisionPanel


def target(selected='logged', optimum=None, selected_mask=True, optimal_mask=True):
    return {'selected_action_id': selected, 'selected_action_mask': selected_mask,
            'optimal_action_ids': ['best'] if optimum is None else optimum,
            'optimal_set_mask': optimal_mask}


class DecisionControls(unittest.TestCase):
    def test_unknown_is_retained_not_guessed(self):
        allowed = observable_menu(['CERTAIN_LEGAL', 'CERTAIN_ILLEGAL', 'UNRESOLVED'], [True] * 3)
        self.assertEqual(allowed.tolist(), [True, False, True])

    def test_public_permission_has_same_effect_on_every_path(self):
        allowed = observable_menu(['CERTAIN_LEGAL', 'UNRESOLVED'], [False, True])
        self.assertEqual(allowed.tolist(), [False, True])

    def test_unknown_status_does_not_fallback_to_legal(self):
        with self.assertRaisesRegex(ValueError, 'unknown observable'):
            observable_menu(['MISSPELLED'], [True])

    def test_fixed_ties_use_menu_not_target(self):
        self.assertEqual(rank_menu(torch.ones(3), torch.ones(3, dtype=torch.bool)), [0, 1, 2])

    def test_nonfinite_score_is_an_instrument_failure(self):
        with self.assertRaisesRegex(ValueError, 'nonfinite'):
            rank_menu(torch.tensor([float('nan')]), torch.tensor([False]))

    def test_known_soluble_ranking_and_separate_endpoints(self):
        m = Ranking()
        m.add(torch.tensor([3., 2., 1.]), torch.ones(3, dtype=torch.bool),
              ['best', 'logged', 'other'], target())
        r = m.report()
        self.assertEqual(r['exact_logged_selection']['MRR']['mean'], .5)
        self.assertEqual(r['exact_logged_selection']['top1']['mean'], 0.)
        self.assertEqual(r['optimal_set']['top1']['mean'], 1.)
        self.assertEqual(r['selected_rank_root_supports'], {'2': 1})
        self.assertEqual(r['best_optimal_rank_root_supports'], {'1': 1})

    def test_filtered_selected_is_miss_not_coerced(self):
        m = Ranking()
        m.add(torch.tensor([3., 2.]), torch.tensor([False, True]), ['logged', 'best'], target())
        r = m.report()
        self.assertEqual(r['exact_logged_selection']['MRR']['mean'], 0.)
        self.assertEqual(r['exact_logged_selection']['MRR']['support'], 1)
        self.assertEqual(r['optimal_set']['MRR']['mean'], 1.)

    def test_absent_selected_target_is_unscored(self):
        m = Ranking()
        m.add(torch.tensor([1.]), torch.tensor([True]), ['best'], target())
        r = m.report()
        self.assertEqual(r['exact_logged_selection']['top1']['support'], 0)
        self.assertEqual(r['selected_exclusions']['TARGET_ABSENT_FROM_PUBLIC_MENU'], 1)
        self.assertEqual(r['optimal_set']['top1']['mean'], 1.)

    def test_empty_optimal_is_not_success(self):
        m = Ranking()
        m.add(torch.tensor([1.]), torch.tensor([True]), ['logged'], target(optimum=[]))
        r = m.report()
        self.assertEqual(r['optimal_set']['top1']['support'], 0)
        self.assertEqual(r['optimal_exclusions']['EMPTY_OPTIMAL_SET'], 1)

    def test_absent_optimal_member_is_not_silently_discarded(self):
        m = Ranking()
        m.add(torch.tensor([1.]), torch.tensor([True]), ['logged'], target(optimum=['logged', 'missing']))
        self.assertEqual(m.report()['optimal_exclusions']['TARGET_ABSENT_FROM_PUBLIC_MENU'], 1)

    def test_empty_retained_menu_has_explicit_zero_hits(self):
        m = Ranking()
        m.add(torch.tensor([1.]), torch.tensor([False]), ['logged'], target(optimum=['logged']))
        r = m.report()
        self.assertEqual(r['empty_retained_menus'], 1)
        self.assertEqual(r['exact_logged_selection']['top1']['mean'], 0.)
        self.assertEqual(r['optimal_set']['top1']['mean'], 0.)

    def test_masked_endpoints_are_not_scored(self):
        m = Ranking()
        m.add(torch.tensor([1.]), torch.tensor([True]), ['logged'],
              target(optimum=['logged'], selected_mask=False, optimal_mask=False))
        r = m.report()
        self.assertIsNone(r['exact_logged_selection']['top1']['mean'])
        self.assertIsNone(r['optimal_set']['top1']['mean'])

    def test_gold_type_restriction_is_separate_diagnostic(self):
        p = DecisionPanel()
        p.add(torch.tensor([3., 2., 1.]), torch.ones(3, dtype=torch.bool),
              ['wait', 'logged', 'best'], ['WAIT', 'MOVE', 'MOVE'], target(), 'r', 'f')
        r = p.report()
        self.assertEqual(r['unrestricted']['exact_logged_selection']['top1']['mean'], 0.)
        self.assertEqual(r['gold_selected_type_diagnostic']['exact_logged_selection']['top1']['mean'], 1.)
        self.assertEqual(r['candidate_count_slices']['1-8']['roots'], 1)
        self.assertEqual(r['root_observations'][0]['uniform_exact_reference'], 1. / 3)

    def test_duplicate_menu_identity_aborts(self):
        with self.assertRaisesRegex(ValueError, 'duplicate public'):
            Ranking().add(torch.ones(2), torch.ones(2, dtype=torch.bool), ['best', 'best'], target())


if __name__ == '__main__':
    unittest.main()
