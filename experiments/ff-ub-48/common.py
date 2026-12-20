"""Pinned identities and exclusive artifact writes for FF-UB-47."""
import hashlib
import importlib.util
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUT = Path('C:/phoenix-target-overgraph/ff-ub-48-20261018-v01')
UB47 = Path('C:/phoenix-target-overgraph/ff-ub-47-20261018-v01')
UB47_MANIFEST = '5dac840f4360f3401e392128b3ad640606ed8bee0a8f903e0e120316633a3dd0'
UB46 = Path('C:/phoenix-target-overgraph/ff-ub-46-20261018-v01')
UB46_MANIFEST = '55c785bf024f5665ea2d24a951a635515cc05410b6a19778615e5de8a57a3450'
UB45 = Path('C:/phoenix-target-overgraph/ff-ub-45-20261018-v01')
UB45_MANIFEST = '09dbe770c1ee688f29df1c683242bd6d979d65bf0cb80c73d3178a46dd784e95'
DEPENDENCIES = Path('C:/phoenix-target-overgraph/ff-ub-45-dependencies-20261018-v01')
UB44 = Path('C:/phoenix-target-overgraph/ff-ub-44-20261018-v01')
UB44_MANIFEST = 'd6a695b4e9adaacf23d76d469f79ab9c84968284bd1e5c56a5e5e15221f8d206'
UB43 = Path('C:/phoenix-target-overgraph/ff-ub-43-20261018-v01')
UB43_MANIFEST = 'b469274f4e9a59fe3d25ca5f7471de610d776ae065afc36818c7a6cc46bbf323'
UB42 = Path('C:/phoenix-target-overgraph/ff-ub-42-20261017-v01')
UB42_MANIFEST = '1e54061fbe549a69db6006208489f589d434c1386f50efb1f267c9902df10e22'
UB41 = Path('C:/phoenix-target-overgraph/ff-ub-41-20261017-v01')
UB41_MANIFEST = '12441d49f3a34ece19870971d4126f637a383e8c7bbc268f04077fc3bb548a22'
COUNTS = (12,24,36)
UB40 = Path('C:/phoenix-target-overgraph/ff-ub-40-20261017-v01')
UB40_MANIFEST = '8b9e5a97567cb257966d7670f0d2b53d581f5e2f82019ada0f652b0903bf72e3'
UB39 = Path('C:/phoenix-target-overgraph/ff-ub-39-20261017-v01')
UB39_MANIFEST = 'b591a87f674b35b6c83e96f0bfc7074bc803e1434d54711915199be6f32863d7'
MODELS = ('UB40',)
UB38 = Path('C:/phoenix-target-overgraph/ff-ub-38-20261017-v01')
UB38_MANIFEST = '100c305345b0ff61f5e07f9fdb296cf261e45c1b4b8ee23337ab34310fbbad62'
UB37 = Path('C:/phoenix-target-overgraph/ff-ub-37-20261017-v01')
UB37_MANIFEST = '2a12d725468b4588de728fcb3e91e1b7a67257b3ba2345a3c3d9a728bb17774a'
UB36 = Path('C:/phoenix-target-overgraph/ff-ub-36-20261017-v01')
UB36_MANIFEST = '743d4be371f2e07744ba46b07debcfaf6ba3cbb181e5d1c7a590426e4ff155b8'
UB35 = Path('C:/phoenix-target-overgraph/ff-ub-35-20261017-v01')
UB35_MANIFEST = 'e36b612c9509e9c017c3650888b61303ed91b854391fbfa18146e882330283cd'
UB34 = Path('C:/phoenix-target-overgraph/ff-ub-34-20261016-v01')
UB34_MANIFEST = '6f6ac902d71b733afccafbba469bce0dbe07eeb6d5f3d81d57c1d996ad2049cb'
UB33 = Path('C:/phoenix-target-overgraph/ff-ub-33-20261016-v01')
UB33_MANIFEST = '312fb52ded8ee9c994e0df87bcbf714586d58495fcb53eb0f2e97ca9da80b627'
UB32 = Path('C:/phoenix-target-overgraph/ff-ub-32-20261016-v01')
UB32_MANIFEST = 'cff816d3d9c951cac28883a6274c8e871370d00e30fd0a0740f6ac85a048ab3e'
UB31 = Path('C:/phoenix-target-overgraph/ff-ub-31-20261016-v01')
UB31_MANIFEST = '8afdcd35802efaab7c6cd9e4371732fd0a883da908fbb209abc6b5a134df8420'
UB30 = Path('C:/phoenix-target-overgraph/ff-ub-30-20261016-v01')
UB30_MANIFEST = 'ad37458a43f8d3dfee0dfe2c0a53b24c1a394d72ace72b019c5a4ca7f94f63f1'
UB29 = Path('C:/phoenix-target-overgraph/ff-ub-29-20261016-v01')
UB29_MANIFEST = '4b9a3aa99f77888d35e4c2fd1585cc7e43db0414476651b6ee41d9b7884c047e'
UB28 = Path('C:/phoenix-target-overgraph/ff-ub-28-20261016-v01')
UB28_MANIFEST = '7e9565ef56b6d3cbe029c48ba5cf2a7e539c6e0fee34fe109c6575ad63d5a037'
UB27 = Path('C:/phoenix-target-overgraph/ff-ub-27-20261016-v01')
UB27_MANIFEST = 'be10923e15e7d4a0218cd425e2126bf2292339e6701fe2bcd7f1ee4e133bcab9'
UB26 = Path('C:/phoenix-target-overgraph/ff-ub-26-20261016-v01')
UB26_MANIFEST = '355ae326dad4cec732d95094f675f21c04741eb931ecb801dedd2e843dcf1395'
UB25 = Path('C:/phoenix-target-overgraph/ff-ub-25-20261016-v01')
UB25_MANIFEST = '1268e6ff4a0c49f44098abcd367d9148ab6dede03c6e0730a8933e21bfc5d2c5'
BASE = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
NAMESPACE = 'FF-UB-48-MOVING-CURRENT-LESSON-20261018-v01'
TRAIN_NAMESPACE = 'FF-UB-34-INCIDENT-DIRECTION-TEACHING-20261016-v01'
SEED = 20261016
FORMS = ('original', 'contains', 'passive')
CONDITIONS = ('REFERENCE','INCIDENT')
VIEWS = tuple(a+'__'+b for a in FORMS for b in FORMS)+('mixed',)
ARMS = FORMS
CONDITIONS = FORMS+('mixed',)
POOLED_VIEWS = tuple(f+'__'+f for f in FORMS)+('mixed',)
ORDERS = ('INPUT_ORDER','REVERSED_ORDER')
ARM_CONDITION = dict(CONTROL='REFERENCE',TEACHING='INCIDENT')
MODELS = ('CONTROL','MOVING')
ANCHORS = (0,9,80)
GROUPS = dict(CANONICAL=0,TAUGHT_FAMILIAR=9,TAUGHT_UNSEEN=80,HELDOUT_FAMILIAR=17,HELDOUT_UNSEEN=90)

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
    assert sha(UB47/'RUN-MANIFEST.json')==UB47_MANIFEST
    for name,h in read(UB47/'RUN-MANIFEST.json')['files'].items():assert sha(UB47/name)==h,name
    assert sha(UB46/'RUN-MANIFEST.json')==UB46_MANIFEST
    for name,h in read(UB46/'RUN-MANIFEST.json')['files'].items():assert sha(UB46/name)==h,name
    assert sha(UB45/'RUN-MANIFEST.json')==UB45_MANIFEST
    for name,h in read(UB45/'RUN-MANIFEST.json')['files'].items(): assert sha(UB45/name)==h,name
    assert sha(UB44/'RUN-MANIFEST.json')==UB44_MANIFEST
    for name,h in read(UB44/'RUN-MANIFEST.json')['files'].items(): assert sha(UB44/name)==h, name
    assert sha(UB25/'RUN-MANIFEST.json')==UB25_MANIFEST
    for root,expected in ((UB43,UB43_MANIFEST),(UB42,UB42_MANIFEST),(UB41,UB41_MANIFEST),(UB40,UB40_MANIFEST),(UB39,UB39_MANIFEST),(UB38,UB38_MANIFEST),(UB37,UB37_MANIFEST),(UB25,UB25_MANIFEST),(UB26,UB26_MANIFEST),(UB27,UB27_MANIFEST),(UB28,UB28_MANIFEST),(UB29,UB29_MANIFEST),(UB30,UB30_MANIFEST),(UB31,UB31_MANIFEST),(UB32,UB32_MANIFEST),(UB33,UB33_MANIFEST),(UB34,UB34_MANIFEST),(UB35,UB35_MANIFEST),(UB36,UB36_MANIFEST)):
        assert sha(root/'RUN-MANIFEST.json')==expected
        manifest=read(root/'RUN-MANIFEST.json')
        assert manifest['status']=='COMPLETE_AND_REPLAYED'
        for name,h in manifest['files'].items(): assert sha(root/name)==h,(root,name)
    for name,h in read(BASE/'EXTRACTION.json')['model_files'].items():
        assert sha(MODEL/name)==h,('model',name)
    return manifest

