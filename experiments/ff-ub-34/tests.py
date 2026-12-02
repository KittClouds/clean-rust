"""Instrument controls before fitting; no neural evaluation contact."""
import unittest
from common import *
from data import generate,catalog,audit,retrieve

class ContractTests(unittest.TestCase):
    def test_three_grammars_preserve_ordered_edges(self):
        language=frozen('language',UB26)
        for form in FORMS:
            for a,b in ((0,1),(1,0),(12,35)):
                self.assertEqual(language.parse(language.render(a,b,form)['fact']),(a,b))

    def test_retrieval_does_not_filter_wrong_direction(self):
        worlds,_,_=generate(); ref0,_,inc0,_=worlds[:4]
        self.assertEqual(retrieve(ref0,1)['source'],ref0['edges'][1]['destination'])
        self.assertEqual(retrieve(inc0,1)['source'],1)
        self.assertEqual(retrieve(inc0,1),retrieve({**inc0,'goal':39},1))

    def test_matched_inputs_balance_and_disjointness(self):
        worlds,truth,families=generate(); texts,ids,_=catalog(worlds)
        r=audit(worlds,truth,families,texts,ids)
        self.assertTrue(r['initial_edges_goals_names_nuisance_syntax_and_positive_packets_matched'])
        self.assertEqual(r['TRAIN_EVAL_text_graph_family_seed_overlap'],0)

if __name__=='__main__': unittest.main()
