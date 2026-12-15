"""Finite-contract regression tests; no model/target fitting."""
import unittest
from common import *
from data import generate,catalog,audit

class ContractTests(unittest.TestCase):
    def test_all_grammatical_directions(self):
        language=frozen('language',UB26)
        for form in FORMS:
            for a,b in ((0,1),(1,0),(12,35)):
                self.assertEqual(language.parse(language.render(a,b,form)['fact']),(a,b))

    def test_incident_retrieval_includes_backward_edge(self):
        retrieve=frozen('interface',UB32).retrieve; worlds,_,_=generate()
        row=worlds[0]; edge=retrieve(row,1)
        self.assertEqual(edge['source'],1)
        self.assertEqual(edge['destination'],row['edges'][1]['destination'])
        self.assertEqual(edge,retrieve({**row,'goal':39},1))

    def test_prospective_population_and_collision_invariants(self):
        worlds,truth,families=generate(); texts,ids,_=catalog(worlds)
        receipt=audit(worlds,truth,families,texts,ids)
        self.assertEqual(receipt['conflicting_text_labels'],0)
        self.assertEqual(receipt['TRAIN_EVAL_text_graph_family_seed_overlap'],0)

if __name__=='__main__': unittest.main()
