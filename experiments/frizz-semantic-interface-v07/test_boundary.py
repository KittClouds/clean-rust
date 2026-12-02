"""Entrance and authority invariants with deterministic model doubles."""
import unittest
from unittest.mock import patch
from util import INPUTS,lines
from engine import compile_input
from routing import route
class BoundaryTests(unittest.TestCase):
    def test_entire_document_before_legacy_admission(self):
        e=next(lines(INPUTS))['envelope'];events=[]
        def raw(text,schema):events.append('raw');return dict(nodes=[],accounting=dict(complete=True))
        def legacy(n,m,*a):
            events.append('legacy');return dict(interpretation_status='INTERPRETATION_VALID',typed_frame={'fixture':True},issues=[])
        with patch('engine.route',side_effect=raw),patch('engine.call',side_effect=legacy):c=compile_input(e)
        self.assertEqual(events,['raw','legacy']);self.assertTrue(c['routing']['accounting']['complete'])
    def test_blocked_document_retains_every_source_character(self):
        e=next(lines(INPUTS))['envelope'];e=dict(e,text='Unrecognized material.\nUnrecognized second span.')
        def predicted(text,schema):return dict(label='BODY',score=.3,margin=.01,scores={'BODY':.3})
        with patch('route_head.predict',side_effect=predicted):c=compile_input(e,retain_successes=False)
        self.assertIsNone(c['typed_frame']);r=c['routing'];self.assertEqual(r['accounting']['covered'],len(e['text']))
        self.assertEqual(''.join(n['source_span']['quote'] for n in r['nodes']),e['text'])
        self.assertTrue(all(n['role_proposals'] for n in r['nodes'] if n['kind']!='WHITESPACE'))
    def test_colon_is_a_proposal_not_mandatory_semantic_split(self):
        schema=next(lines(INPUTS))['envelope']['schema']
        def predicted(text,schema):return dict(label='BODY',score=.99,margin=.98,scores={'BODY':.99})
        with patch('route_head.predict',side_effect=predicted):r=route('Choices: one; two.',schema)
        self.assertEqual(r['nodes'][0]['content_span']['quote'],'Choices: one; two.')
        self.assertEqual(r['nodes'][1]['disposition'],'ACCOUNTED_IN_COMPOSITE')
    def test_no_hidden_reference_in_public_interface(self):
        e=next(lines(INPUTS))['envelope'];c=compile_input(dict(**e,reference_frame={'gold':1}))
        self.assertEqual(c['issues'],['ENVELOPE_ABI']);self.assertIsNone(c['typed_frame'])
if __name__=='__main__':unittest.main()
