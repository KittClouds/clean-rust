"""Two-join control blindness and balanced prelabel observation controls."""
import unittest
import numpy as np
from common import *
from data import generate,catalog,audit,coarse_pool,join_indices,order_indices,permutations

class ContractTests(unittest.TestCase):
    def test_permutation_quotas_and_original_budget(self):
        for n in (200,60):
            p=permutations(n); self.assertEqual(len(set(p)),24)
            self.assertTrue(all(sum(row.index(edge)==slot for row in p)==n//4 for edge in range(4) for slot in range(4)))
        s=np.load(UB36/'FAMILY-SCHEDULE.npy'); self.assertEqual(s.shape,(200,200)); self.assertEqual(len(s)*7,1400)

    def test_two_joins_never_use_goal_or_terminal_direction(self):
        worlds,_,_=generate(); a,b=worlds[:2]
        for c in (0,1):
            self.assertEqual(join_indices(a,c,coarse_pool(a)),join_indices({**a,'goal':39},c,coarse_pool(a)))
            self.assertEqual(order_indices(a,c,coarse_pool(a),'JOIN_ORDERED','INPUT_ORDER'),order_indices(b,c,coarse_pool(b),'JOIN_ORDERED','REVERSED_ORDER'))

    def test_full_instrument(self):
        worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
        r=audit(worlds,truth,families,texts,ids,receipts)
        self.assertTrue(r['arms_same_five_statements_and_word_multisets'])
        self.assertTrue(r['all24_permutations_present_both_splits'])

if __name__=='__main__': unittest.main()
