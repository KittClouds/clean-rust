from __future__ import annotations

import unittest

from panel_d05lex import PROTOCOL, build_panel, verify_panel


class D05LexPanelTests(unittest.TestCase):
    def test_fixed_panel_has_four_valid_cells_per_square(self):
        rows, targets = build_panel()
        self.assertEqual((len(rows), len(targets)), (32, 32))
        self.assertEqual(len({target['square_id'] for target in targets}), 8)
        verify_panel(rows, targets)

    def test_inputs_do_not_expose_targets_or_grouping(self):
        rows, _ = build_panel()
        forbidden = {'family', 'direction', 'square_id', 'relation', 'target'}
        self.assertTrue(all(forbidden.isdisjoint(row) for row in rows))
        self.assertTrue(all('TRUSTS' not in row['text'] for row in rows))

    def test_voice_preserves_roles_and_reversal_swaps(self):
        _, targets = build_panel()
        grouped = {}
        for target in targets:
            grouped.setdefault(target['square_id'], []).append(target)
        for cells in grouped.values():
            by_key = {(cell['voice'], cell['direction']): cell for cell in cells}
            self.assertEqual(by_key['active', 0]['arguments'], by_key['passive', 0]['arguments'])
            self.assertEqual(by_key['active', 1]['arguments'], by_key['passive', 1]['arguments'])
            self.assertNotEqual(by_key['active', 0]['arguments'], by_key['active', 1]['arguments'])

    def test_protocol_is_explicitly_synthetic_and_unselected(self):
        self.assertIn('not independent linguistic adjudication',
                      PROTOCOL['semantic_contract']['limit'])
        self.assertEqual(PROTOCOL['inference']['selection'], 'None. No model/checkpoint selection or parameter fitting is performed.')


if __name__ == '__main__':
    unittest.main()
