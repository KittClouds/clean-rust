import itertools as it, json, random, math
from collections import Counter
from pathlib import Path
rng=random.Random(20261212)
# Exact binary subspace lattice, masks encode GF(2) vectors.
def span(rows):
    s={0}
    for a in rows:s|={x^a for x in s}
    return frozenset(s)
def spaces(n):
    S={frozenset([0])}; todo=list(S)
    for s in todo:
        for a in range(1,1<<n):
            if a not in s:
                t=span([*s,a])
                if t not in S:S.add(t);todo.append(t)
    return sorted(S,key=lambda s:(len(s),tuple(sorted(s))))
def basis(s):
    b=[];u=span(b)
    for a in sorted(s):
        if a not in u:b.append(a);u=span(b)
    return b
def dot(a,x):return (a&x).bit_count()%2
def decode_coeff(b,t):
    for mask in range(1<<len(b)):
        a=0
        for j,v in enumerate(b):
            if mask>>j&1:a^=v
        if a==t:return mask
    raise AssertionError('not spanned')
def index_test(n):
    ss=spaces(n); edges=[(i,j) for i in range(n) for j in range(n) if i!=j]
    hist=Counter();strict=checks=0;examples={};sumopt= sumcoord=0
    for g in range(1<<len(edges)):
        side=[[] for _ in range(n)]
        for k,(i,j) in enumerate(edges):
            if g>>k&1:side[i].append(1<<j)
        # one wanted coordinate each, known other coordinates. Sufficient iff t_i in W+S_i.
        allowed=[{(1<<i)^a for a in span(side[i])} for i in range(n)]
        W=next(w for w in ss if all(w&a for a in allowed)); b=basis(W);r=len(b)
        # Independent fitting-row enumeration: choose one vector in each affine set, minimize rank.
        # n=4 max 8^4 choices, total over all graphs 3^(12)=531441.
        opt2=min(len(span(rows)).bit_length()-1 for rows in it.product(*allowed))
        assert r==opt2
        # All worlds and receiver decoder parity, including local side information.
        for i in range(n):
            c=decode_coeff(b+side[i],1<<i)
            for x in range(1<<n):
                y=sum(dot(a,x)<<j for j,a in enumerate(b+side[i]));assert dot(c,y)==dot(1<<i,x);checks+=1
        hist[r]+=1;sumopt+=r;sumcoord+=n;strict+=r<n
        if r not in examples:examples[r]={'edges':[list(e) for k,e in enumerate(edges) if g>>k&1],'broadcast_basis':b}
    return dict(n=n,graphs=1<<len(edges),subspaces=len(ss),optimal_histogram=dict(hist),strict_savings=strict,all_world_receiver_checks=checks,sum_optimal_symbols=sumopt,sum_coordinate_symbols=sumcoord,examples=examples)
# Constructed shared row dictionary. Exact integer operations, cost model counts nonzero multiply-add terms.
def matvec(A,x):return [sum(a*b for a,b in zip(row,x)) for row in A]
def nnz(A):return sum(a!=0 for row in A for a in row)
def make_case(kind,d=64,m=32,r=8):
    if kind=='dense_shared':
        B=[[rng.choice([-2,-1,1,2]) for _ in range(d)] for _ in range(r)]
        C=[[rng.randint(-2,2) for _ in range(r)] for _ in range(m)]
    elif kind=='sparse_shared':
        B=[[0]*d for _ in range(r)]
        for i in range(r):
            for j in rng.sample(range(d),4):B[i][j]=rng.choice([-1,1])
        C=[[0]*r for _ in range(m)]
        for i in range(m):
            for j in rng.sample(range(r),2):C[i][j]=rng.choice([-1,1])
    elif kind=='cancellation':
        base=[rng.choice([-1,1]) for _ in range(d)]; B=[base[:]]
        for i in range(1,r):
            row=base[:];row[i]+=1;B.append(row)
        C=[[0]*r for _ in range(m)]
        for i in range(m):C[i][0]=-1;C[i][1+i%(r-1)]=1
    else:
        B=[[int(i==j) for j in range(d)] for i in range(d)]
        C=[[rng.choice([-1,1]) for _ in range(d)] for _ in range(m)]
    T=[[sum(c*b[j] for c,b in zip(row,B)) for j in range(d)] for row in C]
    return B,C,T

