"""Model-free ABI tests: all four surfaces, dynamic questions and no fallback."""
import ast
import unittest
from common import HERE,FORMS
from population import generate
from surfaces import mapping,packets,anchor_packet,ANCHORS,SURFACES
from runtime import executor
from verify import certificate

class ContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.public,cls.truth,cls.families=generate()

    def test_surfaces_and_dynamic_question(self):
        for row in self.public:
            for current in range(40):
                if current==row['goal']:continue
                reference=mapping(row,current,'A')
                for surface in SURFACES:
                    m=mapping(row,current,surface);c,g=ANCHORS[surface]
                    self.assertEqual(m[current],'Entity'+str(c));self.assertEqual(m[row['goal']],'Entity'+str(g))
                    self.assertEqual(len(set(m.values())),40)
                    for k in range(40):
                        if k not in (current,row['goal']):self.assertEqual(m[k],reference[k])
                    for form in FORMS:
                        a,b=packets(row,current,'A',form),packets(row,current,surface,form)
                        for x,y in zip(a,b):
                            self.assertEqual(anchor_packet({k:x[k] for k in ('text','fact','question')},surface),{k:y[k] for k in ('text','fact','question')})
                            self.assertEqual(y['question'],f'Which premise gives the immediate container of Entity{c}? The goal is Entity{g}.')

    def test_no_fallback_and_first_failure(self):
        row=self.public[1];target=self.truth[1]['local_target']
        early=executor().execute(row,lambda _:12);self.assertFalse(early['valid']);self.assertEqual(early['reason'],'premature_stop')
        correct=executor().execute(row,lambda cur:target if cur==row['start'] else 12)
        self.assertTrue(certificate(row,correct));self.assertEqual(len(correct['steps']),2)
        late=executor().execute(row,lambda _:target);self.assertTrue(late['steps'][0]['accepted']);self.assertFalse(late['valid'])

    def test_neural_worker_oracle_firewall(self):
        for name in ('infer.py','engine.py','surfaces.py'):
            tree=ast.parse((HERE/name).read_text(encoding='utf-8'))
            imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&{'population','score','precontact','verify'})
            literals=[n.value for n in ast.walk(tree) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
            self.assertFalse(any('EVAL-ORACLE' in s for s in literals))

if __name__=='__main__':unittest.main()
