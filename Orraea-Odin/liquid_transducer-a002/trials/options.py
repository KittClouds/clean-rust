"""Each reviewed option on its own, on development streams 1..200, using the lst-a001 model."""
from pathlib import Path
import importlib.util
from concurrent.futures import ProcessPoolExecutor
sp=importlib.util.spec_from_file_location('o',str(Path(__file__).resolve().parents[2]/'liquid_transducer/oracles/verify_lst.py')); o=importlib.util.module_from_spec(sp); sp.loader.exec_module(o)
A,B,C,D=o.A,o.B,o.C,o.D
class V(o.Cell):
    def __init__(s,**k):
        super().__init__(); s.o=k; s.m=16<<8; s.since=0; s.ring=[0]*64
    def allowed(s):
        mu=s.m>>8 if s.o.get('slow')=='new' else s.mu
        return 3+((mu>=20)+(mu>=26) if s.o.get('miss') else 0)
    def adopt(s,r): super().adopt(r); s.m=max(s.m,12<<8)
    def forget(s): super().forget(); s.since=0
    def tick(s,addr,want):
        k=s.o
        s.ring=(s.ring+[s.rule[addr]!=want])[-64:]
        if s.phase==o.CRYSTAL and k.get('slow','a001')!='a001':
            out=s.rule[addr]; wrong=out!=want; e=256 if wrong else 0
            s.committed+=1; s.fast=max(0,s.fast+(4 if wrong else -2)); quiet=s.slow==0
            if k['slow']=='new':
                s.slow=max(0,s.slow+e-(s.m>>8)-k['slack'])
                if quiet: s.m=max(12<<8,s.m+(((e<<8)-s.m)>>8))
                al=k['alarm']
            else:
                s.slow=max(0,s.slow+min(80,e-s.mu-28)); al=900
                if s.slow==0: s.mu+=(4*sum(s.ring)-s.mu)>>4
            ev=o.ABRUPT if s.fast>=14 else o.GRADUAL if s.slow>=al else 0
            if ev: s.keep({i:s.rule[i] for i in s.evidence}); s.forget()
            return out,ev,0,False
        if s.phase==o.LIQUID and s.kept and s.probe>=24 and k.get('rearm'):
            s.since+=1
            if s.since>=k['rearm']: s.since=0; s.probe=0; s.miss=[0]*len(s.kept)
        # probe with adjustable misses
        if s.phase!=o.CRYSTAL and s.kept and s.probe==23:
            miss=[m+(r.get(addr)!=want) for m,r in zip(s.miss,s.kept)]; b=min(range(len(miss)),key=miss.__getitem__)
            if 3<miss[b]<=s.allowed():
                out=s.rule[addr]; s.committed+=1; s.adopt(s.kept[b]); s.slot=b; return out,o.WAKE,0,False
        r=super().tick(addr,want)
        if r[1]==o.CRYSTALLIZED: s.m=max(12,s.mu)<<8
        return r
def life(seed,k,noise):
    g=o.Rng(seed); x=[g.next()>>63 for _ in range(2560)]; cx=[g.next()>>63 for _ in range(2560)]; c=V(**k)
    n=dict.fromkeys('hits glitch ramp awake dfalse false crys wrong ret'.split(),0); 
    for t in range(2560):
        a=x[t]|(x[t-1]<<1 if t>=1 else 0)|(x[t-2]<<2 if t>=2 else 0)|cx[t]<<3
        dr,no=g.below(256),g.below(100)<noise; ramp=1024<=t<1280
        law=A if t<512 else B if t<1024 else (C if dr<t-1024 else B) if ramp else C if t<1536 else A if t<2048 else D
        y=law>>a&1; seen=y^(no or t in o.GLITCH); bef=c.lut() if c.phase==2 else 0
        out,ev,_,_=c.tick(a,seen); n['hits']+=out==y; n['ret']+=(out==y and 1536<=t<1600)
        if ev in(3,4): n['glitch']+=any(q<=t<q+8 for q in(300,800,1800)); n['false']+=not ramp and o.dist(bef,law)==0
        elif ev==2: n['ramp']+=ramp; n['crys']+=not ramp; n['wrong']+=not ramp and o.dist(c.lut(),law)>0
        elif ev==5:
            own=min((A,B,C,D),key=lambda w:o.dist(c.lut(),w))==law; n['awake']+=1536<=t<2048 and own; n['dfalse']+=t>=2048 and not own
    n['ok']=n['hits']>=2350 and n['awake']>=1 and not(n['glitch'] or n['ramp'] or n['dfalse']); n['woke']=n.pop('awake')>0
    return n
def small(seed,k,noise,d=1):
    g=o.Rng(seed+90000); new=o.flip(g,A,d); c=V(**k); h=0; melts=0
    for t in range(1920):
        a=g.below(16); L=A if t<640 else new; y=L>>a&1; out,ev,_,_=c.tick(a,y^(g.below(100)<noise)); melts+=ev in(3,4) and t>=640
        if t>=640 and ((A^new)>>a)&1: h+=out==y; c.nn=getattr(c,'nn',0)+1
    return h/c.nn,melts,sum(b<<i for i,b in enumerate(c.rule[:16]))==new
def job(a):
    f,s,k,n=a; return f(s,k,n)
if __name__=='__main__':
    N=dict(slow='new',slack=8,alarm=1900); K={'a001':{},'review mu':dict(slow='review'),'recal 8/1900':N,'recal 12/1900':dict(N,slack=12),'recal 16/1400':dict(N,slack=16,alarm=1400),
     'rearm':dict(rearm=64),'recal+rearm':dict(N,rearm=64),'recal+miss':dict(N,miss=1),'recal+both':dict(N,rearm=64,miss=1),'recal12+rearm':dict(N,slack=12,rearm=64)}
    J=[(f,s,k,n) for k in K.values() for f in (life,small) for n in (5,10) for s in range(1,201)]
    with ProcessPoolExecutor(12) as p: R=list(p.map(job,J,chunksize=20))
    i=0
    for name in K:
        for f in ('life','small'):
            for n in (5,10):
                r=R[i:i+200]; i+=200
                if f=='life': print(f'{name:14} life {n:2}%',{q:sum(x[q] for x in r) for q in r[0]})
                else: print(f'{name:14} one answer changed {n:2}%: right on it {sum(x[0] for x in r)/2:.1f}%, melts {sum(x[1] for x in r)}, rule correct at end {sum(x[2] for x in r)}/200')
