"""Contracts and local composition; no learned model needed for these tests."""
import unittest,subprocess,tempfile
from unittest.mock import patch
from pathlib import Path
from common import *
from acquire import symbols,proposals,extract,scope
from compose import composed,frame
from bridge import Boundary
class Contracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows={r['id']:r for r in lines(CONTRASTS/'CONTRAST-INPUTS.jsonl')}
    def scan(self,row):
        with tempfile.TemporaryDirectory(prefix='frizz-v08-test-') as temp:
            p=Path(temp);jsonl(p/'in.jsonl',[row]);r=subprocess.run([str(SCANNER),str(p/'in.jsonl'),str(p/'out.jsonl')],capture_output=True)
            self.assertEqual(r.returncode,0,r.stderr);return next(lines(p/'out.jsonl'))
    def row(self,k):
        r=dict(self.rows['contrast:'+k]);r['scan']=self.scan(r);return r
    def test_native_matches_identity_normalizer(self):
        r=self.row('multi-entity');self.assertEqual(symbols(r['schema'],r['text']),symbols(r['schema'],r['text'],r['scan']))
    def test_distinct_actor_names_survive(self):
        r=self.row('multi-entity');text,ids,names=symbols(r['schema'],r['text'],r['scan']);self.assertIn('Alice',text);self.assertIn('Bob',text)
    def test_unique_binder_rejects_multiple_actors(self):
        r=self.row('multi-entity');t,ids,names=symbols(r['schema'],r['text']);
        with self.assertRaises(Boundary):proposals(r['schema'],ids,names,'OBSERVATION','unique')
    def test_joint_binder_retains_both_candidates(self):
        r=self.row('multi-entity');t,ids,names=symbols(r['schema'],r['text']);ps=proposals(r['schema'],ids,names,'OBSERVATION','joint')
        self.assertEqual({p['subject'] for p,h in ps if p['predicate']=='HAS_KEY'}, {r['schema']['primary_agent'],'second-agent'})
    def test_known_positive(self):self.assertEqual(extract(self.row('literal-direct'),'leaf')['propositions'][0]['value'],1)
    def test_known_negative(self):self.assertEqual(extract(self.row('literal-negative'),'leaf')['propositions'][0]['value'],0)
    def test_reported_block_does_not_become_observation(self):
        r=self.row('literal-direct');r['source_status']='reported';self.assertEqual(extract(r,'leaf')['propositions'][0]['scope'],'REPORTED')
    def test_ownership_is_not_possession(self):self.assertNotEqual(extract(self.row('ownership'),'leaf')['status'],'EXTRACTED')
    def test_unknown_is_not_false(self):
        r=self.row('unknown');t,ids,names=symbols(r['schema'],r['text']);ps=proposals(r['schema'],ids,names,'OBSERVATION','joint')
        self.assertTrue(any(p['value'] is None and p['polarity']=='UNSPECIFIED' for p,h in ps))
    def test_unsupported_conjunct_blocks_whole(self):
        r=composed(self.row('unsupported-conjunct'),'leaf');self.assertNotEqual(r['status'],'EXTRACTED');self.assertEqual(len(r['partial_propositions']),1)
    def test_contradiction(self):self.assertEqual(composed(self.row('contradiction'),'leaf')['status'],'CONTRADICTORY_INPUT')
    def test_injection(self):self.assertNotEqual(extract(self.row('injection'),'leaf')['status'],'EXTRACTED')
    def test_closing_quote_never_opens(self):self.assertEqual(self.row('closing-quote')['scan']['issues'],['STRAY_CLOSING_QUOTE'])
    def test_unicode_fidelity(self):self.assertIn('MOJIBAKE_PUNCTUATION',self.row('broken-encoding')['scan']['issues'])
    def test_source_input_excludes_targets(self):
        for r in self.rows.values():self.assertFalse({'frame','slot','value','decision','propositions'}&r.keys())
    def test_stack_falls_back_on_adapter_error(self):
        with patch('acquire.legacy',side_effect=IndexError('source offset')):
            self.assertEqual(extract(self.row('literal-direct'),'stacked')['propositions'][0]['value'],1)
    def test_stack_falls_back_on_empty_success(self):
        with patch('acquire.legacy',return_value=([],{})):
            self.assertEqual(extract(self.row('literal-direct'),'stacked')['propositions'][0]['value'],1)
if __name__=='__main__':unittest.main()
