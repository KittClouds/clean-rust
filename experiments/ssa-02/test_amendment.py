import copy
import unittest
from graph_v02 import assemble, operator, ref, signatures, current_proposals, validate
from score_v02 import case


def fixture(kind='ASSERT', proposition_time='PRESENT'):
    text = 'Inspector says Nia consented and Devon is verified.'
    row = dict(id='amended', text=text, source_span=[101, 101+len(text)], entities=[
        dict(id='a', type='agent', name='Nia'), dict(id='b', type='agent', name='Devon'),
        dict(id='s', type='agent', name='Inspector'), dict(id='e', type='agent', name='Reviewer'),
        dict(id='r', type='record', name='Record'), dict(id='scope', type='evidence_scope', name='Inspection')])
    span = [101, 101+len(text)]
    contents = [dict(id='p', relation='CONSENT', arguments={'agent': 'a'}, value=None, evidence_intervals=[span]),
                dict(id='q', relation='IDENTITY_VERIFIED', arguments={'agent': 'b'}, value=None, evidence_intervals=[span])]
    group = dict(id='g', type='AND', members=['p', 'q'], evidence_intervals=[span])
    kwargs = dict(attribution=ref('s')) if kind in ('REPORT', 'QUOTE') else dict(holder=ref('a')) if kind == 'UNCERTAIN' else dict(record=ref('r')) if kind in ('EXPLICIT_UNKNOWN', 'NOT_STATED') else dict(evidence_scope=ref('scope')) if kind == 'INSUFFICIENT_EVIDENCE' else {}
    op = operator('o', kind, 'g', [span], operator_time='PRESENT', proposition_time=proposition_time, **kwargs)
    constituent = dict(id='c', span=span, root_ids=['o'], status='ACCOUNTED', reason=None)
    return row, assemble(row, contents, [op], ['o'], [constituent], [group])


class AmendmentTests(unittest.TestCase):
    def test_report_whole_vs_report_one(self):
        row, whole = fixture('REPORT'); one = copy.deepcopy(whole)
        one['operators'][0]['target'] = 'p'; one['groups'][0]['members'] = ['o', 'q']; one['roots'] = ['g']; one['constituents'][0]['root_ids'] = ['g']
        self.assertNotEqual(signatures(whole), signatures(validate(row, one)))
        self.assertFalse(case(row, whole, one)['meaning_exact'])

    def test_negated_conjunction_not_distributed(self):
        self.assertEqual(current_proposals(fixture('NEGATE')[1]), [])
        row, graph = fixture(); graph['operators'].append(operator('n', 'NEGATE', 'g', graph['operators'][0]['evidence_intervals']))
        graph['operators'][0]['target'] = 'n'
        self.assertEqual(current_proposals(validate(row, graph)), [])

    def test_conjunction_member_order_not_semantic(self):
        row, graph = fixture(); other = copy.deepcopy(graph); other['groups'][0]['members'].reverse()
        self.assertTrue(case(row, graph, validate(row, other))['graph_exact'])

    def test_source_endorser_authority_distinct(self):
        row, graph = fixture('REPORT'); other = copy.deepcopy(graph)
        other['operators'][0]['endorsement'] = dict(status='ENDORSED', by=ref('e'))
        other['operators'][0]['source_authority'] = dict(status='EXPLICITLY_AUTHORIZED', by=ref('r'))
        validate(row, other)
        self.assertNotEqual(signatures(graph), signatures(other)); self.assertEqual(current_proposals(other), [])

    def test_source_identity_states_distinct(self):
        row, graph = fixture('REPORT'); values = []
        for status in ('KNOWN', 'UNKNOWN', 'ANONYMOUS'):
            other = copy.deepcopy(graph); other['operators'][0]['attribution'] = ref('s') if status == 'KNOWN' else ref(status=status)
            values.append(str(signatures(validate(row, other))))
        self.assertEqual(len(set(values)), 3)

    def test_unresolved_attribution_visible(self):
        row, graph = fixture('REPORT'); graph['operators'][0]['attribution'] = ref(status='UNRESOLVED')
        with self.assertRaisesRegex(ValueError, 'UNRESOLVED_IDENTITY'):
            validate(row, graph)
        graph['constituents'].append(dict(id='u', span=row['source_span'], root_ids=[], status='UNRESOLVED', reason='UNRESOLVED_REFERENCE'))
        graph['acquisition_status'] = 'UNRESOLVED'; validate(row, graph)

    def test_present_report_past_proposition(self):
        row, past = fixture('REPORT', 'PAST'); present = fixture('REPORT', 'PRESENT')[1]
        self.assertNotEqual(signatures(past), signatures(present)); self.assertEqual(current_proposals(past), [])

    def test_epistemic_scopes(self):
        values = []
        for kind in ('UNCERTAIN', 'EXPLICIT_UNKNOWN', 'NOT_STATED', 'INSUFFICIENT_EVIDENCE'):
            row, graph = fixture(kind); values.append(str(signatures(graph)))
            self.assertEqual(current_proposals(graph), [])
            graph['operators'][0]['epistemic'] = dict(holder=ref(), record=ref(), evidence_scope=ref())
            with self.assertRaisesRegex(ValueError, 'KNOWLEDGE_SCOPE'):
                validate(row, graph)
        self.assertEqual(len(set(values)), 4)

    def test_registered_nonbank_and_unregistered(self):
        row, graph = fixture(); graph['contents'][0].update(relation='ADVISES', arguments=dict(agent='a', recipient='b'))
        validate(row, graph)
        graph['contents'][0]['relation'] = 'TELEPORTS'
        with self.assertRaisesRegex(ValueError, 'UNREGISTERED_RELATION'):
            validate(row, graph)

    def test_all_node_evidence_stays_in_scope(self):
        row, graph = fixture(); original_end = row['source_span'][1]; row['text'] += ' Unknown material.'; row['source_span'][1] += 18
        graph['constituents'].append(dict(id='u', span=[original_end, row['source_span'][1]], root_ids=[], status='UNRESOLVED', reason='NOT_ACQUIRED'))
        graph['acquisition_status'] = 'UNRESOLVED'; graph['contents'][0]['evidence_intervals'] = [[original_end+1, original_end+8]]
        with self.assertRaisesRegex(ValueError, 'EVIDENCE_OUTSIDE'):
            validate(row, graph)

    def test_cycle_through_group(self):
        row, graph = fixture(); graph['groups'][0]['members'][0] = 'o'
        with self.assertRaisesRegex(ValueError, 'CYCLE'):
            validate(row, graph)


if __name__ == '__main__': unittest.main()
