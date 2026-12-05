import gzip
import hashlib
import importlib.util
import json
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-06-20261015-v01')
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
UB02 = Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
UB04 = Path('C:/phoenix-target-overgraph/ff-ub-04-20261015-v01')
UB05 = Path('C:/phoenix-target-overgraph/ff-ub-05-20261015-v01')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
RELEASE_ID = '720b5f077c9f72d7eded5b1216c93fb39839c1665de77247972fc658e2644b29'
SEED = 20261015
LABELS = ['TRUE', 'FALSE', 'UNKNOWN']
CONDITIONS = ['D_P', 'D_NOTP', 'E_P_TRUE', 'E_P_FALSE', 'E_NOTP_TRUE', 'E_NOTP_FALSE']
FIELDS = ('family_id', 'query', 'negative', 'predicate', 'entity_names', 'label')
SHARD_ALLOWLIST = {
    'observation': ('observed_relations', 'scheduled_observations', 'complete_slots', 'tick'),
    'observed_relations': ('predicate', 'args', 'polarity'),
    'scheduled_observations': ('key', 'valid_from', 'valid_to'),
}


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def rows(path):
    opener = gzip.open if str(path).endswith('.gz') else open
    with opener(path, 'rt', encoding='utf-8') as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def write(path, value):
    path = Path(path)
    path.parent.mkdir(exist_ok=True, parents=True)
    with path.open('x', encoding='utf-8') as stream:
        json.dump(value, stream, indent=2, sort_keys=True, allow_nan=False)


def jsonl(path, values):
    with Path(path).open('x', encoding='utf-8') as stream:
        for value in values:
            stream.write(json.dumps(value, sort_keys=True, ensure_ascii=False) + '\n')


def save_npy(path, value):
    import numpy as np
    with Path(path).open('xb') as stream:
        np.save(stream, value)


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def bytes_sha(value):
    return hashlib.sha256(value).hexdigest()


def canonical_sha(value):
    payload = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')
    return bytes_sha(payload)


def stable(value):
    return int(hashlib.sha256(str(value).encode()).hexdigest()[:16], 16)


def verify_parent(root):
    manifest = read(root / 'RUN-MANIFEST.json')
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED', (str(root), manifest['status'])
    for name, digest in manifest['files'].items():
        assert sha(root / name) == digest, (str(root), name)
    return manifest


