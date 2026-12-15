import copy
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from infer_dag_v04 import OUTPUT_ROOT, _tree_files, fidelity, input_rows, json_safe, public_input, verify


def fixture():
    text = '“Zoë” reports: René holds café key 🔑.\nThe record says e\u0301, not é.'
    return dict(id='case-0001', text=text,
                entities=[dict(id='a', name='René', type='agent'), dict(id='k', name='café key 🔑', type='key')],
                completeness={}, source_status='SOURCE_SELECTED',
                reference_time=dict(value='2026-10-11T00:00:00Z', provenance='PUBLIC_INPUT_METADATA'))


class InputOnlyV04Tests(unittest.TestCase):
    def test_unicode_source_is_not_normalized_or_repaired(self):
        row = fixture()
        original = copy.deepcopy(row)
        public_input(row)
        self.assertEqual(row, original)
        receipt = fidelity(row)
        self.assertEqual(receipt['utf8_sha256'], hashlib.sha256(row['text'].encode()).hexdigest())
        self.assertEqual(receipt['source_span'], [0, len(row['text'])])
        self.assertFalse(receipt['normalization_applied'])

    def test_public_schema_keeps_family_and_offsets_out_of_model_view(self):
        row = fixture()
        public_input(row)
        self.assertNotIn('family', row)
        self.assertNotIn('source_span', row)
        for key in ('family', 'source_span', 'references', 'operators', 'decision', 'truth'):
            altered = fixture()
            altered[key] = []
            with self.assertRaisesRegex(ValueError, 'NONPUBLIC'):
                public_input(altered)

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
        from infer_dag_v04 import CHIEF_ID

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = root / 'manifest.json'
            grant = root / 'grant.json'
            body = dict(status='FROZEN_PHASE2_INPUT_ONLY_QUALIFICATION_V04', development_replay_passed=True,
                        comparison_resolved=True, semantic_abi_approved=True, inference_closure_passed=False,
                        output_root=str(OUTPUT_ROOT))
            write(manifest, body)
            write(grant, dict(issuer_thread_id=CHIEF_ID, issuer_actor='chief-kammi',
                 status='AUTHORIZED_INPUT_ONLY_INFERENCE', manifest_sha256=sha(manifest),
                 scope='SSA02_PHASE2_FROZEN_QUALIFICATION_INPUT_ONLY', reference_access_authorized=False,
                 action_execution_authorized=False, output_root=str(OUTPUT_ROOT)))
            with patch('infer_dag_v04.CHIEF_ROOT', root):
                with self.assertRaisesRegex(ValueError, 'PRECEDING_GATES'):
                    verify(manifest, grant, sha(grant))
            self.assertFalse(OUTPUT_ROOT.exists())

    def test_public_population_requires_unique_sorted_ids_without_family_metadata(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'inputs.jsonl'
            rows = []
            for index in range(200):
                row = fixture()
                row['id'] = f'case-{index:04d}'
                rows.append(row)
            path.write_text(''.join(json.dumps(row, ensure_ascii=False) + '\n' for row in rows), encoding='utf-8')
            loaded = input_rows(path)
            self.assertEqual(len(loaded), 200)
            self.assertNotIn('family', loaded[0])
            rows[1]['id'] = rows[0]['id']
            path.write_text(''.join(json.dumps(row, ensure_ascii=False) + '\n' for row in rows), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'DUPLICATE_INPUT_ID'):
                input_rows(path)
            rows[1]['id'] = 'case-0000a'
            path.write_text(''.join(json.dumps(row, ensure_ascii=False) + '\n' for row in reversed(rows)), encoding='utf-8')
            with self.assertRaisesRegex(ValueError, 'INPUT_ORDER_NOT_CANONICAL'):
                input_rows(path)

    def test_complete_manifest_execution_contract_is_exact(self):
        from infer_dag_v04 import PROCEDURE, OUTPUTS, MODEL_PATH, HF_MODULES_CACHE
        self.assertEqual(PROCEDURE, {'device': 'cpu', 'threads': 4, 'dtype': 'float32', 'attention': 'eager', 'batch_size': 1, 'retries': 0, 'deterministic_algorithms': True, 'offline_model_loading': True,
                                     'python_flags': ['-I', '-B', '-X', 'pycache_prefix=' + str(__import__('infer_dag_v04').PYTHON_CACHE_PREFIX)]})
        self.assertEqual(OUTPUTS, ['ATTEMPT.json', 'SOURCE-FIDELITY.jsonl', 'MODEL-CONTACT.json', 'R1-seed-211.PREDICTIONS.jsonl', 'R2-seed-211.PREDICTIONS.jsonl', 'PREDICTION-COMMIT.json', 'RECEIPT.json'])
        self.assertEqual(str(MODEL_PATH), r'D:\codex-runs\encoder-contrast-01\models\LFM2.5-Encoder-230M')
        self.assertEqual(str(HF_MODULES_CACHE), r'C:\Users\shuga\.cache\huggingface\modules')

    def test_loader_receipt_sets_are_deterministic(self):
        self.assertEqual(json.loads(json.dumps(json_safe(dict(keys={'b', 'a'})))), dict(keys=['a', 'b']))

    def test_complete_root_membership_detects_unlisted_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'bound.py').write_text('value = 1\n', encoding='utf-8')
            frozen = _tree_files(root)
            self.assertEqual(frozen, {str((root / 'bound.py').resolve()).casefold()})
            (root / 'late.py').write_text('value = 2\n', encoding='utf-8')
            self.assertNotEqual(_tree_files(root), frozen)


if __name__ == '__main__':
    unittest.main()
