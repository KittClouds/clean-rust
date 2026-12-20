"""CHIASMA III: finite relational seam synthesis. Python 3, no deps."""
from itertools import combinations
from collections import Counter, deque
import json
from pathlib import Path
X=range(8); N=256; FULL=N-1
bits=lambda x: tuple((x>>i)&1 for i in range(3))
par=lambda x: x.bit_count()%2
F={'x':lambda x:x&1,'y':lambda x:(x>>1)&1,'z':lambda x:(x>>2)&1,'xy':lambda x:x&3,'xz':lambda x:x&5,'yz':lambda x:x&6,'parity':par,'xyz':lambda x:x}
# A factor's reconstruction admits every world whose factor value occurs in H.
R={name:[sum(1<<x for x in X if any(h>>y&1 and f(x)==f(y) for y in X)) for h in range(N)] for name,f in F.items()}
base=('x','y','z'); extra=('xy','xz','yz','parity','xyz')
families=[base+e for k in range(len(extra)+1) for e in combinations(extra,k)]
def closure(h,fs):
    m=FULL
    for f in fs:m&=R[f][h]
    return m

def tables(ops,g):
    # ops each maps world -> (successor,receipt)
    T=[[sum(1<<z for z in {ops[a][x][0] for x in X if h>>x&1 and ops[a][x][1]==r}) for a in range(len(ops)) for r in (0,1)] for h in range(N)]
    V=[0 if not h else 1 if all(g(x)==0 for x in X if h>>x&1) else 2 if all(g(x)==1 for x in X if h>>x&1) else 3 for h in range(N)]
    c=V
    while True:
        d={}; nxt=[d.setdefault((V[h],*(c[j] for j in T[h])),len(d)) for h in range(N)]
        if len(set(c))==len(d):break
        c=nxt
    C=[0]*len(d)
    for h in range(N):C[nxt[h]]|=h
    return T,V,nxt,[C[nxt[h]] for h in range(N)]
def witness(T,V,h,j):
    todo=deque([(h,j,[]) ]); seen={(h,j)}
    while todo:
        a,b,w=todo.popleft()
        if V[a]!=V[b]:return w
        for i,(x,y) in enumerate(zip(T[a],T[b])):
            if (x,y) not in seen:seen.add((x,y));todo.append((x,y,w+[i]))
    return None
identity=[(x,0) for x in X]
xor_gate=[(x^(((x>>1)&1)),0) for x in X]
rotate=[(((x<<1)&7)|(x>>2),0) for x in X]
inspect=[(x,x&1) for x in X]
models={'opaque_parity':([identity],par),'opaque_xor_gate':([xor_gate],lambda x:x&1),'rotate_and_inspect':([rotate,inspect],par)}
res={}
for name,(ops,g) in models.items():
    T,V,q,C=tables(ops,g); counts=Counter(); mins=Counter(); mins_no_full=Counter(); stats={}
    for h in range(N):
        good=[]
        for fs in families:
            j=closure(h,fs); assert h&j==h
            safe=q[h]==q[j]
            # independent set-cover formulation: every forbidden world rejected by at least one factor
            cover=all(any(not (R[f][h]>>x&1) for f in fs) for x in X if not (C[h]>>x&1))
            assert safe==cover
            counts['seam_equivalence']+=1
            if safe:good.append(fs)
        mins[min(len(fs)-len(base) for fs in good)]+=1
        good2=[fs for fs in good if 'xyz' not in fs]
        mins_no_full[min(len(fs)-len(base) for fs in good2) if good2 else 'impossible']+=1
        if q[h]!=q[closure(h,base)]:
            w=witness(T,V,h,closure(h,base)); assert w is not None
            a,b=h,closure(h,base)
            for i in w:a,b=T[a][i],T[b][i]
            assert V[a]!=V[b];counts['witnesses']+=1
    for fs in [base,base+('xy','xz','yz'),base+('parity',),base+('xy',),base+('xyz',)]:
        s=Counter()
        for h in range(N):
            j=closure(h,fs);s['present_exact']+=V[h]==V[j];s['language_exact']+=q[h]==q[j];s['world_exact']+=h==j
            for a in range(len(T[h])):
                actual=closure(T[h][a],fs); approx=closure(T[j][a],fs)
                assert actual&approx==actual
                s['forward_exact']+=actual==approx;s['transition_checks']+=1
        stats['+'.join(fs)]=dict(s)
    res[name]={'verdict_classes':len(set(q)),'checks':dict(counts),'minimum_added_factors':dict(mins),'minimum_without_full':dict(mins_no_full),'fixed_families':stats}
# explicit delayed distinction and parity obstruction
T,V,q,C=tables(*models['opaque_xor_gate']); h=sum(1<<x for x in X if bits(x)[0]==bits(x)[1]); j=closure(h,base)
assert V[h]==V[j]==3 and witness(T,V,h,j)==[0]
# all proper coordinate projections of parity cells are full
E=sum(1<<x for x in X if par(x)==0); O=FULL^E
assert closure(E,base+('xy','xz','yz'))==closure(O,base+('xy','xz','yz'))==FULL
assert closure(E,base+('parity',))==E and closure(O,base+('parity',))==O
res['controls']={'delayed_xor':{'H':h,'marginal_hull':j,'witness':[0]},'parity':{'even':E,'odd':O,'pairwise_reconstruction':FULL}}
# Exhaustive synchronized reachability from every initial H, not just one-step parity.
res['longitudinal']={}
for name,fs in [('opaque_parity',base+('parity',)),('opaque_xor_gate',base+('xy','xz','yz')),('opaque_xor_gate',base+('xy',)),('rotate_and_inspect',base+('xyz',))]:
    T,V,q,C=tables(*models[name]); seen={(h,closure(h,fs)) for h in range(N)}; todo=list(seen); edges=0; strict=0
    for h,j in todo:
        assert h&j==h and V[h]==V[j] and q[h]==q[j]
        strict+=closure(h,fs)!=j
        for a in range(len(T[h])):
            pair=(T[h][a],closure(T[j][a],fs));edges+=1
            if pair not in seen:seen.add(pair);todo.append(pair)
    res['longitudinal'][name+':'+ '+'.join(fs)]={'reachable_pairs':len(seen),'edges':edges,'drifted_factor_states':strict}
Path(__file__).with_name('chiasma_pass_iii_results.json').write_text(json.dumps(res,indent=2,sort_keys=False)+'\n')
print(json.dumps(res,indent=2))
