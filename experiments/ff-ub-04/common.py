import gzip
import hashlib
import importlib.util
import json
from functools import lru_cache
from pathlib import Path

HERE=Path(__file__).resolve().parent
OUT=Path('C:/phoenix-target-overgraph/ff-ub-04-20261015-v01')
BASE=Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
PARENT=Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
BANK=Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
MODEL=Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION='f821af159246ab4ac84669d42533281366bc55ab'
SEED=20261014
LABELS=['TRUE','FALSE','UNKNOWN']
VIEWS=['base','paraphrase','renamed','negated','distractors','entity_swap']

def read(p):return json.loads(Path(p).read_text(encoding='utf-8'))
def rows(p):
    opener=gzip.open if str(p).endswith('.gz') else open
    with opener(p,'rt',encoding='utf-8') as f:
        for line in f:
            if line.strip():yield json.loads(line)
def write(p,v):
    p=Path(p);p.parent.mkdir(exist_ok=True,parents=True)
    with p.open('x',encoding='utf-8') as f:json.dump(v,f,indent=2,sort_keys=True,allow_nan=False)
def jsonl(p,v):
    with Path(p).open('x',encoding='utf-8') as f:
        for row in v:f.write(json.dumps(row,sort_keys=True,ensure_ascii=False)+'\n')
def sha(p):
    with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def stable(x):return int(hashlib.sha256(str(x).encode()).hexdigest()[:16],16)

@lru_cache(maxsize=None)
def frozen(name,root=BASE):
    path=root/'source'/(name+'.py')
    assert sha(path)==read(root/'RUN-MANIFEST.json')['files']['source/'+name+'.py']
    spec=importlib.util.spec_from_file_location('frozen_'+root.name.replace('-','_')+'_'+name,path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module

def verify_parent(root):
    for name,h in read(root/'RUN-MANIFEST.json')['files'].items():assert sha(root/name)==h,name
