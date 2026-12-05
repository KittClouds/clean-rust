import hashlib
import importlib.util
import json
from pathlib import Path

HERE=Path(__file__).resolve().parent
OUT=Path('C:/phoenix-target-overgraph/ff-ub-02-20261015-v01')
BASE=Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
MODEL=Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION='f821af159246ab4ac84669d42533281366bc55ab'
SEED=20261014
LABELS=['TRUE','FALSE','UNKNOWN']
VIEWS=['base','paraphrase','renamed','negated','distractors','entity_swap']

def read(p):return json.loads(Path(p).read_text(encoding='utf-8'))
def rows(p):
    with Path(p).open(encoding='utf-8') as f:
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

def inherited(name):
    """Use the immutable UB-01 implementation, with this run's common OUT binding."""
    path=BASE/'source'/(name+'.py')
    expected=read(BASE/'RUN-MANIFEST.json')['files']['source/'+name+'.py']
    assert sha(path)==expected
    spec=importlib.util.spec_from_file_location('frozen_ub01_'+name,path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    return module
