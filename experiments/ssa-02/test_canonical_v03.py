import copy
import unittest
from graph_v03 import operator, ref, validate, current_proposals
from pairs_v03 import pair, families
from score_v03 import case
from test_time_projection import fixture


class CanonicalTests(unittest.TestCase):
    def test_reference_time_required(self):
        row, graph = fixture(); del row['reference_time']
        with self.assertRaisesRegex(ValueError, 'REFERENCE_TIME'): validate(row, graph)

    def test_historical_operator_removed(self):
        row, graph = fixture(); graph['operators'][0]['type'] = 'HISTORICAL'
        with self.assertRaisesRegex(ValueError, 'HISTORICAL'): validate(row, graph)

    def test_present_report_past_content_one_assignment(self):
        row, graph = fixture('REPORT', 'PAST')
        self.assertEqual(current_proposals(validate(row, graph)), [])

    def test_nested_wrapper_time_assignment_rejected(self):
        row, graph = fixture(); span = row['source_span']
        graph['operators'].append(operator('n', 'NEGATE', 'g', [span], operator_time='NOT_APPLICABLE', proposition_time='PRESENT'))
        graph['operators'][0]['target'] = 'n'
        with self.assertRaisesRegex(ValueError, 'OUTER_WRAPPER_TIME'): validate(row, graph)
        graph['operators'][0]['proposition_time'] = 'NOT_APPLICABLE'
        self.assertEqual(current_proposals(validate(row, graph)), []) # NOT(AND) is not distributed.

    def test_direct_negative_current_proposal(self):
        row, graph = fixture(); graph['contents'] = graph['contents'][:1]; graph['groups'] = []
        graph['operators'][0]['proposition_time'] = 'NOT_APPLICABLE'; graph['operators'][0]['target'] = 'n'
        graph['operators'].append(operator('n', 'NEGATE', 'p', [row['source_span']], operator_time='NOT_APPLICABLE', proposition_time='PRESENT'))
        result = current_proposals(validate(row, graph))
        self.assertEqual(result[0]['polarity'], 'NEGATIVE')

    def test_unresolved_identity_specific_link(self):
        row, graph = fixture('REPORT'); graph['operators'][0]['attribution'] = ref(status='UNRESOLVED')
        graph['constituents'].append(dict(id='u', span=row['source_span'], root_ids=[], status='UNRESOLVED', reason='UNRESOLVED_REFERENCE'))
        graph['acquisition_status'] = 'UNRESOLVED'
        with self.assertRaisesRegex(ValueError, 'UNLINKED'): validate(row, graph)
        graph['unresolved_identity_links'] = [dict(operator_id='o', reference_field='attribution', span=row['source_span'], constituent_id='u')]
        validate(row, graph)
        graph['unresolved_identity_links'][0]['constituent_id'] = 'c'
        with self.assertRaisesRegex(ValueError, 'IDENTITY_LINK_REASON'): validate(row, graph)

    def test_pair_wrong_identical_not_success(self):
        row, a = fixture('REPORT'); b = fixture()[1]
        ids = {e['id']: e['id'] for e in row['entities']}
        result = pair([row, row], [a, b], [b, b], ids)
        self.assertFalse(result['pair_exact']); self.assertFalse(result['semantic_delta_exact'])

    def test_pair_correct_source_scope_change(self):
        row, a = fixture('REPORT'); b = copy.deepcopy(a)
        b['operators'][0]['endorsement'] = dict(status='ENDORSED', by=ref('e'))
        validate(row, b)
        ids = {e['id']: e['id'] for e in row['entities']}
        self.assertTrue(pair([row, row], [a, b], [a, b], ids)['pair_exact'])

    def test_families_not_paraphrase_rows(self):
        row, graph = fixture(); row['family'] = 'one'
        result = families([row, row], [case(row, graph, graph), case(row, graph, graph)])
        self.assertEqual(result['families'], 1); self.assertEqual(result['all_member_graph_exact_families'], 1)


if __name__ == '__main__': unittest.main()
