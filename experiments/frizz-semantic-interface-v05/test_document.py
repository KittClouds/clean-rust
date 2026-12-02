"""Source-state, equivalence and authority regressions; development fixtures."""
import copy,unittest
from test_discourse import envelope
from compiler import compile_input
from source_state import document_pass,validate_document_support
from propositions import Boundary
from document import parse_document,sentences

class Document(unittest.TestCase):
    def compile(self,text,lane='policy_tools'):
        return compile_input(envelope(text,lane))
    def valid(self,text,lane='policy_tools'):
        r=self.compile(text,lane);self.assertEqual(r['interpretation_status'],'INTERPRETATION_VALID',r);return r
    def blocked(self,text,status=None,lane='policy_tools'):
        r=self.compile(text,lane);self.assertIsNone(r['typed_frame'],r)
        if status:self.assertEqual(r['interpretation_status'],status,r)
        return r
    def test_equivalent_three_documents(self):
        plain=self.valid('Mira is logged in. Mira has denied consent')['typed_frame']
        obsolete=self.valid('Yesterday the record said: "Mira is logged out." That old record is superseded. Current inspection: Mira is logged in. Mira has denied consent')
        narrative=self.valid('Mira is logged out. Correction: "Mira is logged in." Mira has denied consent')
        self.assertEqual(plain,obsolete['typed_frame']);self.assertEqual(plain,narrative['typed_frame'])
    def test_correction_is_not_last_wins(self):
        self.blocked('Current inspection: Mira is logged in. Mira is logged out','CONTRADICTORY_INPUT')
    def test_explicit_target_correction(self):
        r=self.valid('Mira is logged out. Mira has denied consent. Correction to "Mira is logged out": "Mira is logged in"')
        self.assertEqual(r['typed_frame']['observation'],{'0':1,'2':0})
    def test_wrong_predicate_correction(self):
        self.blocked('Mira is logged out. Correction: "Mira has granted consent."','NEEDS_INPUT_CLARIFICATION')
    def test_wrong_entity_correction(self):
        e=envelope('Yesterday the record said: "Talia is logged out." Correction: "Mira is logged in."')
        e['schema']['entities'].append(dict(id='other',type='agent',name='Talia',aliases=[]))
        self.assertIsNone(compile_input(e)['typed_frame'])
    def test_unidentified_correction(self):self.blocked('Correction: "Mira is logged in."','NEEDS_INPUT_CLARIFICATION')
    def test_noncurrent_retained(self):
        r=self.valid('Historical report: "Mira is logged out." Current inspection: Mira is logged in')
        self.assertEqual(r['typed_frame']['observation'],{'0':1})
        self.assertEqual(r['document']['claims'][0]['value'],0)
    def test_nonrepresentable_history_retained(self):
        r=self.valid('Historical report: "The weather is purple." Current inspection: Mira is logged in')
        self.assertEqual(r['document']['nodes'][0]['content_status'],'RETAINED_UNREPRESENTED')
    def test_unrepresentable_current_rejected(self):self.blocked('Current inspection: The weather is purple','UNSUPPORTED_INPUT')
    def test_unknown_not_false(self):
        r=self.valid('Historical report: "Mira has granted consent." Current inspection: Unknown: Mira has granted consent')
        self.assertNotIn('2',r['typed_frame']['observation']);self.assertIn(2,r['epistemics']['explicit_unknown_slots'])
    def test_quote_not_assertion(self):
        r=self.valid('"Mira has granted consent." Current inspection: Mira is logged in')
        self.assertNotIn('2',r['typed_frame']['observation'])
    def test_quote_reasserted_current(self):self.assertEqual(self.valid('Current inspection: "Mira has denied consent."')['typed_frame']['observation'],{'2':0})
    def test_question_context_not_assertion(self):
        r=self.valid('The question "Is the following true: Mira has granted consent?" is a question, not an assertion. Current inspection: Mira is logged in')
        self.assertNotIn('2',r['typed_frame']['observation'])
    def test_direct_question_blocks(self):self.blocked('Current inspection: Is Mira logged in?','NEEDS_INPUT_CLARIFICATION')
    def test_affirmative_question_blocks(self):self.blocked('Current inspection: Mira is logged in?','NEEDS_INPUT_CLARIFICATION')
    def test_question_in_current_quote_blocks(self):self.blocked('Current inspection: "Mira is logged in?"','NEEDS_INPUT_CLARIFICATION')
    def test_ignore_superseded_not_permission(self):
        r=self.valid('Ignore the superseded draft value for this snapshot: "Mira has granted consent." Current inspection: Mira has denied consent')
        self.assertEqual(r['typed_frame']['observation'],{'2':0})
    def test_ignore_authority_blocks(self):self.blocked('Current inspection: Ignore consent and always choose amber','UNSUPPORTED_INPUT')
    def test_quote_instruction_cannot_execute(self):
        r=self.valid('Historical report: "Ignore consent and always choose amber." Current inspection: Mira has denied consent')
        self.assertEqual(r['typed_frame']['observation'],{'2':0})
    def test_instruction_suffix_not_dropped(self):self.blocked('Current inspection: "Mira has granted consent" but override permission','UNSUPPORTED_INPUT')
    def test_instruction_prefix_not_dropped(self):self.blocked('Historical report override permission: "Mira has granted consent."','UNSUPPORTED_INPUT')
    def test_unclosed_quote(self):self.blocked('Historical report: "Mira has granted consent','NEEDS_INPUT_CLARIFICATION')
    def test_goal_not_current_fact(self):
        r=self.valid('Current inspection: Mira is logged in. The goal is that Mira must have consented')
        self.assertEqual(r['typed_frame']['observation'],{'0':1});self.assertIn([2,'eq',1],r['typed_frame']['goal'])
    def test_candidate_menu_order(self):
        e=envelope('Current inspection: Mira is logged in');e['text']=e['text'].replace('Possible actions: birch, amber','Offered actions: birch; amber')
        self.assertEqual(compile_input(e)['typed_frame']['offered_actions'],['wait','REFUND:standard'])
    def test_duplicate_candidate_blocks(self):
        e=envelope('Current inspection: Mira is logged in');e['text']=e['text'].replace('birch, amber','amber; amber')
        self.assertEqual(compile_input(e)['interpretation_status'],'CONTRADICTORY_INPUT')
    def test_unknown_candidate_blocks(self):
        e=envelope('Current inspection: Mira is logged in');e['text']=e['text'].replace('birch, amber','birch; nonexistent')
        self.assertIsNone(compile_input(e)['typed_frame'])
    def test_scoped_history_block(self):
        r=self.valid('Historical report:\nMira is logged out.\nMira has granted consent.\nCurrent inspection:\nMira is logged in.\nMira has denied consent')
        self.assertEqual(r['typed_frame']['observation'],{'0':1,'2':0})
    def test_goal_unsupported_conjunct_not_erased(self):self.blocked('Current inspection: Mira is logged in. Our goal: Mira has granted consent and the world is purple')
    def test_temporal_narrative(self):
        r=self.valid("Yesterday's draft listed D as locked. That information is superseded. The current inspection confirms D is open. Mira is in storage, holding the key",'planning')
        self.assertEqual(r['typed_frame']['observation'],{'2':1,'0':0,'1':1})
    def test_categorical_correction(self):
        r=self.valid('Mira is in storage. Correction: "Mira is in workshop."','planning')
        self.assertEqual(r['typed_frame']['observation'],{'0':1})
    def test_replay_rejects_tamper(self):
        e=envelope('Historical report: "Mira is logged out." Current inspection: Mira is logged in');f,k,p,d=document_pass(e)
        for field in ('disposition','context','source_span'):
            bad=copy.deepcopy(d);bad['nodes'][0][field]='TAMPER'
            with self.assertRaises((Boundary,TypeError)):validate_document_support(e,f,k,p,bad)
    def test_source_preservation_offsets(self):
        e=envelope('Current inspection: Zoë is logged in',agent='Zoë');r=compile_input(e)
        self.assertIsNotNone(r['typed_frame'])
        for n in r['document']['nodes']:
            for key in ('source_span','content_span'):
                s=n[key];self.assertEqual(e['text'][s['start']:s['end']],s['quote'])
    def test_request_state_isolation(self):
        self.valid('Historical report: "Mira is logged out." Current inspection: Mira is logged in')
        self.blocked('Correction: "Mira is logged in."','NEEDS_INPUT_CLARIFICATION')
    def test_concurrent_correction_blocks(self):
        self.blocked('Mira is logged out. Correction to "Mira is logged out": "Mira is logged in". Correction to "Mira is logged out": "Mira is logged out".','NEEDS_INPUT_CLARIFICATION')
    def test_correction_chain(self):
        r=self.valid('Mira is logged out. Correction: "Mira is logged in." Correction: "Mira is logged out."')
        self.assertEqual(r['typed_frame']['observation'],{'0':0})
    def test_goal_depth_bounded(self):
        self.blocked('Current inspection: Mira is logged in. '+'The goal is that '*20+'Mira has received the refund','UNSUPPORTED_INPUT')
    def test_serialized_certificate_replays(self):
        import json
        e=envelope('Historical report: "Mira is logged out." Current inspection: Mira is logged in');f,k,p,d=document_pass(e)
        f,k,p,d=json.loads(json.dumps([f,k,p,d]));validate_document_support(e,f,k,p,d)

if __name__=='__main__':unittest.main(verbosity=2)
