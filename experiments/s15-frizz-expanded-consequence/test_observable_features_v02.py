"""Synthetic byte/metadata parity; no model or corpus contact."""
import copy
import unittest
from unittest.mock import patch
import torch
from data import observable_features as reference
from observable_features_v02 import observable_features as gathered
from spans import WORLD_FIELDS


def fixture():
    torch.manual_seed(0)
    view = {'bindings': [{'id': 'agent'}, {'id': 'room'}],
            'actions': [{'id': 'move', 'type': 'MOVE', 'args': {'source': 'unbound', 'subject': 'agent'}},
                        {'id': 'wait', 'type': 'WAIT', 'args': {}}]}
    cached = {'entity': torch.randn(2, 1024), 'candidate': torch.randn(2, 1024).half(),
              'world': torch.randn(1, 1024).half(), 'world_types': [WORLD_FIELDS[0]],
              'goal': torch.randn(1024).half(), 'global': torch.randn(1024).half()}
    vocab = {'predicates': ['AT'], 'action_types': ['MOVE', 'WAIT'], 'argument_roles': ['subject', 'source']}
    return view, cached, vocab


def compare(view, cached, vocabulary, keys):
    with patch('data.effect_universe', return_value=keys), \
         patch('observable_features_v02.effect_universe', return_value=keys):
        old, new = reference(view, cached, vocabulary), gathered(view, cached, vocabulary)
    if old.keys() != new.keys():
        raise AssertionError('feature schema')
    for name in old:
        if isinstance(old[name], torch.Tensor):
            if old[name].dtype != new[name].dtype or not torch.equal(old[name], new[name]):
                raise AssertionError('feature byte parity ' + name)
        elif old[name] != new[name]:
            raise AssertionError('feature metadata parity ' + name)
    return new


class GatherControls(unittest.TestCase):
    def test_half_cast_unknown_arguments_and_absent_fact_entities(self):
        v, c, vocabulary = fixture()
        compare(v, c, vocabulary, [('AT', 'agent', 'room'), ('UNKNOWN', 'unbound')])

    def test_empty_fact_universe_keeps_zero_by_four_shape(self):
        v, c, vocabulary = fixture()
        result = compare(v, c, vocabulary, [])
        self.assertEqual(result['fact_entity'].shape, (0, 4, 1024))

    def test_no_candidates_matches_reference(self):
        v, c, vocabulary = fixture()
        v['actions'] = []
        c['candidate'] = c['candidate'][:0]
        compare(v, c, vocabulary, [('AT', 'agent', 'room')])

    def test_no_entity_bindings_are_all_zero_not_truth_fallback(self):
        v, c, vocabulary = fixture()
        v['bindings'] = []
        c['entity'] = c['entity'][:0]
        result = compare(v, c, vocabulary, [('AT', 'agent', 'room')])
        self.assertFalse(result['fact_entity'].any())
        self.assertFalse(result['argument'].any())

    def test_unknown_types_and_roles_keep_unk_zero(self):
        v, c, vocabulary = fixture()
        v['actions'][0]['type'] = 'NEW_TYPE'
        v['actions'][0]['args'] = {'new_role': 'agent'}
        result = compare(v, c, vocabulary, [('AT', 'agent', 'room')])
        self.assertEqual(result['action_type'][0], 0)
        self.assertEqual(result['argument_role'][0, 0], 0)

    def test_binding_order_is_not_replaced_by_id_sorting(self):
        v, c, vocabulary = fixture()
        v['bindings'].reverse()
        c['entity'] = c['entity'].flip(0)
        compare(v, c, vocabulary, [('AT', 'agent', 'room')])

    def test_input_cache_remains_unchanged(self):
        v, c, vocabulary = fixture()
        old = copy.deepcopy(c)
        compare(v, c, vocabulary, [('AT', 'agent', 'room')])
        for name in c:
            if isinstance(c[name], torch.Tensor):
                self.assertTrue(torch.equal(c[name], old[name]))

    def test_oversized_arity_aborts_both_implementations(self):
        v, c, vocabulary = fixture()
        for function in (reference, gathered):
            module = 'data' if function is reference else 'observable_features_v02'
            with patch(module + '.effect_universe', return_value=[('AT', 'a', 'b', 'c', 'd', 'e')]):
                with self.assertRaisesRegex(ValueError, 'unqualified fact arity'):
                    function(v, c, vocabulary)


if __name__ == '__main__':
    unittest.main()
