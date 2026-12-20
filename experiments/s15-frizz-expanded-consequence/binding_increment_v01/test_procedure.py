"""Synthetic tests for exact-set accounting, pairing, masks and learned readouts."""
import unittest
from core import *
from measure import Metric,bootstrap,unpack


class ProcedureTests(unittest.TestCase):
    def test_candidate_root_nonempty_metrics(self):
        y=np.array([[[1,0],[0,0]],[[0,0],[0,0]]],bool);p=y.copy();p[1,0,0]=True
        m=Metric();m.add(y,p,p,p,'f');r=m.report()
        self.assertEqual(r['candidate_exact'],.5);self.assertEqual(r['root_exact'],0)
        self.assertEqual(r['nonempty_candidate_exact'],1);self.assertEqual(r['precision'],.5)
        self.assertEqual(r['recall'],1);self.assertEqual(r['renderer_set_agreement'],1)

    def test_mask_excludes_unknown_not_zero(self):
        y=torch.zeros(2,1,4,dtype=torch.bool);legal=torch.tensor([True,False])
        y[1,0,0]=True
        c=categories(y[legal]);self.assertEqual(c.tolist(),[[[0,0]]])
        self.assertEqual(binary(c.numpy()).sum(),0)

    def test_renderer_mean_and_exclusion(self):
        row={'actions':[{}],'keys':[('AT','a','b')],'start':0,'end':1}
        a=np.array([[[[1.,3.,0.],[3.,1.,0.]]],[[[4.,1.,0.],[3.,1.,0.]]]])
        p,views=unpack(row,a)
        self.assertFalse(p.any());self.assertTrue(views[0][0,0,0]);self.assertFalse(views[1].any())

    def test_bootstrap_paired_identical_zero(self):
        a={'f':[2,3,1,2,0,1],'g':[4,4,2,2,1,1]}
        b=bootstrap(a,a)
        for metric in b['metrics'].values():
            self.assertEqual(metric['difference_plus_z_minus_no_z'],0)
            self.assertEqual(metric['family_bootstrap_95pct'],[0,0])
        with self.assertRaises(ValueError):bootstrap(a,{'f':a['f']})

    def test_public_action_not_prediction_rule(self):
        # Even WAIT can emit ADD with learned weights: no forced no-op output rule.
        net=Readout()
        with torch.no_grad():
            for p in net.parameters():p.zero_()
            net.net[-1].bias[1]=1
        x=torch.zeros(1,len(feature_names()));x[0,ACTIONS.index('WAIT')]=1
        self.assertEqual(net(x,torch.zeros(1,128)).argmax(-1).tolist(),[[1,0]])


if __name__=='__main__':unittest.main()
