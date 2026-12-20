"""Synthetic-only binding ABI and matched-architecture regressions."""
import copy
import unittest
from core import *


def example():
    return {'bindings':[{'id':x} for x in ('e0','e1','e2')],
            'actions':[{'type':'MOVE','args':{'agent':'e0','src':'e1','dst':'e2'}},
                       {'type':'WAIT','args':{'agent':'e0'}}],
            'observed_relations':[{'predicate':'AT','args':['e0','e1'],'polarity':True}],
            'complete_slots':[['location','e0']], 'scheduled_observations':[], 'tick':0}


class Tests(unittest.TestCase):
    def test_literal_separation(self):
        x=public_features(example(),[('STATE','e0','activation','active'),('STATE','e0','activation','inactive')])
        self.assertFalse(torch.equal(x[:,0],x[:,1]))

    def test_role_and_argument_order(self):
        v=example();keys=[('AT','e0','e1'),('AT','e0','e2')]
        x=public_features(v,keys);v['actions'][0]['args']=dict(reversed(list(v['actions'][0]['args'].items())))
        self.assertTrue(torch.equal(x,public_features(v,keys)))
        self.assertFalse(torch.equal(x[0,0],x[0,1]))

    def test_rename_invariance(self):
        v=example();keys=[('AT','e0','e1')];x=public_features(v,keys)
        text=json.dumps(v)
        for a,b in (('e0','renamed0'),('e1','renamed1'),('e2','renamed2')):text=text.replace(a,b)
        self.assertTrue(torch.equal(x,public_features(json.loads(text),[('AT','renamed0','renamed1')])))

    def test_unknown_false_conflict(self):
        v=example();keys=[('AT','e0','e2'),('AT','e2','e1')];x=public_features(v,keys)
        names=feature_names()
        self.assertEqual(x[0,0,names.index('observation/known_false')],1)
        self.assertEqual(x[0,1,names.index('observation/unknown')],1)
        v['observed_relations'].append({'predicate':'AT','args':['e0','e1'],'polarity':False})
        self.assertEqual(public_features(v,[('AT','e0','e1')])[0,0,names.index('observation/conflict')],1)

    def test_schedule_boundary(self):
        v=example();v['scheduled_observations']=[{'key':['BLOCKED','e1','e2'],'valid_from':1,'valid_to':2}]
        x=public_features(v,[('BLOCKED','e1','e2')]);names=feature_names()
        self.assertEqual(x[1,0,names.index('schedule/current')],0)
        self.assertEqual(x[1,0,names.index('schedule/next')],1)
        v['tick']=1;x=public_features(v,[('BLOCKED','e1','e2')])
        self.assertEqual(x[1,0,names.index('schedule/next')],0)

    def test_target_roundtrip(self):
        y=torch.tensor([[[1,0,0,1],[0,0,1,0]]],dtype=torch.bool)
        np.testing.assert_array_equal(binary(categories(y).numpy()),y.numpy())
        with self.assertRaises(ValueError):categories(torch.ones(1,1,4))

    def test_identical_parameter_budget(self):
        torch.manual_seed(7);a=Readout();torch.manual_seed(7);b=Readout()
        self.assertEqual(sum(p.numel() for p in a.parameters()),sum(p.numel() for p in b.parameters()))
        self.assertTrue(all(torch.equal(p,q) for p,q in zip(a.parameters(),b.parameters())))
        x=public_features(example(),[('AT','e0','e1')]).flatten(0,1)
        c=a(x,torch.zeros(len(x),128)).argmax(-1).detach().numpy()
        self.assertFalse((binary(c)[...,0]&binary(c)[...,1]).any())


if __name__=='__main__': unittest.main()
