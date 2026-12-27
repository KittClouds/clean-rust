"""Labels enter here, after native execution. Compare exact (offset,value) pairs."""
from collections import Counter,defaultdict
from itertools import permutations
from pathlib import Path
import json,csv,statistics as st,hashlib,math,struct
d=Path('C:/orraea-odin-target/temporal-reader-a002')
base=d.parent/'temporal-reader-a001'
def rows(p):
    with p.open() as f:
        for r in csv.reader(f):yield tuple(map(int,r))
def stats(times):
    return dict(n=len(times),median_ns=st.median(times),p95_ns=sorted(times)[math.ceil(.95*len(times))-1],qps=round(len(times)*8e9/sum(times)))
def shapley(mask):
    phi=[0]*5
    for ordering in permutations(range(5)):
        residual=1
        for f in ordering:
            nxt=residual-((mask>>f)&1)
            phi[f]+=abs(residual)-abs(nxt)
            residual=nxt
    return tuple(phi)
phis=list(map(shapley,range(32)))
def valid_credit(mask,phi,code):
    assert phi==phis[mask]
    if code<5:assert mask==1<<code and phi[code]==120
    else:assert mask==0 and code in (5,6)
def load_streams(p):
    manifest=json.loads((p/'population.json').read_text())
    b=(p/'streams.bin').read_bytes()
    data=[]
    for m in manifest:
        s,b=b[:m['size']],b[m['size']:]
        assert hashlib.sha256(s).hexdigest()==m['sha256']
        data.append(s)
    assert not b
    return data
report={}
failure_log=[]
gate=bytearray()
assert (base/'streams.bin').read_bytes()==(d/'streams.bin').read_bytes()
for phase,pop in [('original',base),('challenge',d/'challenge')]:
    data=load_streams(pop)
    truth=list(rows(pop/'answers.csv'))
    assert len(truth)==len(data)*8
    results={}
    for mode in [1,2,3,4,5,10,11]:
        tag=f'{phase}-{mode}'
        historical={}
        if mode<10 and phase=='original':
            for i,arm,k,rep,q,x,y,*_ in rows(base/f'arm{mode}.csv'):
                assert historical.setdefault((i,k,q),(x,y))==(x,y)
        def index(path):
            a=list(rows(path))
            result={(r[0],r[2],r[3]):r for r in a}
            assert len(result)==len(a)==len(data)*24
            return result
        blind=index(d/f'blind-{tag}.csv')
        mon=index(d/f'{tag}.csv')
        items={}
        for k in (1,4,8):
            counts=Counter()
            stream_err=[]
            costs=defaultdict(list)
            for i,stream in enumerate(data):
                pre_err=post_err=0
                for q in range(8):
                    ix=(i,k,q)
                    r=mon[ix]
                    b=blind[ix]
                    assert r[:6]==b[:6] and r[1]==mode
                    old,strict,extra,structural=r[4:6],r[6:8],r[8:10],b[6:8]
                    if historical:assert historical[ix]==old
                    idx,key,off,val=truth[i*8+q]
                    expected=(off,val)
                    assert idx==i and key==stream[-31+4*q] and r[27:29]==expected
                    valid_credit(r[11],r[12:17],r[10])
                    if b[8]==2:assert k==1 and stream[-32+4*q]==80 and b[9]==0
                    else:valid_credit(b[9],b[10:15],b[8])
                    for pos,v in (old,strict,extra,structural):
                        if pos>=0:assert pos<len(stream)-32 and stream[pos:pos+3]==bytes([87,key,v])
                        else:assert v==-1
                    if old==expected:
                        assert old==strict==extra==structural
                    pre_err+=old!=expected
                    post_err+=structural!=expected
                    # Do not credit rank-only injection with a budget-only repair at K=1.
                    widened=blind[i,4,q][6:8] if b[8]==2 else structural
                    if old!=expected and k==4:
                        failure_log.append([phase,mode,i,q,key,*expected,*old,*structural,b[8],b[9]])
                    counts.update(total=1,correct_before=int(old==expected),wrong_before=int(old[0]>=0 and old[1]!=val),lucky_before=int(old[1]==val and old[0]!=off),abstain_before=int(old[0]<0 and off>=0),valid_absence=int(off<0 and old==expected),strict_remaining=int(strict!=expected),blind_remaining=int(structural!=expected),wider_remaining=int(widened!=expected),changed_correct=int(old==expected and structural!=old),changed_correct_value=int(old[1]==val and structural[1]!=val),repaired=int(old!=expected and structural==expected),wrong_after=int(structural[0]>=0 and structural[1]!=val))
                    counts['code_'+str(b[8])]+=1
                    if b[8]==0:counts['nonzero_anchor' if b[16] else 'all_zero_anchor']+=1
                    if old!=expected and b[8]!=2:
                        target={1:0,2:1,3:2,4:2,5:0,10:4,11:3}[mode]
                        counts['family_matches']+=int(b[8]==target)
                    if q==0 and len(stream)==131072:
                        costs['rescan'].append(sum(r[j] for j in [19,20,21,23]))
                        costs['cached'].append(sum(r[j] for j in [19,20,21,22,24]))
                        costs['structural'].append(sum(b[17:21]))
                        costs['direct'].append(r[22]+r[25])
                        costs['slow_check'].append(r[23])
                        costs['fast_check'].append(r[24])
                        costs['blind_fix'].append(b[20])
                        costs['base'].append(b[17]+b[18])
                stream_err.append((pre_err,post_err))
            if k==4:
                for pre,post in stream_err:gate.extend([pre,post])
            items[k]=dict(counts=counts,costs={k:stats(v) for k,v in costs.items()},max_reader_bytes=max(v[21] for v in blind.values()))
        results[mode]=items
        c=items[4]['counts']
        print(phase,mode,dict(c))
    report[phase]=results
(d/'gate.bin').write_bytes(gate)
(d/'report.json').write_text(json.dumps(report,indent=2))
with (d/'failures.csv').open('w',newline='') as f:
    w=csv.writer(f);w.writerow('phase mode stream query key expected_offset expected_value old_offset old_value new_offset new_value code mask'.split());w.writerows(failure_log)

