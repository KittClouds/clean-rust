import sys
import unittest
from pathlib import Path

import torch

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
from graph_v04 import validate
from panel_d04 import (FRAMES, NAME_PAIRS, build_panel, equivalence_groups,
                       protocol_frames, reversal_groups, square_groups)
from readouts_d04 import _marked_pair_text, _pair_feature


class D04PanelTests(unittest.TestCase):
    def test_fixed_panel_cardinality_and_grid(self):
        rows, refs = build_panel()
        self.assertEqual((len(rows), len(refs)), (128, 128))
        self.assertEqual(len(square_groups(rows)), 32)
        self.assertEqual(len(reversal_groups(rows)), 64)
        self.assertEqual(len(equivalence_groups(rows)), 64)
        self.assertEqual(len({row['id'] for row in rows}), 128)
        self.assertEqual(len(FRAMES), 8)
        self.assertEqual(len(NAME_PAIRS), 8)

    def test_frozen_protocol_matches_executable_panel(self):
        import json
        protocol = json.loads((HERE / 'PROTOCOL-v03.json').read_text(encoding='utf-8'))
        self.assertEqual(protocol['panel']['frames_fixed'], protocol_frames())
        self.assertEqual(protocol['panel']['name_pairs_fixed'], [list(pair) for pair in NAME_PAIRS])

    def test_commuting_square_semantics_and_role_reversal(self):
        rows, refs = build_panel()
        for group in square_groups(rows):
            cells = [group[k] for k in ('active_forward', 'active_reverse',
                                        'passive_forward', 'passive_reverse')]
            assertions = [refs[i]['operators'][0] for i in cells]
            self.assertTrue(all(op['type'] == 'ASSERT' for op in assertions))
            self.assertTrue(all(op['operator_time'] == 'PRESENT' and
                                op['proposition_time'] == 'PRESENT' for op in assertions))
            args = [refs[i]['contents'][0]['arguments'] for i in cells]
            self.assertEqual(args[0], args[2])
            self.assertEqual(args[1], args[3])
            self.assertEqual(args[0]['agent'], args[1]['recipient'])
            self.assertEqual(args[0]['recipient'], args[1]['agent'])
            self.assertTrue(all(refs[i]['contents'][0]['relation'] == 'TRUSTS' for i in cells))

    def test_public_rows_validate_without_diagnostic_sidecars(self):
        rows, refs = build_panel()
        for row, graph in zip(rows, refs):
            public = dict(row)
            public.pop('family')
            public.pop('d04')
            validate(public, graph)

    def test_active_passive_pairs_and_ids_are_consistent(self):
        rows, _ = build_panel()
        for group in equivalence_groups(rows):
            a, p = rows[group['active_index']], rows[group['passive_index']]
            self.assertEqual(a['d04']['direction'], p['d04']['direction'])
            self.assertNotEqual(a['text'], p['text'])
            self.assertEqual(a['d04']['construction_family'], p['d04']['construction_family'])

    def test_surface_control_marks_roles_not_names(self):
        rows, _ = build_panel()
        row = rows[0]
        forward = _marked_pair_text(row, 0, 1)
        reverse = _marked_pair_text(row, 1, 0)
        self.assertNotEqual(forward, reverse)
        self.assertIn('<agent_candidate>', forward)
        self.assertIn('<recipient_candidate>', forward)
        self.assertNotIn('avenor', forward)
        self.assertNotIn('belqis', forward)

    def test_joint_pair_feature_is_order_sensitive_and_fixed_width(self):
        sample = dict(row={'entities': [dict(id='a', type='agent'), dict(id='b', type='agent')]},
            record={'mentions': [[0], [1]]},
            hidden=torch.arange(2*1024, dtype=torch.float32).reshape(2, 1024),
            local_full=torch.arange(2*192, dtype=torch.float32).reshape(2, 192),
            raw=torch.arange(1024, dtype=torch.float32),
            local=torch.arange(192, dtype=torch.float32),
            node=torch.arange(192, dtype=torch.float32))
        dim = 64
        context = torch.eye(dim, dtype=torch.float64)
        entity = torch.eye(1024, dtype=torch.float64)[:, :dim].contiguous()
        ab = _pair_feature(sample, 0, 1, 'entity_pair', dim, context, entity)
        ba = _pair_feature(sample, 1, 0, 'entity_pair', dim, context, entity)
        self.assertEqual(ab.numel(), 5*dim)
        self.assertFalse(torch.equal(ab, ba))


if __name__ == '__main__':
    unittest.main()
