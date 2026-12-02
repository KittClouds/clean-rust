import unittest
from g7_metrics import *

class Tests(unittest.TestCase):
    def test_unknown_is_not_illegal(self):
        self.assertEqual(compose([[SAT,UNK,NA],[SAT,SAT,NA],[VIOL,UNK,NA]]).tolist(),[UNRESOLVED,LEGAL,ILLEGAL])
    def test_location_exclusivity(self):
        records=[{'key':('AT','e0','e1'),'direct':True,'active':True}]
        self.assertEqual(status(('AT','e0','e1'),False,records),SAT)
        self.assertEqual(status(('AT','e0','e2'),False,records),VIOL)
        self.assertEqual(status(('AT','e3','e2'),False,records),UNK)
    def test_reports_and_time_do_not_fill_unknown(self):
        for direct,active in [(False,True),(True,False)]:
            r=[{'key':('STATE','e0','activation','active'),'direct':direct,'active':active}]
            self.assertEqual(status(('STATE','e0','activation','active'),False,r),UNK)
    def test_absent_negative_is_unknown(self):
        self.assertEqual(status(('BLOCKED','e0','e1'),True,[]),UNK)
    def test_public_parser(self):
        p={'bindings':[{'id':'e0','name':'Kiri','aliases':[]},{'id':'e1','name':'loft','aliases':[]}], 'input_text':'Record Kiri stands at the loft; source direct; confidence 100%. Record Kiri is active; source sensor; confidence 80%.'}
        r=parse(p);self.assertEqual(r['records'][0]['key'],('AT','e0','e1'));self.assertFalse(r['records'][1]['direct'])
        p['WORLD_TRUTH']={'irrelevant_hidden':999};self.assertEqual(r,parse(p))
    def test_loss_mask_balance(self):
        z=torch.zeros(2,1,3,requires_grad=True);y=torch.tensor([[SAT],[NA]]);pi=torch.tensor([[1.,0,0]])
        value=factor_loss(z,y,pi);value.backward();self.assertTrue(torch.isfinite(value));self.assertEqual(float(z.grad[1].abs().sum()),0)
    def test_forward_padding(self):
        torch.manual_seed(1);m=Grounder(2);q=torch.zeros(1,3,5458);mask=torch.tensor([[True,False,False]]);facts=torch.zeros(1,1,TOKEN_DIM);tm=torch.ones(1,1,dtype=torch.bool)
        a=m(q,mask,facts,tm);q[:,1:]=1e6;b=m(q,mask,facts,tm);self.assertTrue(torch.allclose(a,b));self.assertEqual(a.shape,(1,2,3))
    def test_no_protected_population(self):
        with self.assertRaises(ValueError):arrays('TEST')
    def test_status_labels_not_inference_inputs(self):
        logits=np.arange(18).reshape(2,3,3);a=np.array([[SAT,UNK,NA],[VIOL,SAT,NA]])
        b=np.where(a==NA,NA,UNK)
        self.assertTrue(np.array_equal(predicted(logits,a)[0],predicted(logits,b)[0]))
if __name__=='__main__':unittest.main()
