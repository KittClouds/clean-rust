"""Model-free surface, cross-probe and oracle-firewall invariants."""
import ast
import unittest
from common import HERE,FORMS
from population import generate
from surfaces import mapping,packets,cross_packet,swap_packet,first_nonquery,SURFACES
from runtime import language,executor

class ContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):cls.public,cls.truth,cls.families=generate()

    def test_injective_world_surfaces(self):
        for row in self.public:
            for current in range(40):
                if current==row['goal']:continue
                a=mapping(row,current,'A',17)
                for s in SURFACES:
                    m=mapping(row,current,s,17);ca=17 if s=='F' else 80 if s=='U' else 0
                    self.assertEqual(m[current],'Entity'+str(ca));self.assertEqual(m[row['goal']],'Entity1')
                    self.assertEqual(len(set(m.values())),40)
                    for entity in range(40):
                        if entity not in (current,row['goal']):
                            self.assertEqual(m[entity],'Entity82' if s=='N' and entity==first_nonquery(row,current) else a[entity])

    def test_crossed_packets_and_rejection(self):
        for form in FORMS:
            a=language().render(0,42,form)
            for q,p in ((0,0),(80,80),(0,80),(80,0)):
                r=cross_packet(a,q,p)
                self.assertEqual(language().parse(r['fact']),(p,42))
                self.assertIn('container of Entity'+str(q)+'?',r['question'])
                self.assertEqual(r['text'],'Premise: '+r['fact']+'\nQuestion: '+r['question'])
            self.assertEqual(swap_packet(swap_packet(a,0,17),0,17),a)
        bad=executor().execute(self.public[1],lambda _:12)
        self.assertFalse(bad['valid']);self.assertEqual(bad['reason'],'premature_stop')

    def test_neural_worker_oracle_firewall(self):
        for name in ('infer.py','engine.py','surfaces.py'):
            tree=ast.parse((HERE/name).read_text(encoding='utf-8'))
            imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&{'population','score','precontact','catalog','probe_analysis','verify'})
            strings=[n.value for n in ast.walk(tree) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
            self.assertFalse(any('EVAL-ORACLE' in s or 'PROBE-ORACLE' in s for s in strings))

if __name__=='__main__':unittest.main()
