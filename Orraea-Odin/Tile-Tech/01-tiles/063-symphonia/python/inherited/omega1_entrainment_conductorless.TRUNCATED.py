import random,json
# causal comb bank: each candidate period has a phase histogram, updated only after prediction
# integer scores, no division or floating point in kernels
class Bank:
 def __init__(self,lo=5,hi=32,decay=5):
  self.h={p:[0]*p for p in range(lo,hi+1)};self.phase={p:0 for p in self.h};self.decay=decay;self.t=0
 def tick(self,x):
  self.t+=1
  for p,h in self.h.items():
   k=self.phase[p];h[k]=max(-32,min(32,h[k]+(5 if x else -1)))
   self.phase[p]=0 if k+1==p else k+1
 def models(self):
  # penalize multiple active phases, favor short fundamental periods on ties
  return sorted(((max(h)-min(h),-p,p,h.index(max(h))) for p,h in self.h.items()),reverse=True)
 def predict(self,k=1,threshold=20):
  chosen=[]
  for score,_,p,r in self.models():
   if score<threshold:break
   # reject harmonic aliases of selected fundamentals
   if any(p%q==0 or q%p==0 for q,_ in chosen):continue
   chosen.append((p,r))
   if len(chosen)==k:break
  return int(any(self.phase[p]==r for p,r in chosen)),chosen

def rhythm(seed,k,threshold):
 rng=random.Random(seed);p,q=rng.sample([7,11,13,17,19,23,29,31],2);a=rng.randrange(p);b=rng.randrange(q);bank=Bank();tp=fp=fn=0;last=-100;period=p;bt=bf=bn=0
 for t in range(768):
  truth=int(t%p==a or (k==2 and t%q==b));x=truth
  if truth and rng.randrange(4)==0:x=0
  if not truth and rng.randrange(64)==0:x=1
  pred,_=bank.predict(k,threshold);base=int(t==last+period)
  if t>=384:
   tp+=pred*truth;fp+=pred*(1-truth);fn+=(1-pred)*truth;bt+=base*truth;bf+=base*(1-truth);bn+=(1-base)*truth
  if x:
   if 5<=t-last<=32:period=t-last
   last=t
  bank.tick(x)
 return [tp,fp,fn,bt,bf,bn]
# distributed phase-slot coloring: local conflict repair, no central assignment; synchronous collision resolution via independent random proposals
# compare same local observations to greedy serial first-fit, count rounds/messages

def schedule(seed,n=64,slots=8):
 r=random.Random(seed);edges=[(i,j) for i in range(n) for j in range(i) if i%slots!=j%slots and r.randrange(8)==0];adj=[[] for _ in range(n)]
 for i,j in edges:adj[i].append(j);adj[j].append(i)
 c=[r.randrange(slots) for _ in range(n)];work=0
 for t in range(256):
  bad=[any(c[i]==c[j] for j in adj[i]) for i in range(n)];work+=2*len(edges)
  if not any(bad):break
  nxt=c[:]
  for i in range(n):
   if bad[i] and r.randrange(4)==0:
    used=0
    for j in adj[i]:used|=1<<c[j]
    free=[s for s in range(slots) if not (used>>s)&1];work+=len(adj[i]);nxt[i]=r.choice(free) if free else r.randrange(slots)
