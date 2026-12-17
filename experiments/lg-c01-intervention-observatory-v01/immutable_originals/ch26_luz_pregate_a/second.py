import exp_ch26_price_of_tomorrow_v2 as a
from optics import *
import sys,subprocess,tempfile,struct
from pathlib import Path
@lru_cache(12000)
def ordered(x,t):
    r=set(features(x,t))
    for z,o,i,j,v,w in delta(x,t):
        if v:
            for k,c in [('F',v[0]),('L',v[-1])]:
                for b in (z,''):
                    for s in ('C'+u.category(c),'U'+c):r.add((b,'',k+s))
    return frozenset(r)
a.features=ordered
def cost2(g):
    z,o,c=g
    return cost((z,o,c[1:]))+2 if c[:1] in ('F','L') else cost(g)
a.cost=cost2
old=a.archive
def hybrid(X,C,name,seed):
    if name!='Hybrid':return old(X,C,name,seed)
    head=old(X,C,'Dreamer',seed)
    base=old(X,C,'Minimalist',seed)
    suffix=old(X,C,'Inventor',seed)[len(base):]
    k=0
    while k<len(suffix) and len(head)+k+3+suffix[k+2]<=a.CAP:k+=3+suffix[k+2]
    return head+suffix[:k]
a.archive=hybrid
a.policies.append('Hybrid')
if __name__=='__main__':
    if len(sys.argv)>1:(a.life1 if sys.argv[1]=='write' else a.life2)(Path(sys.argv[2]))
    else:
        with tempfile.TemporaryDirectory() as p:
            for m in ['write','read']:subprocess.run([sys.executable,__file__,m,p],check=True)
