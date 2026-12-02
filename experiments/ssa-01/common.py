"""Independent SSA identity; exclusive artifacts and immutable dependencies."""
import hashlib,json,sys
from pathlib import Path
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/ssa-01-20261011-v01')
V09=PACKAGE.parent/'frizz-predicate-v09-20261010-v01'
PYTHON=Path('C:/Users/shuga/AppData/Local/Programs/Python/Python313/python.exe')
MODEL=Path('D:/codex-runs/encoder-contrast-01/models/LFM2.5-Encoder-230M')
ENGINE=PACKAGE.parent/'frizz-bank-v4-engine-20261009-v01/bin/frizz-bank-v4-engine.exe'

def sha(path):
    with Path(path).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def digest(value):return hashlib.sha256(json.dumps(value,sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
def unique_object(pairs):
    result={}
    for key,value in pairs:
        if key in result:raise ValueError('DUPLICATE_JSON_KEY:'+key)
        result[key]=value
    return result

def read(path):return json.loads(Path(path).read_text(encoding='utf-8-sig'),object_pairs_hook=unique_object)
def lines(path):
    with Path(path).open(encoding='utf-8-sig') as f:
        for s in f:
            if s.strip():yield json.loads(s,object_pairs_hook=unique_object)
def write(path,value):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as f:json.dump(value,f,ensure_ascii=False,sort_keys=True,indent=2);f.write('\n')
def jsonl(path,rows):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as f:
        for r in rows:f.write(json.dumps(r,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n')
def verify_seal(root):
    root=Path(root);s=read(root/'SEALED.json')
    members=s['members']
    records=((Path(p),m) for p,m in members.items()) if isinstance(members,dict) else ((root/m['path'],m) for m in members)
    for p,m in records:assert p.stat().st_size==m['bytes'] and sha(p)==m['sha256'],p
    return dict(package=str(root),seal_sha256=sha(root/'SEALED.json'),members=len(s['members']))

if __name__=='__main__':
    selected=read(V09/'SELECTED-BUILD-v02.json')
    ancestry=[verify_seal(r['package']) for r in selected['ancestry']]+[verify_seal(V09)]
    write(PACKAGE/'preflight-v01/HISTORICAL-SEALS.json',dict(status='PASS',ancestry=ancestry,all_v01_v09_read_only=True))
    print('HISTORICAL_SEALS_PASS',len(ancestry),flush=True)