def factor_test():
    out={}
    for kind in ['dense_shared','sparse_shared','cancellation','full_dimension']:
        records=[]
        for z in range(64):
            B,C,T=make_case(kind);cost0=nnz(T);cost1=nnz(B)+nnz(C)
            # Setup proxy for a pre-known factorization vs materializing direct matrix, reported separately.
            for _ in range(16):
                x=[rng.randint(-16,16) for _ in range(64)];assert matvec(T,x)==matvec(C,matvec(B,x))
            records.append([cost0,cost1,len(B),nnz(T),nnz(B)+nnz(C)])
        out[kind]={'fixtures':64,'exact_queries':1024,'direct_terms_mean':sum(t[0] for t in records)/64,'factored_terms_mean':sum(t[1] for t in records)/64,'factor_wins':sum(t[1]<t[0] for t in records),'factor_loses':sum(t[1]>t[0] for t in records),'factor_ties':sum(t[1]==t[0] for t in records),'basis_rows':records[0][2]}
    return out
# Certified shared uncertainty: actual joint image vs independent intervals in finite GF2 worlds.
def uncertainty_test():
    n=5;checks=0;cancel=0;independent_wrong=0
    for _ in range(256):
        Q=[rng.randrange(1,1<<n) for _ in range(2)]
        C=[rng.randrange(1,4) for _ in range(4)]
        rows=[(Q[0] if c&1 else 0)^(Q[1] if c&2 else 0) for c in C]
        for t in range(1,16):
            comb=0
            for i,a in enumerate(rows):
                if t>>i&1:comb^=a
            actual={sum(dot(a,x) for i,a in enumerate(rows) if t>>i&1)%2 for x in range(1<<n)}
            assert actual==({0} if comb==0 else {0,1});checks+=1
            if comb==0 and any(a for i,a in enumerate(rows) if t>>i&1):cancel+=1
        # A shared cancellation cannot be assumed when distinct residuals happen to have equal marginals.
    return {'fixtures':256,'target_checks':checks,'nontrivial_exact_cancellations':cancel,'counterexample':{'shared':'e1=e2=z -> xor 0','independent':'e1=z1,e2=z2 -> xor may be 1'}}
res={'index_coding':[index_test(3),index_test(4)],'factor_cost':factor_test(),'shared_residual':uncertainty_test(),'limitations':'Synthetic exact arithmetic; factorization supplied, no discovery cost or wall-clock claims; broadcasts count field symbols only, not permission/transport cost; no manuscript proof reproduction.'}
p=Path(__file__).with_name('abyss_common_body_pass_i_results.json');p.write_text(json.dumps(res,indent=2)+'\n');print(json.dumps(res,indent=2))
# Finite nonlinear side information and task demands. Exact zero-error broadcast by coloring confusable worlds.
def color(adj):
    n=len(adj); order=sorted(range(n),key=lambda v:-len(adj[v]))
    for k in range(1,n+1):
        c=[-1]*n
        def visit(j,used):
            if j==n:return True
            v=order[j]
            for a in range(min(k,used+1)):
                if all(c[w]!=a for w in adj[v]):
                    c[v]=a
                    if visit(j+1,max(used,a+1)):return True
                    c[v]=-1
            return False
        if visit(0,0):return k,c

def nonlinear():
    S=spaces(3);counts=Counter();example=None;checks=0
    for _ in range(256):
        obs=[[rng.randrange(3) for x in range(8)] for i in range(3)]
        target=[[dot(1<<i,x) for x in range(8)] for i in range(3)]
        adj=[set() for x in range(8)]
        for x,y in it.combinations(range(8),2):
            if any(o[x]==o[y] and t[x]!=t[y] for o,t in zip(obs,target)):adj[x].add(y);adj[y].add(x)
        k,c=color(adj)
        # Exhaustive linear broadcast subspaces, independent receiver cell tests.
        for W in S:
            b=basis(W);keys=[tuple(dot(a,x) for a in b) for x in range(8)]
            if all(len({t[x] for x in range(8) if (o[x],keys[x])==q})==1 for o,t in zip(obs,target) for q in {(o[x],keys[x]) for x in range(8)}):break
        lin=len(b);nonlin=(k-1).bit_length();assert nonlin<=lin
        for o,t in zip(obs,target):
            d={}
            for x in range(8):
                key=(o[x],c[x]);assert key not in d or d[key]==t[x];d[key]=t[x];checks+=1
        counts[(k,lin)]+=1
        if nonlin<lin and example is None:example={'obs':obs,'targets':target,'colors':c,'chromatic':k,'linear_bits':lin}
    return {'fixtures':256,'receiver_checks':checks,'histogram':[{'colors':k,'linear_bits':l,'count':v} for (k,l),v in sorted(counts.items())],'strict_fixed_width_nonlinear_savings':sum(v for (k,l),v in counts.items() if (k-1).bit_length()<l),'example':example}
res['nonlinear_broadcast']=nonlinear();p.write_text(json.dumps(res,indent=2)+'\n');print(json.dumps(res['nonlinear_broadcast'],indent=2))
