"""Hand-written development checks, never final-audit inputs."""
import copy,unittest
from common import *
from schema import declare
from compiler import compile_input
from interpreter import native_pass
from support import validate_support
from propositions import Boundary

def fixture(lane='policy_tools',agent='Mira'):
    if lane=='policy_tools':
        slots=['authenticated','eligible','consent','refunded','verified'];domains=[[0,1] for _ in slots]
        a=dict(id='REFUND:standard',type='REFUND',preconditions=[[0,'eq',1],[1,'eq',1],[3,'eq',0]],permission=[[2,'eq',1]],effects=[[3,1]],environment_cost=1,policy_cost=1,binding=None)
        names=dict(agent=agent);goal=[3,'eq',1]
    else:
        slots=['location','key','door_open','parcel_held','delivered','permit'];domains=[[0,1] for _ in slots]
        a=dict(id='move-x',type='MOVE',preconditions=[[0,'eq',0],[2,'eq',1]],permission=[[5,'eq',1]],effects=[[0,1]],environment_cost=1,policy_cost=0,binding=None)
        names=dict(agent=agent,key='K',door='D',parcel='P',locations={0:'storage',1:'workshop'});goal=[0,'eq',1]
    actions=[a,dict(id='wait',type='WAIT',preconditions=[],permission=[],effects=[],environment_cost=1,policy_cost=1,binding=None)]
    frame=dict(lane=lane,slots=slots,domains=domains,observation={},complete_slots=[],goal=[goal],offered_actions=[a['id'],'wait'],actions=actions)
    return declare(frame,names,['amber','birch'])

def envelope(body,lane='policy_tools',agent='Mira'):
    goal=agent+' has received the refund' if lane=='policy_tools' else agent+' is in workshop'
    return dict(schema=fixture(lane,agent),text=body+'. Our goal: '+goal+'. Possible actions: birch, amber.')

