"""ABI and rejecting-execution tests before prospective contact."""
import unittest
from common import *
from data import generate,local_catalog,pooled_catalog,audit
from runtime import execute_world,branch_row,frame,local_records

class Tests(unittest.TestCase):
    def test_population_and_exact_ABI(self):
        w,t,f=generate(); x,ids=local_catalog(w); p,pi=pooled_catalog(w)
        result=audit(w,t,f,x,ids,p,pi)
        self.assertTrue(result['exact_UB28_question_coordinates_and_pooling'])
        self.assertEqual(result['premises_per_menu'],12)

    def test_wrong_edge_never_replaced(self):
        w,_,_=generate(); row=w[0]
        failed=execute_world(row,lambda current:0)
        self.assertFalse(failed['valid']); self.assertEqual(failed['selected_candidate'],-1)
        self.assertTrue(all(not b['valid'] for b in failed['branches']))
        stopped=execute_world(row,lambda current:12)
        self.assertFalse(stopped['valid'])
        self.assertEqual(stopped['first_failure']['reason'],'premature_stop')

    def test_coordinate_identity_and_selector_blindness(self):
        w,_,_=generate(); a,b=w[:2]
        for current in range(2,40):
            self.assertEqual(frame(a,current),frame(b,current))
            self.assertEqual(frame(a,current)[current],'Entity0')
            self.assertEqual(frame(a,current)[a['goal']],'Entity1')
            for condition in CONDITIONS:
                x=local_records(a,current,condition); y=local_records(b,current,condition)
                self.assertEqual([j for j in range(12) if x[j]!=y[j]],[4,5])

    def test_executor_bytes(self):
        self.assertEqual(sha(HERE/'executor.py'),sha(UB25/'source/executor.py'))

    def test_frozen_head_shapes_and_coordinate_function(self):
        import ast
        import torch
        from runtime import coordinates
        old=ast.parse((UB28/'source/worlds.py').read_text())
        new=ast.parse((HERE/'runtime.py').read_text())
        oldfn=next(n for n in old.body if isinstance(n,ast.FunctionDef) and n.name=='coordinates')
        newfn=next(n for n in new.body if isinstance(n,ast.FunctionDef) and n.name=='coordinates')
        self.assertEqual(ast.dump(oldfn),ast.dump(newfn))
        state=torch.load(UB28/'TEACHING-head.pt',map_location='cpu',weights_only=True)['state']
        self.assertEqual(sum(t.numel() for t in state.values()),98434)
        self.assertIn('stop_bias',state)

if __name__=='__main__': unittest.main()
