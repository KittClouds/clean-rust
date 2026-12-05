"""Chief-gated input-only inference for the SSA-02 semantic qualification, runner v03."""
import argparse
import hashlib
import json
import os
import platform
import sys
import time
from pathlib import Path

SOURCE = Path(__file__).resolve().parent
UPSTREAM = SOURCE.parent / 'ssa-02'
sys.path.insert(0, str(UPSTREAM))
# The script is already loaded as __main__; remove the preparation directory so
# it cannot shadow stdlib or installed packages during model execution.
sys.path[:] = [p for p in sys.path if Path(p or os.getcwd()).resolve() != SOURCE.resolve()]
from common import read, sha, write, jsonl

CHIEF_ROOT = Path('C:/phoenix-data/handoffs/ssa-02-chief-20261011-v01')
CHIEF_ID = '01a0de04-f3a7-7bb0-9dbe-e7e1a38bb339'
MODEL_PATH = Path('D:/codex-runs/encoder-contrast-01/models/LFM2.5-Encoder-230M')
HF_MODULES_CACHE = Path('C:/Users/shuga/.cache/huggingface/modules')
OUTPUT_ROOT = Path('C:/phoenix-target-overgraph/ssa-02-20261011-v01/qualification-run-v01')
PUBLIC_FIELDS = {'id', 'family', 'text', 'entities', 'source_span', 'source_status', 'reference_time'}
EXPECTED_ARMS = [
    {'name': 'R1-seed-211', 'kind': 'R1', 'checkpoint': 'C:/phoenix-target-overgraph/ssa-02-20261011-v01/matched-development-v03/R1-seed-211/HEAD.pt',
     'checkpoint_sha256': '730422e4d58d5ab49914fb8005953a7ab4847b1983f8dc066f289e981fe1ecad'},
    {'name': 'R2-seed-211', 'kind': 'R2', 'checkpoint': 'C:/phoenix-target-overgraph/ssa-02-20261011-v01/matched-development-v03/R2-seed-211/HEAD.pt',
     'checkpoint_sha256': '4b725733bb915079e9359d855f7c339d2bb42b067df6d53406700507b22dc749'},
]
PROCEDURE = {'device': 'cpu', 'threads': 4, 'dtype': 'float32', 'attention': 'eager', 'batch_size': 1, 'retries': 0, 'deterministic_algorithms': True, 'offline_model_loading': True}
OUTPUTS = [
    'ATTEMPT.json', 'SOURCE-FIDELITY.jsonl', 'MODEL-CONTACT.json',
    'R1-seed-211.PREDICTIONS.jsonl', 'R2-seed-211.PREDICTIONS.jsonl',
    'PREDICTION-COMMIT.json', 'RECEIPT.json',
]
REQUIRED_GATES = (
    'development_replay_passed', 'comparison_resolved', 'semantic_abi_approved',
    'inference_closure_passed', 'challenge_authoring_passed',
    'challenge_adjudication_passed', 'reference_firewall_passed',
)


def public_input(row):
    from graph_v04 import validate_input
    if not isinstance(row, dict) or set(row) != PUBLIC_FIELDS:
        raise ValueError('NONPUBLIC_OR_UNDECLARED_INPUT_FIELDS')
    validate_input(row)
    row['text'].encode('utf-8', errors='strict')
    return row


def input_rows(path):
    """Strict UTF-8; preserve source bytes, punctuation, normalization and order."""
    from common import unique
    data = Path(path).read_bytes()
    text = data.decode('utf-8', errors='strict')
    rows = [public_input(json.loads(line, object_pairs_hook=unique)) for line in text.splitlines() if line.strip()]
    if len(rows) != 200 or len({row['id'] for row in rows}) != 200:
        raise ValueError('INPUT_ROWS_OR_IDS')
    family_counts = {}
    for row in rows:
        family_counts[row['family']] = family_counts.get(row['family'], 0) + 1
    if len(family_counts) != 50 or any(count != 4 for count in family_counts.values()):
        raise ValueError('INPUT_FAMILY_GROUPING')
    return rows


