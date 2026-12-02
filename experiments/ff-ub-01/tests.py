import sys
import unittest
from common import *
from english import render
sys.path.insert(0,str(REPO/'experiments/ff-s15-bank-expanded-01'))
from teacher import observable_clause

class ProjectionTests(unittest.TestCase):
    def setUp(self):
        self.o={'observed_relations':[{'predicate':'AT','args':['e0','e1'],'polarity':True}],
                'complete_slots':[['location','e0']],'scheduled_observations':[],
                'tick':0,'bindings':[{'id':f'e{i}'} for i in range(4)]}
    def test_truth_negation_unknown(self):
        self.assertEqual(observable_clause(('AT','e0','e1'),False,self.o),'SATISFIED')
        self.assertEqual(observable_clause(('AT','e0','e2'),False,self.o),'VIOLATED')
        self.assertEqual(observable_clause(('AT','e3','e1'),False,self.o),'UNKNOWN')
        self.assertEqual(observable_clause(('AT','e3','e1'),True,self.o),'UNKNOWN')
    def test_projection_never_reads_truth(self):
        q=('AT','e0','e1');base=render(self.o,q,False,'fixture')
        mutated={**self.o,'canonical_world':{'secret':'forbidden'},'teacher':{'answer':'FALSE'}}
        self.assertEqual(base,render(mutated,q,False,'fixture'))
    def test_renaming_consistent(self):
        q=('AT','e0','e1');r=render(self.o,q,False,'fixture','renamed');n=r['entity_names']
        self.assertIn(n['e0'],r['question']);self.assertIn(n['e1'],r['question'])
        self.assertIn(f"{n['e0']} is at {n['e1']}",r['observation_text'])
    def test_query_does_not_change_observation(self):
        a=render(self.o,('AT','e0','e1'),False,'fixture')
        b=render(self.o,('AT','e3','e1'),True,'fixture')
        self.assertEqual(a['observation_text'],b['observation_text'])

if __name__=='__main__':unittest.main()
