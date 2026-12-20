"""Model-free packing, graph and inference-firewall checks."""
import ast
import unittest
from common import *
from data import generate,catalogs,audit
from engine import packing

class Contracts(unittest.TestCase):
    def test_population(self):
        p,t,f=generate(); x,i=catalogs(p); r=audit(p,t,f,x,i)
        self.assertEqual(r['graph_certificates'],360)
        self.assertEqual(r['prior_graph_matches'],0)

    def test_packing(self):
        packets=[dict(text=str(i),premise_id=i) for i in range(12)]
        table={}; replace={}
        for i,p in enumerate(packets):
            src=[dict(text='companion'+str(i)+str(j)) for j in range(4)]
            src[i%4]=p; table[p['text']]=(('source',i),src,i%4,32)
            for r in src: replace[r['text']]=dict(text='replacement'+r['text'])
        for lane in ('R','S','G'):
            batches=packing(packets,table,lane,replace)
            self.assertEqual(len(batches),3 if lane=='G' else 12)
            found=[]
            for payload,length,targets in batches:
                for i,slot in targets:
                    self.assertEqual(payload[slot],packets[i]); self.assertEqual(slot,i%4); found.append(i)
            self.assertEqual(sorted(found),list(range(12)))

    def test_firewall(self):
        for name in ('engine.py','base_engine.py','sources.py','panels.py','infer.py','timing.py'):
            tree=ast.parse((HERE/name).read_text(encoding='utf-8'))
            modules=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(modules)&{'data','score','prepare','tests'})

if __name__=='__main__': unittest.main()
