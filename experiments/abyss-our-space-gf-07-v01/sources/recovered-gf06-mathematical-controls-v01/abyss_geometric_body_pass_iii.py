import random,itertools,math,json,functools,hashlib
from pathlib import Path
import numpy as np
rng=random.Random(612123)
# Weighted undirected graph; exact Steiner oracle enumerates edge subsets.
def graph(f):
 n=7; edges={(i,i+1):rng.randint(1,9) for i in range(n-1)}
 if f=='star': edges={(0,i):rng.randint(1,9) for i in range(1,n)}
 if f!='tree':
  for e in rng.sample(list(set(itertools.combinations(range(n),2))-edges.keys()),5): edges[e]=rng.randint(1,12)
 return n,sorted((u,v,w) for (u,v),w in edges.items())
def distances(n,E):
 d=[[0 if i==j else 10**9 for j in range(n)] for i in range(n)]; paths=[[set() for j in range(n)] for i in range(n)]
 for k,(u,v,w) in enumerate(E):d[u][v]=d[v][u]=w;paths[u][v]=paths[v][u]={k}
 for k in range(n):
  for i in range(n):
   for j in range(n):
    if d[i][k]+d[k][j]<d[i][j]:d[i][j]=d[i][k]+d[k][j];paths[i][j]=paths[i][k]|paths[k][j]
 return d,paths
def connect(n,E,inds,T):
 p=list(range(n))
 def root(x):
  while p[x]!=x:x=p[x]
  return x
 for k in inds:
  u,v,w=E[k];p[root(u)]=root(v)
 return len({root(t) for t in T})==1

def steiner_all(n,E):
 # enumerating connected edge components yields exact minimum for every terminal mask
 ans=[10**9]*(1<<n); ans[0]=0
 for i in range(n):ans[1<<i]=0
 for mask in range(1,1<<len(E)):
  p=list(range(n));c=0
  def root(x):
   while p[x]!=x:x=p[x]
   return x
  for i,(u,v,w) in enumerate(E):
   if mask>>i&1:p[root(u)]=root(v);c+=w
  comps={}
  for v in range(n):r=root(v);comps[r]=comps.get(r,0)|(1<<v)
  for S in comps.values():
   if c<ans[S]:ans[S]=c
 # any subset of connected vertices can be delivered at same cost
 for i in range(n):
  for S in range(1<<n):
   if not S>>i&1:ans[S]=min(ans[S],ans[S|1<<i])
 return ans

def mst(n,E,T,d,paths):
 reached={min(T)}; selected=set();metric=0
 while reached!=T:
  w,u,v=min((d[u][v],u,v) for u in reached for v in T-reached);metric+=w;selected|=paths[u][v];reached.add(v)
 return metric,selected

def cost(E,idx):return sum(E[i][2] for i in idx)
route={};placements=[];div_checks=0;copy_checks=0
for family in ['tree','star','mesh']:
 rows=[]
 for _ in range(48):
  n,E=graph(family);d,paths=distances(n,E);opt=steiner_all(n,E)
  src=rng.randrange(n);T={src}|set(rng.sample([i for i in range(n) if i!=src],3));S=sum(1<<i for i in T)
  union=set().union(*(paths[src][v] for v in T));metric,mt=mst(n,E,T,d,paths);o=opt[S];u=sum(d[src][v] for v in T);uc=cost(E,union);mc=cost(E,mt)
  assert connect(n,E,union,T) and connect(n,E,mt,T) and o<=min(uc,mc)<=u+mc and uc<=u and mc<=metric<=2*o
  rows.append([u,uc,mc,o])
  for A in range(1,1<<n):
   for B in range(1,1<<n):
    if A&B:assert opt[A|B]<=opt[A]+opt[B];div_checks+=1
  for a,b,z in itertools.product(range(n),repeat=3):
   v=opt[(1<<a)|(1<<b)|(1<<z)]-d[a][b];assert 0<=v<=min(d[a][z],d[b][z]);copy_checks+=1
  # one raw source, fixed common encoding, homogeneous link work + per-node processing cost
  dest=T-{src};raw=16;msg=4;compute=[rng.randint(0,100) for i in range(n)]
  choices=[raw*d[src][v]+compute[v]+msg*opt[sum(1<<i for i in dest|{v})] for v in range(n)]
  # unicast independent compute at recipients, versus source encode, cheapest CPU, closest source (source)
  solo=sum(raw*d[src][v]+compute[v] for v in dest);best=min(choices);cheap=choices[min(range(n),key=lambda v:compute[v])]
  placements.append([solo,choices[src],cheap,best,int(choices[src]>best)])
 route[family]={'mean':[sum(row[i] for row in rows)/len(rows) for i in range(4)],'strict_union_loss':sum(r[1]>r[3] for r in rows),'strict_mst_loss':sum(r[2]>r[3] for r in rows),'max_union_ratio':max(r[1]/r[3] for r in rows)}
# Matrix chain: exact plan enumeration and independent Pareto dynamic program.
# Input matrices resident throughout; extra live elements count generated intermediates + output, no in-place reuse.
@functools.lru_cache(None)
def trees(i,j):
 if i==j:return (i,)
 return tuple((a,b) for k in range(i,j) for a in trees(i,k) for b in trees(k+1,j))
