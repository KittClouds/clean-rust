import gzip
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
OUT = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v02')
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
CACHE = Path('C:/phoenix-target-overgraph/lexi-expanded-acquisition-20261003-v01/data')
MODEL = Path('C:/phoenix-target-overgraph/ff-ub-01-20261014-v01/model')
REVISION = 'f821af159246ab4ac84669d42533281366bc55ab'
SEED = 20261014
LABELS = ['TRUE', 'FALSE', 'UNKNOWN']
PRED = ['PAD','AT','HOLDS','CONTAINS','STATE','CONNECTED','BLOCKED','REL',
        'COMP_LOCATION','COMP_STATE','COMP_EDGE','EMPTY']
SYMBOL = ['PAD']+[f'e{i}' for i in range(64)]+['open','closed','active','inactive','openness','activation']

def read(p):
    return json.loads(Path(p).read_text(encoding='utf-8'))

def write(p, value):
    p=Path(p);p.parent.mkdir(parents=True, exist_ok=True)
    with p.open('x', encoding='utf-8') as f:
        json.dump(value, f, indent=2, sort_keys=True, allow_nan=False)

def rows(p):
    opener=gzip.open if str(p).endswith('.gz') else open
    with opener(p, 'rt', encoding='utf-8') as f:
        for line in f:
            if line.strip():
                yield json.loads(line)

def jsonl(p, items):
    with Path(p).open('x', encoding='utf-8') as f:
        for item in items:
            f.write(json.dumps(item, sort_keys=True, ensure_ascii=False)+'\n')

def sha(p):
    with Path(p).open('rb') as f:
        return hashlib.file_digest(f,'sha256').hexdigest()

def stable(value):
    return int(hashlib.sha256(str(value).encode()).hexdigest()[:16],16)
