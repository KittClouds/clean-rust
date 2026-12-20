"""Receipt Calculus III finite reference. Exact deterministic finite maps.
No actual authority, native runtime, or historical action revision. Run without -O.
"""
from collections import Counter, defaultdict
from random import Random
from pathlib import Path
import json
N=16; R=8; SEED=20261220

def compose(a,b):
    # a then b; adjacent epochs, same contract, disjoint receipt identities
    assert a[0]==b[0] and a[2]==b[1] and not (a[4].keys() & b[4].keys())
    f,g=a[3],b[3]
    return (a[0],a[1],b[2],tuple(g[x] for x in f),a[4]|{r:frozenset(z for z,x in enumerate(f) if x in e) for r,e in b[4].items()})

def atom(k,t,f,p):return (k,t,t+1,tuple(f),{t:frozenset(z for z,x in enumerate(f) if not p[x])})
def ident(k,t):return(k,t,t,tuple(range(N)),{})
def fold(k,atoms,i,j):
    a=ident(k,i)
    for b in atoms[i:j]:a=compose(a,b)
    return a

def raw(maps,preds,i,j,z):
    mask=0
    for t in range(i,j):
        z=maps[t][z]
        if not preds[t][z]:mask|=1<<t
    return z,mask

def masks(packet):
    return [(y,sum(1<<r for r,e in packet[4].items() if z in e)) for z,y in enumerate(packet[3])]

def minimize(rows):
    g=defaultdict(set)
    for y,b in rows:g[y].add(b)
    return {y:tuple(sorted(b for b in bs if not any(c!=b and c&b==c for c in bs))) for y,bs in g.items()}

def check_min(rawrows,body):
    # independent checker: real representatives, no comparable retained masks, every original covered
    try:
        if set(body)!={y for y,b in rawrows}:return False
        for y,bs in body.items():
            if not bs or len(set(bs))!=len(bs):return False
            if any((y,b) not in rawrows for b in bs):return False
            if any(a!=b and a&b==a for a in bs for b in bs):return False
        return all(any(c&b==c for c in body[y]) for y,b in rawrows)
    except (KeyError,TypeError):return False

def read(body,A):return {y for y,bs in body.items() if any(b&A==0 for b in bs)}
def advance(body,f,p,r):return minimize((f[y],b|(0 if p[f[y]] else 1<<r)) for y,bs in body.items() for b in bs)

def run():
    rng=Random(SEED); c=Counter(); example=None
    for k in range(64):
        maps=[];preds=[]
        for t in range(R):
            f=list(range(N));rng.shuffle(f)
            if k%4==0 and t in (2,5):f=[x%4 for x in f]
            if k%4==1 and t in (3,6):f=[x%8 for x in f]
            maps.append(f);preds.append([rng.random()<.7 for _ in range(N)])
        atoms=[atom(k,t,f,p) for t,(f,p) in enumerate(zip(maps,preds))]
        for _ in range(64):
            i,j,l,h=sorted(rng.randrange(R+1) for _ in range(4))
            a,b,d=fold(k,atoms,i,j),fold(k,atoms,j,l),fold(k,atoms,l,h)
            x=compose(compose(a,b),d);y=compose(a,compose(b,d));assert x==y
            assert masks(x)==[raw(maps,preds,i,h,z) for z in range(N)]
            c['composition_cases']+=1;c['composition_anchor_checks']+=N
        # all adjacent operation pairs, order can affect maps, predicate history, or both
        for t in range(R-1):
            f,g=maps[t:t+2];p,q=preds[t:t+2]
            xy=[(g[f[z]],p[f[z]],q[g[f[z]]]) for z in range(N)]
            yx=[(f[g[z]],p[f[g[z]]],q[g[z]]) for z in range(N)]
            c['ordering_pairs']+=1;c['map_order_diff']+=any(a[0]!=b[0] for a,b in zip(xy,yx));c['receipt_order_diff']+=any(a[1:]!=b[1:] for a,b in zip(xy,yx))
        body={z:(0,) for z in range(N)}
        for t in range(R):
            body=advance(body,maps[t],preds[t],t)
            rr=[raw(maps,preds,0,t+1,z) for z in range(N)]
            assert check_min(rr,body)
            for A in range(1<<(t+1)):
                assert read(body,A)=={y for y,b in rr if b&A==0}
                c['context_image_checks']+=1
            c['anchor_records']+=N;c['antichain_records']+=sum(map(len,body.values()));c['rebases']+=1
            c['strict_reductions']+=sum(map(len,body.values()))<N
            c['merged_fiber_steps']+=len(body)<N
            for y,bs in body.items():
                # An omission of any unique minimal term is detectable at complement context.
                for b in bs:
                    bad=dict(body);bad[y]=tuple(a for a in bs if a!=b)
                    A=((1<<(t+1))-1)^b
                    assert y in read(body,A) and y not in read(bad,A)
                    assert not check_min(rr,bad);c['omitted_minimal_term_rejected']+=1
                if example is None and len(bs)>1:example={'model':k,'epoch':t+1,'world':y,'minimal_masks':bs,'raw_masks':[b for x,b in rr if x==y]}
        # explicit mismatch in boundary or identity
        for bad in [ident(k+1,R),ident(k,R-1)]:
            try:compose(fold(k,atoms,0,R),bad)
            except AssertionError:c['bad_composition_rejected']+=1
            else:raise AssertionError('bad composition admitted')
    # cancellation: involution twice; intermediate receipt distinguishes original worlds.
    f=[1,0]+list(range(2,N));p=[True,False]+[True]*(N-2);q=[True]*N
    pkt=compose(atom(0,0,f,p),atom(0,1,f,q));assert pkt[3]==tuple(range(N)) and pkt[4][0]=={0}
    # Same merged world, two incomparable masks: both necessary under arbitrary contexts.
    b=minimize([(0,1),(0,2),(0,3)]);assert b=={0:(1,2)} and read(b,1)=={0} and read(b,2)=={0} and not read(b,3)
    return {'seed':SEED,'counts':dict(c),'named_incomparable_fiber':example,'controls':{'net_identity_with_nonempty_evidence':True,'incomparable_fiber':True},'limits':'fixed historical maps, immutable receipt identities, current-world image equality only, arbitrary historical receipt applicability; future operations and observations factor through current state. No ancestral identity tasks, history revision, native performance, or real authority. Assertion-enabled same-author reference.'}
if __name__=='__main__':
    r=run();Path(__file__).with_name('chiasma_bci02_receipt_algebra_results.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2))
