"""Model-free contract and rejecting-executor tests."""
import ast
import unittest
from common import *
from data import generate,oracle,closure,catalogs,audit
from runtime import executor,coordinates,language

class Contracts(unittest.TestCase):
    def test_counterfactual_population(self):
        public,truth,families=generate()
        history=list(rows(UB40/'HISTORICAL-PUBLIC.jsonl'))
        texts,ids=catalogs(public,history)
        r=audit(public,truth,families,history,texts,ids)
        self.assertEqual(r['graph_oracle_certificates'],180)

    def test_exact_old_abi(self):
        old=frozen('runtime',UB40)
        a=ast.dump(ast.parse((HERE/'runtime.py').read_text()).body[4],include_attributes=False)
        # Behavioral identity across every public current/goal assignment.
        for goal in range(40):
            for current in range(40): self.assertEqual(coordinates({'goal':goal},current),old.coordinates({'goal':goal},current))
        self.assertEqual(sha(HERE/'executor.py'),sha(UB25/'source/executor.py'))
        self.assertEqual(language().test()['direction_roundtrips'],4680)

    def test_no_fallback(self):
        p,t,_=generate(); row=p[1]
        bad=executor().execute(row,lambda cur:12)
        self.assertFalse(bad['valid']); self.assertEqual(bad['reason'],'premature_stop')
        bad=executor().execute(p[0],lambda cur:t[0]['trap_slot'])
        self.assertFalse(bad['valid']); self.assertEqual(bad['reason'],'wrong_subject_or_cycle')

    def test_inference_has_no_oracle_import(self):
        for name in ('predict.py','runtime.py','extract.py'):
            tree=ast.parse((HERE/name).read_text())
            imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&{'data','score','prepare','tests'})

if __name__=='__main__': unittest.main()
