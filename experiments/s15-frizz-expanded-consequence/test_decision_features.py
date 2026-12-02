"""Synthetic feature/substitution controls; never reads TRAIN/DEV/evaluation."""
import copy
import unittest
import torch
from decision_features import decoded_fields, substitute, feature_map, layout, ablate_normalized


def fixture():
    prediction = {'effects': torch.arange(24, dtype=torch.float32).reshape(2, 3, 4) / 10 - 1,
                  'goal': torch.zeros(2, 3), 'reach': torch.zeros(2, 3),
                  'numeric': torch.tensor([[.25, .5, .75], [.5, .6, .7]])}
    for name, n in (('distance', 9), ('environment_cost', 25), ('policy_cost', 25)):
        prediction[name] = torch.zeros(2, n)
    fields = decoded_fields(prediction)
    teacher = {'legal_successor_mask': torch.tensor([True, False]),
               'effects': torch.ones(2, 3, 4), 'goal': torch.ones(2, 3),
               'reach': torch.tensor([[0., 1., 0.], [float('nan')] * 3]),
               'numeric': torch.tensor([[3., 6., 0.], [float('nan')] * 3]),
               'numeric_mask': torch.tensor([[True, True, False], [False] * 3])}
    keys = [('AT', 'agent', 'room'), ('STATE', 'door'), ('AT', 'other', 'elsewhere')]
    actions = [{'id': 'a', 'args': {'subject': 'agent'}}, {'id': 'b', 'args': {'object': 'other'}}]
    goal = {'predicate': 'AT', 'args': ['agent', 'room']}
    return fields, teacher, keys, actions, goal, {'predicates': ['AT', 'STATE']}


def map_fixture(fields=None):
    f, _, keys, actions, goal, vocabulary = fixture()
    return feature_map(f if fields is None else fields, keys, actions, goal, [1., 2.], vocabulary)