def evaltree(t,d):
 if isinstance(t,int):return (0,0,0,t,t)
 a,b=map(lambda z:evaltree(z,d),t);w,p,s,i,k=a;v,q,r,l,j=b;assert l==k+1
 out=d[i]*d[j+1];return w+v+d[i]*d[k+1]*d[j+1],min(max(p,s+q,s+r+out),max(q,r+p,s+r+out)),out,i,j

def pareto(vals):
 out=[];p=math.inf
 for w,m in sorted(set(vals)):
  if m<p:out.append((w,m));p=m
 return out

def dp(d):
 n=len(d)-1;D={(i,i):[(0,0)] for i in range(n)}
 for length in range(2,n+1):
  for i in range(n-length+1):
   j=i+length-1;out=d[i]*d[j+1];v=[]
   for k in range(i,j):
    s=d[i]*d[k+1] if k>i else 0;r=d[k+1]*d[j+1] if j>k+1 else 0
    for w,p in D[i,k]:
     for u,q in D[k+1,j]:v.append((w+u+d[i]*d[k+1]*d[j+1],min(max(p,s+q,s+r+out),max(q,r+p,s+r+out))))
   D[i,j]=pareto(v)
 return D[0,n-1]
def greedy(d):
 l=list(range(len(d)-1))
 def ends(t):return (t,t) if isinstance(t,int) else (ends(t[0])[0],ends(t[1])[1])
 while len(l)>1:
  k=min(range(len(l)-1),key=lambda k:d[ends(l[k])[0]]*d[ends(l[k])[1]+1]*d[ends(l[k+1])[1]+1]);l[k:k+2]=[(l[k],l[k+1])]
 return l[0]
def numeric(t,A):return A[t] if isinstance(t,int) else numeric(t[0],A)@numeric(t[1],A)%101
chains=[];example=None;parity=0
for f in ['uniform','mixed','alternating']:
 for _ in range(64):
  d=[rng.randint(2,8) for i in range(8)] if f=='uniform' else [rng.choice([2,3,4,8,16,32,64]) for i in range(8)] if f=='mixed' else [rng.choice([2,3,4]) if i%2==0 else rng.choice([16,32,64]) for i in range(8)]
  ts=trees(0,6);ev=[evaltree(t,d)[:2] for t in ts];fr=pareto(ev);assert fr==dp(d)
  opt=fr[0];minmem=min(m for w,m in fr);g=evaltree(greedy(d),d)[:2];left=evaltree(functools.reduce(lambda a,b:(a,b),range(7)),d)[:2]
  chains.append((f,opt,g,left,len(fr),minmem))
  if len(fr)>1 and (example is None or fr[0][1]/fr[-1][1]>example['frontier'][0][1]/example['frontier'][-1][1]):example={'dims':d,'frontier':fr,'greedy':g,'left':left}
  A=[np.array([[rng.randrange(101) for _ in range(d[i+1])] for _ in range(d[i])],dtype=np.int64) for i in range(7)];ref=functools.reduce(lambda a,b:a@b%101,A)
  for t in ts:assert np.array_equal(numeric(t,A),ref);parity+=1
chain_summary={}
for f in ['uniform','mixed','alternating']:
 rr=[x for x in chains if x[0]==f];chain_summary[f]={'greedy_mean_ratio':sum(x[2][0]/x[1][0] for x in rr)/64,'left_mean_ratio':sum(x[3][0]/x[1][0] for x in rr)/64,'greedy_worst_ratio':max(x[2][0]/x[1][0] for x in rr),'tradeoff_cells':sum(x[4]>1 for x in rr),'greedy_optimal_work':sum(x[2][0]==x[1][0] for x in rr)}
# Cut information: all GF2 3x3 maps, independently enumerate response functions x^T M y.
cut_hist=[0]*4;cut_checks=0
for mask in range(512):
 rows=[(mask>>(3*i))&7 for i in range(3)];span={0}
 for r in rows:span|={x^r for x in list(span)}
 sig=set()
 for x in range(8):
  t=0
  for i,r in enumerate(rows):
   if x>>i&1:t^=r
  sig.add(tuple((t&y).bit_count()%2 for y in range(8)));cut_checks+=8
 assert len(sig)==len(span);cut_hist[int(math.log2(len(span)))]+=1
res={'routing':route,'routing_cells':144,'diversity_union_checks':div_checks,'copy_checks':copy_checks,'placement':{'mean':[sum(r[i] for r in placements)/len(placements) for i in range(4)],'source_suboptimal':sum(r[4] for r in placements),'best_loses_to_solo':sum(r[3]>r[0] for r in placements)},'chain':chain_summary,'chain_cells':192,'chain_plan_parity':parity,'pareto_example':example,'cut_rank_hist':cut_hist,'cut_response_checks':cut_checks,'limits':'synthetic weighted graph work and exact finite-field dense matrix chains; no hardware timing, physical IO, congestion, real archive, general tensor contraction or quantum simulation; all matrices resident, additional live elements no allocator/workspace; placement raw16/message4 and CPU costs synthetic.'}
p=Path(__file__).with_name('abyss_geometric_body_pass_iii_results.json');p.write_text(json.dumps(res,indent=2)+'\n');print(json.dumps(res,indent=2));print('sha',hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),hashlib.sha256(p.read_bytes()).hexdigest())
