"""Precontact semantic, permutation, and frozen-feature ABI checks."""
import unittest
from common import *
from data import *

class ContractTests(unittest.TestCase):
    def test_new_families_and_full_instrument(self):
        w,t,f=generate(); x,ids=catalog(w)
        r=audit(w,t,f,x,ids)
        self.assertTrue(r['all24_permutations_per_family'])
        self.assertEqual(r['FIT_labeled_candidate_exposures'],19200)

    def test_direction_not_goal_presence(self):
        w,t,_=generate(); x,ids=catalog(w[:2])
        for c in (0,1):
            a,b=[x[int(ids[key('mixed','P00')][i,c])] for i in (0,1)]
            self.assertNotEqual(text_rule(a),text_rule(b))
            self.assertEqual(sorted(re.findall(r'\w+',a['text'])),sorted(re.findall(r'\w+',b['text'])))

    def test_span_contract(self):
        w,_,_=generate(); x,_=catalog(w[:2])
        for r in x:
            self.assertEqual(r['text'][r['question_start']:],QUESTION)
            self.assertEqual([r['text'][a:b] for a,b in r['evidence_spans']],
                [r['candidate_fact']]+r['continuation_facts'])
            self.assertEqual(len(set(PERMS)),24)

    def test_exact_parent_rendering(self):
        worlds,_,_=generate(); sample=worlds[400:402]
        current,ids=catalog(sample); parent=frozen('data',UB37)
        old,oldids,_=parent.catalog(sample)
        for view in VIEWS:
            for order in ORDERS:
                for i in (0,1):
                    for c in (0,1):
                        a=current[int(ids[key(view,order)][i,c])]
                        b=old[int(oldids[parent.key('SHARED_POOL',view,order)][i,c])]
                        self.assertEqual(a,b)

if __name__=='__main__': unittest.main()
