import unittest
import torch
from common import OUT,receipt
from model import ConsequenceState,ConsequenceHeads
class ModelControls(unittest.TestCase):
    def test_candidate_identity_and_masked_world(self):
        torch.manual_seed(0);m=ConsequenceState().eval();c=torch.randn(2,7,1024);w=torch.randn(2,12,1024)
        kind=torch.zeros(2,12,dtype=torch.long);mask=torch.ones(2,12,dtype=torch.bool);mask[:,-1]=False;g=torch.randn(2,1024)
        with torch.no_grad():
            z=m(c,w,kind,mask,g);perm=torch.arange(6,-1,-1)
            self.assertTrue(torch.allclose(z[:,perm],m(c[:,perm],w,kind,mask,g),atol=1e-6))
            corrupt=w.clone();corrupt[:,-1]*=1000
            self.assertTrue(torch.equal(z,m(c,corrupt,kind,mask,g)))
    def test_all_head_shapes_backward(self):
        torch.manual_seed(0);m=ConsequenceHeads(32,96);z=torch.randn(2,7,128,requires_grad=True)
        outputs=m(z,torch.randn(2,20,128));self.assertEqual(list(outputs['add'].shape),[2,7,20])
        sum(v.square().mean() for v in outputs.values()).backward();self.assertTrue(torch.isfinite(z.grad).all())
if __name__=='__main__':
    torch.set_num_threads(4);r=unittest.TextTestRunner(verbosity=2).run(unittest.defaultTestLoader.loadTestsFromTestCase(ModelControls))
    receipt(OUT/'model-tests-v01.json',{'status':'PASS' if r.wasSuccessful() else 'FAIL','tests':r.testsRun,'errors':len(r.errors),'failures':len(r.failures),'scientific_fit':False})
    raise SystemExit(not r.wasSuccessful())
