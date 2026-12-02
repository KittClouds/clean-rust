import unittest
import copy
from graph_v03 import current_proposals
from test_amendment import fixture as previous_fixture
from graph_v03 import operator, ref, validate, VERSION
from score_v03 import case


def fixture(kind='ASSERT', proposition_time='PRESENT'):
    row, graph = previous_fixture(kind, proposition_time)
    row['reference_time'] = dict(value='2026-10-11T00:00:00Z', provenance='PUBLIC_INPUT_METADATA')
    graph.update(version=VERSION, reference_time=row['reference_time'], unresolved_identity_links=[])
    validate(row, graph)
    return row, graph


class TimeProjectionTests(unittest.TestCase):
    def test_past_assertion_not_current(self):
        row, graph = fixture(); graph['operators'][0]['operator_time'] = 'PAST'
        self.assertEqual(current_proposals(graph), [])

    def test_unspecified_assertion_time_not_current(self):
        row, graph = fixture(); graph['operators'][0]['operator_time'] = 'UNSPECIFIED'
        self.assertEqual(current_proposals(graph), [])

    def test_present_both_axes_can_propose(self):
        self.assertEqual(len(current_proposals(fixture()[1])), 2)

    def test_future_proposition_not_current(self):
        self.assertEqual(current_proposals(fixture(proposition_time='FUTURE')[1]), [])

    def test_correct_current_fact_plus_report_not_false_promotion(self):
        row, graph = fixture(); graph['operators'].append(operator('report', 'REPORT', 'g', [row['source_span']],
            operator_time='PRESENT', proposition_time='PRESENT', attribution=ref('s')))
        graph['roots'].append('report'); graph['constituents'][0]['root_ids'].append('report')
        validate(row, graph)
        self.assertEqual(case(row, graph, copy.deepcopy(graph))['false_operative_promotions'], 0)


if __name__ == '__main__': unittest.main()
