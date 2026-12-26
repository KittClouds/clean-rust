import random,json
# online multi-feature phase-conditioned evidence; compare same-sized phase-blind counters
# hidden feature memberships overlap, event observations noisy; period bank supplied by acquisition organ
P=[7,11,13,17];N=32

def trial(seed,step):
 r=random.Random(seed);m=[r.sample(range(4),2 if i%3==0 else 1) for i in range(N)];off=[r.randrange(p) for p in P];h=[[[0]*p for p in P] for i in range(N)];phase=[0]*4;tp=fp=fn=0;oldtp=oldfp=oldfn=0;recovery=[]
 for t in range(1024):
  if t==512:off=[(a+3)%p for a,p in zip(off,P)]
  if t>=256 and t%32==0:
   a=b=c=0
   for i in range(N):
    for j,p in enumerate(P):
     pred=max(h[i][j])>=12;truth=j in m[i];a+=pred*truth;b+=pred*(1-truth);c+=(1-pred)*truth
   tp+=a;fp+=b;fn+=c
  for i in range(N):
   truth=int(any(phase[j]==off[j] for j in m[i]));x=truth
   if r.randrange(16)==0:x^=1
   pred=int(any(h[i][j][phase[j]]>=12 for j in range(4)))
   if t>=256:oldtp+=pred*truth;oldfp+=pred*(1-truth);oldfn+=(1-pred)*truth
   for j in range(4):
    k=phase[j];h[i][j][k]=max(-32,min(32,h[i][j][k]+(step if x else -2)))
  for j,p in enumerate(P):phase[j]=0 if phase[j]+1==p else phase[j]+1
 return [tp,fp,fn,oldtp,oldfp,oldfn]
# exact pairwise phase update via edge-local residual; conserved unwrapped sum even with heterogeneous degree

def sync(seed,shift,mode):
 r=random.Random(seed);n=64;edges=[(0,i) for i in range(1,n)] if mode==0 else [(i,j) for i in range(n) for j in range(i) if r.randrange(4)==0];p=[r.randrange(256) for i in range(n)];res=[0]*len(edges);total=sum(p);deg=[0]*n
 for i,j in edges:deg[i]+=1;deg[j]+=1
 for t in range(1024):
  delta=[0]*n
  for k,(i,j) in enumerate(edges):
   d=(p[j]-p[i])&255;f=d if d<64 else 128-d if d<192 else d-256;s=max(shift,max(deg[i],deg[j]).bit_length());z=res[k]+f;q=(abs(z)+(1<<(s-1)))>>s;q=q if z>=0 else -q;res[k]=z-(q<<s);delta[i]+=q;delta[j]-=q
  p=[x+d for x,d in zip(p,delta)];assert sum(p)==total
 spread=max(min((a-b)&255,(b-a)&255) for a in p for b in p);return spread
if __name__=='__main__':
 out={};train={s:[sum(x) for x in zip(*(trial(i,s) for i in range(4)))] for s in (3,4,5,6)};best=max(train,key=lambda s:2*train[s][0]*100000//(2*train[s][0]+train[s][1]+train[s][2]));out['counterpoint']={'train':train,'winner':best,'test':[sum(x) for x in zip(*(trial(i,best) for i in range(100,116)))]};out['conservation']={str(m):[sync(i,3,m) for i in range(100,116)] for m in (0,1)};print(json.dumps(out));open('/mnt/data/symphonia_omega2_results.json','w').write(json.dumps(out,indent=2))
