"""BCI02 IV: exact stored binary32 and exact dot rounded once RN-even.
Integer lattice candidate; struct/Fraction reference. Run without -O.
"""
import struct,random,json
from fractions import Fraction as F
from functools import lru_cache
from collections import Counter
from pathlib import Path
S=1<<149;P=1<<298;MAX=0x7f7fffff;INF=0x7f800000
@lru_cache(maxsize=65536)
def dec(b):
 if type(b) is not int or not 0<=b<1<<32:raise ValueError('bits')
 e=(b>>23)&255;f=b&0x7fffff
 if e==255:raise ValueError('nonfinite')
 m=f if e==0 else ((1<<23)|f)<<(e-1)
 return -m if b>>31 else m
@lru_cache(maxsize=65536)
def fl(b):return struct.unpack('>f',struct.pack('>I',b))[0]
@lru_cache(maxsize=65536)
def fr(b):return F.from_float(fl(b))
def bits(x):return struct.unpack('>I',struct.pack('>f',x))[0]
def rnd(z):
 sign=0x80000000 if z<0 else 0;a=abs(z)
 if not a:return 0
 sh=max(149,a.bit_length()-24);k,r=divmod(a,1<<sh);h=1<<(sh-1)
 if r>h or (r==h and k&1):k+=1
 if k==1<<24:k>>=1;sh+=1
 if sh==149 and k<1<<23:return sign|k
 e=sh-148
 return sign|INF if e>=255 else sign|(e<<23)|(k-(1<<23))
@lru_cache(maxsize=65536)
def refround(x):
 sign=0x80000000 if x<0 else 0;a=abs(x)
 if a>=2**128-2**103:return sign|INF
 lo,hi=0,MAX
 while lo<hi:
  m=(lo+hi+1)//2
  if fr(m)<=a:lo=m
  else:hi=m-1
 if lo==MAX:return sign|lo
 d,e=a-fr(lo),fr(lo+1)-a
 return sign|(lo+1 if d>e or (d==e and lo&1) else lo)
def finite(b):return (b&INF)!=INF
def dot(a,b):return sum(x*y for x,y in zip(a,b))
def l1(a,b):return sum(abs(x-y) for x,y in zip(a,b))
def linf(a):return max(map(abs,a))
def vals(a):return tuple(map(dec,a))
def refdot(q,x):return sum((F.from_float(fl(a)*fl(b)) for a,b in zip(q,x)),F(0)) # f32 products exact in f64
def iv(s,B):
 l,h=rnd(s-B),rnd(s+B)
 return (l,h) if finite(l) and finite(h) else None
def cert(q,x,Q,X):
 if not q or not len(q)==len(x)==len(Q)==len(X):raise ValueError('dimension')
 a,b,c,d=map(vals,(q,x,Q,X));dx=l1(b,d);dq=l1(a,c);o,n=dot(a,b),dot(c,d);u=linf(a)*dx+linf(d)*dq;v=linf(c)*dx+linf(b)*dq
 return dx,dq,o,n,min(u,v),linf(a)*dx+linf(b)*dq,u,v

def check(q,x,Q,X,c,t):
 dx,dq,o,n,B,stale,u,v=c
 assert F(dx,S)==sum((abs(fr(a)-fr(b)) for a,b in zip(x,X) if a!=b),F(0));assert F(dq,S)==sum((abs(fr(a)-fr(b)) for a,b in zip(q,Q) if a!=b),F(0))
 old,new=refdot(q,x),refdot(Q,X);assert F(o,P)==old and F(n,P)==new and abs(new-old)<=F(B,P)
 ro,rn=refround(old),refround(new);assert rnd(o)==ro and rnd(n)==rn
 t['steps']+=1;t['stale_bound_failures']+=abs(n-o)>stale;t['two_order_strict_gain']+=u!=v;t['exact_score_unchanged']+=n==o
 if finite(ro) and finite(rn):t['finite_score_pairs']+=1;t['real_delta_not_delivered_bound']+=abs(fr(rn)-fr(ro))>F(B,P)
 else:t['overflow_score_pairs']+=1
 z=iv(o,B)
 if z is None:t['interval_refusals']+=1;t['finite_pair_interval_refusals']+=finite(ro) and finite(rn)
 else:
  l,h=z;assert l==refround(old-F(B,P)) and h==refround(old+F(B,P));assert finite(rn) and fr(l)<=fr(rn)<=fr(h);t['interval_checks']+=1;t['singleton_intervals']+=fr(l)==fr(h)
 return B
