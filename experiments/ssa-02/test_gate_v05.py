"""Gate fixtures never contact a tokenizer/model or write Chief-owned paths."""
import copy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from common import digest, sha, write
from graph_v04 import operator, validate
from train_v05 import CHIEF_THREAD, has_current_proposal, verify_binding, verify_authorization
from test_time_projection import fixture


class CurrentSliceTests(unittest.TestCase):
    def test_present_positive(self):
        self.assertTrue(has_current_proposal(fixture()[1]))

    def test_nonpresent_assertion_events(self):
        for time in ('PAST','FUTURE','UNSPECIFIED','NOT_APPLICABLE'):
            row,graph=fixture(); graph['operators'][0]['operator_time']=time
            validate(row,graph); self.assertFalse(has_current_proposal(graph))

    def test_nonpresent_proposition_times_and_report(self):
        for time in ('PAST','FUTURE','UNSPECIFIED'):
            self.assertFalse(has_current_proposal(fixture(proposition_time=time)[1]))
        self.assertFalse(has_current_proposal(fixture('REPORT')[1]))

    def test_direct_negative_and_not_and(self):
        row,graph=fixture(); graph['operators'][0]['target']='n'
        graph['operators'][0]['proposition_time']='NOT_APPLICABLE'
        graph['operators'].append(operator('n','NEGATE','g',[row['source_span']],
                                          operator_time='NOT_APPLICABLE',proposition_time='PRESENT'))
        validate(row,graph); self.assertFalse(has_current_proposal(graph))
        graph['contents']=graph['contents'][:1]; graph['groups']=[]; graph['operators'][-1]['target']='p'
        validate(row,graph); self.assertTrue(has_current_proposal(graph))


class AuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.temporary=tempfile.TemporaryDirectory(); self.addCleanup(self.temporary.cleanup)
        self.root=Path(self.temporary.name); self.binding=dict(status='FROZEN_PREFIT_AWAITING_CHIEF',
             model_contact_authorized=True,protocol=dict(arms=['R1','R2']),output_root=str(self.root/'uncreated-run'))
        self.binding_path=self.root/'BINDING.json'; write(self.binding_path,self.binding)

    def grant(self,**overrides):
        value=dict(issuer_thread_id=CHIEF_THREAD,status='APPROVED_MATCHED_DEVELOPMENT_CONTACT',
            scope='SSA02_R1_R2_DEVELOPMENT_ONLY',binding_sha256=sha(self.binding_path),
            protocol_sha256=digest(self.binding['protocol']),output_root=self.binding['output_root'],
            qualification_authorized=False,execution_authorized=False,
            library_workspace_id='ssa-02-chief-20261011-v01',library_seal_sha256='0'*64)
        value.update(overrides); path=self.root/f'grant-{len(list(self.root.glob("grant-*")))}.json'; write(path,value)
        return path

    def test_self_flag_cannot_grant_contact(self):
        with self.assertRaisesRegex(ValueError,'CHIEF_EXACT_BINDING'):
            verify_binding(self.binding_path,None,None)
        self.assertFalse(Path(self.binding['output_root']).exists())

    def test_requires_chief_receipt_location_and_message_digest(self):
        path=self.grant()
        with self.assertRaisesRegex(ValueError,'LOCATION'): verify_authorization(self.binding_path,self.binding,path,sha(path))
        with patch('train_v05.CHIEF_ROOT',self.root):
            with self.assertRaisesRegex(ValueError,'DIGEST'): verify_authorization(self.binding_path,self.binding,path,'f'*64)
            verify_authorization(self.binding_path,self.binding,path,sha(path))

    def test_stale_binding_wrong_scope_and_extra_authority_fail(self):
        for change in (dict(binding_sha256='0'*64),dict(scope='ALL_MODEL_CONTACT'),
                       dict(qualification_authorized=True),dict(execution_authorized=True),
                       dict(protocol_sha256='0'*64),dict(issuer_thread_id='Frizz'),
                       dict(output_root=str(self.root/'other-run'))):
            path=self.grant(**change)
            with patch('train_v05.CHIEF_ROOT',self.root):
                with self.assertRaisesRegex(ValueError,'SCOPE_OR_BINDING'):
                    verify_authorization(self.binding_path,self.binding,path,sha(path))


if __name__=='__main__': unittest.main()
