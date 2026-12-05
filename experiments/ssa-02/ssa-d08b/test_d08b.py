from __future__ import annotations

import json
import inspect
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SSA = HERE.parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(SSA))
sys.path.insert(0, str(SSA / 'ssa-d05'))

from panel_d08b import NEW_FRAMES, _render, verify_frame_disjointness
from d08b_features import (FEATURE_WIDTH, featurize, role_neutral_pair,
                           predicate_anchored_pair, role_neutral_margin,
                           assert_no_target_fields)


class D08BTests(unittest.TestCase):
    def test_new_frames_disjoint_from_d07_template_strings(self):
        protocol = json.loads((SSA / 'ssa-d07' / 'PROTOCOL-v01.json').read_text())
        verify_frame_disjointness(protocol)
        old = {frame[voice].casefold().strip()
               for part in ('training', 'heldout')
               for frame in protocol['frames'][part]
               for voice in ('active', 'passive')}
        self.assertTrue(all(frame[voice].casefold().strip() not in old
                            for frame in NEW_FRAMES
                            for voice in ('active', 'passive')))

    def test_gold_spans_are_only_surface_intervals(self):
        frame = NEW_FRAMES[1]
        text, spans = _render(frame['active'], 'trusts', ('Kavi', 'Neris'), 0, 'trusts')
        a, b = spans['entity_spans']['e0'][0]
        self.assertEqual(text[a:b], 'Kavi')
        a, b = spans['entity_spans']['e1'][0]
        self.assertEqual(text[a:b], 'Neris')
        a, b = spans['predicate_span']
        self.assertEqual(text[a:b].casefold(), 'trusts')
        self.assertEqual(set(spans), {'predicate_span', 'entity_spans'})

    def test_target_metadata_rejected_at_feature_boundary(self):
        row = {'id': 'r', 'text': 'Kavi trusts Neris.', 'source_span': [0, 18],
               'reference_time': {'value': '2026-10-18T00:00:00Z',
                                  'provenance': 'PUBLIC_INPUT_METADATA'},
               'entities': [{'id': 'e0', 'name': 'Kavi', 'type': 'agent', 'aliases': []},
                            {'id': 'e1', 'name': 'Neris', 'type': 'agent', 'aliases': []}],
               'completeness': {}}
        span = {'id': 'r', 'predicate_span': [5, 11],
                'entity_spans': {'e0': [[0, 4]], 'e1': [[12, 17]]}}
        assert_no_target_fields(row, span)
        bad = dict(span, direction=0)
        with self.assertRaisesRegex(ValueError, 'TARGET_FIELD_IN_FEATURE_INPUT'):
            assert_no_target_fields(row, bad)

    def test_role_neutral_predicate_terms_cancel_and_anchor_is_distinct(self):
        p = [0.2, -0.4, 0.7]
        a = [1.0, 2.0, 3.0]
        b = [-2.0, 0.5, 4.0]
        neutral_ab, neutral_ba = role_neutral_pair(p, a, b)
        neutral_ba2, neutral_ab2 = role_neutral_pair(p, b, a)
        self.assertEqual(neutral_ab, neutral_ab2)
        self.assertEqual(neutral_ba, neutral_ba2)
        self.assertEqual(role_neutral_margin(p, a, b), role_neutral_margin(p, b, a))
        anchored_ab, anchored_ba = predicate_anchored_pair(p, a, b)
        anchored_ba2, anchored_ab2 = predicate_anchored_pair(p, b, a)
        self.assertEqual(anchored_ab, anchored_ab2)
        self.assertEqual(anchored_ba, anchored_ba2)
        self.assertNotEqual(anchored_ab, neutral_ab)
        self.assertEqual(len(anchored_ab), len(p) * 5)
        self.assertEqual(sum(role_neutral_margin(p, a, b)), 0.0)
        anchored_tail_delta = sum(anchored_ab[-len(p):][i] -
                                  anchored_ba[-len(p):][i] for i in range(len(p)))
        self.assertNotEqual(anchored_tail_delta, 0.0)
        self.assertNotIn('target', inspect.signature(featurize).parameters)


if __name__ == '__main__':
    unittest.main()