class FeatureControls(unittest.TestCase):
    def test_layout_names_and_groups_match(self):
        fields, _, keys, actions, goal, vocabulary = fixture()
        x = feature_map(fields, keys, actions, goal, [1., 2.], vocabulary)
        names, groups = layout(vocabulary)
        self.assertEqual(x.shape, (2, len(names)))
        self.assertEqual(groups['effects'], (0, 36))
        self.assertEqual(groups['public_edge_cost'], (48, 49))

    def test_learned_path_needs_no_teacher(self):
        fields, _, *_ = fixture()
        old = {k: v.clone() for k, v in fields.items()}
        result, info = substitute(fields, None, 'all_learned')
        self.assertFalse(info['oracle'])
        for name in fields:
            self.assertTrue(torch.equal(old[name], result[name]))

    def test_gold_effects_only_touch_available_effects(self):
        fields, teacher, *_ = fixture()
        result, _ = substitute(fields, teacher, 'gold_effects')
        self.assertTrue(torch.equal(result['effects'][0], teacher['effects'][0]))
        self.assertTrue(torch.equal(result['effects'][1], fields['effects'][1]))
        for name in ('goal', 'reach', 'numeric', 'ordinal'):
            self.assertTrue(torch.equal(result[name], fields[name]))

    def test_null_policy_cost_is_not_numeric_zero(self):
        fields, teacher, *_ = fixture()
        result, info = substitute(fields, teacher, 'gold_distance_cost')
        self.assertEqual(result['numeric'][0, 0], 3. / 8)
        self.assertEqual(result['ordinal'][0, 1], 6. / 24)
        self.assertEqual(result['numeric'][0, 2], fields['numeric'][0, 2])
        self.assertEqual(result['ordinal'][0, 2], fields['ordinal'][0, 2])
        self.assertEqual(result['reach'][0, 1], 1.)
        self.assertEqual(info['null_numeric_replacements'], [0, 0, 1])
        self.assertTrue(torch.equal(result['reach'][1], fields['reach'][1]))

    def test_no_available_teacher_does_not_impute_zero(self):
        fields, teacher, *_ = fixture()
        teacher['legal_successor_mask'].zero_()
        result, info = substitute(fields, teacher, 'all_gold_consequence')
        self.assertEqual(info['replaced_successor_candidates'], 0)
        for name in fields:
            self.assertTrue(torch.equal(result[name], fields[name]))

    def test_oracle_does_not_mutate_frozen_outputs(self):
        fields, teacher, *_ = fixture()
        old = copy.deepcopy(fields)
        substitute(fields, teacher, 'all_gold_consequence')
        for name in fields:
            self.assertTrue(torch.equal(fields[name], old[name]))

    def test_fact_permutation_preserves_semantic_pooling(self):
        fields, _, keys, actions, goal, vocabulary = fixture()
        old = feature_map(fields, keys, actions, goal, [1., 2.], vocabulary)
        order = [2, 0, 1]
        fields['effects'] = fields['effects'][:, order]
        new = feature_map(fields, [keys[i] for i in order], actions, goal, [1., 2.], vocabulary)
        self.assertTrue(torch.allclose(old, new, atol=1e-7, rtol=1e-7))

    def test_candidate_permutation_preserves_named_features(self):
        fields, _, keys, actions, goal, vocabulary = fixture()
        old = feature_map(fields, keys, actions, goal, [1., 2.], vocabulary)
        fields = {k: v.flip(0) for k, v in fields.items()}
        new = feature_map(fields, keys, actions[::-1], goal, [2., 1.], vocabulary)
        self.assertTrue(torch.equal(new, old.flip(0)))

    def test_goal_and_candidate_identity_have_distinct_pooling(self):
        x = map_fixture()
        # First effect channel, observable goal exact fact at index 0.
        fields, *_ = fixture()
        self.assertEqual(x[0, 2], fields['effects'][0, 0, 0])
        self.assertEqual(x[1, 2], fields['effects'][1, 0, 0])
        self.assertEqual(x[1, 5], fields['effects'][1, 2, 0])

    def test_unseen_predicate_goes_to_fixed_unk_column(self):
        fields, _, keys, actions, goal, vocabulary = fixture()
        keys[2] = ('UNSEEN', 'other', 'elsewhere')
        x = feature_map(fields, keys, actions, goal, [1., 2.], vocabulary)
        self.assertEqual(x[0, 6], fields['effects'][0, 2, 0])
        self.assertEqual(x.shape[-1], len(layout(vocabulary)[0]))

    def test_ablation_replaces_only_named_learned_group(self):
        x = map_fixture()
        _, groups = layout({'predicates': ['AT', 'STATE']})
        for name in ('effects', 'goal_progress', 'distance', 'cost', 'dead_end'):
            changed = ablate_normalized(x, {'predicates': ['AT', 'STATE']}, name)
            start, stop = groups[name]
            self.assertTrue(torch.equal(changed[:, :start], x[:, :start]))
            self.assertTrue(torch.equal(changed[:, stop:], x[:, stop:]))
            self.assertTrue(torch.equal(changed[:, start:stop], torch.zeros_like(x[:, start:stop])))
            self.assertTrue(torch.equal(changed[:, -1], x[:, -1]))

    def test_no_unknown_abi_fallback(self):
        fields, *_ = fixture()
        with self.assertRaisesRegex(ValueError, 'undeclared oracle'):
            substitute(fields, None, 'best_posthoc')
        with self.assertRaisesRegex(ValueError, 'undeclared reverse'):
            ablate_normalized(map_fixture(), {'predicates': ['AT', 'STATE']}, 'world')

    def test_nonfinite_oracle_field_stops_instrument(self):
        fields, teacher, *_ = fixture()
        teacher['effects'][0, 0, 0] = float('nan')
        result, _ = substitute(fields, teacher, 'gold_effects')
        with self.assertRaisesRegex(ValueError, 'nonfinite'):
            map_fixture(result)


if __name__ == '__main__':
    unittest.main()
