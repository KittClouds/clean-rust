import numpy as np, itertools as it, math, random, json
from pathlib import Path
P=101
rng=random.Random(61212)
def solve(A,b,p=P):
    A=np.array(A,dtype=np.int64); b=np.array(b,dtype=np.int64).reshape(-1,1); m,n=A.shape
    M=np.concatenate((A,b),axis=1)%p; piv=[]; r=0
    for c in range(n):
        j=next((j for j in range(r,m) if M[j,c]),None)
        if j is None: continue
        M[[r,j]]=M[[j,r]]; M[r]=M[r]*pow(int(M[r,c]),-1,p)%p
        f=M[:,c].copy(); f[r]=0; M=(M-f[:,None]*M[r])%p
        piv.append(c);r+=1
        if r==m:break
    if np.any(M[r:,-1]):return None,r
    x=np.zeros(n,dtype=np.int64);x[piv]=M[:r,-1];return x,r

def sym(x,d):
    return sum(math.prod(s) for s in it.combinations(x,d))*pow(math.comb(len(x),d),-1,P)%P
pol=0
for n in range(2,9):
 for d in range(n+1):
  for _ in range(64):
   x=[rng.randrange(P) for _ in range(n)];z=rng.randrange(P)
   assert sym([(a+z)%P for a in x],d)==sum(math.comb(d,k)*sym(x,k)*pow(z,d-k,P) for k in range(d+1))%P
   assert sym([z]*n,d)==pow(z,d,P);pol+=1
# Packet decoder: F_a=(1,a), E=(0,1), pi=(1,0), n channels.
# Constraints all subsets J of <=t replacements by E, target label0 value1 only J empty.
# Compare full nonsymmetric decoder and symmetric polynomial Hasse interpolation independently.
packet=[]; tests=0
for L in [2,3]:
 for t in range(3):
  for n in range(1,9):
   subsets=[J for J in range(1<<n) if J.bit_count()<=t]
   A=[];H=[];b=[]
   for a in range(L):
    for J in subsets:
     A.append([pow(a,(K^J).bit_count(),P) if K&J==J else 0 for K in range(1<<n)])
     b.append(int(a==0 and J==0))
    for j in range(min(t,n)+1):
     H.append([math.comb(k,j)*pow(a,k-j,P)%P if k>=j else 0 for k in range(n+1)])
   rhs=[int(a==0 and j==0) for a in range(L) for j in range(min(t,n)+1)]
   w,r=solve(A,b); c,_=solve(H,rhs)
   assert (w is None)==(c is None)
   if w is not None:
    assert np.all(np.array(A)@w%P==b)
    # arbitrary replacement vectors, not only basis errors. Independent Kronecker evaluator.
    for a in range(L):
     for _ in range(16):
      J=set(rng.sample(range(n),rng.randrange(min(t,n)+1))); v=np.array([1]);expected=int(a==0)
      for j in range(n):
       f=[rng.randrange(P),rng.randrange(P)] if j in J else [1,a];expected=expected*f[0]%P;v=np.kron(v,f)%P
      # Kronecker ordering reverses bit positions, solution constraints symmetric in positions anyway
      assert int(v@w)%P==expected;tests+=1
   packet.append(dict(labels=L,t=t,n=n,feasible=w is not None,rank=r,variables=1<<n,constraints=len(A)))
# Privacy quotient: all partitions of 4 worlds, two recipients with random side / target / allowed views.
def partitions(n):
 def gen(a):
  if len(a)==n:yield tuple(a);return
  for i in range(max(a)+2):yield from gen(a+[i])
 return list(gen([0]))
parts=partitions(4); pairs=list(it.combinations(range(4),2)); priv={'cases':0,'feasible':0,'ordinary_feasible':0,'blocked_by_privacy':0,'min_alphabet_increased':0}
for _ in range(4096):
 O=[rng.choice(parts) for i in range(2)];G=[tuple(rng.randrange(2) for _ in range(4)) for i in range(2)];V=[rng.choice(parts) for i in range(2)]
 # restrict to lawful side and target functions of each recipient's permitted view; coarsen only by constructing them from V
 O=[tuple(rngmap[v] for v in vi) for vi in V for rngmap in [[rng.randrange(3) for j in range(4)]]]
 G=[tuple(rngmap[v] for v in vi) for vi in V for rngmap in [[rng.randrange(2) for j in range(4)]]]
 conflict=[(x,y) for x,y in pairs if any(o[x]==o[y] and g[x]!=g[y] for o,g in zip(O,G))]
 equal=[(x,y) for x,y in pairs if any(v[x]==v[y] for v in V)]
 roots=list(range(4))
 def root(i):
  while roots[i]!=i:i=roots[i]
  return i
 for x,y in equal:roots[root(x)]=root(y)
 pred=all(root(x)!=root(y) for x,y in conflict)
 valid=[m for m in parts if all(m[x]!=m[y] for x,y in conflict)]
 safe=[m for m in valid if all(m[x]==m[y] for x,y in equal)]
 assert pred==bool(safe);priv['cases']+=1;priv['ordinary_feasible']+=bool(valid);priv['feasible']+=bool(safe);priv['blocked_by_privacy']+=not bool(safe)
 if safe:priv['min_alphabet_increased']+=min(len(set(m)) for m in safe)>min(len(set(m)) for m in valid)
