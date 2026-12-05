"""FF-UB-53 identity, source custody, and exclusive artifact helpers."""
import hashlib
import importlib.util
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-53-20261018-v02')
UB51 = Path('C:/phoenix-target-overgraph/ff-ub-51-20261018-v01')
UB51_MANIFEST = '5644a14325e042f959280a953454dc7fff73e18a55b4ba3940c03d532282573c'
UB25 = Path('C:/phoenix-target-overgraph/ff-ub-25-20261016-v01')
UB25_MANIFEST = '1268e6ff4a0c49f44098abcd367d9148ab6dede03c6e0730a8933e21bfc5d2c5'
UB26 = Path('C:/phoenix-target-overgraph/ff-ub-26-20261016-v01')
UB26_MANIFEST = '355ae326dad4cec732d95094f675f21c04741eb931ecb801dedd2e843dcf1395'
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
DEPENDENCIES = Path('C:/phoenix-target-overgraph/ff-ub-45-dependencies-20261018-v01')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
NAMESPACE = 'FF-UB-53-GOAL-INVARIANT-ARBITRATION-20261018-v02'
FORMS = ('original', 'contains', 'passive')
CONDITIONS = FORMS + ('mixed',)
COUNTS = (12, 24, 36)
PARENTS = {'FF51': UB51}


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def rows(path):
    with Path(path).open(encoding='utf-8') as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line)


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def canonical_sha(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, separators=(',', ':')).encode()).hexdigest()


def stable(value):
    return int(hashlib.sha256(str(value).encode()).hexdigest()[:16], 16)


def write(path, value):
    with Path(path).open('x', encoding='utf-8') as stream:
        json.dump(value, stream, sort_keys=True, indent=2, allow_nan=False)


def jsonl(path, values):
    with Path(path).open('x', encoding='utf-8') as stream:
        for value in values:
            stream.write(json.dumps(value, sort_keys=True, allow_nan=False) + '\n')


def save_npy(path, value):
    import numpy as np
    with Path(path).open('xb') as stream:
        np.save(stream, value)


def frozen(name, root):
    path = root / 'source' / (name + '.py')
    manifest = read(root / 'RUN-MANIFEST.json')
    assert sha(path) == manifest['files']['source/' + name + '.py']
    spec = importlib.util.spec_from_file_location('ff53_parent_' + root.name.replace('-', '_') + '_' + name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_parent():
    assert sha(UB51 / 'RUN-MANIFEST.json') == UB51_MANIFEST
    manifest = read(UB51 / 'RUN-MANIFEST.json')
    assert manifest['identity'] == 'FF-UB-51' and manifest['status'] == 'COMPLETE_AND_REPLAYED'
    for name, digest in manifest['files'].items():
        assert sha(UB51 / name) == digest, name
    assert manifest['protected_evaluation_opened'] is False
    assert sha(UB25 / 'RUN-MANIFEST.json') == UB25_MANIFEST
    assert sha(UB26 / 'RUN-MANIFEST.json') == UB26_MANIFEST
    model = read(UB51 / 'MODEL-FREEZE.json')
    for name, digest in model['artifacts'].items():
        assert sha(UB51 / name) == digest
    assert model['no_training'] and model['no_threshold_search']
    for name, digest in read(BASE / 'EXTRACTION.json')['model_files'].items():
        assert sha(MODEL / name) == digest, name
    assert sha(UB25 / 'source' / 'executor.py') == '9e2a58d3bb25993d09a4ddae223b34a468c19880bb244d8e4eb4172f03f330f7'
    assert sha(HERE / 'executor.py') == sha(UB25 / 'source' / 'executor.py')


def check_freeze():
    verify_parent()
    plan = read(OUT / 'DESIGN-FREEZE.json')
    for name, digest in plan['source_sha256'].items():
        assert sha(HERE / name) == sha(OUT / 'source' / name) == digest, name
    for name, digest in plan['input_sha256'].items():
        assert sha(OUT / name) == digest, name
    return plan
