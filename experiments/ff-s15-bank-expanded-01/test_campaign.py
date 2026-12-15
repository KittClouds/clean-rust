import unittest,copy
from campaign import *
from worlds import *
from teacher import *
from instrument import verify,verify_distances
from render import *

class CampaignTests(unittest.TestCase):
    def sample(self,stage,i=0,sibling=0):
        w=build_world('DEV',stage,i,sibling);w['stage']=stage
        obs,t=teach(w);return w,obs,t
    def test_all_types_and_stages(self):
        for stage in STAGES:
            for i in range(36):
                for sib in range(2):
                    w,o,t=self.sample(stage,i,sib);verify(w,o,t);verify_distances(w,t)
    def test_renderer_roundtrip(self):
        for stage in STAGES:
            _,obs,_=self.sample(stage)
            for family in FAMILIES: self.assertEqual(parse(render(obs,family)['input_text'],family),obs)
    def test_identical_uncertainty_twins(self):
        for i in range(80):
            a,oa,ta=self.sample('uncertainty',i,0);b,ob,tb=self.sample('uncertainty',i,1)
            self.assertEqual(oa,ob)
            self.assertNotEqual(a['state'],b['state'])
            self.assertTrue(any(c['observable_legality']=='UNRESOLVED' for c in ta['candidates']))
    def test_hidden_truth_mask(self):
        _,_,t=self.sample('uncertainty')
        self.assertFalse(t['selected_action_eligible'])
        for c in t['candidates']:self.assertFalse(any(c['canonical_training_available'].values()))
    def test_negative_clause(self):
        self.assertEqual(compose(['SATISFIED','UNKNOWN']),'UNRESOLVED')
        self.assertEqual(compose(['VIOLATED','UNKNOWN']),'CERTAIN_ILLEGAL')
        self.assertEqual(compose([]),'CERTAIN_LEGAL')
    def test_comparison_density(self):
        for i in range(48):
            _,_,t=self.sample('same-type-comparison',i)
            self.assertGreaterEqual(t['metadata']['same_type_legal_count'],3)
            self.assertGreaterEqual(t['metadata']['consequence_diversity'],2)
    def test_composed_failure(self):
        self.assertTrue(any(self.sample('legality-composed',i,1)[2]['metadata']['focus_failed_clauses']>=2 for i in range(36)))
    def test_real_composition(self):
        self.assertTrue(any((self.sample('integration',i)[2]['metadata']['composition_depth'] or 0)>=2 for i in range(24)))
    def test_timed_wait_not_false_deadend(self):
        _,_,t=self.sample('grounding',8)
        wait=next(c for c in t['candidates'] if c['action_type']=='WAIT')
        self.assertTrue(wait['canonical']['goal_progressing']);self.assertFalse(wait['canonical']['dead_end'])
    def test_fresh_split_namespace(self):
        a,_,_=self.sample('grounding');b=build_world('TRAIN','grounding',0,0)
        self.assertNotEqual(a['names'],b['names'])
    def test_selected_semantic_eligibility(self):
        for stage in STAGES:
            _,_,t=self.sample(stage,3)
            self.assertEqual(t['selected_action_eligible'],len(t['optimal_action_ids'])==1 and not t['disposition']=='UNRESOLVED')

    def test_path_counts_decoupled(self):
        counts=[]
        for i in range(6):
            w,obs,t=self.sample('same-type-comparison',4*i)
            counts.append((len(w['names']),len(w['state']),len(obs['actions']),len(obs['transition_actions'])))
        self.assertEqual(len(set(counts)),1)
    def test_all_optimal_candidates_in_root_menu(self):
        for i in range(24):
            w,o,t=self.sample('integration',i)
            self.assertEqual([a['id'] for a in o['actions']],[c['candidate_id'] for c in t['candidates']])
            if t['global']['remaining_cost'] not in (None,0):self.assertTrue(t['optimal_action_ids'])

if __name__=='__main__':unittest.main()
