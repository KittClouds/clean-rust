import copy
import unittest
from graph import assemble, current_proposals, signatures, validate


def fixture(chain=('ASSERT',), text='Nia consented.', base=0):
    row = dict(id='test', text=text, source_span=[base, base+len(text)], entities=[
        dict(id='a', name='Nia', type='agent'), dict(id='s', name='Inspector', type='agent')])
    span = [base, base+len(text)]
    contents = [dict(id='p', relation='CONSENT', arguments=dict(agent='a'), value=None, evidence_intervals=[span])]
    target = 'p'; operators = []
    for index, kind in reversed(list(enumerate(chain))):
        node_id = 'o'+str(index)
        operators.append(dict(id=node_id, type=kind, target=target, source='s' if kind == 'REPORT' else None,
                              time='PRESENT', endorsement='UNSPECIFIED', evidence_intervals=[span]))
        target = node_id
    constituent = dict(id='c', span=span, root_ids=[target], status='ACCOUNTED', reason=None)
    return row, assemble(row, contents, operators, [target], [constituent])


class GraphTests(unittest.TestCase):
    def test_current(self):
        self.assertEqual(current_proposals(fixture()[1])[0]['polarity'], 'POSITIVE')

    def test_inner_negation(self):
        self.assertEqual(current_proposals(fixture(('ASSERT', 'NEGATE'))[1])[0]['polarity'], 'NEGATIVE')

    def test_report_denial_scope(self):
        a = fixture(('REPORT', 'NEGATE'))[1]; b = fixture(('ASSERT', 'NEGATE', 'REPORT'))[1]
        self.assertNotEqual(signatures(a), signatures(b))
        self.assertEqual(current_proposals(a), []); self.assertEqual(current_proposals(b), [])

    def test_noncurrent_never_promoted(self):
        for kind in ('REPORT', 'QUOTE', 'HISTORICAL', 'GOAL', 'HYPOTHETICAL', 'UNCERTAIN', 'NOT_STATED', 'INSUFFICIENT_EVIDENCE'):
            self.assertEqual(current_proposals(fixture(('ASSERT', kind))[1]), [])

    def test_epistemic_distinct(self):
        values = [signatures(fixture((kind,))[1]) for kind in ('UNCERTAIN', 'NOT_STATED', 'INSUFFICIENT_EVIDENCE')]
        self.assertEqual(len({str(v) for v in values}), 3)

    def test_unicode_offsets(self):
        row, graph = fixture(text='Nía 🦊 consented.', base=77)
        self.assertEqual(validate(row, graph), graph)

    def test_cycle(self):
        row, graph = fixture(); graph['operators'][0]['target'] = graph['operators'][0]['id']
        with self.assertRaisesRegex(ValueError, 'CYCLE'):
            validate(row, graph)

    def test_orphan(self):
        row, graph = fixture(); graph['contents'].append(dict(graph['contents'][0], id='unused'))
        with self.assertRaisesRegex(ValueError, 'ORPHAN'):
            validate(row, graph)

    def test_unknown_material_cannot_disappear(self):
        row, graph = fixture(); row['text'] += ' Also unspecified.'; row['source_span'][1] = len(row['text'])
        with self.assertRaisesRegex(ValueError, 'SILENT_OMISSION'):
            validate(row, graph)

    def test_dangling(self):
        row, graph = fixture(); graph['operators'][0]['target'] = 'missing'
        with self.assertRaisesRegex(ValueError, 'DANGLING'):
            validate(row, graph)

    def test_truth_authority(self):
        row, graph = fixture(); graph['authority']['execution_authorized'] = True
        with self.assertRaisesRegex(ValueError, 'AUTHORITY'):
            validate(row, graph)

    def test_shared_content_sources(self):
        row, graph = fixture(('REPORT',)); second = copy.deepcopy(graph['operators'][0]); second['id'] = 'second'; second['source'] = 'a'
        graph['operators'].append(second); graph['roots'].append('second'); graph['constituents'][0]['root_ids'].append('second')
        self.assertEqual(len(signatures(validate(row, graph))), 2)


if __name__ == '__main__':
    unittest.main()
