import gzip
import hashlib
import importlib.util
import json
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-05-20261015-v01')
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
UB02 = Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
UB04 = Path('C:/phoenix-target-overgraph/ff-ub-04-20261015-v01')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
SEED = 20261015
LABELS = ['TRUE', 'FALSE', 'UNKNOWN']
CELLS = ['OO', 'OP', 'PO', 'PP']
CELL_HALVES = {
    'OO': ('base', 'base'),
    'OP': ('base', 'paraphrase'),
    'PO': ('paraphrase', 'base'),
    'PP': ('paraphrase', 'paraphrase'),
}
SEMANTIC_FIELDS = ('family_id', 'query', 'negative', 'predicate', 'entity_names', 'label')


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
    with Path(path).open('xb') as stream:
        import numpy as np
        np.save(stream, value)


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def bytes_sha(value):
    return hashlib.sha256(value).hexdigest()


def canonical_sha(value):
    blob = json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode('utf-8')
    return bytes_sha(blob)


def verify_parent(root):
    manifest = read(root / 'RUN-MANIFEST.json')
    for name, digest in manifest['files'].items():
        assert sha(root / name) == digest, (str(root), name)
    return manifest


@lru_cache(maxsize=None)
def frozen(name, root=BASE):
    path = root / 'source' / (name + '.py')
    manifest = read(root / 'RUN-MANIFEST.json')
    digest = manifest['files'].get('source/' + name + '.py')
    assert digest and sha(path) == digest, (str(root), name)
    spec_name = 'ffub05_' + root.name.replace('-', '_') + '_' + name
    spec = importlib.util.spec_from_file_location(spec_name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_inputs():
    manifests = {root: verify_parent(root) for root in (BASE, UB02, UB04)}
    assert all(manifests[root]['status'] == 'COMPLETE_AND_REPLAYED' for root in manifests)
    assert all(manifests[root]['model_revision'] == REVISION for root in manifests)
    assert sha(BASE / 'DEV.jsonl') == sha(UB02 / 'DEV.jsonl') == sha(UB04 / 'DEV.jsonl')
    assert manifests[UB02]['inherited_implementation_files']['extract'] == manifests[BASE]['files']['source/extract.py']
    assert manifests[UB02]['inherited_implementation_files']['fit'] == manifests[BASE]['files']['source/fit.py']
    model_hashes = read(BASE / 'EXTRACTION.json')['model_files']
    for name, digest in model_hashes.items():
        assert sha(MODEL / name) == digest, ('frozen model', name)
    return manifests
