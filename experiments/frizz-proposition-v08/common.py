"""Isolated v08 engineering identity and create-only receipts."""
import hashlib,json,sys
from pathlib import Path
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/frizz-proposition-v08-20261010-v01')
V07=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v07-20261010-v01')
PYTHON=Path('D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe')
SCANNER=SOURCE/'bin/frizz-v08-scan.exe'
CONTRASTS=PACKAGE/'corpus/contrasts-v03'
def sha(p):
    with Path(p).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def digest(x):return hashlib.sha256(json.dumps(x,sort_keys=True,separators=(',',':'),ensure_ascii=False).encode()).hexdigest()
def read(p):return json.loads(Path(p).read_text(encoding='utf-8-sig'))
def lines(p):
    with Path(p).open(encoding='utf-8-sig') as f:
        for s in f:
            if s.strip():yield json.loads(s)
def write(p,x):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8',newline='\n') as f:json.dump(x,f,sort_keys=True,ensure_ascii=False,indent=2);f.write('\n')
def jsonl(p,rows):
    p=Path(p);p.parent.mkdir(parents=True,exist_ok=True)
    with p.open('x',encoding='utf-8',newline='\n') as f:
        for r in rows:f.write(json.dumps(r,sort_keys=True,ensure_ascii=False,separators=(',',':'))+'\n')
def split(family):
    v=int(digest(family)[:8],16)%5
    return 'audit' if v==0 else 'selection' if v==1 else 'fit'
