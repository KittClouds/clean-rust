from pathlib import Path
import json,csv,statistics as st,math
from collections import defaultdict
d=Path('C:/orraea-odin-target/bolmo_chrono')
N=1<<20
MASK=(1<<64)-1
def feed(h,a,b,q,n):
    for x in (a,b,q,n):
        h=(h^x)&MASK
        h=((h<<23|h>>41)*0x9e3779b97f4a7c15)&MASK
    return h
def rows(path):
    with path.open() as f:yield from csv.reader(f)
raw=list(rows(d/'ref.csv'))
assert raw==list(rows(d/'repeat.csv')) and len(raw)==64
def fixtures():
    seed=2026122631
    ba=bytearray(N)
    for i in range(N):
        seed=(seed*6364136223846793005+1442695040888963407)&MASK
        ba[i]=i if i<256 else seed>>56
    yield ba
    yield (b'ABYSS '+bytes.fromhex('c2b720e6bca2e5ad9720f09fa68a0a'))*(N//21+1)
    yield bytes([0,255])*(N//2)
    yield bytes([65])*N
expected={}
for f,data in enumerate(fixtures()):
    a=b=q=h=g=last=count=0
    cases={int(n):tuple(map(int,(p,r,e))) for k,n,p,r,e in raw if int(k)==f}
    assert len(cases)==16
    for i in range(N):
        v=data[i]
        t=v//64
        a,b=((a,b),(-b,a),(-a,-b),(b,-a))[t]
        a+=v-128
        b+=v%16-8
        q=(q+t)%4
        n=i+1
        h=feed(h,a,b,q,n)
        fire=n-last==16 or n==N or (v-128)*(data[n]-128)<-4096
        if fire:
            g=feed(g,a,b,q,n)
            last=n
            count+=1
        if n in cases:
            p=count+int(not fire)
            z=g if fire else feed(g,a,b,q,n)
            assert cases[n]==(p,h,z),(f,n,cases[n],p,h,z)
            expected[f,n]=[n,p,h,z,feed(0,a,b,q,n)]
checks={x['name']:x for x in json.loads((d/'checks.json').read_text())}
memory={}
kinds=[0,0,1,1,1,1,2,2,1,1,1,0,0,1,0,0,2,2]
for i,kind in enumerate(kinds):
    key='mem'+str(i)
    name,*vals=next(rows(d/(key+'.csv')))
    src,dst,tmp,size,setup,ns,h=map(int,vals)
    assert src==N and h==expected[0,N][2+kind]
    memory[name]=dict(input=src,output_capacity=dst,scratch_capacity=tmp,delivered=size,worker_setup_ns=setup,first_call_ns=ns,peak_ws=checks[key]['peak_ws'],kind=kind)
def stats(times,n):
    med=st.median(times)
    return dict(samples=len(times),p50_ns=med,p95_ns=sorted(times)[math.ceil(len(times)*.95)-1],MiB_s=round(n*1e9/N/med,2))
def summarize(root,arms,reps):
    groups=defaultdict(dict)
    for j in range(3):
        for f,n,r,name,used,ns in rows(root/f'race{j}.csv'):
            f,n,r,used,ns=map(int,(f,n,r,used,ns))
            kind=memory[name]['kind']
            assert used==([n,expected[f,n][1],1][kind]) and ns>0
            groups[f,n,name][j,r]=ns
    assert len(groups)==18*arms
    out=[]
    for (f,n,name),values in sorted(groups.items()):
        assert len(values)==reps*3
        baseline=['raw_all','raw_ends','raw_final'][memory[name]['kind']]
        ref=groups[f,n,baseline]
        out.append(dict(fixture=f,length=n,arm=name,**stats(list(values.values()),n),paired_vs_serial=round(st.median(ref[k]/v for k,v in values.items()),4)))
    return out
report=dict(status='proposed',qualification='HOLD',oracle_cases=64,oracle_mismatches=0,memory=memory,
    diagnostics=summarize(d,18,18),round2=summarize(d/'round2',14,14),pilot=summarize(d/'pilot',9,9))
quiet=defaultdict(dict)
for rep,pre,post,passed,name,ns in rows(d/'quiet.csv'):
    if passed=='true':
        assert max(int(pre),int(post))<=1500
        quiet[name][rep]=int(ns)
report['quiet']={k:stats(list(v.values()),N) for k,v in quiet.items()}
if quiet:
    assert len(quiet)==10 and all(v.keys()==quiet['raw_all'].keys() for v in quiet.values())
    for k,v in quiet.items():
        base=['raw_all','bolmo_materialized','raw_final'][memory[k]['kind']]
        report['quiet'][k]['paired_vs_'+base]=round(st.median(quiet[base][r]/ns for r,ns in v.items()),4)
(d/'report.json').write_text(json.dumps(report,indent=2))
print('oracle 64/64, verified arms',len(memory),'cells',len(report['diagnostics']))
print(report['quiet'])

