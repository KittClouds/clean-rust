import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from infer_dag_v03 import OUTPUT_ROOT, fidelity, input_rows, json_safe, public_input, verify


def fixture():
    text = '“Zoë” reports: René holds café key 🔑.\nThe record says e\u0301, not é.'
    return dict(id='offline-unicode', family='offline', text=text,
                entities=[dict(id='a', name='René', type='agent'), dict(id='k', name='café key 🔑', type='key')],
                source_span=[0, len(text)], source_status='SOURCE_SELECTED',
                reference_time=dict(value='2026-10-11T00:00:00Z', provenance='PUBLIC_INPUT_METADATA'))


class InputOnlyV03Tests(unittest.TestCase):
    def test_unicode_source_is_not_normalized_or_repaired(self):
        row = fixture()
        original = copy.deepcopy(row)
        public_input(row)
        self.assertEqual(row, original)
        receipt = fidelity(row)
        self.assertEqual(receipt['utf8_sha256'], hashlib.sha256(row['text'].encode()).hexdigest())
        self.assertEqual(receipt['source_span'], row['source_span'])
        self.assertFalse(receipt['normalization_applied'])

    def test_hidden_and_undeclared_fields_are_rejected(self):
        for key in ('references', 'contents', 'operators', 'decision', 'optimal_candidates', 'truth', 'target'):
            row = fixture()
            row[key] = []
            with self.assertRaisesRegex(ValueError, 'NONPUBLIC'):
                public_input(row)

    def test_strict_utf8_and_duplicate_keys(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'input.jsonl'
            path.write_bytes(b'\xff')
            with self.assertRaises(UnicodeDecodeError):
                input_rows(path)
            path.write_text('{"id":"a","id":"b"}', encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'DUPLICATE_KEY'):
                input_rows(path)

    def test_input_tokens_have_no_teacher_graph(self):
        from dag_readout_v04 import token_record

        class CharacterTokenizer:
            def __call__(self, text, **kwargs):
                return dict(input_ids=list(range(len(text))), attention_mask=[1] * len(text),
                            offset_mapping=[(index, index + 1) for index in range(len(text))])

        row = fixture()
        record = token_record(CharacterTokenizer(), public_input(row))
        self.assertFalse({'targets', 'bio', 'spans'} & set(record))
        self.assertIn((0, 1), record['offsets'])
        for start, end in record['offsets']:
            self.assertTrue(0 <= start <= end <= len(row['text']))

    def test_no_grant_means_no_contact(self):
        with tempfile.TemporaryDirectory() as directory:
            grant = Path(directory) / 'not-chief.json'
            with self.assertRaisesRegex(ValueError, 'CHIEF_GRANT_LOCATION'):
                verify(Path(directory) / 'missing-manifest', grant, '0' * 64)

    def test_all_preceding_gates_are_mandatory_before_input(self):
        from common import sha, write
        from infer_dag_v03 import CHIEF_ID

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / 'manifest.json'
            grant = root / 'grant.json'
            body = dict(status='FROZEN_INPUT_ONLY_QUALIFICATION', development_replay_passed=True,
                        comparison_resolved=True, semantic_abi_approved=True, inference_closure_passed=False,
                        output_root=str(OUTPUT_ROOT))
            write(manifest, body)
            write(grant, dict(issuer_thread_id=CHIEF_ID, issuer_actor='chief-kammi',
                 status='AUTHORIZED_INPUT_ONLY_INFERENCE', manifest_sha256=sha(manifest),
                 scope='SSA02_FROZEN_QUALIFICATION_INPUT_ONLY', reference_access_authorized=False,
                 action_execution_authorized=False, output_root=str(OUTPUT_ROOT)))
            with patch('infer_dag_v03.CHIEF_ROOT', root):
                with self.assertRaisesRegex(ValueError, 'PRECEDING_GATES'):
                    verify(manifest, grant, sha(grant))
            self.assertFalse(OUTPUT_ROOT.exists())

    def test_complete_manifest_execution_contract_is_exact(self):
        from infer_dag_v03 import PROCEDURE, OUTPUTS, MODEL_PATH, HF_MODULES_CACHE
        self.assertEqual(PROCEDURE, {'device': 'cpu', 'threads': 4, 'dtype': 'float32', 'attention': 'eager', 'batch_size': 1, 'retries': 0, 'deterministic_algorithms': True, 'offline_model_loading': True})
        self.assertEqual(OUTPUTS, ['ATTEMPT.json', 'SOURCE-FIDELITY.jsonl', 'MODEL-CONTACT.json', 'R1-seed-211.PREDICTIONS.jsonl', 'R2-seed-211.PREDICTIONS.jsonl', 'PREDICTION-COMMIT.json', 'RECEIPT.json'])
        self.assertEqual(str(MODEL_PATH), r'D:\codex-runs\encoder-contrast-01\models\LFM2.5-Encoder-230M')
        self.assertEqual(str(HF_MODULES_CACHE), r'C:\Users\shuga\.cache\huggingface\modules')

    def test_loader_receipt_sets_are_deterministic(self):
        self.assertEqual(json.loads(json.dumps(json_safe(dict(keys={'b', 'a'})))), dict(keys=['a', 'b']))


if __name__ == '__main__':
    unittest.main()
