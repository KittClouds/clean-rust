"""Shared identities and helpers for FF-UB-25; all parent reads are hash verified."""
import hashlib
import importlib.util
import json
import sys
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-25-20261016-v01')
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
UB02 = Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
UB07 = Path('C:/phoenix-target-overgraph/ff-ub-07-20261015-v01')
UB08 = Path('C:/phoenix-target-overgraph/ff-ub-08-20261015-v01')
UB09 = Path('C:/phoenix-target-overgraph/ff-ub-09-20261015-v01')
UB10 = Path('C:/phoenix-target-overgraph/ff-ub-10-20261015-v01')
UB11 = Path('C:/phoenix-target-overgraph/ff-ub-11-20261015-v01')
UB12 = Path('C:/phoenix-target-overgraph/ff-ub-12-20261015-v01')
UB13 = Path('C:/phoenix-target-overgraph/ff-ub-13-20261015-v01')
UB14 = Path('C:/phoenix-target-overgraph/ff-ub-14-20261015-v01')
LEDGER = Path('C:/phoenix-target-overgraph/ff-ub-14-ledger-20261015-v01')
UB15 = Path('C:/phoenix-target-overgraph/ff-ub-15-20261015-v01')
UB15_MANIFEST = '2f4f280a22e2531714b0c801c3273f4f92eb318ca1da5856d225000e713e027f'
UB16 = Path('C:/phoenix-target-overgraph/ff-ub-16-20261015-v01')
UB16_MANIFEST = '73115cc625d281e7f93ed168ce1d398a5e9175ec7596abcb998ee1c467fdc5c5'
UB17 = Path('C:/phoenix-target-overgraph/ff-ub-17-20261015-v01')
UB17_MANIFEST = '1e45375df9fe92e467989afc1e4251a5a9b5773df97bcfedb20a1631f904826d'
UB18 = Path('C:/phoenix-target-overgraph/ff-ub-18-20261015-v01')
UB18_MANIFEST = 'dc002744b6ae0c58cd7d31c63cb91fb2d3623017e290bedf3af4a73427ef4d17'
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
NAMESPACE = 'FF-UB-25-PUBLIC-TRANSFER-20261016-v01'
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
SEED = 20261016
NAME_SEED = 20261015
SAMPLER_SEED = 20261016
EPOCHS = 200
LABELS = ('TRUE', 'FALSE', 'UNKNOWN')
VIEWS = ('base', 'paraphrase', 'renamed', 'negated', 'distractors', 'entity_swap')


def stable(value):
    return int(hashlib.sha256(str(value).encode()).hexdigest()[:16], 16)


def bank_sources():
    seal = read(BANK / 'RELEASE-SEAL-v03.json')
    assert sha(BANK / 'RELEASE-SEAL-v03.json') == '083d6df89c69b51637d4e7c5182c1c64ed807b75ccaa06e69a2d37499ed8c519'
    hashes = {n: h for n, h in seal['files'].items() if n.startswith('source/')}
    for name, digest in hashes.items():
        assert sha(BANK / name) == digest, name
    return hashes


def bank_modules():
    bank_sources()
    sys.path.insert(0, str(BANK / 'source'))
    sys.path.insert(0, str(BANK / 'source' / 'vendor'))
    import bank2.worldgen
    import teacher
    return bank2.worldgen, teacher


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def rows(path):
    with Path(path).open(encoding='utf-8') as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8') as stream:
        json.dump(value, stream, indent=2, sort_keys=True, allow_nan=False)


def jsonl(path, values):
    with Path(path).open('x', encoding='utf-8') as stream:
        for value in values:
            stream.write(json.dumps(value, sort_keys=True, ensure_ascii=False,
                                    allow_nan=False) + '\n')


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def bytes_sha(value):
    return hashlib.sha256(value).hexdigest()


def canonical_sha(value):
    return bytes_sha(json.dumps(value, ensure_ascii=False, sort_keys=True,
                                separators=(',', ':')).encode('utf-8'))


def save_npy(path, value):
    import numpy as np
    with Path(path).open('xb') as stream:
        np.save(stream, value)


