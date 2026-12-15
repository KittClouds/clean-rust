"""Pinned FF-UB-52 parent identities, byte custody and exclusive writes."""
import hashlib
import importlib.util
import json
from pathlib import Path
HERE=Path(__file__).resolve().parent
OUT=Path('C:/phoenix-target-overgraph/ff-ub-52-20261018-v01')
UB49=Path('C:/phoenix-target-overgraph/ff-ub-49-20261018-v01')
UB49_MANIFEST='fe06755160b48b4f537069a1b8b65b986a0668b296611a7863e3823a17dfcd1b'
UB48=Path('C:/phoenix-target-overgraph/ff-ub-48-20261018-v02')
UB48_MANIFEST='ab3788995251cd850baa281e845987d050a3c36dd7d6cb753bd1bb798e1e65e1'
UB40=Path('C:/phoenix-target-overgraph/ff-ub-40-20261017-v01')
UB40_MANIFEST='8b9e5a97567cb257966d7670f0d2b53d581f5e2f82019ada0f652b0903bf72e3'
UB28=Path('C:/phoenix-target-overgraph/ff-ub-28-20261016-v01')
UB26=Path('C:/phoenix-target-overgraph/ff-ub-26-20261016-v01')
UB26_MANIFEST='355ae326dad4cec732d95094f675f21c04741eb931ecb801dedd2e843dcf1395'
UB25=Path('C:/phoenix-target-overgraph/ff-ub-25-20261016-v01')
UB25_MANIFEST='1268e6ff4a0c49f44098abcd367d9148ab6dede03c6e0730a8933e21bfc5d2c5'
BASE=Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
MODEL=Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
DEPENDENCIES=Path('C:/phoenix-target-overgraph/ff-ub-45-dependencies-20261018-v01')
REVISION='f821af159246ab4ac84669d42533281366bc55ab'
NAMESPACE='FF-UB-52-GOAL-ROLE-COLLISION-20261018-v01'
FORMS=('original','contains','passive')
CONDITIONS=FORMS+('mixed',)
ANCHORS=(0,9,80,17,90)
COUNTS=(12,24,36)
MODELS=('MOVING',)
UB50=Path('C:/phoenix-target-overgraph/ff-ub-50-20261018-v01')
UB50_MANIFEST='d0df73df510dbac83475bfc0bf45fd1d7b189d12006e49b587b4615b81a1b1e5'
UB51=Path('C:/phoenix-target-overgraph/ff-ub-51-20261018-v01')
UB51_MANIFEST='5644a14325e042f959280a953454dc7fff73e18a55b4ba3940c03d532282573c'
PARENTS=dict(UB51=UB51)

def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))

def rows(path):
    with Path(path).open(encoding='utf-8') as f:
        for line in f:
            if line.strip(): yield json.loads(line)

def sha(path):
    with Path(path).open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()

def canonical_sha(value):
    return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':')).encode()).hexdigest()

def stable(value):
    return int(hashlib.sha256(str(value).encode()).hexdigest()[:16],16)

def write(path,value):
    with Path(path).open('x',encoding='utf-8') as f:
        json.dump(value,f,sort_keys=True,indent=2,allow_nan=False)

def jsonl(path,values):
    with Path(path).open('x',encoding='utf-8') as f:
        for value in values: f.write(json.dumps(value,sort_keys=True,allow_nan=False)+'\n')

def save_npy(path,value):
    import numpy as np
    with Path(path).open('xb') as f: np.save(f,value)

def frozen(name,root):
    path=root/'source'/(name+'.py')
    assert sha(path)==read(root/'RUN-MANIFEST.json')['files']['source/'+name+'.py']
    spec=importlib.util.spec_from_file_location('ub44_parent_'+root.name.replace('-','_')+'_'+name,path)
    m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m


def verify_parent():
    assert sha(UB51/'RUN-MANIFEST.json')==UB51_MANIFEST
    for name,h in read(UB51/'RUN-MANIFEST.json')['files'].items():assert sha(UB51/name)==h,name
    assert sha(UB50/'RUN-MANIFEST.json')==UB50_MANIFEST
    for name,h in read(UB50/'RUN-MANIFEST.json')['files'].items():assert sha(UB50/name)==h,name
    assert sha(UB49/'RUN-MANIFEST.json')==UB49_MANIFEST
    for name,h in read(UB49/'RUN-MANIFEST.json')['files'].items():assert sha(UB49/name)==h,name
    for root,h in ((UB48,UB48_MANIFEST),(UB40,UB40_MANIFEST),(UB26,UB26_MANIFEST),(UB25,UB25_MANIFEST)):
        assert sha(root/'RUN-MANIFEST.json')==h
    for name,h in read(UB48/'RUN-MANIFEST.json')['files'].items():assert sha(UB48/name)==h,name
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():assert sha(MODEL/name)==h
    assert sha(UB48/'MOVING-head.pt')=='221713a6e0ea5c4109980d0124669ee2cb5ef90cb00dadfe09323c39a370ed9b'
    assert sha(UB48/'SELECTOR-SCALER.npz')=='eaec6e806b074ed2b970a893204f14c0ac38f5bd692e25fd276c27de6acdcf95'

def check_freeze():
    assert sha(UB51/'RUN-MANIFEST.json')==UB51_MANIFEST
    assert sha(UB50/'RUN-MANIFEST.json')==UB50_MANIFEST
    assert sha(UB49/'RUN-MANIFEST.json')==UB49_MANIFEST
    assert sha(UB48/'RUN-MANIFEST.json')==UB48_MANIFEST
    plan=read(OUT/'DESIGN-FREEZE.json')
    for name,h in plan['source_sha256'].items():assert sha(HERE/name)==sha(OUT/'source'/name)==h,name
    for name,h in plan['input_sha256'].items():assert sha(OUT/name)==h,name
    return plan
