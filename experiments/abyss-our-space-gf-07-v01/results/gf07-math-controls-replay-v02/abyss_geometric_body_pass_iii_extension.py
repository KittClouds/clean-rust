import itertools, random, functools, math, json, hashlib
from pathlib import Path
import numpy as np
rng=random.Random(612124)
# Closed pairwise tensor networks: one independent index per edge, all output scalar.
def fixture(f):
 n=6; E=set((i,i+1) for i in range(5))
 if f=='star':E={(0,i) for i in range(1,n)}
 if f=='cycle':E.add((0,5))
 if f=='chorded':E.update(rng.sample(sorted(set(itertools.combinations(range(n),2))-E),4))
 E=sorted(E); ds=[rng.choice([2,3,4]) for _ in E];return n,E,ds

def plans(n,E,ds):
 full=(1<<n)-1
 boundary=[{j for j,(u,v) in enumerate(E) if bool(S>>u&1)!=bool(S>>v&1)} for S in range(1<<n)]
 def vol(J):return math.prod(ds[j] for j in J)
 def step(A,B):return vol(boundary[A]|boundary[B])
 def size(S):return 0 if S.bit_count()==1 else vol(boundary[S])
 @functools.lru_cache(None)
 def dp(S):
  if S.bit_count()==1:return (0,0,S.bit_length()-1)
  best=None;A=(S-1)&S
  while A:
   B=S^A
   if A<B:
    w,p,t=dp(A);u,q,z=dp(B);a,b=size(A),size(B);out=size(S)
    cand=(w+u+step(A,B),min(max(p,a+q,a+b+out),max(q,b+p,a+b+out)),(t,z))
    if best is None or cand[:2]<best[:2]:best=cand
   A=(A-1)&S
  return best
 nodes=[(1<<i,i,0,0) for i in range(n)]
 while len(nodes)>1:
  i,j=min(itertools.combinations(range(len(nodes)),2),key=lambda ij:step(nodes[ij[0]][0],nodes[ij[1]][0]))
  A,t,w,p=nodes[i];B,z,u,q=nodes[j];a,b=size(A),size(B);out=size(A|B)
  nodes=[x for k,x in enumerate(nodes) if k not in (i,j)]+[(A|B,(t,z),w+u+step(A,B),min(max(p,a+q,a+b+out),max(q,b+p,a+b+out)))]
 _,t,w,p=nodes[0];return dp(full),(w,p,t),boundary

def evaluate(tree,arrays,inds):
 if isinstance(tree,int):return arrays[tree],inds[tree]
 A,I=evaluate(tree[0],arrays,inds);B,J=evaluate(tree[1],arrays,inds);K=sorted(set(I)^set(J));return np.einsum(A,I,B,J,K,optimize=False)%101,K
res={};checks=0
for f in ['path','star','cycle','chorded']:
 rows=[]
 for _ in range(32):
  n,E,ds=fixture(f);a,b,bd=plans(n,E,ds);assert a[0]<=b[0]
  inds=[[j for j,e in enumerate(E) if i in e] for i in range(n)];arrays=[np.array([rng.randrange(101) for _ in range(math.prod(ds[j] for j in I))],dtype=np.int64).reshape(tuple(ds[j] for j in I)) for I in inds]
  # independent direct reference enumerates all edge assignments; modular arithmetic avoids overflow.
  ref=0
  for x in itertools.product(*(range(d) for d in ds)):
   v=1
   for A,I in zip(arrays,inds):v=v*int(A[tuple(x[j] for j in I)])%101
   ref=(ref+v)%101
  for t in [a[2],b[2]]: assert int(evaluate(t,arrays,inds)[0])==ref;checks+=1
  rows.append((a[:2],b[:2]))
 res[f]={'greedy_mean_work_ratio':sum(b[0]/a[0] for a,b in rows)/32,'greedy_worst_work_ratio':max(b[0]/a[0] for a,b in rows),'greedy_work_optimal':sum(a[0]==b[0] for a,b in rows),'mean_work_opt':sum(a[0] for a,b in rows)/32,'mean_work_greedy':sum(b[0] for a,b in rows)/32}
# fixed star placement convex in 2D L1, all coordinates jointly interpolated, exact integer midpoint comparison
for _ in range(1024):
 A=[(rng.randint(-20,20),rng.randint(-20,20)) for i in range(5)];B=[(rng.randint(-20,20),rng.randint(-20,20)) for i in range(5)];w=[rng.randint(1,9) for i in range(4)]
 def F(P):return sum(w[i-1]*sum(abs(P[i][k]-P[0][k]) for k in range(2)) for i in range(1,5))
 assert F([(a[0]+b[0],a[1]+b[1]) for a,b in zip(A,B)])<=F(A)+F(B)
# Facility alternatives min(|x-1|, |x+1|) nonconvex; caching and decoder overhead kill sharing.
# 3 consumers locally retain input; compute cost each 2, encode cost 8, route cost 3, decode 1 each.
r={'tensor_networks':res,'cells':128,'reference_evaluations':checks,'fixed_topology_convexity_checks':1024,'nonconvex_min_alternative':{'f(-1)':0,'f(0)':1,'f(1)':0},'cached_input_adverse':{'local_direct':6,'shared_encode_route_decode':14},'limits':'closed pairwise networks, dense exact GF101; subset DP minimizes arithmetic terms, tie-break peak only among retained subplans (not a full memory Pareto guarantee); no timing, no physical IO, no generic quantum simulation. L1 convexity exact midpoint tests only.'}
p=Path(__file__).with_name('abyss_geometric_body_pass_iii_extension_results.json');p.write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2));print(hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),hashlib.sha256(p.read_bytes()).hexdigest())
