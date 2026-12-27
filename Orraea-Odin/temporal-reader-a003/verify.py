"""Offline only. Re-derive all predicted responses and policy decisions."""
from pathlib import Path
import hashlib,csv,json,statistics as st
from collections import Counter,defaultdict
from fractions import Fraction
d=Path('C:/orraea-odin-target/temporal-reader-a003')
a=d.parent/'temporal-reader-a002'
MASK=(1<<64)-1
policies=['no_probe','cost_aware','cost_blind','singleton','repair_only']
def grid_for(log,prior,seed):
    slots={}
    writes=[]
    anchors=[0]
    for i in range(0,len(log),4):
        op,k,val,_=log[i:i+4]
        if op==87:
            anchor=anchors[-1]
            writes.append((anchor,k,(i,val)))
            j=(5*anchor+k)%16
            if j not in slots or slots[j][0]!=(anchor,k):slots[j]=((anchor,k),[])
            slots[j][1].append((i,val))
        elif op==43:anchors[-1]+=1
        elif op==45:anchors[-1]-=1
        elif op==91:anchors.append(1+i//4)
        elif op==93:anchors.pop()
        else:raise ValueError(op)
    shuffled=[x[0] for x in writes]
    state=0x17879+len(log)
    for i in reversed(range(1,len(writes))):
        state=(state*6364136223846793005+1)&MASK
        j=((state>>32)*(i+1))>>32
        shuffled[i],shuffled[j]=shuffled[j],shuffled[i]
    by=defaultdict(list)
    mis=defaultdict(list)
    flat=defaultdict(list)
    for (anchor,key,pair),other in zip(writes,shuffled):
        by[anchor,key].append(pair)
        mis[other,key].append(pair)
        flat[key].append(pair)
    def select(seq):
        if not seq:return (-1,-1)
        if not prior:return seq[0]
        return next((x for x in seq[1:] if x[1]!=seq[0][1]),(-1,-1))
    grid=[]
    costs=[]
    state=seed+90137
    for key in range(16):
        state=(state*6364136223846793005+1442695040888963407)&MASK
        costs.append(1<<(state>>62))
        def top(b,reverse=True):
            seq=[]
            for anchor in reversed(anchors):
                ls=b[anchor,key]
                seq.extend(ls[-4:][::-1] if reverse else ls[:4])
            return seq[:4]
        v=[]
        for anchor in reversed(anchors):
            tag,items=slots.get((5*anchor+key)%16,(None,[]))
            if tag==(anchor,key):
                v=items[::-1]
                break
        norm=top(by)
        grid.append([select(norm),select(flat[key][-4:][::-1]),select(v),select(top(mis)),select(top(by,False)),select(norm if key&1 else []),select(norm[:1])])
    return grid,costs

def bitset(hs):return sum(1<<h for h in hs)
def choose(grid,prices,key,hs):
    options=[]
    for i,row in enumerate(grid):
        if i==key:continue
        buckets=Counter(row[h][1] for h in hs)
        gain=len(hs)-max(buckets.values())
        if gain:
            spread=max(buckets)-min(buckets)
            options.append((i,gain,spread,list(buckets.values()).count(1)))
    result=[-1]*4
    if options:
        for j in (1,2):
            result[j]=max(options,key=lambda p:(Fraction(p[1],prices[p[0]] if j==1 else 1),p[2],-p[0]))[0]
        best=max(options,key=lambda p:(p[3],-prices[p[0]],-p[0]))
        if best[3]:result[3]=best[0]
    return result+[result[1] if 0 not in hs else -1]

def load(phase):
    path=a if phase=='original' else a/'challenge'
    labels=d.parent/'temporal-reader-a001' if phase=='original' else path
    manifest=json.loads((labels/'population.json').read_text())
    truth=[tuple(map(int,r)) for r in csv.reader((labels/'answers.csv').open())]
    binary=(path/'streams.bin').read_bytes()
    assert binary==(d/('' if phase=='original' else 'challenge')/'streams.bin').read_bytes()
    historical={}
    for h,mode in enumerate([3,1,2,5,10,11,3]):
        for row in csv.reader((a/f'blind-{phase}-{mode}.csv').open()):
            i,_,k,q,x,y=map(int,row[:6])
            if k==(1 if h==6 else 4):historical[i,q,h]=x,y
    assert len(historical)==len(truth)*7
    perf=defaultdict(list)
    totals=defaultdict(Counter)
    cases=set()
    outcomes={}
    grids=0
    stream=-1
    with (d/(phase+'.csv')).open() as f:
        for line in csv.reader(f):
            row=list(map(int,line[1:]))
            if row[0]!=stream:
                stream=row[0]
                m=manifest[stream]
                data,binary=binary[:m['size']],binary[m['size']:]
                assert hashlib.sha256(data).hexdigest()==m['sha256']
                grid,prices=grid_for(data[:-32],data[-32]==80,stream)
                plan={}
            if line[0]=='G':
                i,key,h,x,y,p=row
                assert grid[key][h]==(x,y) and prices[key]==p,(phase,i,key,h,x,y,grid[key])
                grids+=1
                continue
            if line[0]=='S':
                i,prep,slow,fast,extra=row
                if m['size']==131072:
                    for k,v in zip(['build','exhaustive','fused','classes'],row[1:]):perf[k].append(v)
                continue
            i,q,key,h,j,x,y,mask,pin,obs,calls,cost,kept,pred,code,xx,yy,slow,fast,pr,fix,_=row
            assert (i,q,h,j) not in cases
            cases.add((i,q,h,j))
            idx,key0,px,py=truth[i*8+q]
            assert i==idx and key==key0 and historical[i,q,h]==(x,y)==grid[key][h]
            hs=[g for g in range(7) if grid[key][g]==(x,y)]
            assert mask==bitset(hs)
            if (key,mask) not in plan:plan[key,mask]=choose(grid,prices,key,hs)
            assert pin==plan[key,mask][j]
            if pin<0:
                assert calls==cost==0 and obs==-2
                left=hs
            else:
                assert calls==1 and pin!=key and prices[pin]==cost and grid[pin][h][1]==obs
                left=[g for g in hs if grid[pin][g][1]==obs]
            assert kept==bitset(left) and pred==(h if len(left)==1 else -1)
            initial_good=(x,y)==(px,py)
            final_good=(xx,yy)==(px,py)
            assert (x,y)==(xx,yy) or pred==h
            assert not initial_good or final_good
            assert (xx,yy)==(x,y) or final_good
            assert not (y==py and yy!=py)
            if xx>=0:assert data[xx:xx+3]==bytes([87,key,yy])
            if len(hs)>1 and j==1:
                perf['native_pick'].append(slow);perf['compact_pick'].append(fast)
            outcomes[i,q,h,j]=(xx,yy)
            if j==4:
                assert not calls or 0 not in hs
                assert 0 not in hs or not calls
            groups=['all']
            if len(hs)>1:
                groups+=['ambiguous','correct' if initial_good else 'incorrect','profile_'+str(h),'task_'+str(m['task'])]
            else:groups+=['initially_unique']
            for suffix in groups:
                c=totals[policies[j]+'_'+suffix]
                c.update(n=1,probes=calls,cost=cost,resolved=int(pred>=0),unresolved=int(pred<0),
                    repairs=int(final_good and not initial_good),correct_in=int(initial_good),correct_out=int(final_good),
                    harm=int(initial_good and not final_good),wrong_diagnoses=int(pred>=0 and pred!=h),
                    probe_ns=pr,repair_ns=fix)
    assert len(cases)==len(manifest)*8*7*5 and grids==len(manifest)*112 and not binary
    assert all(outcomes[i,q,h,4]==outcomes[i,q,h,1] for i,q,h,j in cases)
    print(phase,'grids',grids,'trials',len(cases))
    for suffix in ('ambiguous','incorrect','all'):
        for policy in policies:
            k=policy+'_'+suffix
            print(k,*[totals[k][j] for j in ('n','probes','cost','resolved','repairs','harm')])
    result={k:st.median(v) for k,v in perf.items()}
    print(result)
    return dict(trials=len(cases),verified_predictions=grids,counts=totals,median_ns=result)
if __name__=='__main__':
    report={p:load(p) for p in ('original','challenge')}
    (d/'report.json').write_text(json.dumps(report,indent=2))


