"""Synthetic prospective ABI tests; no Chief input or reference bodies."""
import unittest
from util import *
from input_adapter import parser_input,source_carrier
from explicit import classify
from composition import composed
from semantic_mapping import project,evidence_valid
from independent_score import case

class Mapping(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.rows={r['id']:r for r in lines(PACKAGE/'development-corpus-v02/INPUTS.jsonl')}
    def row(self,name):return dict(self.rows['v09-dev:'+name])
    def mapped(self,name):
        r=self.row(name);got=composed(r,'explicit');return r,got,project(r,got)
    def test_consent_not_verification(self):
        r,g,v=self.mapped('consent-true');p=v['propositions'][0]
        self.assertEqual((p['predicate'],p['arguments'],p['literal'],p['polarity']),('CONSENT',{'agent':r['schema']['primary_agent']},1,'POSITIVE'))
    def test_negative_is_domain_zero(self):self.assertEqual(self.mapped('consent-false')[2]['propositions'][0]['literal'],0)
    def test_goal_is_not_current_observation(self):
        r,g,v=self.mapped('goals');self.assertEqual(v['current_observation'],{});self.assertEqual(len(v['goal_constraints']),2)
    def test_secondary_has_no_new_slot(self):
        r=self.row('consent-true');r['text']=r['text'].replace('Mira','Noah');r['source_span']=dict(start=0,end=len(r['text']),quote=r['text'])
        v=project(r,classify(r));self.assertIsNotNone(v['propositions'][0]['abi_limitation']);self.assertEqual(v['bank_admission'],'REVIEW');self.assertIsNone(v['current_observation'])
    def test_reported_is_not_known_current(self):
        r,g,v=self.mapped('reported-consent');p=v['propositions'][0]
        self.assertEqual((p['knowledge'],p['source_scope']),('REPORTED','REPORTED'));self.assertIsNone(v['current_observation'])
    def test_unknown_not_false_or_current_key(self):
        r,g,v=self.mapped('consent-unknown');p=v['propositions'][0]
        self.assertEqual((p['knowledge'],p['literal'],p['polarity']),('UNKNOWN',None,'UNSPECIFIED'));self.assertFalse(p['current_observation_admissible'])
    def test_no_partial_composition_projection(self):
        r,g,v=self.mapped('unsupported-conjunct');self.assertIsNone(v['current_observation']);self.assertEqual(len(v['propositions']),1)
    def test_menu_preserves_order_separately(self):
        r,g,v=self.mapped('menu');self.assertEqual(v['propositions'][0]['predicate'],'OFFERED_MENU')
        self.assertEqual(v['offered_menu'],[c['candidate_id'] for c in g['candidates']])
    def test_strict_extent_is_not_relaxed(self):
        r,g,v=self.mapped('consent-true');g['id']=r['id'];g['semantic_view']=v;g['evidence_valid']=evidence_valid(r,g)
        ref=dict(v,id=r['id'],constituents=[dict(index=0,text=r['text'],span=[0,len(r['text'])],proposition_index=0,accounted=True,bank_admission='ADMIT')])
        scored,_=case(g,ref,r);self.assertTrue(scored['exact'])
        ref['constituents'][0]['span'][1]-=1
        scored,_=case(g,ref,r);self.assertFalse(scored['exact']);self.assertTrue(scored['counts']['semantic_exact'])
    def test_neutral_input_does_not_supply_scope(self):
        r=self.row('reported-consent');r['source_status']='SOURCE_SELECTED';p=parser_input(r)
        self.assertEqual(p['source_status'],'NEUTRAL_UNSPECIFIED');self.assertEqual(classify(p)['propositions'][0]['scope'],'REPORTED_CLAIM')
    def test_input_span_transport_is_lossless(self):
        r=self.row('consent-true');r['source_span']=[0,len(r['text'])];r['source_status']='SOURCE_SELECTED'
        before=hashed(r);carrier=source_carrier(r)
        self.assertEqual(hashed(r),before);self.assertEqual(carrier['source_span']['quote'],r['text'])
        self.assertEqual(classify(parser_input(carrier))['propositions'][0]['predicate'],'CONSENT')
        r['source_span']=[0,len(r['text'])-1]
        with self.assertRaises(ValueError):source_carrier(r)

if __name__=='__main__':unittest.main()
