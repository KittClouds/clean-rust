"""Deterministic construction identities and parent provenance; no model dependencies."""
import hashlib
import json
import pathlib
import random
import sys

sys.dont_write_bytecode = True

SOURCE = pathlib.Path(__file__).resolve().parent
OUT_MAIN = pathlib.Path('C:/phoenix-data/banks/BANK-v5-20261118-v01')
OUT_PILOT = pathlib.Path('C:/phoenix-data/banks/BANK-v5-pilot-20261118-v01')
OUT_RECON = pathlib.Path('C:/phoenix-data/banks/BANK-v5-reconstruction-20261118-v01')
CARGO_TARGET = pathlib.Path('D:/cargo-targets/ff-s15-bank-05')

NAMESPACE = 'BANK-v5-bounded-inquiry-20261118-v01'
PILOT_NAMESPACE = 'BANK-v5-pilot-20261118-v01'

V4_SOURCE = pathlib.Path('C:/code land/clean-rust/experiments/ff-s15-bank-04')
V4_RELEASE = pathlib.Path('C:/phoenix-data/banks/BANK-v4-20261003-v01')
V4_ENGINE_SRC = pathlib.Path('C:/code land/clean-rust/experiments/frizz-bank-v4-engine-v01')
V4_ENGINE_REL = pathlib.Path('C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01')

EXPECTED_V4_CONTRACT_SHA256 = 'ee920359e4ac8e687caecd65e8105afffea7350644cba8006095c15058eba61c'
EXPECTED_V4_CORPUS_SEAL = 'sha256:66ed32b0e232a4aaf2a724864495d726d29ef6a4bba5d51970c526100c59aa6f'
EXPECTED_V4_CLOSEOUT_SEAL = 'sha256:4e86fc50027ad3abb6c636d1b2b0915e26645452303e43cdf6764b55ba53900d'

LANES = (
    'planning',
    'sokoban',
    'sudoku',
    'household',
    'policy_tools',
    'graph',
    'api_binding',
    'inspection_routing',
    'resource_scheduling',
    'evidence_authorization',
)

SPLITS = ('TRAIN', 'DEV', 'IID_AUDIT', 'MECHANISM_TRANSFER', 'JOINT_TRANSFER')

TARGET_BUDGET = {
    'TRAIN': 2048,
    'DEV': 256,
    'IID_AUDIT': 256,
    'MECHANISM_TRANSFER': 256,
    'JOINT_TRANSFER': 256,
}

PILOT_BUDGET = {s: 16 for s in SPLITS}
SMOKE_BUDGET = {s: 2 for s in SPLITS}

SCHEMA_V4_COMPAT = 'BANK_V4_COMPAT_V1'
SCHEMA_V5_INQUIRY = 'BANK_V5_INQUIRY_V1'
CONV_CANONICAL = 'CANONICAL_TYPED_V1'
CONV_WITHHELD = 'WITHHELD_TYPED_V1'


def encode(x):
    return json.dumps(x, sort_keys=True, separators=(',', ':'), allow_nan=False).encode('utf-8')


def digest(x):
    return hashlib.sha256(encode(x)).hexdigest()


def sha(path):
    with pathlib.Path(path).open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def rng(*parts, namespace=NAMESPACE):
    return random.Random(int(digest([namespace, *parts])[:16], 16))


def write(path, x, overwrite=False):
    p = pathlib.Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    mode = 'wb' if overwrite else 'xb'
    with p.open(mode) as f:
        f.write(encode(x) + b'\n')


def read(path):
    return json.loads(pathlib.Path(path).read_bytes())


def verify_parent_v4():
    contract_path = V4_RELEASE / 'CONTRACT-v02.json'
    actual_contract = sha(contract_path)
    assert actual_contract == EXPECTED_V4_CONTRACT_SHA256, (
        f'V4 contract hash mismatch: {actual_contract} != {EXPECTED_V4_CONTRACT_SHA256}'
    )
    data_loc = read(V4_SOURCE / 'DATA-LOCATIONS.json')
    assert data_loc['qualified_corpus_seal'] == EXPECTED_V4_CORPUS_SEAL, 'V4 corpus seal mismatch'
    assert data_loc['closeout_seal'] == EXPECTED_V4_CLOSEOUT_SEAL, 'V4 closeout seal mismatch'
    return {
        'v4_contract_path': str(contract_path),
        'v4_contract_sha256': actual_contract,
        'v4_data_locations': data_loc,
        'v4_source_hashes': {
            p.name: sha(p) for p in sorted(V4_SOURCE.glob('*.py')) + sorted(V4_SOURCE.glob('*.json')) + sorted(V4_SOURCE.glob('*.md'))
        },
        'v4_engine_readme_sha256': sha(V4_ENGINE_SRC / 'README.md'),
        'v4_engine_report_sha256': sha(V4_ENGINE_REL / 'REPORT.md'),
    }
