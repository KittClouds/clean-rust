"""Synthetic precontact contract tests; no neural or evaluation inputs."""
import unittest
from contrast import alternate,choose
from common import *
from population import generate
from surfaces import packet,mapping
from verify import label,certificate
from runtime import executor

class Contract(unittest.TestCase):
    def test_span_identity_not_direction(self):
        for form in FORMS:
            for direction in ('IN','OUT'):
                p=packet(18,96,form,direction)
                self.assertIn('container of Entity96?',alternate(p)['question'])
                self.assertEqual(alternate(p)['fact'],p['fact'])
                self.assertEqual(alternate(alternate(p)),{k:p[k] for k in ('fact','question','text')})
    def test_unrelated_and_goal_question(self):
        p=packet(17,16,'contains','IN',2);self.assertIsNone(alternate(p))
        p=packet(17,1,'original','IN');self.assertIn('container of Entity1?',alternate(p)['question'])
    def test_threshold_ties(self):
        self.assertEqual(choose([None,-1.,0.]),3)
        self.assertEqual(choose([1.,1.,None]),0)
        self.assertEqual(choose([-.01,2.,3.]),2)
    def test_lexical_boundary(self):
        self.assertIsNone(alternate(packet(17,16,'original','OUT',7)))
        with self.assertRaises(AssertionError):alternate(dict(fact='Entity17 is inside Entity17.',question=packet(17,16,'original','OUT')['question']))
    def test_fresh_graphs(self):
        public,truth,families=generate();self.assertEqual(len(families),60)
        for r,t in zip(public,truth):
            self.assertEqual(label(r),t['label'])
            result=executor().execute(r,lambda current:next((f['premise_id'] for f in r['facts'] if f['child']==current),12))
            self.assertTrue(result['valid'] and certificate(r,result))
        for a,b in zip(public[::2],public[1::2]):self.assertEqual(sum(x!=y for x,y in zip(a['facts'],b['facts'])),1)
    def test_policy_firewall(self):
        source=(HERE/'contrast.py').read_text()
        for forbidden in ('parse(',"['child']","['parent']",'oracle','from runtime','from verify'):self.assertNotIn(forbidden,source)

if __name__=='__main__':unittest.main()
