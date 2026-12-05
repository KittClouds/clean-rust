"""Contract, monotone competition and dynamic STOP-index tests."""
import ast
import unittest
import numpy as np
from common import *
from data import generate,catalogs,audit
from runtime import coordinates,language,executor

class Contracts(unittest.TestCase):
    def test_nested_population(self):
        p,t,f=generate(); texts,ids=catalogs(p); a=audit(p,t,f,texts,ids)
        self.assertEqual(a['graph_certificates'],360)

    def test_exact_old_interface(self):
        old=frozen('runtime',UB40)
        for current in range(40):
            for goal in range(40): self.assertEqual(coordinates({'goal':goal},current),old.coordinates({'goal':goal},current))
        self.assertEqual(sha(HERE/'executor.py'),sha(UB25/'source/executor.py'))
        self.assertEqual(language().test()['direction_roundtrips'],4680)

    def test_variable_stop_and_rejection(self):
        p,t,f=generate()
        for n in COUNTS:
            a,b=p[n][:2]
            good=executor().execute(a,lambda current:n)
            self.assertTrue(good['valid'])
            bad=executor().execute(b,lambda current:n)
            self.assertFalse(bad['valid']); self.assertEqual(bad['reason'],'premature_stop')
            good=executor().execute(b,lambda current:t[n][1]['edited_slot'] if current==b['start'] else n)
            self.assertTrue(good['valid']); self.assertTrue(executor().verify_proof(b,good))

    def test_score_competition(self):
        stop=.1; base=np.array([-2.,-3.,-4.]); added=np.array([-1.,.2])
        old=stop-base.max(); new=stop-np.concatenate((base,added)).max()
        self.assertLessEqual(new,old); self.assertLess(new,0)
        self.assertEqual(int(np.append(np.concatenate((base,added)),stop).argmax()),4)

    def test_no_oracle_in_inference(self):
        for name in ('predict.py','runtime.py','benchmark.py','extract.py'):
            tree=ast.parse((HERE/name).read_text(encoding='utf-8'))
            modules=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(modules)&{'data','score','prepare','tests'})

if __name__=='__main__': unittest.main()
