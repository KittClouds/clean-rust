import csv,json
from pathlib import Path
m=json.loads(Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05\HOLDOUT-AND-SPLIT-MAP.json').read_text(encoding='utf-8-sig'))
root=Path(r'D:\northstar-mt5-corpus\osv1-mt5-freeze-v1\furnace\corpus')
out=Path(r'C:\code land\clean-rust\Orraea-Odin\mnemosyne-bc01\attempts\n05\N05-HEADERS.json')
s={}
for d in m['dev_runs']:
  p=root/d['run_key']
  for f in p.rglob('*.tsv'):
    with f.open('r',encoding='utf-8-sig',newline='') as h: cols=next(csv.reader(h,delimiter='\t'))
    suf=next(x for x in ('_inputs.tsv','_nodes.tsv','_events.tsv','_runs.tsv','_context.tsv','_attempts.tsv','_transits.tsv','_episodes.tsv','_features.tsv') if f.name.endswith(x))
    table=('structure_events' if f.name.startswith('MasterStructure_') and suf=='_events.tsv' else suf[1:-4])
    s.setdefault(table,set()).add(tuple(cols))
assert len(s)==10 and all(len(v)==1 for v in s.values()),{k:len(v) for k,v in s.items()}
out.write_text(json.dumps({k:list(next(iter(v))) for k,v in sorted(s.items())},indent=2,sort_keys=True)+'\n',encoding='utf-8')
print(json.dumps({k:len(v) for k,v in sorted(s.items())}))

