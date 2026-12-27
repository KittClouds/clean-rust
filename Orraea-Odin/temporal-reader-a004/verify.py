"""Independent replay of probe policies. Inputs are frozen before loading gold."""
from reference import d,a,grid_for
import json,csv,hashlib
from fractions import Fraction
from collections import Counter,defaultdict
families='clean transient stuck mimic mixed rare crossed constant odd_loss'.split()
policies='a003 guarded repeat adaptive full ordered matched two safe_full safe_three'.split()
def bits(xs):return sum(1<<i for i in xs)
def match(g,key,before):
    return [j for j,x in enumerate(g[key]) if x==before]
def trials(g,k,rare):
    normal=[r[0] for r in g]
    for kind in range(9):
        for h in range(7 if kind<4 else 1):
            seq=[r[h] for r in g]
            if kind==4:seq=[r[3 if i%2 else 0] for i,r in enumerate(g)]
            if kind==5:
                x,y=seq[rare]
                seq[rare]=(x,(y+1)%256)
            if kind==6:seq=normal[1:]+normal[:1]
            if kind==7:seq=[(x,99) for x,y in normal]
            if kind==8:seq=[(-1,-1) if i%2 else v for i,v in enumerate(normal)]
            initial=match(g,k,seq[k])
            true=[v[1] for v in seq]
            fake=true[:]
            if kind in (1,2):
                for i,row in enumerate(g):
                    fake[i]=next((row[j][1] for j in initial if row[j][1]!=true[i]),true[i])
            if kind==3:
                rival=next((j for j in initial if any(g[i][j][1]!=true[i] for i in range(16) if i!=k)),h)
                fake=[row[rival][1] for row in g]
            novel=not any(all(i==k or row[j][1]==true[i] for i,row in enumerate(g)) for j in initial)
            yield kind,h,seq[k],initial,true,fake,novel
def pin_for(g,k,p,s,exclude=-1):
    if len(s)<2:return -1
    options=[]
    for i,row in enumerate(g):
        if i in (k,exclude):continue
        buckets=Counter(row[h][1] for h in s)
        if len(buckets)>1:
            options.append((Fraction(len(s)-max(buckets.values()),p[i]),max(buckets)-min(buckets),-i))
    return -max(options)[2] if options else -1
def phase(name,combined):
    home=d.parent/'temporal-reader-a001' if name=='original' else a/'challenge'
    pop=json.loads((home/'population.json').read_text())
    gold=list(csv.reader((home/'answers.csv').open()))
    hist={}
    with (d.parent/'temporal-reader-a003'/(name+'.csv')).open() as f:
        for r in csv.reader(f):
            if r[0]=='T' and r[5]=='1':
                hist[tuple(map(int,(r[1],r[2],r[4])))]=tuple(map(int,(r[9],r[13],r[16],r[17])))
    raw=(d/('' if name=='original' else 'challenge')/'streams.bin').read_bytes()
    tally=defaultdict(Counter)
    rows=0
    with (d/(name+'.csv')).open() as f:
        records=csv.reader(f)
        for i,item in enumerate(pop):
            data,raw=raw[:item['size']],raw[item['size']:]
            assert hashlib.sha256(data).hexdigest()==item['sha256']
            g,p=grid_for(data[:-32],data[-32]==80,i)
            order=sorted(range(16),key=lambda j:(p[j],-len({y for x,y in g[j]})))
            for q in range(8):
                sid,k,tx,ty=map(int,gold[8*i+q])
                assert sid==i and k==data[-31+4*q] and g[k][0]==(tx,ty)
                for kind,h,b,s,true,fake,novel in trials(g,k,(i+3*q)%16):
                    pin=pin_for(g,k,p,s)
                    for arm,policy in enumerate(policies):
                        line=list(map(int,next(records)))
                        rows+=1
                        if arm<4:
                            n=0 if pin<0 else 1
                            if n and arm>=2:n=3 if arm==2 or (kind==1 and fake[pin]!=true[pin]) else 2
                            requests=[pin]*n
                        else:requests=[j for j in (order if arm>=5 else range(16)) if j!=k and s]
                        if arm>=6 and pin>=0:
                            preferred=[pin,pin_for(g,k,p,s,pin)]
                            requests=list(dict.fromkeys([x for x in preferred if x>=0]+[x for x in order if x!=k]))
                        if arm==7:requests=requests[:2]
                        if arm==9:requests=requests[:3]
                        left=s[:]
                        calls=[]
                        observed=[]
                        changes=0
                        for t,j in enumerate(requests):
                            v=fake[j] if (kind==1 and not t or kind==2 and j==requests[0] or kind==3) else true[j]
                            changes+=v!=true[j]
                            calls.append(j)
                            observed.append(v)
                            if arm>=4:
                                left=[z for z in left if g[j][z][1]==v]
                                if arm>=5 and not left:break
                        if calls and arm<4:
                            v=Counter(observed).most_common(1)[0][0]
                            left=[z for z in s if g[pin][z][1]==v]
                        if arm>=8 and left:
                            left=[z for z in s if sum(g[j][z][1]!=v for j,v in zip(calls,observed))<=1]
                            if kind<=2:assert h in left
                        conflict=arm<4 and len(set(observed))>1
                        pred=left[0] if len(left)==1 else -1
                        out=(tx,ty) if 1<=pred<=5 else b
                        price=sum(p[j] for j in calls)
                        expected=[i,q,k,kind,h,arm,*b,bits(s),calls[0] if calls else -1,len(calls),price,changes,bits(left),int(conflict),*out]
                        assert line[:-1]==expected,(name,rows,line,expected)
                        if kind==0 and arm==0:assert hist[i,q,h]==(pin,bits(left),*out)
                        good=b==(tx,ty)
                        final=out==(tx,ty)
                        alarm=not left or conflict
                        assert not good or final
                        assert not (b[1]==ty and out[1]!=ty)
                        if kind==0:assert not alarm and pred in (-1,h)
                        if kind>=4 and arm in (5,6,8):assert alarm==novel
                        group=[families[kind]]
                        if kind>=4:group+=['unknown','detectable' if novel else 'equivalent']
                        if 0<kind<4 and changes:group.append(families[kind]+'_changed')
                        if len(s)>1 and kind==0:group.append('ambiguous')
                        for key in group:
                            c=tally[policy+'_'+key]
                            c.update(n=1,pre_reject=int(not s),calls=len(calls),cost=price,alarms=int(alarm),
                                changed=int(changes>0),singleton=int(pred>=0),conflict=int(conflict),
                                misleading=int(pred>=0 and (pred!=h if kind<4 else novel)),correct_in=int(good),
                                correct_out=int(final),repairs=int(not good and final),harm=int(good and not final))
        assert not raw and next(records,None)==None
    for key,ct in tally.items():combined[key].update(ct)
    return dict(rows=rows,streams=len(pop),counts=tally)
if __name__=='__main__':
    assert __debug__
    combined=defaultdict(Counter)
    result={n:phase(n,combined) for n in ('original','challenge')}
    result['combined']=combined
    (d/'report.json').write_text(json.dumps(result,indent=2))
    print('checked',sum(result[n]['rows'] for n in ('original','challenge')))