# Incremental conflict counts. One receiver signature/target changes at one world; only incident pairs for that receiver.
N=24;R=6;steps=64; traces=64; checks=0; changed=0; pairs_checked=0
for _ in range(traces):
 O=[[rng.randrange(4) for _ in range(N)] for i in range(R)]; G=[[rng.randrange(3) for _ in range(N)] for i in range(R)]
 pairs=list(it.combinations(range(N),2))
 def e(i,x,y):return O[i][x]==O[i][y] and G[i][x]!=G[i][y]
 cnt={p:sum(e(i,*p) for i in range(R)) for p in pairs}
 for _ in range(steps):
  i=rng.randrange(R);v=rng.randrange(N); affected=[p for p in pairs if v in p];old={p:e(i,*p) for p in affected};old_graph={p for p,c in cnt.items() if c}
  O[i][v]=rng.randrange(4);G[i][v]=rng.randrange(3)
  for p in affected:cnt[p]+=int(e(i,*p))-int(old[p])
  ref={p:sum(e(j,*p) for j in range(R)) for p in pairs};assert cnt==ref;checks+=1;pairs_checked+=len(pairs);changed+=len(old_graph^{p for p,c in cnt.items() if c})
# Distinct factor tests using prefix/suffix matrix products exact GF101.
prod_checks=0
for n in [4,8,16,32]:
 for _ in range(64):
  A=[np.array([[rng.randrange(P) for _ in range(3)] for _ in range(3)],dtype=np.int64) for i in range(n)];B=[np.array([[rng.randrange(P) for _ in range(3)] for _ in range(3)],dtype=np.int64) for i in range(n)]
  pre=[np.eye(3,dtype=np.int64)];post=[None]*n+[np.eye(3,dtype=np.int64)]
  for a in A:pre.append(pre[-1]@a%P)
  for i in reversed(range(n)):post[i]=A[i]@post[i+1]%P
  for i in range(n):
   y=np.eye(3,dtype=np.int64)
   for j in range(n):y=y@(B[j] if j==i else A[j])%P
   assert np.array_equal(y,pre[i]@B[i]%P@post[i+1]%P);prod_checks+=1
# Higher-order linear rank: bit-vector rows over GF2. Exhaustive rank set function.
def rank2(rows):
 basis={}
 for x in rows:
  while x:
   j=x.bit_length()-1
   if j in basis:x^=basis[j]
   else:basis[j]=x;break
 return len(basis)
rank_cases=0; inequalities=0; greedy_gaps=0; optimal_sum=0; greedy_sum=0; worst=1.0
for _ in range(128):
 blocks=[[rng.randrange(1,256) for j in range(rng.randrange(1,5))] for i in range(8)]
 ranks=[rank2([x for i in range(8) if mask>>i&1 for x in blocks[i]]) for mask in range(256)]
 for a in range(256):
  for i in range(8):
   if a>>i&1:continue
   for j in range(i+1,8):
    if a>>j&1:continue
    assert ranks[a|1<<i]+ranks[a|1<<j]>=ranks[a]+ranks[a|1<<i|1<<j];inequalities+=1
 g=0
 for _ in range(3):
  j=max((j for j in range(8) if not g>>j&1),key=lambda j:(ranks[g|1<<j],-j));g|=1<<j
 opt=max(ranks[a] for a in range(256) if a.bit_count()<=3);val=ranks[g]
 greedy_gaps+=val<opt;optimal_sum+=opt;greedy_sum+=val;worst=min(worst,val/opt);rank_cases+=1
res={'seed':61212,'field':P,'polarization':{'translation_and_diagonal_cases':pol},'packet_decoder':{'configurations':len(packet),'feasible':sum(q['feasible'] for q in packet),'arbitrary_factor_checks':tests,'first_feasible_n':{f'L{L}_t{t}':next((q['n'] for q in packet if q['labels']==L and q['t']==t and q['feasible']),None) for L in [2,3] for t in range(3)},'rows':packet},'privacy':priv,'incremental_conflicts':{'updates':checks,'pair_count_comparisons':pairs_checked,'changed_edges':changed,'old_new_local_receiver_predicate_checks':checks*2*(N-1),'full_rebuild_receiver_predicate_checks':checks*R*math.comb(N,2)},'distinguished_factor':{'exact_replacement_products':prod_checks,'logical_dense_matrix_multiplications':{str(n):{'direct':n*n,'prefix_suffix':4*n} for n in [4,8,16,32]}},'higher_order_rank':{'systems':rank_cases,'submodular_inequalities':inequalities,'greedy_suboptimal':greedy_gaps,'sum_optimal_rank':optimal_sum,'sum_greedy_rank':greedy_sum,'worst_greedy_ratio':worst},'limitations':'synthetic exact algebra; no runtime, code discovery, physical IO, native qualification, proof replay or real permission testing'}
Path(__file__).with_name('abyss_distributive_body_pass_ii_results.json').write_text(json.dumps(res,indent=2)+'\n');print(json.dumps({**res,'packet_decoder':{k:v for k,v in res['packet_decoder'].items() if k!='rows'}},indent=2))
