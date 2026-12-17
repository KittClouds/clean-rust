"""Study of affine pullback certificates including singular maps.
Reuse frozen Pass V dual generator/checker; separately coded exact polygon image reference.
No native execution. Run without -O; inherited checker uses assertions.
"""
from fractions import Fraction as Q
from random import Random
from collections import Counter
from pathlib import Path
import json,copy,hashlib
import chiasma_pass_v as donor

def dot(a,b):return sum(x*y for x,y in zip(a,b))
def mv(M,x):return tuple(dot(a,x) for a in M)
def add(a,b):return tuple(x+y for x,y in zip(a,b))
def cross(o,a,b):return (a[0]-o[0])*(b[1]-o[1])-(a[1]-o[1])*(b[0]-o[0])
def hull(ps):
    ps=sorted(set(ps))
    if len(ps)<=1:return ps
    lo=[];hi=[]
    for p in ps:
        while len(lo)>1 and cross(lo[-2],lo[-1],p)<=0:lo.pop()
        lo.append(p)
    for p in reversed(ps):
        while len(hi)>1 and cross(hi[-2],hi[-1],p)<=0:hi.pop()
        hi.append(p)
    return lo[:-1]+hi[:-1]
def clip(poly,h):
    if not poly:return []
    out=[]
    for a,b in zip(poly,poly[1:]+poly[:1]):
        da=dot(h[:2],a)-h[2];db=dot(h[:2],b)-h[2]
        if da<=0:out.append(a)
        if da*db<0:
            t=da/(da-db);out.append(tuple(x+t*(y-x) for x,y in zip(a,b)))
    return hull(out)
def reference(hs,M,d,receipt,u):
    poly=[(Q(-1),Q(-1)),(Q(1),Q(-1)),(Q(1),Q(1)),(Q(-1),Q(1))]
    for h in hs[4:]:poly=clip(poly,h)
    image=hull(add(mv(M,p),d) for p in poly)
    post=clip(image,receipt)
    return None if not post else max(dot(u,p) for p in post)
def pullback(M,d,r):return tuple(dot(r[:2],c) for c in zip(*M))+(r[2]-dot(r[:2],d),)
def compile_case(hs,M,d,receipt,u):
    E=hs+[pullback(M,d,receipt)];v=tuple(dot(u,c) for c in zip(*M));c=dot(u,d)
    p=donor.geometric_compile(E,v)
    return {'proof':p,'result':None if p['status']=='EMPTY' else str(Q(p['upper'])+c)}
def verify(hs,M,d,receipt,u,packet):
    try:
        E=hs+[pullback(M,d,receipt)];v=tuple(dot(u,c) for c in zip(*M));c=dot(u,d);p=packet['proof']
        if not donor.geometric_check(E,v,p):return False
        return packet['result'] is None if p['status']=='EMPTY' else Q(packet['result'])==Q(p['upper'])+c
    except (ValueError,TypeError,KeyError,ZeroDivisionError):return False
def run():
    r=Random(20261215);cnt=Counter();ranks=Counter();named={}
    row=lambda:tuple(r.randint(-3,3) for _ in range(2))
    for i in range(384):
        k=i%3
        if k==0:M=((0,0),(0,0))
        elif k==1:
            a,b=row(),row()
            while not any(a):a=row()
            while not any(b):b=row()
            M=tuple(tuple(x*y for y in b) for x in a)
        else:
            M=(row(),row())
            while M[0][0]*M[1][1]-M[0][1]*M[1][0]==0:M=(row(),row())
        ranks[k]+=1;d=row();receipt=(*row(),r.randint(-6,6));u=row()
        components=[donor.BOX+[(*row(),r.randint(-4,5)) for _ in range(r.randrange(4))] for _ in range(1+r.randrange(3))]
        vals=[];expected=[];packets=[]
        for hs in components:
            p=compile_case(hs,M,d,receipt,u);assert verify(hs,M,d,receipt,u,p)
            v=None if p['result'] is None else Q(p['result']);ref=reference(hs,M,d,receipt,u);assert v==ref
            vals.append(v);expected.append(ref);packets.append(p);cnt['component_checks']+=1;cnt['empty_components']+=v is None
            b=copy.deepcopy(p);b['proof']['lambda'][0]='-1';assert not verify(hs,M,d,receipt,u,b);cnt['negative_multiplier_rejected']+=1
            b=copy.deepcopy(p);b['result']='0' if v is None else str(v+1);assert not verify(hs,M,d,receipt,u,b);cnt['wrong_transported_bound_rejected']+=1
        result=max((v for v in vals if v is not None),default=None);ref=max((v for v in expected if v is not None),default=None);assert result==ref
        cnt['union_checks']+=1;cnt['empty_unions']+=result is None
        if k not in named and result is not None:named[k]={'M':M,'d':d,'receipt':receipt,'direction':u,'components':components,'packets':packets}
    return {'seed':20261215,'cases':384,'map_ranks':dict(ranks),'counts':dict(cnt),'named':named,'donor_sha256':hashlib.sha256(Path(donor.__file__).read_bytes()).hexdigest(),'limits':'same author, frozen Pass V dual generator/checker reused; bounded rational 2D, single affine step and halfspace receipt, no native or general nonlinear claim'}
if __name__=='__main__':
    result=run();Path(__file__).with_name('chiasma_bci01_geometric_study_results.json').write_text(json.dumps(result,indent=2)+'\n');print({k:v for k,v in result.items() if k!='named'})
