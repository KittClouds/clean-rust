"""Cheap architecture invariants, no model/tokenizer/held-case contact."""
import unittest,copy
import torch
from structured import GraphHead,LowRank,LABELS,loss,token_record

class StructuredTests(unittest.TestCase):
    def setUp(self):
        torch.set_num_threads(2);torch.manual_seed(4)
        self.head=GraphHead(hidden=16,width=12)
        self.hidden=torch.randn(7,16)
        self.record=dict(row=dict(entities=[dict(id='x',type='agent'),dict(id='y',type='key')]),
            mentions=[[1],[4]],spans=[[1,2,3,4]],bio=[0,1,2,2,2,0,0])
    def test_entity_permutation_equivariance(self):
        a=self.head(self.hidden,self.record)
        r=copy.deepcopy(self.record);r['row']['entities'].reverse();r['mentions'].reverse()
        b=self.head(self.hidden,r)
        self.assertTrue(torch.equal(a['roles'][:,:,0],b['roles'][:,:,1]))
        self.assertTrue(torch.equal(a['roles'][:,:,1],b['roles'][:,:,0]))
        self.assertTrue(torch.equal(a['roles'][:,:,2],b['roles'][:,:,2]))
        for k in LABELS:self.assertTrue(torch.equal(a['coordinates'][k],b['coordinates'][k]))
    def test_arbitrary_ids_not_network_features(self):
        r=copy.deepcopy(self.record);r['row']['entities'][0]['id']='random-opaque-999'
        a=self.head(self.hidden,self.record);b=self.head(self.hidden,r)
        self.assertTrue(torch.equal(a['roles'],b['roles']))
    def test_absent_registered_entity_cannot_fill_role(self):
        r=copy.deepcopy(self.record);r['mentions'][0]=[]
        a=self.head(self.hidden,r)
        self.assertTrue((a['roles'][:,:,0]<-999).all())
    def test_types_not_positions_mask_roles(self):
        a=self.head(self.hidden,self.record)
        self.assertLess(float(a['roles'][0,0,1].detach()),-999) # key cannot agent
        self.assertLess(float(a['roles'][0,1,0].detach()),-999) # agent cannot object
    def test_zero_adapter_identity_and_gradients(self):
        base=torch.nn.Linear(16,12);adapter=LowRank(base)
        expected=base(self.hidden);actual=adapter(self.hidden)
        self.assertTrue(torch.equal(expected,actual));self.assertFalse(base.weight.requires_grad)
        actual.square().mean().backward()
        self.assertIsNotNone(adapter.up.weight.grad);self.assertIsNotNone(adapter.down.weight.grad)
    def test_unresolved_has_its_own_trainable_target(self):
        r=copy.deepcopy(self.record)
        r['targets']=[{k:(vs.index('UNRESOLVED') if k=='relation' else vs.index('INCOMPLETE_ASSERTION') if k=='resolution' else -100) for k,vs in LABELS.items()}]
        r['roles']=[[2,2,2,2]]
        value,terms=loss(self.head(self.hidden,r),r)
        self.assertTrue(torch.isfinite(value));value.backward()
        self.assertIn('resolution',terms);self.assertNotIn('knowledge',terms)
    def test_ambiguous_alias_cannot_be_assigned_by_entity_order(self):
        class Tokenizer:
            def __call__(self,text,**kw):return dict(input_ids=list(range(len(text))),attention_mask=[1]*len(text),offset_mapping=[(i,i+1) for i in range(len(text))])
        row=dict(text='Sam consented.',entities=[dict(id='a',name='Nia',type='agent',aliases=['Sam']),dict(id='b',name='Devon',type='agent',aliases=['Sam'])])
        r=token_record(Tokenizer(),row);self.assertEqual(r['mentions'],[[],[]])

if __name__=='__main__':unittest.main()