@lru_cache(maxsize=None)
def frozen(name, root):
    """Load one source module only after checking its sealed parent manifest hash."""
    path = root / 'source' / (name + '.py')
    manifest = read(root / 'RUN-MANIFEST.json')
    digest = manifest['files'].get('source/' + name + '.py')
    assert digest and sha(path) == digest, (str(root), name)
    spec = importlib.util.spec_from_file_location(
        f'ffub25_{root.name.replace("-", "_")}_{name}', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_parent(root, required=(), full=False):
    manifest = read(root / 'RUN-MANIFEST.json')
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED', (str(root), manifest['status'])
    assert manifest['model_revision'] == REVISION
    for name in required:
        assert name in manifest['files'] and sha(root / name) == manifest['files'][name], (root, name)
    if full:
        for name, digest in manifest['files'].items():
            assert sha(root / name) == digest, (str(root), name)
    return manifest


def verify_inputs(full=False):
    required = {
        BASE: ('TRAIN.jsonl', 'DEV.jsonl', 'DATA-RECEIPT.json', 'EXTRACTION.json',
               'source/extract.py', 'source/fit.py', 'source/english.py'),
        UB02: ('features.npy', 'TRAIN-SCALER.npz', 'tiny-head.pt', 'source/pooling.py'),
        UB07: ('CASES.jsonl', 'features.npy', 'COMPILED-probabilities.npy',
               'source/compiler.py', 'source/runtime.py'),
        UB08: ('QUERY-CASES.jsonl', 'CASES.jsonl', 'features.npy', 'METRICS.json'),
        UB09: ('CASES-v02.jsonl', 'UNIQUE-TEXTS-v02.jsonl', 'candidate-features-v02.npy',
               'candidate-head-v02.pt', 'candidate-TRAIN-SCALER-v02.npz',
               'candidate-probabilities-v02.npy', 'METRICS-v02.json', 'REPLAY-v02.json',
               'source/selector.py', 'source/fit.py', 'source/score.py'),
        UB11: ('CASES.jsonl', 'COMPILED-PROBABILITIES.npy', 'METRICS.json',
               'candidate-head.pt', 'TRAIN-SCALER.npz', 'REPLAY.json'),
        UB12: ('CASES.jsonl', 'COMPILED-PROBABILITIES.npy', 'METRICS.json',
               'candidate-head.pt', 'TRAIN-SCALER.npz', 'REPLAY.json', 'source/normalize.py'),
        UB13: ('source/generate.py', 'source/heads.py', 'source/extract.py',
               'PUBLIC-CASES.jsonl', 'CASE-INPUTS.jsonl', 'REPLAY.json'),
    }
    manifests = {root: verify_parent(root, required[root], full) for root in required}
    assert read(UB09 / 'COMPLETION-RECEIPT-v02.json')['status'] == 'COMPLETE_AND_REPLAYED'
    assert read(UB09 / 'REPLAY-v02.json')['status'] == 'PASS'
    parents = read(UB09 / 'PARENT-IDENTITIES-v02.json')
    for root in (BASE, UB02, UB07, UB08):
        assert parents[str(root)]['run_manifest_sha256'] == sha(root / 'RUN-MANIFEST.json')
    extraction = read(BASE / 'EXTRACTION.json')
    assert extraction['revision'] == REVISION
    for name, digest in extraction['model_files'].items():
        assert sha(MODEL / name) == digest, ('frozen model file', name)
    for name in ('tiny-head.pt', 'TRAIN-SCALER.npz'):
        assert sha(UB02 / name) == manifests[UB02]['files'][name]
    assert read(BASE / 'DATA-RECEIPT.json')['protected_evaluation_opened'] is False
    assert sha(BASE / 'DEV.jsonl') == sha(UB02 / 'DEV.jsonl')
    return manifests


def public_clause():
    """Load sealed FF-UB-09 public parser with its exact sealed selector dependency."""
    selector = frozen('selector', UB09)
    sys.modules['selector'] = selector
    return frozen('public_clause', UB09)


def check_freeze():
    plan = read(OUT / 'DESIGN-FREEZE.json')
    for name, digest in plan['source_sha256'].items():
        assert sha(HERE / name) == sha(OUT / 'source' / name) == digest, name
    for name, digest in plan['input_sha256'].items():
        assert sha(OUT / name) == digest, name
    for root, digest in plan['parent_manifest_sha256'].items():
        assert sha(Path(root) / 'RUN-MANIFEST.json') == digest, root
    return plan


UB19 = Path('C:/phoenix-target-overgraph/ff-ub-19-20261015-v01')
UB19_MANIFEST = '596f01a04505015a57e38c3af5939a336fff3193dcfa735423bcda990d5f367b'


UB20 = Path('C:/phoenix-target-overgraph/ff-ub-20-20261015-v01')
UB20_MANIFEST = 'bde6c634653bcae82adfd032a2dcbbb6dc01b91bc72d429d425efd14298ecdfb'


UB21 = Path('C:/phoenix-target-overgraph/ff-ub-21-20261015-v01')
UB21_MANIFEST = '858faaf878f2ad3c17b0d42cdb7bf584453a3b68fdafa049c82ec256cf5ab636'


UB22 = Path('C:/phoenix-target-overgraph/ff-ub-22-20261015-v01')
UB22_MANIFEST = 'e73ef715846d9e4b80072c58b7f324cd4cdd52a9f643c4d574404f8d05359ca5'


UB23 = Path('C:/phoenix-target-overgraph/ff-ub-23-20261015-v01')
UB23_MANIFEST = '0558a4fedd904c6f6210066b01507cf8f703e140a41e90fc0224c399399d892a'


