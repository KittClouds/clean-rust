"""Matched fact budget,unsupplied association,and position counterbalance controls."""
import unittest
import numpy as np
from common import *
from data import generate,catalog,audit,coarse_pool

class ContractTests(unittest.TestCase):
    def test_shared_pool_never_uses_query_candidate_or_goal(self):
        worlds,_,_=generate(); a,b=worlds[:2]
        self.assertEqual([e['premise_id'] for e in coarse_pool(a)],[2,3])
        self.assertEqual(coarse_pool(a),coarse_pool({**a,'goal':39}))
        self.assertEqual(a['edges'][:2],b['edges'][:2])

    def test_original_budget_and_initialization(self):
        s=np.load(UB35/'FAMILY-SCHEDULE.npy')
        self.assertEqual(s.shape,(200,200)); self.assertEqual(len(s)*7,1400)
        self.assertTrue(all(np.array_equal(np.sort(v),np.arange(200)) for v in s))
        self.assertEqual(sha(UB35/'SCORER-INITIAL.pt'),sha(UB34/'SCORER-INITIAL.pt'))

    def test_full_public_contract(self):
        worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
        r=audit(worlds,truth,families,texts,ids,receipts)
        self.assertTrue(r['shared_pool_candidate_independent'])
        self.assertTrue(r['arms_same_three_statements_and_word_multisets'])

if __name__=='__main__': unittest.main()
