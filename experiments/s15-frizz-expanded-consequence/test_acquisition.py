import unittest
from test_data import *
from acquisition import Acquisition
from losses import consequence_loss
class FitInstrument(unittest.TestCase):
    def test_families_finite_backward_and_candidate_equivariance(self):
        torch.set_num_threads(4);torch.manual_seed(0)
        b=next(batches('TRAIN'));v=b['views'][0];s=__import__('spans').spans(v)
        cache={'candidate':torch.randn(len(v['actions']),1024).half(),
            'world':torch.randn(len(s['world']),1024).half(),'world_types':[k for k,_,_ in s['world']],
            'goal':torch.randn(1024).half(),'global':torch.randn(1024).half(),
            'entity':torch.randn(len(v['bindings']),1024).half()}
        vocab={'predicates':sorted({k[0] for k in effect_universe(v)}),
            'action_types':sorted({a['type'] for a in v['actions']}),
            'argument_roles':sorted({r for a in v['actions'] for r in a['args']})}
        x=observable_features(v,cache,vocab);t=labels(b,x['fact_keys'])
        for family in ('linear','tiny','unary','cross','main'):
            model=Acquisition(vocab,family).eval();out=model(x)
            loss,parts=consequence_loss(out,t,('effects','goal','numeric','ordering'))
            self.assertTrue(torch.isfinite(loss));loss.backward()
            self.assertTrue(all(torch.isfinite(p.grad).all() for p in model.parameters() if p.grad is not None))
            perm=torch.arange(len(v['actions'])-1,-1,-1);changed=dict(x)
            for key in ('candidate','argument','argument_role','argument_presence','action_type'):changed[key]=x[key][perm]
            reordered=model(changed)
            for key in out:self.assertTrue(torch.allclose(out[key][perm],reordered[key],atol=2e-5,rtol=1e-5),key)
    def test_no_successor_no_loss(self):
        z=torch.randn(3,128,requires_grad=True)
        loss,parts=consequence_loss({'state':z},{'legal_successor_mask':torch.zeros(3,dtype=torch.bool)},('numeric',))
        self.assertEqual(float(loss.detach()),0);self.assertEqual(parts,{})
if __name__=='__main__':unittest.main()
