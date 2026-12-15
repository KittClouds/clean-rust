"""Rotation,paired exposure,and exact sealed TRAIN preservation controls."""
import unittest
import numpy as np
from common import *
from data import generate,catalog,audit,rotation

class ContractTests(unittest.TestCase):
    def test_balanced_rotation_and_identical_budget(self):
        p=rotation(); self.assertEqual(p.shape,(200,200))
        self.assertTrue(np.all(p.sum(0)==100) and np.all(p.sum(1)==100))
        schedule=np.load(UB34/'FAMILY-SCHEDULE.npy')
        self.assertTrue(all(np.array_equal(np.sort(v),np.arange(200)) for v in schedule))
        self.assertEqual(sum(len(row[begin:begin+32]) for row in schedule for begin in range(0,200,32)),40000)
        self.assertEqual(len(schedule)*len(range(0,200,32)),1400)

    def test_training_teacher_and_initialization_lineage(self):
        a=read(UB34/'CONTROL-FIT.json'); b=read(UB34/'TEACHING-FIT.json')
        self.assertEqual(a['initial_state_sha256'],b['initial_state_sha256'])
        self.assertEqual(a['scaler_sha256'],b['scaler_sha256'])
        worlds,truth,_=generate()
        self.assertEqual(worlds[:800],[r for r in rows(UB34/'PUBLIC-GRAPHS.jsonl') if r['split']=='TRAIN'])
        self.assertEqual([t['correct_candidate'] for t in truth[:800]],[0,1,0,1]*200)

    def test_public_input_and_family_controls(self):
        worlds,truth,families=generate(); texts,ids,_=catalog(worlds)
        r=audit(worlds,truth,families,texts,ids)
        self.assertEqual(r['TRAIN_EVAL_text_graph_family_seed_overlap'],0)
        self.assertEqual(r['new_EVAL_graph_overlap_with_UB34'],0)

if __name__=='__main__': unittest.main()
