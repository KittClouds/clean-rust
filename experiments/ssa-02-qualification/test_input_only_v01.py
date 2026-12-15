import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from infer_dag_v01 import public_input,input_rows,fidelity,verify,json_safe


def fixture():
    text='“Zoë” reports: René holds café key 🔑.\nThe record says e\u0301, not é.'
    return dict(id='offline-unicode',family='offline',text=text,source_span=[17,17+len(text)],
        entities=[dict(id='a',name='René',type='agent'),dict(id='k',name='café key 🔑',type='key')],
        reference_time=dict(value='2026-10-11T00:00:00Z',provenance='PUBLIC_INPUT_METADATA'))


class InputOnlyTests(unittest.TestCase):
    def test_unicode_source_is_not_normalized_or_repaired(self):
        row=fixture(); original=copy.deepcopy(row); public_input(row)
        self.assertEqual(row,original)
        receipt=fidelity(row)
        self.assertEqual(receipt['utf8_sha256'],hashlib.sha256(row['text'].encode()).hexdigest())
        self.assertEqual(receipt['source_span'],row['source_span'])
        self.assertFalse(receipt['normalization_applied'])

    def test_hidden_or_target_fields_rejected(self):
        for key in ('references','contents','operators','decision','optimal_candidates','truth','target'):
            row=fixture(); row[key]=[]
            with self.assertRaisesRegex(ValueError,'NONPUBLIC'): public_input(row)

    def test_strict_utf8_and_duplicate_keys(self):
        with tempfile.TemporaryDirectory() as directory:
            path=Path(directory)/'input.jsonl'
            path.write_bytes(b'\xff')
            with self.assertRaises(UnicodeDecodeError): input_rows(path)
            path.write_text('{"id":"a","id":"b"}',encoding='utf-8')
            with self.assertRaisesRegex(ValueError,'DUPLICATE_KEY'): input_rows(path)

    def test_input_only_tokens_have_no_teacher_graph(self):
        from dag_readout_v04 import token_record
        class CharacterTokenizer:
            def __call__(self,text,**kwargs):
                return dict(input_ids=list(range(len(text))),attention_mask=[1]*len(text),
                            offset_mapping=[(i,i+1) for i in range(len(text))])
        row=fixture(); record=token_record(CharacterTokenizer(),public_input(row))
        self.assertFalse({'targets','bio','spans'} & set(record))
        self.assertIn((0,1),record['offsets'])
        for a,z in record['offsets']: self.assertTrue(0<=a<=z<=len(row['text']))

    def test_no_grant_means_no_contact(self):
        with tempfile.TemporaryDirectory() as directory:
            grant=Path(directory)/'not-chief.json'
            with self.assertRaisesRegex(ValueError,'CHIEF_GRANT_LOCATION'):
                verify(Path(directory)/'missing-manifest',grant,'0'*64)

    def test_ungated_protocol_refuses_before_inputs(self):
        from common import sha,write
        from infer_dag_v01 import CHIEF_ID
        with tempfile.TemporaryDirectory() as directory:
            root=Path(directory); manifest=root/'manifest.json'; grant=root/'grant.json'
            body=dict(status='FROZEN_INPUT_ONLY_QUALIFICATION',comparison_resolved=False,
                      development_replay_passed=False,output_root=str(root/'uncreated'))
            write(manifest,body)
            write(grant,dict(issuer_thread_id=CHIEF_ID,status='AUTHORIZED_INPUT_ONLY_INFERENCE',
                 manifest_sha256=sha(manifest),scope='SSA02_FROZEN_QUALIFICATION_INPUT_ONLY',
                 reference_access_authorized=False,action_execution_authorized=False,output_root=body['output_root']))
            with patch('infer_dag_v01.CHIEF_ROOT',root):
                with self.assertRaisesRegex(ValueError,'PRECEDING_GATES'): verify(manifest,grant,sha(grant))
            self.assertFalse(Path(body['output_root']).exists())

    def test_loader_receipt_sets(self):
        self.assertEqual(json.loads(json.dumps(json_safe(dict(keys={'b','a'})))),dict(keys=['a','b']))


if __name__=='__main__': unittest.main()