EDGE=[0,0x80000000,1,0x80000001,0x007fffff,0x00800000,0x3f800000,0x3f800001,MAX,MAX|0x80000000]
def rv(r,e=False):
 if e:return r.choice(EDGE) if r.randrange(3)==0 else (r.randrange(2)<<31)|(r.randrange(255)<<23)|r.randrange(1<<23)
 return bits(r.randrange(-4096,4097)/256)
def mut(r,a,k,e=False):
 b=list(a)
 for i in r.sample(range(len(b)),min(k,len(b))):b[i]=rv(r,e)
 return tuple(b)
def run():
 r=random.Random(20261222);single={};hist={};named={};rounds=Counter()
 for d in (1,8,64,768):
  t=Counter()
  for i in range(1024):
   e=i%8==0;q=tuple(rv(r,e) for _ in range(d));x=tuple(rv(r,e) for _ in range(d));Q=mut(r,q,1+i%min(d,8),e) if i%4!=0 else q;X=mut(r,x,1+i%min(d,8),e) if i%4!=1 else x
   check(q,x,Q,X,cert(q,x,Q,X),t)
  single[str(d)]=dict(t);print('single',d,dict(t),flush=True);t=Counter()
  for i in range(32):
   q0=tuple(rv(r) for _ in range(d));x0=tuple(rv(r) for _ in range(d));q,x=q0,x0;s0=dot(vals(q),vals(x));bp=xp=qp=ds=0
   for j in range(64):
    if j==63 and i%4==0:Q,X=q0,x0
    else:Q=mut(r,q,1+j%min(d,4)) if j%3!=0 else q;X=mut(r,x,1+j%min(d,4)) if j%3!=1 else x
    c=cert(q,x,Q,X);bp+=check(q,x,Q,X,c,t);xp+=c[0];qp+=c[1];ds+=c[3]-c[2];net=cert(q0,x0,Q,X)
    assert net[0]<=xp and net[1]<=qp and ds==net[3]-s0 and abs(ds)<=bp and abs(ds)<=net[4]
    t['net_strictly_tighter']+=net[4]<bp;t['path_strictly_tighter']+=bp<net[4];t['net_zero_path_nonzero']+=net[0]==net[1]==0 and xp+qp>0
    z=iv(s0,min(bp,net[4]));rn=refround(refdot(Q,X));assert z is not None and finite(rn) and fr(z[0])<=fr(rn)<=fr(z[1]);t['cumulative_checks']+=1;q,x=Q,X
  hist[str(d)]=dict(t);print('history',d,dict(t),flush=True)
 for b in [0,1,2,0x007ffffe,0x007fffff,0x00800000,0x3f7fffff,0x3f800000,0x3f800001,MAX]+[r.randrange(MAX+1) for _ in range(1024)]:
  m=(fr(b)+(F(2**128) if b==MAX else fr(b+1)))/2;z=int(m*P)
  for v in (z-1,z,z+1):
   for sign in (1,-1):assert rnd(v*sign)==refround(F(v*sign,P));rounds['midpoint_checks']+=1
 for bad in (0x7f800000,0xff800000,0x7fc00000,0x7f800001,-1,1<<32):
  try:dec(bad)
  except ValueError:rounds['invalid_bits_rejected']+=1
  else:raise AssertionError('bad bits')
 c=cert((bits(1),),(bits(1),),(bits(2),),(bits(2),));assert F(c[4],P)==3 and F(c[5],P)==2;named['cross_term']={'true_delta':'3','stale_bound':'2','safe_bound':'3'}
 q=(bits(1),bits(2**-24),bits(2**-48));x=(bits(1),bits(1),bits(0));X=(bits(1),bits(1),bits(1));c=cert(q,x,q,X);delta=c[3]-c[2];assert delta==P//2**48 and fr(rnd(c[3]))-fr(rnd(c[2]))==F(1,2**23);assert iv(c[2],delta)[1]==rnd(c[3]);named['rounding_jump']={'real_delta':'2^-48','coordinate_local_bound':'2^-48','delivered_delta':'2^-23','ratio':2**25}
 z=P+(P>>24)+(P>>80);assert bits(float(F(z,P)))!=rnd(z);named['double_rounding']={'exact_rn_bits':hex(rnd(z)),'via_f64_bits':hex(bits(float(F(z,P))))}
 for request in (9e-8,1e-8):
  rq=fl(bits(request));new=bits(1+rq);named[str(request)]={'requested':str(fr(bits(request))),'realized':str(fr(new)-1)}
 return {'seed':20261222,'single_cases':single,'histories':hist,'rounding':dict(rounds),'named':named}
if __name__=='__main__':
 out=run();Path(__file__).with_name('chiasma_bci02_numerical_bloodstream_results.json').write_text(json.dumps(out,indent=2)+'\n')
