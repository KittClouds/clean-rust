import unittest
from graph_v04 import operator, validate
from test_time_projection import fixture


class NegationEventTests(unittest.TestCase):
    def test_negation_is_not_a_timed_event(self):
        row, graph = fixture()
        graph['operators'][0]['target'] = 'n'
        graph['operators'][0]['proposition_time'] = 'NOT_APPLICABLE'
        graph['operators'].append(operator('n', 'NEGATE', 'g', [row['source_span']],
                                          operator_time='PRESENT', proposition_time='PRESENT'))
        with self.assertRaisesRegex(ValueError, 'NEGATE_EVENT_TIME'): validate(row, graph)
        graph['operators'][-1]['operator_time'] = 'NOT_APPLICABLE'
        validate(row, graph)


if __name__ == '__main__': unittest.main()
