"""Shared identities and helpers for FF-UB-12; all parent reads are hash verified."""
import hashlib
import importlib.util
import json
import sys
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-12-20261015-v01')
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
UB02 = Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
UB07 = Path('C:/phoenix-target-overgraph/ff-ub-07-20261015-v01')
UB08 = Path('C:/phoenix-target-overgraph/ff-ub-08-20261015-v01')
UB09 = Path('C:/phoenix-target-overgraph/ff-ub-09-20261015-v01')
UB10 = Path('C:/phoenix-target-overgraph/ff-ub-10-20261015-v01')
UB11 = Path('C:/phoenix-target-overgraph/ff-ub-11-20261015-v01')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
SEED = 20261014
NAME_SEED = 20261015
SAMPLER_SEED = 20261016
EPOCHS = 225
LABELS = ('TRUE', 'FALSE', 'UNKNOWN')
VIEWS = ('base', 'paraphrase', 'renamed', 'negated', 'distractors', 'entity_swap')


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
        f'ffub12_{root.name.replace("-", "_")}_{name}', path)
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

