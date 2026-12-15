"""Pinned helpers and identities for the FF-UB-14 information ledger."""
import hashlib
import importlib.util
import json
import sys
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-14-ledger-20261015-v01')
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
UB07 = Path('C:/phoenix-target-overgraph/ff-ub-07-20261015-v01')
UB09 = Path('C:/phoenix-target-overgraph/ff-ub-09-20261015-v01')
UB11 = Path('C:/phoenix-target-overgraph/ff-ub-11-20261015-v01')
UB12 = Path('C:/phoenix-target-overgraph/ff-ub-12-20261015-v01')
UB13 = Path('C:/phoenix-target-overgraph/ff-ub-13-20261015-v01')
PANEL = Path('C:/phoenix-target-overgraph/ff-ub-14-20261015-v01')
PANEL_RUN_SHA256 = '2a6b86b21e62e3819fa8e3efbe590ae45ac33ce063d7f06f15735a245fc7cd61'
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
NAMESPACE = 'FF-UB-14-LEDGER-FIT-20261015-v01'
DEPTHS = (6, 12, 18, 24)
SURFACES = ('marker_complete', 'inventory_mean', 'closure_mean',
            'candidate_fact_mean', 'control_fact_mean', 'question_mean',
            'sequence_mean', 'production_q_e')
PROBE_TASKS = ('completeness_bit', 'observable_label')
SEED = 20261015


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
        json.dump(value, stream, indent=2, sort_keys=True, ensure_ascii=False,
                  allow_nan=False)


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
    payload = json.dumps(value, ensure_ascii=False, sort_keys=True,
                         separators=(',', ':')).encode('utf-8')
    return bytes_sha(payload)


def stable(value):
    return int(hashlib.sha256(str(value).encode('utf-8')).hexdigest()[:16], 16)


def save_npy(path, value):
    import numpy as np
    with Path(path).open('xb') as stream:
        np.save(stream, value)


@lru_cache(maxsize=None)
def frozen(name, root):
    """Import an immutable parent source only after its manifest hash matches."""
    path = root / 'source' / (name + '.py')
    manifest = read(root / 'RUN-MANIFEST.json')
    digest = manifest['files'].get('source/' + name + '.py')
    assert digest and sha(path) == digest, (str(root), name)
    module_name = f'ffub14ledger_{root.name.replace("-", "_")}_{name}'
    spec = importlib.util.spec_from_file_location(module_name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def verify_parent(root, full=True):
    manifest_path = root / 'RUN-MANIFEST.json'
    manifest = read(manifest_path)
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED', (root, manifest['status'])
    assert manifest['model_revision'] == REVISION
    assert manifest['protected_evaluation_opened'] is False
    if full:
        for name, digest in manifest['files'].items():
            assert sha(root / name) == digest, (str(root), name)
    return {'path': str(root), 'run_manifest_sha256': sha(manifest_path),
            'identity': manifest.get('identity', manifest.get('experiment', root.name)),
            'file_count': len(manifest['files']),
            'model_revision': manifest['model_revision']}


def bank_source_hashes():
    seal_path = BANK / 'RELEASE-SEAL-v03.json'
    assert sha(seal_path) == '083d6df89c69b51637d4e7c5182c1c64ed807b75ccaa06e69a2d37499ed8c519'
    seal = read(seal_path)
    hashes = {k: v for k, v in seal['files'].items() if k.startswith('source/')}
    for name, digest in hashes.items():
        assert sha(BANK / name) == digest, name
    return hashes


def bank_modules():
    bank_source_hashes()
    source = str(BANK / 'source')
    vendor = str(BANK / 'source' / 'vendor')
    if source not in sys.path:
        sys.path.insert(0, source)
    if vendor not in sys.path:
        sys.path.insert(0, vendor)
    import bank2.worldgen
    import teacher
    return bank2.worldgen, teacher


def public_clause():
    selector = frozen('selector', UB09)
    sys.modules['selector'] = selector
    return frozen('public_clause', UB09)


def verify_inputs():
    roots = (BASE, UB07, UB09, UB11, UB12, UB13)
    parent = {str(root): verify_parent(root, full=True) for root in roots}
    assert parent[str(UB12)]['run_manifest_sha256'] == (
        '82842e449cf209c0eadf7cb6a3a51a908bcf1542b15202c139399b030f9e0e70')
    assert parent[str(UB13)]['run_manifest_sha256'] == (
        '4724acc246665bd3f82b4c438501209c42e8ca730f83c6c5f5b0177d09e81175')
    extraction = read(BASE / 'EXTRACTION.json')
    assert extraction['revision'] == REVISION
    for name, digest in extraction['model_files'].items():
        assert sha(MODEL / name) == digest, ('frozen model', name)
    assert extraction['encoder_parameters'] == 151032576
    assert read(BASE / 'DATA-RECEIPT.json')['protected_evaluation_opened'] is False
    bank = bank_source_hashes()
    return {'parents': parent, 'bank_source_sha256': bank,
            'model_files': extraction['model_files'],
            'model_revision': REVISION, 'encoder_parameters': 151032576}


def source_hashes():
    names = ('common.py', 'prepare.py', 'extract.py', 'analyze.py',
             'intervene.py', 'replay.py', 'freeze.py')
    return {name: sha(HERE / name) for name in names}


def check_plan():
    plan = read(OUT / 'PLAN-FREEZE.json')
    for name, digest in plan['source_sha256'].items():
        assert sha(HERE / name) == digest, ('source drift after plan freeze', name)
        assert sha(OUT / 'source' / name) == digest, ('archived source drift', name)
    for path, digest in plan['parent_manifest_sha256'].items():
        assert sha(Path(path) / 'RUN-MANIFEST.json') == digest, path
    return plan


def check_data_freeze():
    check_plan()
    freeze = read(OUT / 'DATA-FREEZE.json')
    for name, digest in freeze['input_sha256'].items():
        assert sha(OUT / name) == digest, name
    return freeze
