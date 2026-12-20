import json,os
from pathlib import Path
D=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05')
mp=json.loads((D/'HOLDOUT-AND-SPLIT-MAP.json').read_text(encoding='utf-8-sig'))
root=Path(r'D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus')
files=[p for x in mp['dev_runs'] for p in (root/x['run_key']).rglob('*.tsv')]
assert len(files)==200
terms={b'EMPTY_VALUE':0,b'DBL_MAX':0}; size=0
for p in files:
    tail=b''
    with p.open('rb') as f:
        while True:
            chunk=f.read(8*1024*1024)
            if not chunk: break
            data=tail+chunk
            upper=data.upper()
            for t in terms: terms[t]+=upper.count(t)
            tail=data[-16:]
            size+=len(chunk)
print(json.dumps({'files':len(files),'bytes_scanned':size,'literal_token_counts':{k.decode():v for k,v in terms.items()}}))
