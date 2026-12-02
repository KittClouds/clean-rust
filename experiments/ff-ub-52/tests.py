"""Synthetic precontact tests; no model or evaluation-score access."""
import unittest,json,ast
from common import *
from surfaces import packet,language
from population import generate
class TestContract(unittest.TestCase):
    def test_roles(self):
        for form in FORMS:
            for direction in ('IN','OUT'):
                for q in (17,1):
                    p=packet(17,1,form,direction,q,3)
                    self.assertEqual(language().parse(p['fact']),(17,1) if direction=='OUT' else (1,17))
                    self.assertIn('container of Entity'+str(q)+'?',p['question'])
                    self.assertIn('goal is Entity3.',p['question'])
    def test_goal_only_change(self):
        for form in FORMS:
            a=packet(17,1,form,'IN',1,1);b=packet(17,1,form,'IN',1,3)
            self.assertEqual(a['fact'],b['fact']);self.assertEqual(a['question'].rsplit('Entity',1)[0],b['question'].rsplit('Entity',1)[0])
    def test_population(self):
        p,t,f,g=generate(dict(matched_neutral=2,changed_neutral=3))
        self.assertEqual(len(p),9648);self.assertEqual(len(set(r['probe_id'] for r in p)),len(p))
        self.assertEqual(len(g),180);self.assertEqual(len(f),60)
        self.assertEqual(json.loads(json.dumps(g)),g)
        for row in g:self.assertEqual(len(set(f['child'] for f in row['facts'])),12)
        for x,y in zip(p,t):self.assertEqual(y['applicable'],language().parse(x['fact'])[0]==x['query_alias'])
    def test_inference_firewall(self):
        s=(HERE/'infer.py').read_text()
        for banned in ('EVAL-ORACLE','REGRESSION-EXPECTED','score.py','language().parse','optimizer','backward('):self.assertNotIn(banned,s)
    def test_frozen_feature_math(self):
        def methods(path):
            tree=ast.parse(path.read_text());cls=next(n for n in tree.body if isinstance(n,ast.ClassDef) and n.name=='Engine')
            return {n.name:ast.dump(n) for n in cls.body if isinstance(n,ast.FunctionDef)}
        a=methods(HERE/'engine.py');b=methods(UB51/'source/engine.py')
        for name in ('batch','probe'):self.assertEqual(a[name],b[name])
    def test_markdown_escape(self):
        from finish import cell
        self.assertEqual(cell('a|b'),'a/b')
if __name__=='__main__':unittest.main()
