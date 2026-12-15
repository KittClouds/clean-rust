from __future__ import annotations

import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'ssa-d05'))

from data_d06 import PROTOCOL, build_final_panels, build_training_specs


class D06DatasetTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        import json
        root = Path('C:/phoenix-target-overgraph/ssa-d05-binding-lesson-20261018-v01')
        cls.d05 = [json.loads(line) for line in (root / 'TRAINING-EXAMPLES.jsonl').read_text(encoding='utf-8').splitlines()]

    def test_nested_support_counts_and_matched_rows(self):
        rows, receipt = build_training_specs(self.d05)
        for support in (8, 32, 64):
            for arm in ('control', 'binding_lesson'):
                selected = [row for row in rows if row['support'] == support and row['arm'] == arm]
                self.assertEqual(len(selected), support * 4)
                self.assertEqual({row['target_class'] for row in selected}, {0, 1})
            self.assertEqual(receipt['levels'][str(support)]['source_examples'], support)

    def test_curricula_differ_only_by_voice_exposure_for_synthetic_sources(self):
        rows, _ = build_training_specs(self.d05)
        for support in (32, 64):
            lesson = [r for r in rows if r['support'] == support and r['arm'] == 'binding_lesson'
                      and r['source_id'].startswith('support')]
            control = [r for r in rows if r['support'] == support and r['arm'] == 'control'
                       and r['source_id'].startswith('support')]
            self.assertEqual(len(lesson), len(control))
            self.assertEqual(sum(r['form'] == 'passive' for r in lesson), 2 * (support - 8))
            self.assertEqual(sum(r['form'] == 'passive' for r in control), 0)

    def test_final_panels_are_separate_and_square_complete(self):
        rows, targets = build_final_panels()
        self.assertEqual((len(rows), len(targets)), (64, 64))
        self.assertEqual({target['stratum'] for target in targets},
                         {'construction_held_out', 'lexical_family_held_out'})
        self.assertTrue(all('TRUSTS' not in row['text'] for row in rows))

    def test_support_increment_is_stipulated_not_adjudicated(self):
        semantics = PROTOCOL['synthetic_frame_families']['semantics']
        self.assertIn('not independently adjudicated', semantics)


if __name__ == '__main__':
    unittest.main()
