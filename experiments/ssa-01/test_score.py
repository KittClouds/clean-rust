import copy,unittest
from semantic import graph,claim
from test_semantic import fixture
from score import case,aggregate,pair

class ScoringTests(unittest.TestCase):
    def setup_graph(self):
        r=fixture('Nia consented and was verified.')
        cs=[claim('CONSENT',dict(agent='p7'),[0,13]),claim('IDENTITY_VERIFIED',dict(agent='p7'),[18,len(r['text'])])]
        return r,cs,graph(r,cs)
    def test_joint_not_marginal(self):
        r,cs,g=self.setup_graph();cs[0]['relation']='IDENTITY_VERIFIED';cs[1]['relation']='CONSENT'
        # Identical truth coordinates here make exchange semantically equivalent;
        # varying knowledge establishes distinct complete propositions instead.
        g['claims'][0]['time']='PAST';cs[0]['time']='PAST'
        p=graph(r,cs);s=case(r,g,p)
        self.assertEqual(s['coordinates']['relation']['correct'],2)
        self.assertEqual(s['joint']['correct'],0);self.assertFalse(s['meaning_exact'])
    def test_duplicate_cannot_hide_missing_claim(self):
        r,cs,g=self.setup_graph();p=graph(r,[cs[0],cs[0]])
        s=case(r,g,p);self.assertEqual(s['joint']['correct'],1)
        self.assertEqual(s['joint']['missed'],1);self.assertFalse(s['meaning_exact'])
    def test_malformed_counts_all_misses(self):
        r,cs,g=self.setup_graph();p=copy.deepcopy(g);p['edges'].pop()
        s=case(r,g,p);self.assertEqual(s['joint']['missed'],2);self.assertIsNotNone(s['invalid_prediction'])
    def test_no_cartesian_predicate_confusions(self):
        r,cs,g=self.setup_graph();self.assertEqual(case(r,g,g)['predicate_confusions'],[])
    def test_refusal_not_coverage(self):
        r,cs,g=self.setup_graph();s=case(r,g,graph(r,[]));a=aggregate([s])
        self.assertEqual(a['joint']['recall'],0);self.assertIsNone(a['joint']['precision'])
        self.assertEqual(a['meaning_exact_cases'],0)
    def test_evidence_separate(self):
        r,cs,g=self.setup_graph();cs[0]['evidence_intervals']=[[0,12]]
        s=case(r,g,graph(r,cs));self.assertTrue(s['meaning_exact']);self.assertFalse(s['graph_exact'])
    def test_pair_requires_change_and_invariants(self):
        r=fixture('Nia consented.');a=graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])])])
        b=graph(r,[claim('CONSENT',dict(agent='p7'),[0,len(r['text'])],polarity='NEGATIVE')])
        correspondence={e['id']:e['id'] for e in r['entities']}
        s=pair([r,r],[a,b],[a,a],correspondence)
        self.assertFalse(s['pair_exact']);self.assertFalse(s['changed_coordinates_correct'])
        self.assertTrue(s['invariant_coordinates_correct'])
        self.assertTrue(pair([r,r],[a,b],[a,b],correspondence)['pair_exact'])
    def test_pair_cardinality_and_referents_fail_closed(self):
        r,cs,g=self.setup_graph()
        with self.assertRaises(ValueError):pair([r],[g],[g],{})
        with self.assertRaises(ValueError):pair([r,r],[g,g],[g,g],{'p7':'p7'})
    def test_pair_needs_complete_constituent_exactness(self):
        r=fixture('Nia owns the key. Devon has...')
        cs=[claim('OWNS',dict(agent='p7',object='k8'),[0,17])]
        a=graph(r,cs,[dict(span=[18,len(r['text'])],reason='INCOMPLETE_ASSERTION')])
        b=graph(r,cs)
        s=pair([r,r],[a,a],[b,b],{e['id']:e['id'] for e in r['entities']})
        self.assertTrue(s['both_meanings_exact']);self.assertFalse(s['pair_exact'])

if __name__=='__main__':unittest.main()
