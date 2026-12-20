import unittest
from data import *
class Contracts(unittest.TestCase):
    def test_masked_successors(self):
        b=next(batches('TRAIN'));keys=effect_universe(b['views'][0]);t=labels(b,keys)
        for j,c in enumerate(b['targets']['candidates']):
            d=c['supervised_canonical']
            self.assertEqual(bool(t['legal_successor_mask'][j]),d.get('legal',False))
            if not d.get('legal',False):self.assertFalse(t['numeric_mask'][j].any())
    def test_public_only_features_and_order(self):
        b=next(batches('TRAIN'));v=b['views'][0];s=__import__('spans').spans(v)
        cache={'candidate':torch.randn(len(v['actions']),1024).half(),
            'world':torch.randn(len(s['world']),1024).half(),'world_types':[k for k,_,_ in s['world']],
            'goal':torch.randn(1024).half(),'global':torch.randn(1024).half(),
            'entity':torch.arange(len(v['bindings'])).float()[:,None].expand(-1,1024).half()}
        predicates=sorted({k[0] for k in effect_universe(v)})
        vocab={'predicates':predicates,'action_types':sorted({a['type'] for a in v['actions']}),
            'argument_roles':sorted({r for a in v['actions'] for r in a['args']})}
        features=observable_features(v,cache,vocab)
        self.assertEqual(features['fact_entity'].shape,(len(features['fact_keys']),4,1024))
        for j,k in enumerate(features['fact_keys']):
            for p,arg in enumerate(k[1:]):
                if arg.startswith('e'):
                    expected=[e['id'] for e in v['bindings']].index(arg)
                    self.assertEqual(float(features['fact_entity'][j,p,0]),expected)
        self.assertNotIn('supervised_canonical',features)
if __name__=='__main__':unittest.main()
