"""Synthetic atomic-head ledger; not physical durability or actual ACL. Assertions on.
Dependencies: pinned Receipt Algebra III and Numerical Bloodstream IV."""
import json, hashlib, copy, random
from collections import Counter
from fractions import Fraction as F
from pathlib import Path
import chiasma_bci02_receipt_algebra as alg
import chiasma_bci02_numerical_bloodstream as num
N=8; SEED=20261223

def enc(x):return json.dumps(x,sort_keys=True,separators=(',',':')).encode()
def sha(x):return hashlib.sha256(enc(x)).hexdigest()
def init(k):return dict(model=k,g=0,chain='GENESIS',body=[[i,0] for i in range(N)],known=0,active=0,allowed=0,q=[num.bits(1)]*2,x=[num.bits(1),num.bits(-1)],bases={},checked=None)
def read(s):return sorted({y for y,b in s['body'] if not b&s['active']&s['allowed']})
def packet(s):
 v=sorted({y%2 for y in read(s)});a=[(b['B'],int(i),b) for i,b in s['bases'].items() if b['active'] and b['allowed']];p=None
 if a:
  B,i,b=min(a);iv=num.iv(b['score'],B);p=dict(id=i,baseline=b['g'],frontier=s['g'],score=b['score'],bound=B,interval=list(iv) if iv else None)
 return dict(model=s['model'],checked=s['g'],chain=s['chain'],values=v,verdict='INVALID' if not v else 'ESTABLISHED' if len(v)==1 else 'UNKNOWN',numerical=p)
def deliver(s,head,required=None):
 p=s['checked'];return p if sha(s)==head and (required is None or required==s['g']) and p and p['checked']==s['g'] and p['chain']==s['chain'] else None

def transport(q,x,Q,X):
 a,b,c,d=map(num.vals,(q,x,Q,X));dx=num.l1(b,d);dq=num.l1(a,c)
 return min(num.linf(a)*dx+num.linf(d)*dq,num.linf(c)*dx+num.linf(b)*dq)

def apply(s,e):
 if e['g']==s['g'] and sha(e)==s['chain']:return s,'DUPLICATE'
 if e['model']!=s['model'] or e['g']!=s['g']+1 or e['prev']!=s['chain']:raise ValueError('chain')
 t=copy.deepcopy(s);g=e['g'];assert len(e['ops'])<=16
 for j,o in enumerate(e['ops']):
  k=o['kind'];rid=16*g+j
  if k=='world':
   f,p=o['f'],o['p'];assert len(f)==len(p)==N and all(type(y)==int and 0<=y<N for y in f) and all(type(v)==bool for v in p)
   a=alg.minimize((f[y],b|(0 if p[f[y]] else 1<<rid)) for y,b in t['body']);t['body']=sorted([y,b] for y,bs in a.items() for b in bs)
   for key in ('known','active','allowed'):t[key]|=1<<rid
  elif k in ('active','allowed'):
   bit=1<<o['id'];assert t['known']&bit and type(o['on'])==bool;t[k]=t[k]|bit if o['on'] else t[k]&~bit
  elif k=='mutate':
   q,x,Q,X=(o[key] for key in ('q','x','Q','X'));assert q==t['q'] and x==t['x'] and len(Q)==len(X)==2
   assert o['edits']==[[name,i] for name,a,b in [('q',q,Q),('x',x,X)] for i in range(2) if a[i]!=b[i]]
   B=transport(q,x,Q,X);assert o['bound']==B
   for b in t['bases'].values():b['B']+=B
   t['q'],t['x']=Q,X
  elif k=='acquire':
   z=num.dot(num.vals(t['q']),num.vals(t['x']));assert o['score']==z;t['bases'][str(rid)]=dict(score=z,B=0,g=g,active=True,allowed=True)
  elif k in ('base_active','base_allowed'):
   assert type(o['on'])==bool and str(o['id']) in t['bases'];t['bases'][str(o['id'])][k[5:]]=o['on']
  else:raise ValueError('kind')
 t['g']=g;t['chain']=sha(e)
 if e['check']:t['checked']=packet(t)
 return t,'COMMITTED'

