"""Primary-endpoint and positional-control unit tests for SSA-D05."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from panel_d05 import build_panel
from run_d05 import _metrics_for_control, _score_metrics


class MetricTests(unittest.TestCase):
    def test_perfect_square_scores_primary_endpoint(self) -> None:
        rows, targets = build_panel()
        square = targets[:4]
        predictions = [dict(id=target['id'], predicted={'arguments': target['arguments']})
                       for target in square]
        scores = _score_metrics(predictions, square)
        self.assertEqual(scores['row_exact'], 4)
        self.assertEqual(scores['active_passive_same_roles_exact'], 2)
        self.assertEqual(scores['reversal_pair_exact'], 2)
        self.assertEqual(scores['complete_squares_exact'], 1)

    def test_single_wrong_cell_breaks_only_its_square(self) -> None:
        rows, targets = build_panel()
        square = targets[:4]
        predictions = [dict(id=target['id'], predicted={'arguments': target['arguments']})
                       for target in square]
        predictions[0]['predicted']['arguments'] = {'agent': 'agent-b', 'recipient': 'agent-a'}
        scores = _score_metrics(predictions, square)
        self.assertEqual(scores['row_exact'], 3)
        self.assertEqual(scores['complete_squares_exact'], 0)
        self.assertEqual(scores['active_passive_same_roles_exact'], 1)

    def test_first_and_last_mention_are_explicit_position_controls(self) -> None:
        rows, targets = build_panel()
        first = _metrics_for_control(rows, targets, 'first_mention')
        last = _metrics_for_control(rows, targets, 'last_mention')
        self.assertEqual(first['support'], 128)
        self.assertEqual(last['support'], 128)
        self.assertEqual(first['row_exact'] + last['row_exact'], 128)
        self.assertEqual(first['complete_squares_exact'], 0)
        self.assertEqual(last['complete_squares_exact'], 0)


if __name__ == '__main__':
    unittest.main()
