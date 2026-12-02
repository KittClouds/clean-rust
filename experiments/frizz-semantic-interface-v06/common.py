"""v06 identities and create-only receipts; ancestors are strictly read-only."""
import hashlib,json,sys
from pathlib import Path
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v06-20261009-v01')
V05_SOURCE=SOURCE.parent/'frizz-semantic-interface-v05'
V05=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v05-20261009-v01')
PYTHON=Path('D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe')
NLI=Path('D:/phoenix-models/nli-deberta-v3-small')
GLINER=Path('D:/phoenix-models/gliner2.5-base-v1-source-72ac19b')
def sha(path):
    with Path(path).open('rb') as s:return hashlib.file_digest(s,'sha256').hexdigest()
def hashed(obj):return hashlib.sha256(json.dumps(obj,sort_keys=True,separators=(',',':'),ensure_ascii=False).encode()).hexdigest()
def pairs(items):
    out={}
    for k,v in items:
        if k in out:raise ValueError('DUPLICATE_KEY:'+k)
        out[k]=v
    return out
def loads(text):return json.loads(text,object_pairs_hook=pairs)
def read(path):return loads(Path(path).read_text(encoding='utf-8-sig'))
def write(path,obj):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as s:json.dump(obj,s,sort_keys=True,indent=2,ensure_ascii=False);s.write('\n')
def jsonl(path,rows):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as s:
        for r in rows:s.write(json.dumps(r,sort_keys=True,separators=(',',':'),ensure_ascii=False)+'\n')
def lines(path):
    with Path(path).open(encoding='utf-8-sig') as s:
        for l in s:
            if l.strip():yield loads(l)