def fidelity(row):
    text = row['text']
    return dict(id=row['id'], characters=len(text), utf8_bytes=len(text.encode('utf-8')),
                utf8_sha256=hashlib.sha256(text.encode('utf-8')).hexdigest(),
                source_span=row['source_span'], normalization_applied=False,
                replacement_character_count=text.count('\ufffd'))


def json_safe(value):
    if isinstance(value, dict):
        return {key: json_safe(item) for key, item in value.items()}
    if isinstance(value, (set, frozenset)):
        return sorted((json_safe(item) for item in value), key=lambda item: json.dumps(item, sort_keys=True))
    if isinstance(value, (list, tuple)):
        return [json_safe(item) for item in value]
    return value


def normalized_member_set(rows):
    result = {}
    for item in rows:
        path = Path(item['path']).resolve()
        key = str(path).casefold()
        if key in result:
            raise ValueError('DUPLICATE_MEMBER_PATH')
        result[key] = (str(path), item['sha256'], item['bytes'])
    return result


def verify(manifest_path, grant_path, grant_sha256):
    """Fail closed before opening fresh input content, weights or output root."""
    manifest_path = Path(manifest_path).resolve()
    grant_path = Path(grant_path).resolve()
    if not grant_path.is_relative_to(CHIEF_ROOT.resolve()):
        raise ValueError('CHIEF_GRANT_LOCATION')
    if sha(grant_path) != grant_sha256:
        raise ValueError('CHIEF_GRANT_DIGEST')
    grant = read(grant_path)
    manifest = read(manifest_path)
    if (grant.get('issuer_thread_id') != CHIEF_ID or grant.get('issuer_actor') != 'chief-kammi'
        or grant.get('status') != 'AUTHORIZED_INPUT_ONLY_INFERENCE'
        or grant.get('manifest_sha256') != sha(manifest_path)
        or grant.get('scope') != 'SSA02_FROZEN_QUALIFICATION_INPUT_ONLY'
        or grant.get('reference_access_authorized') is not False
        or grant.get('action_execution_authorized') is not False
        or grant.get('output_root') != str(OUTPUT_ROOT)
        or grant.get('output_root') != manifest.get('output_root')
        or grant.get('input_sha256') != manifest.get('inputs', {}).get('sha256')):
        raise ValueError('CHIEF_GRANT_SCOPE_OR_MANIFEST')
    if manifest.get('status') != 'FROZEN_INPUT_ONLY_QUALIFICATION':
        raise ValueError('MANIFEST_NOT_FROZEN')
    if any(manifest.get(gate) is not True for gate in REQUIRED_GATES):
        raise ValueError('PRECEDING_GATES_REQUIRED')
    abi = manifest.get('semantic_abi', {})
    if (abi.get('version') != 'SSA_SEMANTIC_GRAPH_0_2_AMENDMENT_2'
        or abi.get('approval_event') != 'sha256:16ed2c46ccae8084a0bc80224c587d593fe94ceff42057d9ed924750f77113e6'
        or abi.get('approval_seal') != 'sha256:3aea3e7437abeeae40cc012dfce9f289c775e2f606a73550c92a41fbedbf5d4e'):
        raise ValueError('SEMANTIC_ABI_BINDING')
    if manifest.get('procedure') != PROCEDURE or manifest.get('expected_outputs') != OUTPUTS:
        raise ValueError('PROCEDURE_OR_OUTPUT_INVENTORY')
    if manifest.get('model_path') != str(MODEL_PATH) or manifest.get('hf_modules_cache') != str(HF_MODULES_CACHE):
        raise ValueError('MODEL_OR_DYNAMIC_CACHE_PATH')
    runtime = manifest.get('runtime', {})
    actual_sys_path = [str(Path(item or os.getcwd()).resolve()) for item in sys.path]
    expected_sys_path = [str(Path(item).resolve()) for item in runtime.get('sys_path', [])]
    if (str(Path(sys.executable).resolve()) != runtime.get('executable')
        or sys.version != runtime.get('python')
        or platform.platform() != runtime.get('platform')
        or platform.machine() != runtime.get('machine')
        or platform.processor() != runtime.get('processor')
        or str(Path.cwd().resolve()) != runtime.get('cwd')
        or actual_sys_path != expected_sys_path
        or os.environ.get('PYTHONPATH') != runtime.get('pythonpath')
        or os.environ.get('PYTHONHOME') != runtime.get('pythonhome')
        or os.environ.get('PYTHONUSERBASE') != runtime.get('pythonuserbase')
        or hashlib.sha256((os.environ.get('PATH') or '').encode('utf-8')).hexdigest() != runtime.get('path_sha256')):
        raise ValueError('RUNTIME_ENVIRONMENT_MISMATCH')
    arms = manifest.get('arms')
    if arms != EXPECTED_ARMS:
        raise ValueError('ARM_SELECTION_OR_CHECKPOINT_BINDING')
    closure = manifest.get('closure', {})
    inventory_path = Path(closure.get('members_path', '')).resolve()
    if sha(inventory_path) != closure.get('members_sha256'):
        raise ValueError('CLOSURE_INVENTORY_HASH')
    if closure.get('status') != 'PASS_PRECONTACT_CLOSURE':
        raise ValueError('CLOSURE_AUDIT_NOT_PASS')
    inventory = [json.loads(line) for line in inventory_path.read_text(encoding='utf-8').splitlines() if line]
    expected = normalized_member_set(inventory)
    for extra in (closure.get('receipt_member'), manifest.get('inputs'), manifest.get('input_manifest_member'), closure.get('inventory_member')):
        if not isinstance(extra, dict):
            raise ValueError('MISSING_BOUND_SUPPLEMENTAL_MEMBER')
        item = {'path': extra['path'], 'sha256': extra['sha256'], 'bytes': extra['bytes']}
        key = str(Path(item['path']).resolve()).casefold()
        if key in expected:
            raise ValueError('DUPLICATE_SUPPLEMENTAL_MEMBER')
        expected[key] = (str(Path(item['path']).resolve()), item['sha256'], item['bytes'])
    actual = normalized_member_set(manifest.get('members', []))
    if actual != expected:
        raise ValueError('INCOMPLETE_OR_EXTRA_MANIFEST_MEMBERS')
    for path, digest, size in actual.values():
        item_path = Path(path)
        if not item_path.is_file() or item_path.stat().st_size != size or sha(item_path) != digest:
            raise ValueError('BOUND_BYTE_MISMATCH:' + path)
    inputs = manifest.get('inputs', {})
    if (Path(inputs.get('path', '')).resolve() != Path(manifest.get('input_manifest', {}).get('input_path', '')).resolve()
        or inputs.get('rows') != 200 or inputs.get('families') != 50
        or inputs.get('classification') != 'PUBLIC_OBSERVATION_ONLY'):
        raise ValueError('INPUT_BINDING_OR_CLASSIFICATION')
    if OUTPUT_ROOT.exists():
        raise ValueError('OUTPUT_ROOT_EXISTS')
    if any(key in manifest for key in ('references', 'reference_path', 'reference_sha256', 'truth_path', 'gold_path')):
        raise ValueError('REFERENCE_MATERIAL_IN_INFERENCE_MANIFEST')
    return manifest