@lru_cache(maxsize=None)
def frozen(name, root=BASE):
    path = root / 'source' / (name + '.py')
    manifest = read(root / 'RUN-MANIFEST.json')
    digest = manifest['files'].get('source/' + name + '.py')
    assert digest and sha(path) == digest, (str(root), name)
    spec_name = 'ffub06_' + root.name.replace('-', '_') + '_' + name
    spec = importlib.util.spec_from_file_location(spec_name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_inputs():
    roots = (BASE, UB02, UB04, UB05)
    manifests = {root: verify_parent(root) for root in roots}
    assert all(m['model_revision'] == REVISION for m in manifests.values())
    assert sha(BASE / 'DEV.jsonl') == sha(UB02 / 'DEV.jsonl') == sha(UB04 / 'DEV.jsonl')
    assert manifests[UB02]['inherited_implementation_files']['extract'] == manifests[BASE]['files']['source/extract.py']
    assert manifests[UB02]['inherited_implementation_files']['fit'] == manifests[BASE]['files']['source/fit.py']
    assert manifests[UB05]['identity'] == 'FF-UB-05'
    model_hashes = read(BASE / 'EXTRACTION.json')['model_files']
    for name, digest in model_hashes.items():
        assert sha(MODEL / name) == digest, ('frozen model', name)
    receipt = read(BASE / 'DATA-RECEIPT.json')
    assert receipt['protected_evaluation_opened'] is False
    seal = read(BANK / 'RELEASE-SEAL-v03.json')
    assert seal['status'] == 'SEALED_MODEL_READY' and seal['release_identity'] == RELEASE_ID
    dev_manifest = read(BANK / 'DEV-MANIFEST.json')
    targets = dev_manifest['bindings']['targets']
    shards = {k: v for k, v in receipt['source_shards'].items() if k.startswith('targets/DEV/')}
    assert targets == shards, 'target source shards must match the sealed DEV binding exactly'
    for name in ('source/teacher.py', 'source/worlds.py'):
        assert sha(BANK / name) == seal['files'][name], ('observable algebra source', name)
    return {'parents': manifests, 'receipt': receipt, 'bank_seal': seal, 'dev_manifest': dev_manifest}


def verify_quick_inputs():
    critical = {
        BASE: ('DEV.jsonl', 'TRAIN.jsonl', 'FEATURES-INDEX.json', 'features.npy', 'tiny-head.pt',
              'TRAIN-SCALER.npz', 'DATA-RECEIPT.json', 'source/english.py', 'source/extract.py', 'source/fit.py'),
        UB02: ('DEV.jsonl', 'FEATURES-INDEX.json', 'features.npy', 'tiny-head.pt', 'TRAIN-SCALER.npz',
               'source/pooling.py'),
        UB04: ('DEV.jsonl', 'tiny-head.pt', 'TRAIN-SCALER.npz', 'neural-probabilities.npy'),
        UB05: ('CASES.jsonl', 'PAIRING.json', 'features.npy', 'UB02-probabilities.npy', 'UB04-probabilities.npy'),
    }
    manifests = {}
    for root, names in critical.items():
        manifest = read(root / 'RUN-MANIFEST.json')
        assert manifest['status'] == 'COMPLETE_AND_REPLAYED' and manifest['model_revision'] == REVISION
        for name in names:
            assert name in manifest['files'] and sha(root / name) == manifest['files'][name], (str(root), name)
        manifests[root] = manifest
    assert sha(BASE / 'DEV.jsonl') == sha(UB02 / 'DEV.jsonl') == sha(UB04 / 'DEV.jsonl')
    return manifests


def _ws(text, at):
    while at < len(text) and text[at] in ' \t\r\n':
        at += 1
    return at


def _skip_value(text, at):
    at = _ws(text, at)
    assert at < len(text), 'truncated JSON value'
    if text[at] == '"':
        at += 1
        while at < len(text):
            if text[at] == '\\':
                at += 2
            elif text[at] == '"':
                return at + 1
            else:
                at += 1
        raise ValueError('unterminated JSON string')
    if text[at] in '[{':
        stack = [']' if text[at] == '[' else '}']
        at += 1
        in_string = False
        while at < len(text) and stack:
            char = text[at]
            if in_string:
                if char == '\\':
                    at += 2
                    continue
                if char == '"':
                    in_string = False
            elif char == '"':
                in_string = True
            elif char == '[':
                stack.append(']')
            elif char == '{':
                stack.append('}')
            elif char in ']}':
                assert stack[-1] == char, 'mismatched JSON delimiter'
                stack.pop()
            at += 1
        assert not stack, 'unterminated JSON container'
        return at
    while at < len(text) and text[at] not in ',]} \t\r\n':
        at += 1
    return at


def _selected_object(text, at, parsers):
    at = _ws(text, at)
    assert text[at] == '{'
    result = {}
    at = _ws(text, at + 1)
    if text[at] == '}':
        return result, at + 1
    decoder = json.JSONDecoder()
    while True:
        key, end = decoder.raw_decode(text, at)
        assert isinstance(key, str)
        at = _ws(text, end)
        assert text[at] == ':'
        value_at = _ws(text, at + 1)
        parser = parsers.get(key)
        if parser is None:
            at = _skip_value(text, value_at)
        else:
            result[key], at = parser(text, value_at)
        at = _ws(text, at)
        if text[at] == '}':
            return result, at + 1
        assert text[at] == ','
        at = _ws(text, at + 1)


def _decode(text, at):
    return json.JSONDecoder().raw_decode(text, at)


def _array_of_selected(parsers):
    def parse(text, at):
        assert text[at] == '['
        items = []
        at = _ws(text, at + 1)
        if text[at] == ']':
            return items, at + 1
        while True:
            item, at = _selected_object(text, at, parsers)
            items.append(item)
            at = _ws(text, at)
            if text[at] == ']':
                return items, at + 1
            assert text[at] == ','
            at = _ws(text, at + 1)
    return parse


def _simple(text, at):
    return _decode(text, at)


def _observation(text, at):
    relation = _array_of_selected({k: _simple for k in SHARD_ALLOWLIST['observed_relations']})
    scheduled = _array_of_selected({k: _simple for k in SHARD_ALLOWLIST['scheduled_observations']})
    return _selected_object(text, at, {
        'observed_relations': relation,
        'scheduled_observations': scheduled,
        'complete_slots': _simple,
        'tick': _simple,
    })


def _target_line(text):
    row, end = _selected_object(text, 0, {'root_id': _simple, 'observation': _observation})
    assert _ws(text, end) == len(text), 'trailing target JSON data'
    assert set(row) == {'root_id', 'observation'}
    obs = row['observation']
    assert set(obs) == set(SHARD_ALLOWLIST['observation'])
    assert isinstance(obs['tick'], int)
    assert all(set(r) == set(SHARD_ALLOWLIST['observed_relations']) for r in obs['observed_relations'])
    assert all(set(r) == set(SHARD_ALLOWLIST['scheduled_observations']) for r in obs['scheduled_observations'])
    assert all(isinstance(slot, list) for slot in obs['complete_slots'])
    return row['root_id'], obs


def public_observations(receipt, dev_manifest):
    shards = receipt['source_shards']
    expected = dev_manifest['bindings']['targets']
    assert {k: v for k, v in shards.items() if k.startswith('targets/DEV/')} == expected
    observations = {}
    rows_seen = 0
    for relative, digest in sorted(expected.items()):
        assert relative.startswith('targets/DEV/') and '..' not in Path(relative).parts
        path = BANK / Path(relative)
        assert sha(path) == digest, ('public observation shard hash', relative)
        with gzip.open(path, 'rt', encoding='utf-8') as stream:
            for line in stream:
                if not line.strip():
                    continue
                root_id, obs = _target_line(line)
                rows_seen += 1
                digest = canonical_sha(obs)
                prior = observations.get(root_id)
                if prior is not None:
                    assert prior['observation_sha256'] == digest, ('ambiguous public observation root', root_id)
                else:
                    observations[root_id] = {'observation': obs, 'observation_sha256': digest}
    return observations, {'source_shards': len(expected), 'target_rows_scanned': rows_seen,
                          'unique_root_ids': len(observations), 'fields_read': list(SHARD_ALLOWLIST['observation']),
                          'nested_fields_read': {k: list(v) for k, v in SHARD_ALLOWLIST.items() if k != 'observation'}}
