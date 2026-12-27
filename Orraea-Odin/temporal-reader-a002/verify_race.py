from pathlib import Path
import json,csv,statistics as s
d=Path('C:/orraea-odin-target/temporal-reader-a002')
def rows(name):
    with (d/name).open() as f:
        for row in csv.reader(f):yield tuple(map(int,row))
summary={}
for phase,count in [('original',192),('challenge',48)]:
    observed={r[0:1]+r[2:4]:r[4:8] for r in rows('blind-'+phase+'-2.csv')}
    samples={}; seen=set()
    for i,k,q,op,ov,np,nv,original,bulk,prep,query in rows('bulk-'+phase+'.csv'):
        assert (op,ov,np,nv)==observed[i,k,q]
        seen.add((i,k,q))
        if q or k!=4:continue
        n=[1024,8192,32768,131072][(i//(count//12))%4]
        samples.setdefault(n,[]).append([original,bulk,prep,query])
    assert len(seen)==count*24
    summary[phase]={}
    for n,v in samples.items():
        a,b,p,q=zip(*v)
        summary[phase][n]=dict(n=len(v),old_ns=s.median(a),new_ns=s.median(b),paired_factor=s.median(x/y for x,y,_,_ in v),
            setup_ns=s.median(p),batch_ns=s.median(q),total_ns=s.median(y+j+k for x,y,j,k in v),
            total_qps=round(8e9*len(v)/sum(y+j+k for x,y,j,k in v)))
    print(phase,summary[phase][131072])
g=(d/'gate.bin').read_bytes()
for n,mode,old,new,accepted in rows('gate.csv'):
    a,b=g[:n*2:2],g[1:n*2:2]
    g=g[2*n:]
    assert sum(a[1::2])==old and sum(b[1::2])==new
    assert new==0 and accepted==(mode not in (3,4))
    assert sum(x>0 for x in a[1::2])>=5 or old==0
assert not g
report=json.loads((d/'report.json').read_text())
for phase in report:
    for k in ('1','4','8'):
        values=[report[phase][str(i)][k]['counts'] for i in (1,2,3,4,5)]
        print(phase,k,{x:sum(c[x] for c in values) for x in ['total','correct_before','repaired','blind_remaining','wider_remaining','changed_correct','changed_correct_value','wrong_after']})
(d/'race-report.json').write_text(json.dumps(summary,indent=2))