class Reference:
 def __init__(self,k):
  self.k=k;self.rows=[[i,set()] for i in range(N)];self.active=set();self.allowed=set();self.known=set();self.bases={};self.q=[num.bits(1)]*2;self.x=[num.bits(1),num.bits(-1)];self.checked=None;self.g=0;self.chain='GENESIS'
 def step(self,e):
  self.g=g=e['g'];self.chain=sha(e)
  for j,o in enumerate(e['ops']):
   rid=16*g+j;k=o['kind']
   if k=='world':
    for row in self.rows:
     row[0]=o['f'][row[0]]
     if not o['p'][row[0]]:row[1].add(rid)
    self.known.add(rid);self.active.add(rid);self.allowed.add(rid)
   elif k in ('active','allowed'):
    a=getattr(self,k);a.add(o['id']) if o['on'] else a.discard(o['id'])
   elif k=='mutate':
    Q,X=o['Q'],o['X'];a,b,c,d=[list(map(num.fr,v)) for v in (self.q,self.x,Q,X)];dx=sum(abs(v-w) for v,w in zip(b,d));dq=sum(abs(v-w) for v,w in zip(a,c));B=min(max(map(abs,a))*dx+max(map(abs,d))*dq,max(map(abs,c))*dx+max(map(abs,b))*dq)
    for v in self.bases.values():v['B']+=B
    self.q,self.x=Q,X
   elif k=='acquire':self.bases[rid]=dict(score=num.refdot(self.q,self.x),B=F(0),g=g,active=True,allowed=True)
   elif k.startswith('base_'):self.bases[o['id']][k[5:]]=o['on']
  if e['check']:
   v=sorted({y%2 for y,L in self.rows if not L&(self.active&self.allowed)});a=[(b['B'],i,b) for i,b in self.bases.items() if b['active'] and b['allowed']];p=None
   if a:
    B,i,b=min(a);lo=num.refround(b['score']-B);hi=num.refround(b['score']+B);p=dict(id=i,baseline=b['g'],frontier=g,score=int(b['score']*num.P),bound=int(B*num.P),interval=[lo,hi] if num.finite(lo) and num.finite(hi) else None)
   self.checked=dict(model=self.k,checked=g,chain=self.chain,values=v,verdict='INVALID' if not v else 'ESTABLISHED' if len(v)==1 else 'UNKNOWN',numerical=p)
 def verify(self,s):
  assert s['g']==self.g and s['model']==self.k and s['chain']==self.chain and s['q']==self.q and s['x']==self.x and s['checked']==self.checked
  for key in ('known','active','allowed'):assert s[key]==sum(1<<i for i in getattr(self,key))
  raw=[(y,sum(1<<i for i in L)) for y,L in self.rows];b={}
  for y,m in s['body']:b.setdefault(y,[]).append(m)
  assert alg.check_min(raw,b) and read(s)==sorted({y for y,L in self.rows if not L&(self.active&self.allowed)})
  assert s['bases']=={str(i):{**v,'score':int(v['score']*num.P),'B':int(v['B']*num.P)} for i,v in self.bases.items()}
  z=num.refdot(self.q,self.x)
  for v in self.bases.values():assert abs(z-v['score'])<=v['B']
  return True

def recover(store,head):
 try:
  s=json.loads(store[head]);return s if sha(s)==head else None
 except (KeyError,ValueError,TypeError):return None

