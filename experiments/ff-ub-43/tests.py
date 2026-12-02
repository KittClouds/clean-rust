"""Model-free contracts, cache collision rejection and immutable snapshots."""
import ast
import unittest
import numpy as np
from common import *
from data import generate,catalogs,audit
from runtime import coordinates

class Contracts(unittest.TestCase):
    def test_fresh_population(self):
        p,t,f=generate(); x,i=catalogs(p); r=audit(p,t,f,x,i)
        self.assertEqual(r['graph_certificates'],360)
        self.assertEqual(r['prior_graph_matches'],0)

    def test_unchanged_coordinates_executor(self):
        old=frozen('runtime',UB40)
        for c in range(40):
            for g in range(40): self.assertEqual(coordinates({'goal':g},c),old.coordinates({'goal':g},c))
        self.assertEqual(sha(HERE/'executor.py'),sha(UB25/'source/executor.py'))

    def test_cache_collision_immutability(self):
        from engine import Store,Engine
        s=Store(); a=np.arange(1536,dtype=np.float32); s.put('forced',b'identityA',a,a)
        a[0]=999; self.assertEqual(float(s.get('forced',b'identityA')[1][0]),0.)
        with self.assertRaises(AssertionError): s.get('forced',b'identityB')
        with self.assertRaises(AssertionError): s.put('forced',b'identityB',a,a)
        e=Engine.__new__(Engine); e.abi='modelA'; r=dict(text='foo')
        e.table={'foo':(('root','original',(0,1)),[r,dict(text='bar')],0,32)}
        first=e.feature_identity(r,[('Visible','Entity0')])[0]
        e.abi='modelB'; self.assertNotEqual(first,e.feature_identity(r,[('Visible','Entity0')])[0])
        e.abi='modelA'; self.assertNotEqual(first,e.feature_identity(r,[('Other','Entity0')])[0])

    def test_no_truth_imports(self):
        for name in ('engine.py','sources.py','panels.py','infer.py','timing.py'):
            tree=ast.parse((HERE/name).read_text(encoding='utf-8'))
            modules=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(modules)&{'data','score','prepare','tests'})

if __name__=='__main__': unittest.main()
