from pathlib import Path
from statistics import median
import csv,json
d=Path('C:/orraea-odin-target/bolmo_chrono')
r=json.loads((d/'report.json').read_text())
samples=list(csv.reader((d/'fresh.csv').open()))
out={}
for i in range(18):
    key,*vals=next(csv.reader((d/f'mem{i}.csv').open()))
    r['memory'][key]['digest']=int(vals[-1])
for name,m in r['memory'].items():
    s=[row for row in samples if row[1]==name]
    assert len(s)==18
    assert all(int(row[2])*16==m['delivered'] and int(row[5])==m['digest'] for row in s)
    ready=median(int(row[3]) for row in s)
    out[name]=dict(ready_ns=ready,MiB_s=round(1e9/ready,2),through_scratch_release_ns=median(int(row[4]) for row in s))
    print(name,ready,out[name]['MiB_s'],round(m['peak_ws']/1048576,2))
(d/'fresh-summary.json').write_text(json.dumps(out,indent=2))