def run():
 rng=random.Random(SEED);c=Counter()
 for k in range(64):
  s=init(k);ref=Reference(k);journal=[];head=sha(s);store={head:enc(s)};ids=[];bids=[]
  for j in range(128):
   old=s;oldhead=head;g=s['g']+1;kind=j%8;ops=[]
   if kind==0:
    f=list(range(N));rng.shuffle(f)
    if k%4==0 and j==32:f=[v%4 for v in f]
    ops=[dict(kind='world',f=f,p=[rng.random()<.8 for _ in range(N)])]
   elif kind in (1,4):
    i=rng.choice(ids);key='active' if kind==1 else 'allowed';ops=[dict(kind=key,id=i,on=not bool(s[key]&(1<<i)))]
   elif kind==2:
    q,x=s['q'],s['x'];Q=q.copy();X=x.copy();Q[rng.randrange(2)]=num.bits(rng.randrange(-8,9)/4);X[rng.randrange(2)]=num.bits(rng.randrange(-8,9)/4);ops=[dict(kind='mutate',q=q,x=x,Q=Q,X=X,edits=[[name,i] for name,a,b in [('q',q,Q),('x',x,X)] for i in range(2) if a[i]!=b[i]],bound=num.cert(q,x,Q,X)[4])]
   elif kind==3:ops=[dict(kind='acquire',score=num.dot(num.vals(s['q']),num.vals(s['x'])))]
   elif kind==5:
    i=rng.choice(bids);key=rng.choice(['active','allowed']);ops=[dict(kind='base_'+key,id=i,on=not s['bases'][str(i)][key])]
   elif kind==6:
    i=rng.choice(ids);ops=[dict(kind='active',id=i,on=False),dict(kind='active',id=i,on=True)]
   e=dict(model=k,g=g,prev=s['chain'],ops=ops,check=j%3!=0);s,status=apply(old,e);assert status=='COMMITTED';journal.append(e);ref.step(e)
   for i,o in enumerate(ops):
    if o['kind']=='world':ids.append(16*g+i)
    if o['kind']=='acquire':bids.append(16*g+i)
    c[o['kind']]+=1
   assert ref.verify(s);c['exact_state_checks']+=1
   c['finite_image_changes']+=read(s)!=read(old);c['invalid_to_feasible']+=not read(old) and bool(read(s));c['finite_output_changes']+={v%2 for v in read(s)}!={v%2 for v in read(old)}
   newhead=sha(s);assert recover(store,oldhead)==old;c['before_stage_recoveries']+=1
   store[newhead]=enc(s);assert recover(store,oldhead)==old;c['after_stage_before_publish_recoveries']+=1
   assert recover(store,newhead)==s;c['after_publish_recoveries']+=1
   assert recover({newhead:enc(old)},newhead) is None;c['stale_checkpoint_rejected']+=1
   bad=copy.deepcopy(s);bad['g']+=1;assert recover({newhead:enc(bad)},newhead) is None;c['corrupt_checkpoint_rejected']+=1
   bad=copy.deepcopy(s);bad['body']=[];h=sha(bad);assert recover({h:enc(bad)},h)==bad
   try:ref.verify(bad)
   except AssertionError:c['semantic_checkpoint_rejected']+=1
   else:raise AssertionError('bad body')
   assert apply(s,e)==(s,'DUPLICATE');c['duplicate_noop']+=1
   for key,val in [('g',g+1),('prev','WRONG'),('model',k+1000)]:
    bad=copy.deepcopy(e);bad[key]=val
    try:apply(old,bad)
    except ValueError:c['bad_'+key+'_rejected']+=1
    else:raise AssertionError('invalid event')
   bad=copy.deepcopy(e);bad['check']=not e['check']
   try:apply(s,bad)
   except ValueError:c['conflicting_duplicate_rejected']+=1
   else:raise AssertionError('collision')
   if kind==2:
    for key,val in [('bound',ops[0]['bound']+1),('edits',ops[0]['edits']+[['x',0]])]:
     bad=copy.deepcopy(e);bad['ops'][0][key]=val
     try:apply(old,bad)
     except AssertionError:c['bad_'+key+'_rejected']+=1
     else:raise AssertionError('bad mutation')
    if ops[0]['edits']:
     bad=copy.deepcopy(e);bad['ops'][0]['edits'].pop()
     try:apply(old,bad)
     except AssertionError:c['omitted_edit_rejected']+=1
     else:raise AssertionError('missing edit')
    if ops[0]['bound']>0:
     bad=copy.deepcopy(e);bad['ops'][0]['bound']-=1
     try:apply(old,bad)
     except AssertionError:c['underbound_rejected']+=1
     else:raise AssertionError('underbound')
   if kind==6:
    bad=copy.deepcopy(e);bad['ops'][1]['id']=0
    try:apply(old,bad)
    except AssertionError:c['partial_batch_rejected']+=1
    else:raise AssertionError('partial batch')
   assert sha(old)==oldhead;head=newhead;out=deliver(s,head)
   if e['check']:
    assert out==packet(s);c['current_checks']+=1;c['verdict_'+out['verdict']]+=1;p=out['numerical']
    if p:
     assert p['baseline']<=p['frontier']==g;actual=num.refround(num.refdot(s['q'],s['x']));iv=p['interval'];assert iv and num.fr(iv[0])<=num.fr(actual)<=num.fr(iv[1]);c['numerical_intervals']+=1;c['old_baseline_used']+=p['baseline']<g
    else:c['no_applicable_baseline']+=1
   else:assert out is None;c['stale_or_unchecked_refused']+=1
   if old['checked'] and old['checked']['checked']==old['g']:
    p=old['checked']['numerical'];live=p and s['bases'][str(p['id'])]['active'] and s['bases'][str(p['id'])]['allowed'];c['baseline_dependency_lost']+=bool(p and not live)
   if old['checked'] and old['checked']['checked']==old['g']:
    assert deliver(old,oldhead,g) is None;c['missing_tail_rejected']+=1
    if p and not live and e['check']:
     c['alternate_baseline_after_loss']+=out['numerical'] is not None
     c['no_baseline_after_loss']+=out['numerical'] is None
   assert deliver(s,oldhead) is None;c['unpublished_delivery_rejected']+=1
   s=recover(store,head);assert s is not None
  replay=Reference(k)
  for e in journal:replay.step(e)
  assert replay.verify(s);c['terminal_replays']+=1
 a,b,d,e=F(11,10),F(36,10),F(21,10),F(26,10);assert a<d and e<b and e>d
 return dict(seed=SEED,models=64,transactions_per_model=128,counts=dict(c),named=dict(stale_outsider=dict(g0=[str(a),str(b)],g1=[str(a),str(d)],g2=[str(e),str(d)],latest_only_wrong='A',exact='B')),limits='single writer; trusted atomic head; in-memory JSON byte snapshots; no OS durability, concurrency, actual ACL or auth; full endpoints; fixed historical actions; synthetic scope gates only; same author and reused III/IV kernels')
if __name__=='__main__':
 z=run();Path(__file__).with_name('chiasma_bci02_continuity_ledger_results.json').write_text(json.dumps(z,indent=2)+'\n');print(z)
