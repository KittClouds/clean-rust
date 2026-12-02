"""TRAIN derivation, unchanged positives, exposure conservation and ABI tests."""
import unittest
import numpy as np
from common import *
from data import populations,catalogs,replacement_schedule,history_syntax,audit

class Tests(unittest.TestCase):
    def test_instrument(self):
        pop=populations(); tr,te,aug,lin,fresh,truth,fam,hist,ht=pop
        texts,ids=catalogs(tr,te,aug,lin,fresh,hist); flags=replacement_schedule(tr,lin)
        result=audit(pop,texts,ids,flags,history_syntax(hist))
        self.assertEqual(result['replaced_STOP_exposures'],40000)
        self.assertTrue(result['only_terminal_decision_menu_changes'])

    def test_derived_graph_edits_and_targets(self):
        pop=populations(); tr,te,aug,lineage=pop[:4]
        for row,r in zip(aug,lineage):
            old=tr[r['root_index']]
            self.assertEqual([i for i in range(12) if old['facts'][i]!=row['facts'][i]],[r['source_premise_id']])
            self.assertEqual(old['start'],row['start']); self.assertEqual(old['goal'],row['goal'])
            self.assertEqual(old['complete'],row['complete'])

    def test_no_positive_replacement_and_fixed_terminal_budget(self):
        tr,te,aug,lin,*_=populations(); flags=replacement_schedule(tr,lin)
        for i,t in enumerate(te):
            if not any(s['stop'] for s in t['oracle_trace']): self.assertFalse(flags[:,i].any())
        self.assertTrue(np.all(flags.sum(1)==200))

    def test_executor_unchanged(self):
        self.assertEqual(sha(HERE/'executor.py'),sha(UB25/'source/executor.py'))

if __name__=='__main__': unittest.main()
