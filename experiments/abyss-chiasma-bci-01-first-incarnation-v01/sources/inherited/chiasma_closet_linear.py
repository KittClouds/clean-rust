"""Exploratory GF(3) row-closure inheritance; no native code or source access."""
import itertools as it, random, collections, json
from pathlib import Path
P=3; N=3; X=list(it.product(range(P), repeat=N)); Z=(0,)*N

def dot(a,b):return sum(x*y for x,y in zip(a,b))%P

def add(a,b):return tuple((x+y)%P for x,y in zip(a,b))

def scale(c,a):return tuple(c*x%P for x in a)

def span(rows):
    S={Z}
    for r in rows:S={add(s,scale(c,r)) for s in S for c in range(P)}
    return frozenset(S)

def basis(rows):
    B=[]; S=span(B)
    for r in sorted(rows):
        if r not in S:B.append(r);S=span(B)
    return B

def rowmul(r,A):return tuple(sum(r[i]*A[i][j] for i in range(N))%P for j in range(N))

def closure(rows,As):
    B=basis(rows)
    while True:
        C=basis(B+[rowmul(b,A) for b in B for A in As])
        if len(C)==len(B):return C
        B=C

def image(B,H):return frozenset(tuple(dot(b,x) for b in B) for x in H)

def verdict(H,g):return frozenset(dot(g,x) for x in H)

def exact(H,A,d,r,v):return frozenset(add(tuple(dot(a,x) for a in A),d) for x in H if dot(r,x)==v)

def coeff(B,row):
    for c in it.product(range(P),repeat=len(B)):
        if tuple(sum(c[i]*B[i][j] for i in range(len(B)))%P for j in range(N))==row:return c
    raise AssertionError(row)

rng=random.Random(20261214)
subspaces={span(b) for k in range(N+1) for b in it.combinations(X[1:],k)}
# combinations can omit a nonzero element because X[0] is zero, deliberately.
cells={frozenset(add(x,s) for s in S) for S in subspaces for x in X}|{frozenset()}
rankhist=collections.Counter(); counts=collections.Counter(); named=[]
for trial in range(64):
    k=1+trial%3
    # g and receipt depend on first k coordinates; top k rows of both A preserve that subspace.
    g=tuple(rng.randrange(P) if j<k else 0 for j in range(N))
    if g==Z:g=(1,0,0)
    As=[tuple(tuple(rng.randrange(P) if i>=k or j<k else 0 for j in range(N)) for i in range(N)) for _ in range(2)]
    rs=[tuple(rng.randrange(P) if j<k else 0 for j in range(N)) for _ in range(2)]
    ds=[rng.choice(X) for _ in range(2)]
    B=closure([g]+rs,As);rankhist[len(B)]+=1
    rc=[coeff(B,r) for r in rs];gc=coeff(B,g); Ms=[[coeff(B,rowmul(b,A)) for b in B] for A in As]; bs=[tuple(dot(b,d) for b in B) for d in ds]
    def abstract(Y,a,v):return frozenset(tuple((dot(m,y)+b)%P for m,b in zip(Ms[a],bs[a])) for y in Y if dot(rc[a],y)==v)
    for H in cells:
        Y=image(B,H)
        assert frozenset(dot(gc,y) for y in Y)==verdict(H,g);counts['verdicts']+=1
        for a in range(2):
            for v in range(P):
                assert abstract(Y,a,v)==image(B,exact(H,As[a],ds[a],rs[a],v));counts['transitions']+=1
    # independently check singleton continuation equivalence by BFS on pairs, with explicit receipts.
    for x,y in it.combinations(X,2):
        todo=[(x,y)]; seen=set(todo); distinguishes=False
        for u,w in todo:
            if dot(g,u)!=dot(g,w) or any(dot(r,u)!=dot(r,w) for r in rs):distinguishes=True;break
            for A,d in zip(As,ds):
                nxt=(add(tuple(dot(a,u) for a in A),d),add(tuple(dot(a,w) for a in A),d))
                if nxt not in seen:seen.add(nxt);todo.append(nxt)
        assert distinguishes == (image(B,[x])!=image(B,[y]));counts['singleton_pairs']+=1
result={'seed':20261214,'models':64,'worlds':27,'affine_cells_including_empty':len(cells),'rank_histogram':dict(rankhist),'checks':dict(counts),'limitations':'Structured synthetic linear/affine models, known receipt maps and task; not general nonlinear or real information; same-author exact references; finite cells tested are affine cosets and empty, not all powersets.'}
Path(__file__).with_name('chiasma_closet_linear_results.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