def check_freeze():
    assert sha(UB47/'RUN-MANIFEST.json')==UB47_MANIFEST
    assert sha(UB46/'RUN-MANIFEST.json')==UB46_MANIFEST
    assert sha(UB45/'RUN-MANIFEST.json')==UB45_MANIFEST
    assert sha(UB44/'RUN-MANIFEST.json')==UB44_MANIFEST
    assert sha(UB43/'RUN-MANIFEST.json')==UB43_MANIFEST
    assert sha(UB42/'RUN-MANIFEST.json')==UB42_MANIFEST
    assert sha(UB41/'RUN-MANIFEST.json')==UB41_MANIFEST
    assert sha(UB40/'RUN-MANIFEST.json')==UB40_MANIFEST
    assert sha(UB37/'RUN-MANIFEST.json')==UB37_MANIFEST
    assert sha(UB38/'RUN-MANIFEST.json')==UB38_MANIFEST
    assert sha(UB39/'RUN-MANIFEST.json')==UB39_MANIFEST
    p=read(OUT/'DESIGN-FREEZE.json')
    for n,h in p['source_sha256'].items():
        assert sha(HERE/n)==sha(OUT/'source'/n)==h,n
    for n,h in p['input_sha256'].items(): assert sha(OUT/n)==h,n
    for n,h in p.get('engineering_sha256',{}).items(): assert sha(OUT/n)==h,n
    assert sha(UB25/'RUN-MANIFEST.json')==UB25_MANIFEST
    assert sha(UB26/'RUN-MANIFEST.json')==UB26_MANIFEST
    assert sha(UB27/'RUN-MANIFEST.json')==UB27_MANIFEST
    assert sha(UB28/'RUN-MANIFEST.json')==UB28_MANIFEST
    assert sha(UB29/'RUN-MANIFEST.json')==UB29_MANIFEST
    assert sha(UB30/'RUN-MANIFEST.json')==UB30_MANIFEST
    assert sha(UB31/'RUN-MANIFEST.json')==UB31_MANIFEST
    assert sha(UB32/'RUN-MANIFEST.json')==UB32_MANIFEST
    assert sha(UB33/'RUN-MANIFEST.json')==UB33_MANIFEST
    assert sha(UB34/'RUN-MANIFEST.json')==UB34_MANIFEST
    assert sha(UB35/'RUN-MANIFEST.json')==UB35_MANIFEST
    assert sha(UB36/'RUN-MANIFEST.json')==UB36_MANIFEST
    return p
