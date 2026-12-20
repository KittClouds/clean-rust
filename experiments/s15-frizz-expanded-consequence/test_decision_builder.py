"""CPU synthetic packing, pairing and stage-firewall controls."""
import unittest
from unittest.mock import patch
import torch
from build_decision_features import pack_to_cpu, combine_features, run_builder
from decision_features import feature_map, decoded_fields


def prediction(offset=0.):
    result = {'state': torch.zeros(2, 4), 'effects': torch.full((2, 2, 4), offset),
              'goal': torch.full((2, 3), offset), 'reach': torch.full((2, 3), offset),
              'numeric': torch.full((2, 3), offset), 'utility': torch.zeros(2)}
    for name, n in (('distance', 9), ('environment_cost', 25), ('policy_cost', 25)):
        result[name] = torch.zeros(2, n)
    return result


class BuilderControls(unittest.TestCase):
    def test_one_transfer_preserves_all_named_shapes_and_float32_bytes(self):
        p = prediction()
        p['effects'] = torch.arange(16).reshape(2, 2, 4).double()
        packed = pack_to_cpu(p)
        self.assertEqual(packed.keys(), p.keys())
        for name in p:
            self.assertEqual(packed[name].shape, p[name].shape)
            self.assertEqual(packed[name].dtype, torch.float32)
            self.assertTrue(torch.equal(packed[name], p[name].float().cpu()))

    def test_noncontiguous_output_is_packed_without_axis_changes(self):
        p = prediction()
        p['state'] = torch.arange(8).reshape(4, 2).transpose(0, 1)
        packed = pack_to_cpu(p)
        self.assertTrue(torch.equal(packed['state'], p['state'].float()))

    def test_nonfinite_prediction_stops_before_generated_chunk(self):
        p = prediction()
        p['goal'][0, 0] = float('nan')
        with self.assertRaisesRegex(ValueError, 'nonfinite'):
            pack_to_cpu(p)

    def test_stage_guard_precedes_spec_cache_and_model_contact(self):
        with patch('build_decision_features.read', return_value={'status': 'NOT_COMPLETE'}) as reader, \
             patch('build_decision_features.load') as loader, \
             patch('build_decision_features.Acquisition') as model:
            with self.assertRaisesRegex(ValueError, 'must finish'):
                run_builder()
            self.assertEqual(reader.call_count, 1)
            loader.assert_not_called()
            model.assert_not_called()

    def test_two_views_and_mean_raw_remain_separate(self):
        view = {'actions': [{'id': 'a', 'type': 'MOVE', 'args': {'subject': 'x'}},
                            {'id': 'b', 'type': 'WAIT', 'args': {}}],
                'goal': {'predicate': 'AT', 'args': ['x']},
                'policy': {'action_costs': {'MOVE': 1., 'WAIT': 2.}}}
        keys = [('AT', 'x'), ('STATE', 'y')]
        vocabulary = {'predicates': ['AT', 'STATE']}
        a, b = prediction(-3.), prediction(1.)
        result = combine_features([a, b], view, keys, vocabulary)
        mean = {name: (a[name] + b[name]) / 2 for name in a}
        expected = feature_map(decoded_fields(mean), keys, view['actions'], view['goal'], [1., 2.], vocabulary)
        self.assertTrue(torch.equal(result['paired_mean_raw'], expected))
        self.assertFalse(torch.equal(result['views'][0], result['views'][1]))
        self.assertFalse(torch.equal(result['paired_mean_raw'], (result['views'][0] + result['views'][1]) / 2))

    def test_single_view_cannot_silently_stand_in_for_pairs(self):
        with self.assertRaisesRegex(ValueError, 'both renderings'):
            combine_features([prediction()], {}, [], {})


if __name__ == '__main__':
    unittest.main()
