"""Model-free invariants for the new surface ABI and failure attribution."""
import ast
import unittest
from common import HERE,FORMS
from population import generate
from surfaces import mapping,packets,shift_packet
from runtime import executor,language
from verify import certificate

class ContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls): cls.public,cls.truth,cls.families=generate()

    def test_all_frames_and_surface_transport(self):
        for row in self.public:
            for current in range(40):
                if current==row['goal']: continue
                a,b,c=[mapping(row,current,s) for s in ('A','B','C')]
                for entity in range(40):
                    if entity in (current,row['goal']): self.assertEqual(a[entity],b[entity]); self.assertEqual(b[entity],c[entity])
                    else:
                        self.assertNotEqual(a[entity],b[entity])
                        self.assertEqual(int(b[entity][6:])+40,int(c[entity][6:]))
                for form in FORMS:
                    pb,pc=packets(row,current,'B',form),packets(row,current,'C',form)
                    for x,y in zip(pb,pc):
                        self.assertEqual(shift_packet({k:x[k] for k in ('text','fact','question')}),{k:y[k] for k in ('text','fact','question')})

    def test_no_fallback_and_separate_downstream_stop(self):
        row=self.public[1]; target=self.truth[1]['local_target']; n=len(row['facts'])
        bad=executor().execute(row,lambda current:n)
        self.assertFalse(bad['valid']); self.assertEqual(bad['reason'],'premature_stop')
        def valid(current): return target if current==row['start'] else n
        p=executor().execute(row,valid)
        self.assertTrue(certificate(row,p)); self.assertEqual(len(p['steps']),2)
        p=executor().execute(row,lambda current:target)
        self.assertFalse(p['valid']); self.assertTrue(p['steps'][0]['accepted']); self.assertFalse(p['steps'][1]['accepted'])

    def test_neural_worker_oracle_firewall(self):
        for name in ('infer.py','engine.py','surfaces.py'):
            tree=ast.parse((HERE/name).read_text(encoding='utf-8'))
            imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&{'population','score','precontact','verify'})
            literals=[n.value for n in ast.walk(tree) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
            self.assertFalse(any('EVAL-ORACLE' in s for s in literals))

if __name__=='__main__': unittest.main()
