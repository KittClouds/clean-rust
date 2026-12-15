import hashlib
import importlib.util
import json
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-08-20261015-v01')
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
UB02 = Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
UB07 = Path('C:/phoenix-target-overgraph/ff-ub-07-20261015-v01')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
SEED = 20261015
LABELS = ('TRUE', 'FALSE', 'UNKNOWN')
VIEWS = ('base', 'entity_swap')
CONDITIONS = ('REFERENCE', 'SPOTLIGHT', 'CONTROL')


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def rows(path):
    with Path(path).open(encoding='utf-8') as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def write(path, value):
    path = Path(path); path.parent.mkdir(parents=True, exist_ok=True)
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
    return bytes_sha(json.dumps(value, ensure_ascii=False, sort_keys=True,
                                separators=(',', ':')).encode('utf-8'))


@lru_cache(maxsize=None)
def frozen(name, root):
    path = root / 'source' / (name + '.py')
    manifest = read(root / 'RUN-MANIFEST.json')
    digest = manifest['files'].get('source/' + name + '.py')
    assert digest and sha(path) == digest, (str(root), name)
    spec = importlib.util.spec_from_file_location(f'ffub08_{root.name.replace("-", "_")}_{name}', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_parent(root, full=False):
    manifest = read(root / 'RUN-MANIFEST.json')
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED', (str(root), manifest['status'])
    assert manifest['model_revision'] == REVISION
    if full:
        for name, digest in manifest['files'].items():
            assert sha(root / name) == digest, (str(root), name)
    return manifest


def verify_inputs(full=False):
    manifests = {root: verify_parent(root, full=full) for root in (BASE, UB02, UB07)}
    assert sha(BASE / 'DEV.jsonl') == sha(UB02 / 'DEV.jsonl')
    for root, names in {
        BASE: ('DEV.jsonl', 'FEATURES-INDEX.json', 'EXTRACTION.json', 'source/extract.py', 'source/fit.py', 'source/english.py'),
        UB02: ('DEV.jsonl', 'FEATURES-INDEX.json', 'features.npy', 'neural-probabilities.npy', 'tiny-head.pt', 'TRAIN-SCALER.npz', 'source/pooling.py'),
        UB07: ('CASES.jsonl', 'UNIQUE-TEXTS.jsonl', 'features.npy', 'positive-probabilities.npy',
               'COMPILED-probabilities.npy', 'source/compiler.py', 'source/runtime.py'),
    }.items():
        m = manifests[root]
        for name in names:
            assert name in m['files'] and sha(root / name) == m['files'][name], (str(root), name)
    if full:
        extraction = read(BASE / 'EXTRACTION.json')
        assert extraction['revision'] == REVISION
        for name, digest in extraction['model_files'].items():
            assert sha(MODEL / name) == digest, ('frozen model', name)
        assert read(BASE / 'DATA-RECEIPT.json')['protected_evaluation_opened'] is False
        assert read(UB07 / 'COMPLETION-RECEIPT.json')['status'] == 'COMPLETE_AND_REPLAYED'
    return manifests
