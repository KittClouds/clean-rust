import unittest
from core import *
from model import objective
from metrics import compose

class Tests(unittest.TestCase):
 def test_query_only_public(self):
  o={'gates':[],'actions':[sim.make_action('MOVE',agent='e0',src='e1',dst='e2'),sim.make_action('WAIT',agent='e0')],'fact_queries':[]}
  q,c,f=queries(o);self.assertEqual(len(q),3);self.assertEqual([x[4] for x in q],[0,0,1])
 def test_closure_token(self):
  o={'observed_relations':[],'scheduled_observations':[],'tick':0,'complete_slots':[['location','e0'],['state','e1','activation'],['edge','BLOCKED','e1','e2']]}
  f=memory(o);self.assertEqual({PRED[x[0]] for x in f},{'COMP_LOCATION','COMP_STATE','COMP_EDGE'})
 def test_algebra(self):
  self.assertEqual(compose([]),'CERTAIN_LEGAL');self.assertEqual(compose([0,2]),'UNRESOLVED');self.assertEqual(compose([2,1]),'CERTAIN_ILLEGAL')
 def test_padding_no_loss(self):
  q=torch.zeros((2,3,5),dtype=torch.long);q[:,:,0]=1;y=torch.tensor([[0,1,-100],[2,-100,-100]]);z=torch.randn(2,3,3,requires_grad=True)
  loss=objective(z,y,q,torch.ones((len(PRED)*2,3)));loss.backward();self.assertEqual(float(z.grad[0,2].abs().sum()),0.)
 def test_unknown_is_class(self):self.assertEqual(STATUS.index('UNKNOWN'),2)
if __name__=='__main__':unittest.main()
