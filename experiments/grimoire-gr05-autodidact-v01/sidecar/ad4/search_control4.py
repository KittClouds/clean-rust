"""Search used to pick the K-control pair of sweep4.py (exposed seed 30299). Stops after 100 s or 12 hits, so the number
of hits depends on machine speed; their order does not. Also traces D_univ from census7 + P_9.
Run: python -B sidecar/ad4/search_control4.py"""
import sys,random,time
import pathlib; R=str(pathlib.Path(__file__).resolve().parents[1])+"/"
for s in ("ad","ad2","ad3","ad4"): sys.path.insert(0,R+s)
import chasm4 as C, run3
from canon4 import to_canonical
from learner3 import M3, normalize_traced
from learner4 import Learner4
from gen import random_term
from pattern import Cost, normalize2
from terms import fmt,size,substitute,atom
run3.configure(4); sup=run3.get_support(); A=C.A; AN=C.AND_
cen=Learner4(M3["census"],sup)
nf=lambda t,L: normalize2(t,L.idx,Cost())
def im(t): 
    b=sup.improve(t,Cost()); return size(t) if b is None else size(b)
L0=Learner4(M3["exp"],sup,seed=0); n0=len(L0.laws); L0.step(C.gen_P9_tier1(random.Random(1))[0]); P=L0.laws[n0]
# derivation of D_univ from P9 + census, traced
dl,dr=C.D_univ_pair()
for lab,lr in(("learned",(P["l"],P["r"])),("literal",C.P9_pattern())):
    X=Learner4(M3["census"],sup); X.laws.append({"l":lr[0],"r":lr[1],"family":"P","lineage":{}}); X._rebuild(); X.law_ids[(lr)]=len(X.laws)-1
    f=[]; r=normalize_traced(dl,X.idx,X.law_ids,Cost(),f)
    print(lab,fmt(dl),"=>",fmt(r),"using",[fmt(X.laws[i]["l"])+" -> "+fmt(X.laws[i]["r"]) for i in f])
rng=random.Random(30299); t0=time.time(); found=[]; tries=0; seen=set()
while time.time()-t0<100 and len(found)<12:
    tries+=1
    k=3 if tries%2 else 4
    U=random_term(rng,list(range(k)),rng.choice([5,6,7])); X=random_term(rng,list(range(k)),rng.choice([3,4,5,6,7]))
    if nf(U,L0)!=U or im(U)<size(U) or nf(X,L0)!=X or im(X)<size(X): continue
    S=AN(U,X)
    if size(S)<9 or S in seen: continue
    seen.add(S)
    if nf(S,L0)!=S: continue
    g=im(S)
    if g>=size(S): continue
    V=AN(A(6),AN(A(7),A(8)))
    T=C.P9_lhs(U,V,A(9),X)
    try: ct,_=to_canonical(T)
    except Exception: continue
    if size(nf(ct,cen))!=size(ct) or im(ct)<size(ct): continue
    a=nf(ct,L0); b=im(a)
    if b>=size(a): continue
    import copy
    L=Learner4(M3["exp"],sup,seed=0); L.step(C.gen_P9_tier1(random.Random(1))[0]); m=len(L.laws); L.step(T)
    new=[(fmt(x["l"])+" -> "+fmt(x["r"])) for x in L.laws[m:]]
    found.append((fmt(U),fmt(X),size(ct),size(a),b,size(S),g,new)); print(found[-1],flush=True)
print(tries,len(seen))
