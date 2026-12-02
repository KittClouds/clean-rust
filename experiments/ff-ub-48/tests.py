"""Model-free semantic invariants and public-only inference boundaries."""
import ast
import unittest
import numpy as np
from common import *
from population import generate,train_states
from surfaces import mapping,roundtrip,decoy
from runtime import executor
from verify import label,certificate

class ContractTests(unittest.TestCase):
    def test_all_evaluation_frames_and_semantics(self):
        public,truth,families=generate();self.assertEqual(len(families),300)
        for row,t in zip(public,truth):
            self.assertEqual(label(row),1)
            for current in (row['start'],next(f['child'] for f in row['facts'] if f['child'] not in (row['start'],row['goal']))):
                roundtrip(row,current,row['anchor'])
                if row['anchor']:
                    self.assertEqual(mapping(row,current,row['anchor'])[decoy(row,current)],'Entity0')
            p=executor().execute(row,lambda current:next((f['premise_id'] for f in row['facts'] if f['child']==current),12))
            self.assertTrue(p['valid']);self.assertTrue(certificate(row,p))
        bad=executor().execute(public[1],lambda _:12)
        self.assertFalse(bad['valid']);self.assertEqual(bad['reason'],'premature_stop')

    def test_training_conservation(self):
        states,schedule=train_states();self.assertEqual(len(states),1600);self.assertEqual(schedule.shape,(200,800))
        self.assertTrue(np.all(np.bincount(schedule.flatten(),minlength=3)>53000))
        for s in states:
            outgoing=[f['premise_id'] for f in s['public']['facts'] if f['child']==s['current']]
            self.assertEqual(s['target'],outgoing[0] if outgoing else 12)

    def test_inference_and_training_oracle_firewall(self):
        forbidden={'population','score','precontact','catalog','verify'}
        for name in ('infer.py','engine.py','surfaces.py','train.py','features.py'):
            tree=ast.parse((HERE/name).read_text())
            imports=[n.module for n in ast.walk(tree) if isinstance(n,ast.ImportFrom)]
            self.assertFalse(set(imports)&forbidden)
            strings=[n.value for n in ast.walk(tree) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
            self.assertFalse(any('EVAL-ORACLE' in s for s in strings))

if __name__=='__main__':unittest.main()
