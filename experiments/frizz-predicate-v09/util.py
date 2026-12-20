"""Create-only engineering receipts, no writes into sealed predecessors."""
import hashlib,json,sys
from pathlib import Path
sys.dont_write_bytecode=True
SOURCE=Path(__file__).resolve().parent
PACKAGE=Path('C:/phoenix-target-overgraph/frizz-predicate-v09-20261010-v01')
SELECTED=PACKAGE/'SELECTED-BUILD-v02.json'
V08=PACKAGE.parent/'frizz-proposition-v08-20261010-v01'
V08_SOURCE=SOURCE.parent/'frizz-proposition-v08'
PYTHON=Path('D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe')
SCANNER=SOURCE/'bin/frizz-v09-scan.exe'

def sha(path):
    with Path(path).open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def hashed(value):return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':'),ensure_ascii=False).encode()).hexdigest()
def read(path):return json.loads(Path(path).read_text(encoding='utf-8-sig'))
def lines(path):
    with Path(path).open(encoding='utf-8-sig') as f:
        for line in f:
            if line.strip():yield json.loads(line)
def write(path,value):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as f:json.dump(value,f,ensure_ascii=False,sort_keys=True,indent=2);f.write('\n')
def jsonl(path,rows):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True)
    with path.open('x',encoding='utf-8',newline='\n') as f:
        for row in rows:f.write(json.dumps(row,ensure_ascii=False,sort_keys=True,separators=(',',':'))+'\n')

