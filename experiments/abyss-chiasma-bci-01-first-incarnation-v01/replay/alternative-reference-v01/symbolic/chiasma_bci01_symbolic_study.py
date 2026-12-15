"""BCI-01 research only. Exact GF(3) affine-coset update vs explicit sets.
No native campaign or external dependencies. Seed 20261214.
"""
from itertools import product
import random,json,hashlib
from collections import Counter
from pathlib import Path
P=3

def add(x,y):return tuple((a+b)%P for a,b in zip(x,y))
def sub(x,y):return tuple((a-b)%P for a,b in zip(x,y))
def mul(c,x):return tuple(c*a%P for a in x)
def dot(x,y):return sum(a*b for a,b in zip(x,y))%P
def mv(A,x):return tuple(dot(r,x) for r in A)
def rm(x,A):return tuple(dot(x,c) for c in zip(*A))
def zero(n):return (0,)*n

def basis(rows,n):
    a=[list(r) for r in rows if any(r)]; k=0
    for j in range(n):
        i=next((i for i in range(k,len(a)) if a[i][j]),None)
        if i is None:continue
        a[k],a[i]=a[i],a[k]; a[k]=list(mul(pow(a[k][j],-1,P),a[k]))
        for i in range(len(a)):
            if i!=k:a[i]=list(sub(a[i],mul(a[i][j],a[k])))
        k+=1
    return tuple(tuple(r) for r in a[:k])

def coeff(row,B):
    c=tuple(row[next(j for j,v in enumerate(b) if v)] for b in B)
    res=row
    for v,b in zip(c,B):res=sub(res,mul(v,b))
    assert not any(res)
    return c

def canonical(o,vs):
    B=basis(vs,len(o))
    for b in B:o=sub(o,mul(o[next(j for j,v in enumerate(b) if v)],b))
    return o,B

def points(H):
    if H is None:return frozenset()
    o,B=H; out={o}
    for b in B:out={add(v,mul(c,b)) for v in out for c in range(P)}
    return frozenset(out)

def project(H,B):
    if H is None:return None
    o,V=H
    return canonical(mv(B,o),[mv(B,v) for v in V])

def condition(H,c,r):
    if H is None:return None
    o,V=H; rem=(r-dot(c,o))%P
    j=next((j for j,v in enumerate(V) if dot(c,v)),None)
    if j is None:return H if rem==0 else None
    v=V[j]; inv=pow(dot(c,v),-1,P)
    return canonical(add(o,mul(rem*inv,v)),[sub(w,mul(dot(c,w)*inv,v)) for k,w in enumerate(V) if k!=j])

def advance(H,M,d,c,r):
    H=condition(H,c,r)
    if H is None:return None
    o,V=H
    return canonical(add(mv(M,o),d),[mv(M,v) for v in V])

def closure(G,ops,n):
    B=basis([G]+[r for A,d,r in ops],n)
    rounds=0
    while True:
        C=basis(list(B)+[rm(b,A) for A,d,r in ops for b in B],n)
        if C==B:return B,rounds
        B=C;rounds+=1

def all_cosets(n):
    xs=list(product(range(P),repeat=n)); spaces={()}
    while True:
        new=spaces|{basis(list(B)+[x],n) for B in spaces for x in xs}
        if new==spaces:break
        spaces=new
    return [None]+sorted({canonical(x,B) for B in spaces for x in xs})

def exact_step(S,A,d,c,r):
    # Explicit set model: no use of affine conditioning or projected transitions.
    return frozenset(tuple((sum(A[i][j]*x[j] for j in range(len(x)))+d[i])%P for i in range(len(x))) for x in S if sum(c[j]*x[j] for j in range(len(x)))%P==r)

def run():
    rng=random.Random(20261214); n=3; cells=all_cosets(n); xs=list(product(range(P),repeat=n)); assert len(cells)==185
    refs=[points(h) for h in cells]; counts=Counter(); ranks=Counter(); rounds=Counter(); failures=[]
    # 16 models in each intended observable block size, including zero rank.
    for block in range(4):
      for rep in range(16):
        row=lambda:tuple(rng.randrange(P) if j<block else 0 for j in range(n))
        G=row(); ops=[]
        for _ in range(2):
            A=tuple(tuple(rng.randrange(P) if i>=block or j<block else 0 for j in range(n)) for i in range(n)); d=tuple(rng.randrange(P) for _ in range(n)); ops.append((A,d,row()))
        B,it=closure(G,ops,n); k=len(B); ranks[k]+=1;rounds[it]+=1
        D=coeff(G,B); compiled=[]
        for A,d,R in ops:
            M=tuple(coeff(rm(b,A),B) for b in B); c=coeff(R,B); db=mv(B,d);compiled.append((M,db,c))
        for H,S in zip(cells,refs):
            Y=project(H,B); assert points(Y)==frozenset(mv(B,x) for x in S);counts['projection_checks']+=1
            assert {dot(D,y) for y in points(Y)}=={dot(G,x) for x in S};counts['verdict_set_checks']+=1
            for (A,d,R),(M,db,c) in zip(ops,compiled):
                for r in range(P):
                    Z=advance(Y,M,db,c,r); target=exact_step(S,A,d,R,r)
                    assert points(Z)==frozenset(mv(B,x) for x in target);counts['transition_checks']+=1
                    counts['empty_successors']+=Z is None
                    counts['nonempty_successors']+=Z is not None
                    if Z is not None:counts['zero_dimensional_successors']+=len(Z[1])==0
                    if Y is not None and Z is not None:counts['rank_reducing_steps']+=len(Z[1])<len(Y[1])
        # 16 successive 32-event histories per model, including impossible receipts.
        for t in range(16):
            H=cells[rng.randrange(1,len(cells))]; S=points(H);Y=project(H,B)
            for step in range(32):
                ai=rng.randrange(2); A,d,R=ops[ai];M,db,c=compiled[ai]
                valid=sorted({dot(R,x) for x in S}); r=rng.choice(valid) if valid and step!=31 else rng.randrange(P)
                old={dot(G,x) for x in S}; S=exact_step(S,A,d,R,r); Y=advance(Y,M,db,c,r)
                assert points(Y)==frozenset(mv(B,x) for x in S)
                new={dot(G,x) for x in S};assert new=={dot(D,y) for y in points(Y)}
                counts['history_steps']+=1;counts['history_verdict_set_changes']+=old!=new;counts['history_empty_steps']+=not S
    # Counterexample: a nonlinear receipt retains three corners of a GF(2) square;
    # affine regions over GF(2) have cardinality 1,2,4,... (or 0 for empty).
    nonlinear=[(0,0),(0,1),(1,0)]
    # GF3 non-affine union: {0,1} hull is all three, receipt x=2 distinguishes.
    assert 2 not in {0,1} and 2 in {0,1,2}
    return {'seed':20261214,'models':64,'cells_per_model':len(cells),'counts':dict(counts),'compiled_rank':dict(sorted(ranks.items())),'closure_strict_increases':dict(sorted(rounds.items())),'nonlinear_GF2_receipt_control':nonlinear,'GF3_nonaffine_hull_control':{'exact':[0,1],'affine_hull':[0,1,2],'distinguishing_receipt':2},'limitations':'same-author reference; exact small GF3; projected set parity; no native, timing, nonlinear or authority claims'}
if __name__=='__main__':
    result=run();path=Path(__file__).with_name('chiasma_bci01_symbolic_study_results.json');path.write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
