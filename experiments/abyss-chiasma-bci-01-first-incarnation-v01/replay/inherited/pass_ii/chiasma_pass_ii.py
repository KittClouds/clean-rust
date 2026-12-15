from pathlib import Path
from collections import defaultdict, deque, Counter
from itertools import product
import random,json

def analyze(n,ops,g):
    N=1<<n; masks=range(N); sigma=[(a,r) for a in range(len(ops)) for r in (0,1)]
    def post(h,a,r):
        z=0
        for x,(t,s) in enumerate(ops[a]):
            if h>>x&1 and s==r:z|=1<<t
        return z
    T=[tuple(post(h,a,r) for a,r in sigma) for h in masks]
    V=[0 if not h else (1 if all(g[x]==0 for x in range(n) if h>>x&1) else 2 if all(g[x]==1 for x in range(n) if h>>x&1) else 3) for h in masks]
    def quotient(v):
        c=list(v)
        while True:
            d={}; nxt=[d.setdefault((v[h],*(c[j] for j in T[h])),len(d)) for h in masks]
            if len(set(c))==len(d):return nxt
            c=nxt
    q=quotient(V); l=quotient([int(bool(h)) for h in masks]); hulls=defaultdict(int)
    for h in masks:hulls[q[h]]|=h
    C=[hulls[q[h]] for h in masks]
    # independent pair distinguishability by backward propagation on unordered pairs
    bad={(i,j) for i in masks for j in range(i+1,N) if V[i]!=V[j]}
    while True:
        new={(i,j) for i in masks for j in range(i+1,N) if any(tuple(sorted((a,b))) in bad for a,b in zip(T[i],T[j]))}-bad
        if not new:break
        bad|=new
    checks=Counter()
    for h in masks:
        assert h&C[h]==h and C[C[h]]==C[h] and q[C[h]]==q[h]
        checks['hull_state']+=1
        for k in masks:
            assert (q[h]!=q[k])==(tuple(sorted((h,k))) in bad)
            assert (h&k!=h) or (C[h]&C[k]==C[h])
            assert q[C[h]|k]==q[h|k]
            checks['pair']+=1
        for a,j in enumerate(T[h]):
            assert C[T[C[h]][a]]==C[j]
            assert T[C[h]][a]&C[j]==T[C[h]][a]
            checks['transition']+=1
        # singleton membership via quotient of union (separate direct condition)
        for x in range(n):
            assert bool(C[h]>>x&1)==(q[h|(1<<x)]==q[h])
            checks['singleton']+=1
    reach={N-1}; todo=[N-1]
    for h in todo:
        for j in T[h]:
            if j not in reach:reach.add(j);todo.append(j)
    return dict(states=N,verdict_classes=len(set(q)),validity_classes=len(set(l)),reachable=len(reach),reachable_verdict_classes=len({q[h] for h in reach}),incomparable_overlap=any(a&b and a&b!=a and a&b!=b for a in hulls.values() for b in hulls.values()),hulls=sorted(hulls.values()),checks=dict(checks))

def main():
    rng=random.Random(20261214); summary={}; allchecks=Counter()
    for name,n,m,models in [('exhaustive_n2_a2',2,2,((tuple(z[:2]),tuple(z[2:]),g) for z in product(list(product(range(2),range(2))),repeat=4) for g in product(range(2),repeat=2))),('exhaustive_n3_a1',3,1,((tuple(z),g) for z in product(list(product(range(3),range(2))),repeat=3) for g in product(range(2),repeat=3)))]:
        c=Counter()
        for model in models:
            s=analyze(n,model[:m],model[m]); c['models']+=1;c['strict_reduction']+=s['verdict_classes']<s['states'];c['incomparable_overlap']+=s['incomparable_overlap'];allchecks.update(s['checks'])
        summary[name]=dict(c)
    for n in (3,4,5,6):
        c=Counter()
        for i in range(128):
            ops=[[(rng.randrange(n),rng.randrange(2)) for _ in range(n)] for _ in range(2)];g=[rng.randrange(2) for _ in range(n)]
            s=analyze(n,ops,g);c['models']+=1;c['strict_reduction']+=s['verdict_classes']<s['states'];c['incomparable_overlap']+=s['incomparable_overlap'];allchecks.update(s['checks'])
        summary[f'random_n{n}_a2']=dict(c)
    orig=analyze(4,[[(1,0),(0,0),(2,0),(3,1)],[(2,1),(3,1),(2,0),(2,1)]],[0,0,0,1])
    witness={}
    for n in range(2,9):
        # reachability and distinction for two-operation family; avoid quadratic refinement for n8 by direct subset traversal
        N=1<<n; rotate=lambda h: ((h<<1)&(N-1))|(h>>(n-1)); reach={N-1}; todo=[N-1]
        for h in todo:
            for j in (rotate(h),h&~1,h&1,0):
                if j not in reach:reach.add(j);todo.append(j)
        assert len(reach)==N
        # independent membership signatures via rotated test receipt 1
        signatures=set()
        for h in range(N):
            sig=[];p=h
            for i in range(n):sig.append(bool(p&1));p=rotate(p)
            signatures.add(tuple(sig))
        assert len(signatures)==N
        witness[n]=dict(reachable=len(reach),distinct_validity_signatures=len(signatures))
    out=dict(seed=20261214,populations=summary,checks=dict(allchecks),original_all_cells=orig,exponential_witness=witness)
    print(json.dumps(out,indent=2));open(Path(__file__).with_name('chiasma_pass_ii_results.json'),'w').write(json.dumps(out,indent=2)+'\n')
if __name__=='__main__':main()
