"""Meaning and fidelity regression tests; synthetic controls are not audit truth."""
import unittest,tempfile,subprocess
from pathlib import Path
from unittest.mock import patch
from util import *
from explicit import classify
from review import extract
from composition import composed,parts
from ancestor import old
from input_adapter import parser_input,provenance

class Semantics(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows={r['id']:r for r in lines(PACKAGE/'development-corpus-v02/INPUTS.jsonl')}
        cls.refs={r['id']:r for r in lines(PACKAGE/'development-corpus-v02/REFERENCES.jsonl')}
    def row(self,name):return dict(self.rows['v09-dev:'+name])
    def scan(self,r):
        with tempfile.TemporaryDirectory(prefix='frizz-v09-test-') as temp:
            root=Path(temp);jsonl(root/'in.jsonl',[r]);p=subprocess.run([str(SCANNER),str(root/'in.jsonl'),str(root/'out.jsonl')],capture_output=True)
            self.assertEqual(p.returncode,0,p.stderr);return next(lines(root/'out.jsonl'))
    def test_reference_entities_exist(self):
        for id,r in self.rows.items():
            ids={e['id'] for e in r['schema']['entities']}
            for p in self.refs[id]['propositions']:
                self.assertIn(p['subject'],ids)
                if p['object'] is not None:self.assertIn(p['object'],ids)
    def test_policy_distinctions(self):
        for name,predicate in [('consent-true','CONSENT'),('verified-identity','VERIFIED'),('authenticated1','AUTHENTICATED'),('eligible1','ELIGIBLE'),('refunded1','REFUNDED')]:
            r=classify(self.row(name));self.assertEqual(r['status'],'EXTRACTED');self.assertEqual(r['propositions'][0]['predicate'],predicate)
    def test_boolean_false_is_known(self):
        p=classify(self.row('consent-false'))['propositions'][0];self.assertEqual((p['value'],p['epistemic_status'],p['polarity']),(0,'KNOWN','NEGATIVE'))
    def test_unknown_not_false(self):
        p=classify(self.row('consent-unknown'))['propositions'][0];self.assertEqual((p['predicate'],p['value'],p['epistemic_status'],p['polarity']),('CONSENT',None,'UNKNOWN','UNSPECIFIED'))
    def test_unknown_literal(self):self.assertIsNone(classify(self.row('consent-unknown-literal'))['propositions'][0]['value'])
    def test_known_assertion_in_unknown_source_conflicts(self):
        r=self.row('consent-true');r['source_status']='unknown';self.assertEqual(classify(r)['status'],'CONTRADICTORY_INPUT')
    def test_ownership_unsupported(self):self.assertEqual(classify(self.row('ownership'))['status'],'UNSUPPORTED_INPUT')
    def test_transfer_not_possession(self):self.assertEqual(classify(self.row('transfer'))['status'],'UNSUPPORTED_INPUT')
    def test_permission_not_completion(self):self.assertEqual(classify(self.row('permission-not-completion'))['status'],'UNSUPPORTED_INPUT')
    def test_reported_role_binding(self):
        a=classify(self.row('reported-consent'))['propositions'][0];b=classify(self.row('reported-reverse'))['propositions'][0]
        self.assertNotEqual(a['subject'],b['subject']);self.assertEqual((a['scope'],b['scope']),('REPORTED_CLAIM','REPORTED_CLAIM'))
        r=self.row('reported-consent');r['source_status']='reported';self.assertEqual(classify(r)['propositions'][0]['scope'],'REPORTED')
    def test_historical_not_current(self):self.assertEqual(classify(self.row('historical-possession'))['propositions'][0]['scope'],'HISTORICAL')
    def test_all_conjuncts(self):self.assertEqual(len(composed(self.row('composition'),'explicit')['propositions']),2)
    def test_goal_scope_all_conjuncts(self):
        ps=composed(self.row('goals'),'explicit')['propositions'];self.assertEqual(len(ps),2);self.assertEqual({p['scope'] for p in ps},{'GOAL'})
    def test_unsupported_conjunct_blocks(self):
        got=composed(self.row('unsupported-conjunct'),'explicit');self.assertEqual(got['status'],'UNSUPPORTED_INPUT');self.assertEqual(got['propositions'],[]);self.assertEqual(len(got['partial_propositions']),1)
    def test_contradiction(self):self.assertEqual(composed(self.row('contradiction'),'explicit')['status'],'CONTRADICTORY_INPUT')
    def test_no_sentence_subject_invention(self):self.assertEqual(composed(self.row('no-sentence-inheritance'),'explicit')['status'],'UNSUPPORTED_INPUT')
    def test_exact_child_provenance(self):
        r=self.row('composition');cs=parts(r)
        for c in cs:self.assertEqual(r['text'][c['source_span']['start']:c['source_span']['end']],c['source_span']['quote'])
        self.assertEqual(cs[1]['text'],'eligible');self.assertEqual(cs[1]['interpretation_text'],'Mira is eligible')
    def test_menu_complete_order(self):
        r=self.row('menu');got=composed(r,'explicit');self.assertEqual(got['status'],'EXTRACTED');self.assertEqual([c['candidate_id'] for c in got['candidates']],[c['candidate_id'] for c in self.refs[r['id']]['candidates']])
    def test_menu_condition_not_dropped(self):self.assertEqual(composed(self.row('menu-condition'),'explicit')['status'],'UNSUPPORTED_INPUT')
    def test_review_success_is_not_bypass(self):
        r=self.row('consent-unknown');bad=dict(status='EXTRACTED',propositions=[dict(classify(self.row('verified0'))['propositions'][0])],issues=[])
        with patch('review.baseline',return_value=bad),patch('review.challenge',return_value=dict(agrees_with_certificate=False)):
            got=extract(r,'reviewed');self.assertEqual(got['propositions'][0]['predicate'],'CONSENT');self.assertIsNone(got['propositions'][0]['value']);self.assertTrue(got['trace']['proposal_overridden'])
    def test_review_blocks_ownership_success(self):
        bad=dict(status='EXTRACTED',propositions=classify(self.row('possession'))['propositions'],issues=[])
        with patch('review.baseline',return_value=bad),patch('review.challenge',return_value={}):self.assertEqual(extract(self.row('ownership'),'reviewed')['status'],'UNSUPPORTED_INPUT')
    def test_span_fidelity_refusal(self):
        r=self.row('consent-true');r['source_span']=dict(start=0,end=9,quote='unrelated');self.assertEqual(classify(r)['status'],'UNSUPPORTED_INPUT')
    def test_native_offset_with_leading_whitespace(self):
        r=self.row('consent-true');r['text']='  '+r['text'];r['source_span']=dict(start=0,end=len(r['text']),quote=r['text']);r['scan']=self.scan(r);self.assertEqual(classify(r)['propositions'][0]['predicate'],'CONSENT')
    def test_unicode_quote_direction(self):
        r=self.row('consent-true');r['text']='“'+r['text']+'”';r['source_span']=dict(start=0,end=len(r['text']),quote=r['text']);r['scan']=self.scan(r);self.assertEqual(classify(r)['propositions'][0]['scope'],'QUOTED')
        r['source_status']='historical';self.assertEqual(classify(r)['propositions'][0]['scope'],'HISTORICAL-QUOTED')
        r['source_status']='historical-quoted';self.assertEqual(classify(r)['propositions'][0]['scope'],'HISTORICAL-QUOTED')
        r['source_status']='goal';self.assertEqual(classify(r)['status'],'UNSUPPORTED_INPUT')
        r['text']='Mira is verified.”';self.assertEqual(self.scan(r)['issues'],['STRAY_CLOSING_QUOTE'])
    def test_no_reference_fields_in_input(self):
        for r in self.rows.values():self.assertFalse({'propositions','slot','value','decision','frame','predicate'}&r.keys())
        r=self.row('reported-consent');r['source_status']='SOURCE_SELECTED';p=parser_input(r)
        got=provenance(r,classify(p));self.assertEqual(got['propositions'][0]['scope'],'REPORTED_CLAIM')
        self.assertFalse(got['entry_context']['semantic_scope_supplied']);self.assertEqual(r['source_status'],'SOURCE_SELECTED')
if __name__=='__main__':unittest.main()
