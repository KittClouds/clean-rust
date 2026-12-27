"""Independent evaluator: observed rows cross the ABI, not generation indices."""
import ctypes as c, random, itertools as it, hashlib, json, sys
from pathlib import Path
from collections import Counter
from functools import lru_cache

root=Path(__file__).resolve().parent
target=Path('C:/orraea-odin-target/pentad-dendraclave-a002')
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
lib=c.CDLL(str(target/'tree.dll'))
I=c.c_int32
P=c.POINTER(I)
for name,args in dict(fit=[I]*5+[P]*4,court=[I,I]+[P]*4,footprint=[],
                      observe=[c.c_void_p,I,I],commit_frame=[c.c_void_p,I],
                      inspect=[c.c_void_p,P],compose=[P]*3+[I],fiber=[P,I,I,P],archive=[P]*4).items():
    f=getattr(lib,name)
    f.argtypes=args
    f.restype=I
def arr(v):return (I*len(v))(*v)
ID,EQ,UD,REF,LIMIT=range(5)
def frame(d,quad=False):
    base=[1<<j for j in range(d)]
    return [0]+base+([a+b for a,b in it.combinations(base,2)] if quad else [])
def random_law(r,d,quad=False):
    terms=frame(d,quad)
    coeff=[r.randrange(1<<d) for _ in terms]
    def evaluate(x):
        y=0
        for m,v in zip(terms,coeff):
            if m&x==m:y^=v
        return y
    return evaluate
def fit(d,x,y,q,quad=False,bij=False):
    out=(I*258)()
    s=lib.fit(d,quad,bij,len(x),len(q),arr(x),arr(y),arr(q),out)
    return s,out[0],out[1],tuple(out[2:2+len(q)])
def learn(table):
    x=frame(4)
    s,r,w,p=fit(4,x,[table[i] for i in x],range(16))
    assert s==ID and r==5 and p==table
    return p,w
def cold(r):
    for d,q in [(16,False),(8,True)]:
        f=random_law(r,d,q)
        x=frame(d,q)
        r.shuffle(x)
        y=list(map(f,x))
        checks=list(range(256)) if q else [r.randrange(65536) for _ in range(256)]
        s,rank,w,p=fit(d,x,y,checks,q)
        assert s==ID and rank==len(x) and p==tuple(map(f,checks))
        a=fit(d,x[:-1],y[:-1],x,q)
        assert a[0]==UD and a[3][-1]==-1
        assert fit(d,x+x[:1],y+[y[0]^1],[],q)[0]==REF

# In dimension two, enumerate independent class completions then join, unlike
# native pair-first feasibility. Equal labels mean persistence; unequal are free.
perms=list(it.permutations(range(4)))
def code(p):return sum(v<<(2*i) for i,v in enumerate(p))
@lru_cache(None)
def completions(rows):return tuple(p for p in perms if all(p[x]==y for x,y in rows))
def truth(events):
    labels=sorted({s for x,y,s in events})
    families=set()
    forced=[0]*32
    for tail in it.product(range(2),repeat=len(labels)-1):
        if not any(tail):continue
        a=dict(zip(labels,(0,)+tail))
        parts=[completions(tuple(sorted((x,y) for x,y,s in events if a[s]==i))) for i in range(2)]
        for p,q in it.product(*parts):
            if p==q:continue
            families.add(tuple(sorted([p,q],key=code)))
            for s in labels:
                for x,v in enumerate((p,q)[a[s]]):forced[4*s+x]|=1<<v
    sig={tuple(tuple(sorted(v)) for v in zip(p,q)) for p,q in families}
    verdict=REF if not families else ID if len(families)==1 else EQ if len(sig)==1 else UD
    return verdict,{code(p)+256*code(q) for p,q in families},forced
def solve(events,budget=276):
    out=(I*310)(*([-1]*310))
    s=lib.court(len(events),budget,*map(arr,zip(*events)),out)
    if budget<276:
        assert s==LIMIT and not any(out)
        return
    result=(s,set(out[34:34+out[0]]),out[2:34])
    assert out[1]==276 and result==truth(events),(events,result,truth(events))
    return result
def d02():
    a=((0,1,2,3),(2,3,0,1))
    b=((0,3,2,1),(2,1,0,3))
    unlinked=[(x,y,2*x+i) for x in range(4) for i,y in enumerate(sorted(p[x] for p in a))]
    assert unlinked==[(x,y,2*x+i) for x in range(4) for i,y in enumerate(sorted(p[x] for p in b))]
    cases={'twins':unlinked,'deficient':[(x,a[i][x],s) for i,s in enumerate([5,3]) for x in [0,2,0,2]],
           'frames':[(x,a[i][x],s) for i,s in enumerate([5,3]) for x in range(4)]}
    for name,f in [('sepA',a),('sepB',b)]:
        # Only the selected two events share a session.
        cases[name]=[(x,y,0 if x<2 and y==f[0][x] else s) for x,y,s in unlinked]
    cases['distinct_forced']=[(x,x,3) for x in range(4)]+[(0,0,6),(1,1,6)]
    cases['duplicate_refusal']=[(x,x,s) for x in range(4) for s in (3,6)]
    cases['collision']=[(x,p[x],s) for s,p in [(1,a[0]),(4,b[0])] for x in (0,1,2)]+[(0,0,7)]
    results={}
    for name,rows in cases.items():
        s,f,u=solve(rows)
        solve(rows,275)
        results[name]=[s,sorted(f),u]
    assert [v[0] for v in results.values()]==[EQ,UD,ID,ID,ID,ID,REF,ID]
    assert results['sepA'][1]!=results['sepB'][1]
    assert results['distinct_forced'][2][26].bit_count()==1
    return results
def linked(r):
    # Session numbers are sampled before choosing the maps. No hidden ID in ABI.
    labels=r.sample(range(8),2)
    p,q=r.sample(perms,2)
    rows=[(x,f[x],s) for s,f in zip(labels,[p,q]) for x in [0,1,2]]
    r.shuffle(rows)
    s,f,u=solve(rows)
    assert s==ID
    # Privileged baseline lives here only. Relabel the latent dictionary, preserving behavior.
    for order in [(p,q),(q,p)]:
        assignment=[order.index(g) for g in [p,q]]
        control=[completions(tuple((x,y) for x,y,l in rows if assignment[labels.index(l)]==i)) for i in range(2)]
        assert all(len(t)==1 for t in control) and {t[0] for t in control}=={p,q}
        replay=[(x,order[assignment[labels.index(l)]][x],l) for x,y,l in rows]
        assert replay==rows and solve(replay)==(s,f,u)
    # New public names and reversed order: same unordered grammar.
    assert solve([(x,y,7-l) for x,y,l in reversed(rows)])[1]==f
    blind=[(x,y,i) for i,(x,y,l) in enumerate(sorted(rows))]
    return solve(blind)[0]
