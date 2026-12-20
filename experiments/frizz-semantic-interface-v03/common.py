"""Separate v03 identities. Historical packages are read-only dependencies."""
import hashlib
import json
from pathlib import Path
import sys
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v03-20261009-v01')
V02_SOURCE=SOURCE.parent/'frizz-semantic-interface-v02'
V01_SOURCE=SOURCE.parent/'frizz-bank-v4-engine-v01'
V02=Path('C:/phoenix-target-overgraph/frizz-semantic-interface-v02-20261009-v01')
V01=Path('C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01')
BANK=Path('C:/phoenix-data/banks/BANK-v4-20261003-v01')
ENGINE=V01/'bin/frizz-bank-v4-engine.exe'
VALIDATOR=V02/'bin/frizz-semantic-validator-v02-r02.exe'
EXTENSION=PACKAGE/'bin/frizz-multi-unknown-v03.exe'

def sha(path):
    with Path(path).open('rb') as s:return hashlib.file_digest(s,'sha256').hexdigest()

def hashed(obj):return hashlib.sha256(json.dumps(obj,sort_keys=True,separators=(',',':'),ensure_ascii=False).encode()).hexdigest()

def pairs(items):
    result={}
    for key,value in items:
        if key in result:raise ValueError('DUPLICATE_KEY:'+key)
        result[key]=value
    return result

def loads(text):return json.loads(text,object_pairs_hook=pairs)
def read(path):return loads(Path(path).read_text(encoding='utf-8-sig'))

def write(path,obj):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as stream:
        json.dump(obj,stream,sort_keys=True,indent=2,ensure_ascii=False);stream.write('\n')

def jsonl(path,rows):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as stream:
        for row in rows:stream.write(json.dumps(row,sort_keys=True,separators=(',',':'),ensure_ascii=False)+'\n')

def lines(path):
    with Path(path).open(encoding='utf-8-sig') as stream:
        for line in stream:
            if line.strip():yield loads(line)

def verify_seals():
    receipts=[]
    for root in (V01,V02):
        seal=read(root/'SEALED.json')
        records=[dict(path=p,**r) for p,r in seal['members'].items()] if isinstance(seal['members'],dict) else seal['members']
        for item in records:
            p=Path(item['path']) if Path(item['path']).is_absolute() else root/item['path']
            assert p.stat().st_size==item['bytes'] and sha(p)==item['sha256'],str(p)
        assert hashed(seal['members'])==seal.get('root',seal.get('root_sha256'))
        receipts.append(dict(package=str(root),members=len(seal['members']),seal_sha256=sha(root/'SEALED.json')))
    return receipts
