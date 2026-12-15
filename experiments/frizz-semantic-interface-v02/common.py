"""Independent v02 identities, strict JSON and create-only receipts."""
import hashlib
import json
from pathlib import Path
import sys
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v02-20261009-v01')
V01=Path('C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01')
BANK=Path('C:/phoenix-data/banks/BANK-v4-20261003-v01')
EXE=V01/'bin/frizz-bank-v4-engine.exe'
MODEL=Path('D:/codex-runs/jev-lfm-variable-v07/models/lfm2.5-1.2b-base')
VALIDATOR=PACKAGE/'bin/frizz-semantic-validator-v02-r02.exe'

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
    with path.open('x',encoding='utf-8',newline='\n') as s:json.dump(obj,s,indent=2,sort_keys=True,ensure_ascii=False);s.write('\n')
def jsonl(path,rows):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as s:
        for row in rows:s.write(json.dumps(row,sort_keys=True,separators=(',',':'),ensure_ascii=False)+'\n')

