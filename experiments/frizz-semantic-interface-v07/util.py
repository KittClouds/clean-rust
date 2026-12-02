"""Isolated v07 identity and create-only receipts."""
import hashlib,json,sys
from pathlib import Path
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v07-20261010-v01')
V06=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v06-20261009-v01')
V06_SOURCE=SOURCE.parent/'frizz-semantic-interface-v06'
PYTHON=Path('D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe')
INPUTS=V06/'qualification-handoffs/inputs-release-v02/inputs.jsonl'
REFERENCES=V06/'qualification-handoffs/references-release-v01/references.jsonl'
def sha(p):
    with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def hashed(x):return hashlib.sha256(json.dumps(x,sort_keys=True,separators=(',',':'),ensure_ascii=False).encode()).hexdigest()
def pairs(xs):
    d={}
    for k,v in xs:
        if k in d:raise ValueError('DUPLICATE_KEY:'+k)
        d[k]=v
    return d
def loads(x):return json.loads(x,object_pairs_hook=pairs)
def read(p):return loads(Path(p).read_text(encoding='utf-8-sig'))
def lines(p):
    with Path(p).open(encoding='utf-8-sig') as f:
        for l in f:
            if l.strip():yield loads(l)
def write(p,x):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8',newline='\n') as f:json.dump(x,f,ensure_ascii=False,sort_keys=True,indent=2);f.write('\n')
def jsonl(p,xs):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8',newline='\n') as f:
        for x in xs:f.write(json.dumps(x,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n')
