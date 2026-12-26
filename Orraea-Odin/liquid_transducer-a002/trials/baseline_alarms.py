"""Which alarm melts a crystal, and what each baseline rule does to it. Development streams 1..200, lst-a001 model."""
from pathlib import Path
# which alarm fires, and what each baseline rule does. dev seeds only
import sys,importlib.util
from concurrent.futures import ProcessPoolExecutor
sp=importlib.util.spec_from_file_location('o',str(Path(__file__).resolve().parents[2]/'liquid_transducer/oracles/verify_lst.py')); o=importlib.util.module_from_spec(sp); sp.loader.exec_module(o)
def rs(v,s): return (v+(1<<s>>1))>>s if v>=0 else -((-v+(1<<s>>1))>>s)
def run(mode,noise,d,seed,T=2048,cap=80,slack=28,alarm=900,fast=True,ramp=False):
    r=o.Rng(seed); law=o.A; new=o.flip(r,law,d) if d else law
    # frozen crystal of A after 512 calm ticks of noise, then change at t=0
    mu=4*round(64*noise/1000); mu16=mu*16; ring=[0]*64
    for i in range(64): ring[i]=r.below(1000)<noise
    f=s=0; W=512 if d else 0; mus=0;n=0
    for t in range(-W,T):
        a=r.below(16); L=new if t>=0 else law
        if ramp and 0<=t<512: L=new if r.below(512)<t else law
        w=((law>>a)^(L>>a))&1^(r.below(1000)<noise)
        ring[(t)%64]=w
        f=max(0,f+(4 if w else -2)); e=256 if w else 0
        s=max(0,s+min(cap,e-mu-slack))
        if mode=='a001':
            if s==0 and e<=mu+28: mu+=(e-mu)>>6
        elif s==0:
            win=4*sum(ring)
            if mode=='review': mu+=(win-mu)>>4
            elif mode=='round': mu+=rs(win-mu,4)
            elif mode=='fine': mu16+=win-mu; mu=mu16>>4
        mus+=mu;n+=1
        af=fast and f>=14; as_=s>=alarm
        if af or as_:
            if t<0: f=s=0; continue   # restart; only post-change counted
            return ('F' if af else 'S'),t,mus/n
    return '-',T,mus/n
def job(a):
    mode,noise,d,kw=a
    R=[run(mode,noise,d,s,**kw) for s in range(1,201)]
    det=[x for x in R if x[0]!='-']
    return a,sum(x[0]=='F' for x in R),sum(x[0]=='S' for x in R),sorted(x[1] for x in R)[100],sum(x[2] for x in R)/200
if __name__=='__main__':
    J=[]
    for fast in (True,False):
        for noise in (50,100,200):
            for d in (0,1,2,4):
                for m in ('a001','review','round','fine'): J.append((m,noise,d,dict(fast=fast)))
    with ProcessPoolExecutor(10) as p:
        print('mode noise/1000 changed | melts by fast, by slow (of 200), median tick, mean mu')
        for (m,n,d,k),F,Sl,med,mu in p.map(job,J): print('both ' if k['fast'] else 'slow-only',f'{m:7} {n:4} d={d} | F {F:3} S {Sl:3} med {med:5} mu {mu:5.1f}')
