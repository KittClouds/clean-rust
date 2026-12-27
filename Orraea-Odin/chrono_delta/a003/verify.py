"""Reconstruct all exact prefix states, verify evidence, summarize paired times."""
from pathlib import Path
from statistics import median
import hashlib, json, re, csv, struct
from collections import defaultdict
d=Path('C:/orraea-odin-target/chrono_delta/a003')
data=(d/'inputs.bin').read_bytes()
assert data==(d.parent/'run1/inputs.bin').read_bytes()
seed=2026122631
mask=(1<<64)-1
h=0
q=0
# Integer pairs keep every operation exact.
a=b=0
for i in range(1<<20):
    if i<512:
        t,x,y=struct.unpack_from('<iii',data,28672+12*i)
    else:
        seed=(seed*6364136223846793005+1442695040888963407)&mask
        t=seed>>62
        x=((seed>>16)&65535)-32768
        y=((seed>>32)&65535)-32768
    q=(q+t)&3
    a,b=((a,b),(-b,a),(-a,-b),(b,-a))[t]
    a+=x
    b+=y
    for v in (q,a,b):
        h^=v&mask
        h=((h<<23|h>>41)*0x9e3779b97f4a7c15)&mask

def stats(s):
    return dict(median=median(s),p95=sorted(s)[(95*len(s)-1)//100])
def summary(prefix):
    logs=sorted(d.glob(prefix+'-*.log'))
    windows=[]
    rows=defaultdict(list)
    runs={}
    for f in logs:
        txt=f.read_text()
        assert f'verified=1048576 hash={h}' in txt
        pre,post=[int(x) for x in re.findall(r'(?:pre|post)_bp=(\d+)',txt)]
        quiet='QUIET_HOST_BLOCKED' not in txt
        assert not quiet or max(pre,post)<=1500
        windows.append(dict(run=f.stem,pre=pre,post=post,quiet=quiet))
        r=defaultdict(list)
        for line in csv.reader(f.with_suffix('.csv').open()):
            n,rep,*ts=map(int,line)
            assert rep==len(r[n]) and len(ts)==4 and min(ts)>0
            r[n].append(ts)
        assert len(r)==(14 if prefix=='long' else 27),len(r)
        for n,ts in r.items():
            assert len(ts)==(40 if prefix=='dense' and n<=24576 else 16)
        runs[f.stem]=r
    assert runs
    num=sum(w['quiet'] for w in windows)
    for w in windows:
        if num and not w['quiet']:continue
        for n,ts in runs[w['run']].items():rows[n].extend(ts)
    table={}
    for n,ts in sorted(rows.items()):
        per=[median([a/b for _,_,a,b in runs[w['run']][n]]) for w in windows if w['quiet'] or not num]
        v=dict(zip(['wide_serial','tree','bounded_serial','blocked'],map(stats,zip(*ts))))
        v.update(samples=len(ts),blocked_wins=sum(a>b for _,_,a,b in ts),
                 blocked_ratio=median(a/b for _,_,a,b in ts),by_process=per,
                 tree_ratio=median(a/b for a,b,_,_ in ts))
        table[n]=v
        if prefix=='dense':print(n,v['bounded_serial']['median'],v['blocked']['median'],round(v['blocked_ratio'],2),v['blocked_wins'],[round(x,2) for x in per])
    return dict(quiet=num,windows=windows,table=table)
short=[int(re.search('pre_bp=(\\d+)',f.read_text())[1]) for pattern in ('race-*.log','retry-*.log') for f in sorted(d.glob(pattern))]
results=dict(qualification='HOLD',input_sha256=hashlib.sha256(data).hexdigest(),hash=h,short_pre_bp=short,long=summary('long'),dense=summary('dense'))
assert len(short)==50 and min(short)>1500
byte_rows=[list(map(int,row)) for row in csv.reader((d/'bytes.csv').open())]
assert byte_rows==[[n,1048576,219957,2,-24497,-53225] for n in (1,7,1024,4093,1048576)]
results.update(status='proposed',timing='QUIET_HOST_BLOCKED',byte_rows=byte_rows,byte_columns=['chunk','bytes','patches','quarter_turn','real','imag'])
(d/'results.json').write_text(json.dumps(results,indent=2))