def run(manifest_path, grant_path, grant_sha256):
    manifest = verify(manifest_path, grant_path, grant_sha256)
    root = OUTPUT_ROOT
    root.mkdir(parents=True, exist_ok=False)
    write(root / 'ATTEMPT.json', dict(status='AUTHORIZED_INPUT_CONTACT_STARTED',
          manifest_sha256=sha(manifest_path), grant_sha256=grant_sha256,
          input_sha256=manifest['inputs']['sha256'], references_loaded=False, action_execution=False))
    started = time.perf_counter()
    receipt = dict(status='STARTED', arms=[], references_loaded=False, action_execution=False,
                   input_contact_started=True)
    try:
        rows = input_rows(manifest['inputs']['path'])
        os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false',
                          HF_MODULES_CACHE=str(HF_MODULES_CACHE))
        import torch
        from transformers import AutoTokenizer, AutoModelForMaskedLM
        from dag_readout_v04 import Readout, token_record, decode, unresolved_graph
        torch.set_num_threads(4)
        torch.use_deterministic_algorithms(True)
        tokenizer = AutoTokenizer.from_pretrained(str(MODEL_PATH), local_files_only=True, trust_remote_code=True)
        records = []
        for row in rows:
            try:
                records.append(token_record(tokenizer, row))
            except ValueError as error:
                if str(error) != 'OVERLENGTH_NO_TRUNCATION':
                    raise
                records.append(None)
        wrapper, info = AutoModelForMaskedLM.from_pretrained(str(MODEL_PATH), local_files_only=True,
            trust_remote_code=True, dtype=torch.float32, attn_implementation='eager', output_loading_info=True)
        if info['missing_keys'] or info['unexpected_keys'] or info['mismatched_keys']:
            raise ValueError('MODEL_LOADING_KEYS')
        backbone = wrapper.lfm2.eval().requires_grad_(False)
        features = []
        with torch.no_grad():
            for record in records:
                if record is None:
                    features.append(None)
                    continue
                encoded = {key: torch.tensor([value]) for key, value in record['encoded'].items()}
                features.append(backbone(**encoded, use_cache=False).last_hidden_state[0].clone())
        del wrapper, backbone
        jsonl(root / 'SOURCE-FIDELITY.jsonl', (fidelity(row) for row in rows))
        write(root / 'MODEL-CONTACT.json', dict(load_info=json_safe(info), rows=len(rows), GPU_used=False,
              public_text_and_clock_only=True, targets_loaded=False,
              maximum_tokens=max((len(record['offsets']) for record in records if record), default=0)))
        for arm in manifest['arms']:
            head = Readout(arm['kind'])
            head.load_state_dict(torch.load(arm['checkpoint'], map_location='cpu', weights_only=True), strict=True)
            head.eval()
            with torch.no_grad():
                predictions = [unresolved_graph(row, 'OVER_CAPACITY') if record is None else decode(head, hidden, record)
                               for row, record, hidden in zip(rows, records, features)]
            path = root / (arm['name'] + '.PREDICTIONS.jsonl')
            jsonl(path, predictions)
            receipt['arms'].append(dict(name=arm['name'], path=str(path), sha256=sha(path), rows=len(predictions),
                                        checkpoint_sha256=arm['checkpoint_sha256']))
        write(root / 'PREDICTION-COMMIT.json', dict(status='ALL_NAMED_ARMS_COMMITTED', arms=receipt['arms'],
              ordered_ids=[row['id'] for row in rows], input_sha256=manifest['inputs']['sha256'],
              manifest_sha256=sha(manifest_path), references_loaded=False, operational_targets_loaded=False,
              reference_release_authorized=False))
        receipt['status'] = 'PASS'
    except Exception as error:
        import traceback
        receipt.update(status='FAIL', error=repr(error), traceback=traceback.format_exc())
    receipt['seconds'] = time.perf_counter() - started
    write(root / 'RECEIPT.json', receipt)
    if receipt['status'] != 'PASS':
        raise RuntimeError(receipt['error'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('manifest', type=Path)
    parser.add_argument('chief_grant', type=Path)
    parser.add_argument('chief_grant_sha256')
    args = parser.parse_args()
    run(args.manifest, args.chief_grant, args.chief_grant_sha256)
