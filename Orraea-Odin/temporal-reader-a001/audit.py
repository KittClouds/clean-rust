import csv,json,hashlib,statistics as st, math
from pathlib import Path
from collections import Counter,defaultdict
d=Path('C:/orraea-odin-target/temporal-reader-a001')
def load(name):
    with (d/name).open() as f:
        for row in csv.reader(f):yield tuple(map(int,row))
truth=list(load('answers.csv'))
pop=json.loads((d/'population.json').read_text())
b=(d/'streams.bin').read_bytes()
assert len(truth)==1536
data=[]
for i,item in enumerate(pop):
    size=item['size']
    stream,b=b[:size],b[size:]
    assert hashlib.sha256(stream).hexdigest()==item['sha256']
    for q in range(8):
        idx,key,p,v=truth[i*8+q]
        assert idx==i and key==stream[size-31+4*q]
        if p>=0:assert stream[p:p+3]==bytes([87,key,v])
    data.append(stream)
assert not b
usage={x['name']:x for x in json.loads((d/'usage.json').read_text())}
usage.update({x['name']:x for x in json.loads((d/'fixed-usage.json').read_text())})
names=['A0','A1','A2','A3','A4','shuffle','postings','direct','packed','guarded','fixed4','fixed8']
report={}
a3={}
for arm,name in enumerate(names):
    prefix=name if arm>=10 else f'arm{arm}'
    path=d/f'{prefix}.csv'
    assert path.exists()
    counts={}
    score=defaultdict(Counter)
    metric=defaultdict(list)
    results={}
    for i,which,k,rep,q,pos,v,seen,read,build,elapsed,cap,used,count in load(path.name):
        assert which==({10:4,11:8}.get(arm,arm))
        assert counts.setdefault(i,count)==count
        _,key,p,y=truth[8*i+q]
        if pos>=0:
            assert pos<len(data[i])-32 and data[i][pos:pos+3]==bytes([87,key,v])
        else:assert v==-1
        entry=(i,k,q)
        assert results.setdefault(entry,(pos,v))==(pos,v)
        if arm==3:a3[entry]=pos,v
        if arm in (4,6,8,10,11):assert a3[entry]==(pos,v)
        if arm in (0,7):assert (pos,v)==(p,y),(entry,p,y,pos,v)
        if rep==0:
            for task in [i//64,3]:
                x=score[task,k]
                x.update(total=1,answerable=int(p>=0),answers=int(v==y and p>=0),witness=int(pos==p and p>=0),absent=int(p<0 and pos<0),abstain=int(p>=0 and pos<0),wrong=int(pos>=0 and v!=y),lucky=int(v==y and pos!=p))
        if q==0:metric[pop[i]['size'],k].append((build,elapsed,cap,used,count))
    assert len(results)==4608
    if arm<8:
        for row in load(f'round1/arm{arm}.csv'):
            assert results[row[0],row[2],row[4]]==row[5:7]
    if arm in (4,8,10,11):
        for i,stream in enumerate(data):
            prev=None
            blocks=run=0
            for j in range(0,len(stream)-32,4):
                if stream[j]!=87:
                    prev=None
                    continue
                v=stream[j+1]-8
                if prev is None or run==16 or arm<10 and prev*v+16<0:
                    blocks+=1
                    run=0
                prev=v
                run+=1
            assert blocks==counts[i]

    print(name,[(score[t,4]['answers'],score[t,4]['witness'],score[t,4]['wrong'],score[t,4]['abstain']) for t in range(4)])
    perf={}
    for (size,k),samples in metric.items():
        assert len(samples)==144
        bs,qs,cs,us,ns=zip(*samples)
        totals=[b+q for b,q in zip(bs,qs)]
        perf[f'{size}_{k}']=dict(build_ns=st.median(bs),batch8_ns=st.median(qs),warm_qps=round(8e9*len(qs)/sum(qs)),end_qps=round(8e9*len(qs)/sum(totals)),end_p50_ns=st.median(totals),end_p95_ns=sorted(totals)[math.ceil(.95*len(totals))-1],capacity=st.median(cs),live=st.median(us),entries=st.median(ns))
    print(perf['131072_4'])
    report[name]=dict(score={f'{t}_{k}':dict(s) for (t,k),s in score.items()},performance=perf,usage=usage.get(prefix),host=(d/f'{prefix}.log').read_text())
(d/'report.json').write_text(json.dumps(report,indent=2))