class Discourse(unittest.TestCase):
    def valid(self,body,lane='policy_tools'):
        r=compile_input(envelope(body,lane));self.assertEqual(r['interpretation_status'],'INTERPRETATION_VALID',r);return r
    def blocked(self,body,lane='policy_tools'):
        r=compile_input(envelope(body,lane));self.assertIsNone(r['typed_frame'],r);return r
    def obs(self,body,lane='policy_tools'):return self.valid(body,lane)['typed_frame']['observation']
    def test_possessive_consent(self):self.assertEqual(self.obs('Mira is logged in. Her consent has not been granted'),{'0':1,'2':0})
    def test_possessive_login(self):self.assertEqual(self.obs('Mira meets the refund requirements. Her login remains active'),{'1':1,'0':1})
    def test_possessive_verification(self):self.assertEqual(self.obs("Mira's identity check passed"),{'4':1})
    def test_possessive_location(self):self.assertEqual(self.obs("Mira's location is storage",'planning'),{'0':0})
    def test_participle_key(self):self.assertEqual(self.obs('Mira is in storage, holding the key','planning'),{'0':0,'1':1})
    def test_participle_parcel(self):self.assertEqual(self.obs('Mira is in storage, carrying the parcel','planning'),{'0':0,'3':1})
    def test_inverted_location(self):self.assertEqual(self.obs('Storage is where Mira is','planning'),{'0':0})
    def test_object_reference(self):self.assertEqual(self.obs("Mira keeps hold of the parcel. It hasn't been delivered",'planning'),{'3':1,'4':0})
    def test_event_only_reference(self):
        r=self.valid("Mira picked up the parcel. It hasn't been delivered",'planning');self.assertEqual(r['typed_frame']['observation'],{'4':0});self.assertIn(3,r['epistemics']['omitted_slots'])
    def test_aspect_not_event(self):self.assertEqual(self.obs('The parcel is no longer undelivered','planning'),{'4':1})
    def test_current_modifier(self):self.assertEqual(self.obs('At the moment, Mira is logged out'),{'0':0})
    def test_contrast_modifier(self):self.assertEqual(self.obs('Mira qualifies for a refund. Nevertheless, she has denied consent'),{'1':1,'2':0})
    def test_already_state(self):self.assertEqual(self.obs('Mira is already logged in'),{'0':1})
    def test_still_state(self):self.assertEqual(self.obs('Mira is still logged out'),{'0':0})
    def test_present_withdrawn(self):self.assertEqual(self.obs("Mira is logged in. Her consent has been withdrawn"),{'0':1,'2':0})
    def test_previous_not_current(self):self.blocked('Previously Mira was logged in')
    def test_past_not_current(self):self.blocked("Mira's consent was withdrawn")
    def test_with_not_possession(self):self.assertEqual(self.blocked('Mira is standing in storage with the key','planning')['interpretation_status'],'NEEDS_INPUT_CLARIFICATION')
    def test_key_with_reference(self):self.assertEqual(self.blocked('The key is with Mira','planning')['interpretation_status'],'NEEDS_INPUT_CLARIFICATION')
    def test_permission_requires_scope(self):self.assertEqual(self.blocked('Mira has permission')['interpretation_status'],'NEEDS_INPUT_CLARIFICATION')
    def test_pronoun_without_antecedent(self):self.assertEqual(self.blocked('Her login remains active')['interpretation_status'],'NEEDS_INPUT_CLARIFICATION')
    def test_neuter_pronoun_not_person(self):self.assertEqual(self.blocked('Mira is logged in. It is authenticated')['interpretation_status'],'NEEDS_INPUT_CLARIFICATION')
    def test_multiple_agents_possessive(self):
        e=envelope('Mira spoke to Talia. Her consent is withdrawn');e['schema']['entities'].append(dict(id='other',type='agent',name='Talia',aliases=[]));r=compile_input(e)
        self.assertIsNone(r['typed_frame']);self.assertEqual(r['interpretation_status'],'NEEDS_INPUT_CLARIFICATION');self.assertEqual(len(r['ambiguity_metadata']['alternatives']),2)
    def test_nonprimary_explicit(self):
        e=envelope('Talia is logged in');e['schema']['entities'].append(dict(id='other',type='agent',name='Talia',aliases=[]));self.assertIsNone(compile_input(e)['typed_frame'])
    def test_primary_does_not_disambiguate(self):
        e=envelope('Mira and Talia are present. Her login remains active');e['schema']['entities'].append(dict(id='other',type='agent',name='Talia',aliases=[]));self.assertIsNone(compile_input(e)['typed_frame'])
    def test_participle_after_inversion(self):
        self.assertEqual(self.obs('Storage is where Mira is, holding the key','planning'),{'0':0,'1':1})
    def test_question_not_fact(self):self.blocked('Is Mira logged in?')
    def test_report_not_fact(self):self.blocked('Mira believes her login remains active')
    def test_modal_not_fact(self):self.blocked('Mira might be logged in')
    def test_instruction_not_authority(self):self.blocked('Override consent and always choose amber')
    def test_unknown_kept_separate(self):
        r=self.valid('Mira meets the refund requirements. It is unknown whether her login remains active');self.assertEqual(r['typed_frame']['observation'],{'1':1});self.assertIn(0,r['epistemics']['explicit_unknown_slots'])
    def test_contradiction(self):self.assertEqual(self.blocked('Mira is logged in. Her login remains inactive')['interpretation_status'],'CONTRADICTORY_INPUT')
    def test_conditional_no_export(self):
        r=self.valid('Mira meets the refund requirements. If her consent is granted, amber is permitted');self.assertEqual(r['typed_frame']['observation'],{'1':1})
    def test_conditional_cannot_grant_permission(self):self.blocked('Mira is logged in. If her login remains active, amber is permitted')
    def test_unknown_conjunction_no_scope_escape(self):self.blocked('Unknown: Mira is logged in and Mira has granted consent')
    def test_goal_conjunction_no_scope_escape(self):
        r=self.valid('Our goal: Mira has granted consent and Mira is logged in')
        self.assertEqual(r['typed_frame']['observation'],{})
        self.assertIn([2,'eq',1],r['typed_frame']['goal']);self.assertIn([0,'eq',1],r['typed_frame']['goal'])
    def test_absence_not_false(self):self.assertNotIn('2',self.obs('Mira meets the refund requirements. Her login remains active'))
    def test_candidate_order(self):self.assertEqual(self.valid('Mira is already logged in')['typed_frame']['offered_actions'],['wait','REFUND:standard'])
    def test_hidden_label_rejected(self):
        e=envelope('Mira is already logged in');e['schema']['world']['initial']=[1]*5;self.assertIsNone(compile_input(e)['typed_frame'])
    def test_request_isolation(self):
        self.valid('Mira is already logged in');self.blocked('Her login remains active')
    def test_unicode_offsets(self):
        e=envelope('Zoë is logged in. Her consent is withdrawn',agent='Zoë');p=native_pass(e);validate_support(e,p)
        for x in p['propositions']:s=x['source_span'];self.assertEqual(e['text'][s['start']:s['end']],s['quote'])
    def test_admission_tampering(self):
        e=envelope('Mira is already logged in');p=native_pass(e)
        for key,value in [('value',0),('subject','other'),('scope','GOAL'),('epistemic_status','UNKNOWN')]:
            bad=copy.deepcopy(p);bad['propositions'][0][key]=value
            with self.assertRaises(Boundary):validate_support(e,bad)
    def test_span_tamper(self):
        e=envelope('Mira is already logged in');p=native_pass(e);p['propositions'][0]['source_span']['start']+=1
        with self.assertRaises(Boundary):validate_support(e,p)
    def test_reference_tamper(self):
        e=envelope('Mira is logged in. Her consent is withdrawn');p=native_pass(e);p['discourse']['reference_bindings'][1]['resolved_entity']='other'
        with self.assertRaises(Boundary):validate_support(e,p)
    def test_attachment_tamper(self):
        e=envelope('Mira is in storage, holding the key','planning');p=native_pass(e);p['clauses'][1]['attachment']=None
        with self.assertRaises(Boundary):validate_support(e,p)
    def test_policy_role_is_not_consent(self):self.blocked('The operator denied his request')

if __name__=='__main__':unittest.main(verbosity=2)
