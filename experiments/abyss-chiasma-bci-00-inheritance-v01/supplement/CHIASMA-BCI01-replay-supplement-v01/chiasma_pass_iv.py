"""CHIASMA BCI-01 Pass IV. Exact rational geometry, seed 20261214.
Independent H-rep vertex enumeration vs incremental polygon clipping.
No real vectors, floating-point certification, timing or native implementation.
"""
from fractions import Fraction as F
from itertools import combinations, product
from random import Random
import json
from pathlib import Path
R=Random(20261214)
SQUARE=[(F(-1),F(-1)),(F(1),F(-1)),(F(1),F(1)),(F(-1),F(1))]
BOX=[(1,0,1),(-1,0,1),(0,1,1),(0,-1,1)]
def dot(a,p): return sum(x*y for x,y in zip(a,p))
def clip(poly,h):
    a,b,c=h
    if not poly:return []
    out=[]
    for p,q in zip(poly,poly[1:]+poly[:1]):
        d=a*p[0]+b*p[1]-c;e=a*q[0]+b*q[1]-c
        if d<=0:out.append(p)
        if (d<0<e) or (e<0<d):
            t=d/(d-e);out.append(tuple(x+t*(y-x) for x,y in zip(p,q)))
    return list(dict.fromkeys(out))
def verts(hs):
    out=set()
    for (a,b,c),(d,e,f) in combinations(hs,2):
        det=a*e-b*d
        if not det:continue
        p=(F(c*e-b*f,det),F(a*f-c*d,det))
        if all(x*p[0]+y*p[1]<=z for x,y,z in hs):out.add(p)
    return out
def bounds(poly,v,c=0):
    if not poly:return None
    vals=[c+dot(v,p) for p in poly];return min(vals),max(vals)
def row():return (R.randint(-5,5),R.randint(-5,5))
def nonzero():
    a=row()
    while a==(0,0):a=row()
    return a
# A: shared residual vs independent marginal bounds, integer exact corner oracle.
A={}
for family in ('shared','independent','opposed'):
    d=dict(cases=0,strict_tighter=0,independent_certified=0,joint_certified=0,additional=0,zero_joint_width=0)
    for _ in range(512):
        u=[R.randint(-5,5) for _ in range(4)]
        if family=='shared':v=[x+R.randint(-1,1) for x in u]
        elif family=='opposed':v=[-x for x in u]
        else:v=[R.randint(-5,5) for _ in u]
        gap=R.randint(1,25)
        rad=sum(abs(x-y) for x,y in zip(u,v));box=sum(map(abs,u))+sum(map(abs,v))
        vals=[gap+dot([x-y for x,y in zip(u,v)],p) for p in product((-1,1),repeat=4)]
        assert (min(vals),max(vals))==(gap-rad,gap+rad)
        assert rad<=box
        d['cases']+=1;d['strict_tighter']+=rad<box;d['independent_certified']+=gap>box;d['joint_certified']+=gap>rad;d['additional']+=gap>rad and gap<=box;d['zero_joint_width']+=rad==0
    A[family]=d
# B: anchor always eligible, challenger eligible iff h(z)<=0. Strict ranking.
# Ref: enumerate exact vertices of conditioned domain; compare clipping and box.
B=dict(cases=0,empty_eligible=0,nonempty_eligible=0,strict_tighter=0,unconditional_joint_certified=0,marginal_certified=0,conditioned_certified=0,additional_vs_joint=0,additional_vs_marginal=0,nonempty_certified=0,exact_bounds_checks=0)
for _ in range(1024):
    u,v=nonzero(),nonzero();gap=R.randint(-5,15)
    # halfspace p dot z <= c; some thresholds deliberately impossible or vacuous.
    a,b=nonzero();c=R.randint(-8,8)
    h=(a,b,c);poly=clip(SQUARE,h);ref=verts(BOX+[h]);assert set(poly)==ref
    delta=tuple(x-y for x,y in zip(u,v));refb=bounds(ref,delta,gap);got=bounds(poly,delta,gap);assert got==refb
    unc=bounds(SQUARE,delta,gap)[0];marg=gap-sum(map(abs,u))-sum(map(abs,v))
    valid=got is None or got[0]>0
    assert not (unc>0 and not valid);assert not (marg>0 and not valid)
    B['cases']+=1;B['empty_eligible']+=not poly;B['nonempty_eligible']+=bool(poly);B['strict_tighter']+=bool(poly) and got[0]>unc
    B['unconditional_joint_certified']+=unc>0;B['marginal_certified']+=marg>0;B['conditioned_certified']+=valid;B['additional_vs_joint']+=valid and unc<=0;B['additional_vs_marginal']+=valid and marg<=0;B['nonempty_certified']+=bool(poly) and valid;B['exact_bounds_checks']+=1
# C: continuing closed halfspace receipts in fixed latent frame; score changes
# via affine row updates (query/score functional changes, not source mutations).
# independent reference retains complete constraint history, re-enumerates vertices.
# Include feasible trajectories through z=(0,0), and invalid receipts at final step.
C=dict(trajectories=128,steps=0,valid_steps=0,invalid_steps=0,vertex_set_checks=0,score_bound_checks=0,conditioned_tighter=0,history_free_transitions=0,changed_verdicts=0,invalid_detected=0,degenerate_nonempty=0)
for i in range(C['trajectories']):
    poly=SQUARE[:];hist=BOX[:];v=nonzero();gap=R.randint(-4,4);prev=None
    for t in range(12):
        a,b=nonzero();c=R.randint(0,6)
        if t==11 and i%2==0:a,b,c=1,0,-2
        h=(a,b,c);poly=clip(poly,h);hist.append(h);ref=verts(hist);assert set(poly)==ref
        e=row();v=tuple(x+y for x,y in zip(v,e));gap+=R.randint(-2,2)
        got=bounds(poly,v,gap);truth=bounds(ref,v,gap);assert got==truth
        val='INVALID' if got is None else 'POS' if got[0]>0 else 'NONPOS' if got[1]<=0 else 'UNKNOWN'
        if got is not None:
            C['valid_steps']+=1;C['conditioned_tighter']+=got!=bounds(SQUARE,v,gap)
            C['degenerate_nonempty']+=len(poly)<3
            if prev is not None:C['changed_verdicts']+=val!=prev
        else:C['invalid_steps']+=1;C['invalid_detected']+=1
        prev=val;C['steps']+=1;C['vertex_set_checks']+=1;C['score_bound_checks']+=1;C['history_free_transitions']+=1
# D: exact adversarial geometry: convex hull fills a gap; wrong shared symbol
# aliasing erases true residual difference; exact clipping of line and point.
line=clip(SQUARE,(1,0,0));line=clip(line,(-1,0,0));assert set(line)=={(F(0),F(-1)),(F(0),F(1))}
point=clip(clip(line,(0,1,0)),(0,-1,0));assert point==[(F(0),F(0))]
# Two feasible points -1,+1 vs interval [-1,1] with equality receipt z=0.
assert not any(x==0 for x in (-1,1)) and -1<=0<=1
# independent errors e1,e2 in [-1,1]: true gap=1+e1-e2 min=-1; alias falsely min=1.
assert min(1+x-y for x,y in product((-1,1),repeat=2))==-1
D={'disconnected_hull_false_receipt':True,'false_shared_symbol_min_true':-1,'false_shared_symbol_min_claimed':1,'line_vertices':len(line),'point_vertices':len(point)}
# E: invertible affine frame transport. Vertex map vs independently transformed
# halfspace representation, followed by a closed receipt. Track box relaxation.
def transform(p,M,d):return tuple(dot(r,p)+b for r,b in zip(M,d))
def transport_h(h,M,d):
    (a,b),(c,e)=M;det=a*e-b*c;assert abs(det)==1
    u,v,w=h; n=(F(u*e-v*c,det),F(-u*b+v*a,det))
    return (*n,w+dot(n,d))
def bbox(poly):
    if not poly:return []
    xs,ys=zip(*poly);return list(dict.fromkeys([(min(xs),min(ys)),(max(xs),min(ys)),(max(xs),max(ys)),(min(xs),max(ys))]))
E=dict(trajectories=64,steps=0,nonempty=0,empty=0,box_false_nonempty=0,strict_bound_improvement=0,exact_vertex_checks=0,exact_support_checks=0)
for i in range(64):
    poly=SQUARE[:];box=SQUARE[:];hs=BOX[:]
    for t in range(8):
        M=R.choice([((1,1),(0,1)),((1,0),(-1,1)),((0,-1),(1,0)),((-1,0),(0,1))]);d=row()
        poly=[transform(p,M,d) for p in poly];box=bbox([transform(p,M,d) for p in box]);hs=[transport_h(h,M,d) for h in hs]
        a,b=nonzero();c=R.randint(-4,12)
        h=(a,b,c);poly=clip(poly,h);box=bbox(clip(box,h));hs.append(h)
        ref=verts(hs);assert set(poly)==ref
        v=nonzero();exact=bounds(poly,v);outer=bounds(box,v);assert exact==bounds(ref,v)
        if exact is not None:
            assert outer is not None and outer[0]<=exact[0]<=exact[1]<=outer[1]
            E['nonempty']+=1;E['strict_bound_improvement']+=exact!=outer
        else:
            E['empty']+=1;E['box_false_nonempty']+=bool(box)
        E['steps']+=1;E['exact_vertex_checks']+=1;E['exact_support_checks']+=1
# E2: separate feasible-conditioned cohort. Hidden planted point used only to
# generate consistent receipts; observers receive just transformations/halfspaces.
E2=dict(trajectories=64,steps=0,nonempty=0,strict_bound_improvement=0,exact_vertex_checks=0,exact_support_checks=0)
for i in range(64):
    poly=SQUARE[:];box=SQUARE[:];hs=BOX[:];w=(F(0),F(0))
    for t in range(8):
        M=R.choice([((1,1),(0,1)),((1,0),(-1,1)),((0,-1),(1,0)),((-1,0),(0,1))]);d=row()
        w=transform(w,M,d);poly=[transform(p,M,d) for p in poly];box=bbox([transform(p,M,d) for p in box]);hs=[transport_h(h,M,d) for h in hs]
        a,b=nonzero();c=dot((a,b),w)+R.randint(0,5);h=(a,b,c)
        poly=clip(poly,h);box=bbox(clip(box,h));hs.append(h)
        ref=verts(hs);assert set(poly)==ref and poly
        v=nonzero();exact=bounds(poly,v);outer=bounds(box,v);assert exact==bounds(ref,v)
        assert outer is not None and outer[0]<=exact[0]<=exact[1]<=outer[1]
        E2['steps']+=1;E2['nonempty']+=1;E2['strict_bound_improvement']+=exact!=outer;E2['exact_vertex_checks']+=1;E2['exact_support_checks']+=1
# F: phase circle support versus independent coordinate box. Exact squared
# comparisons avoid evaluating irrational square roots; integer thresholds.
P=dict(cases=0,phase_certified=0,box_certified=0,additional=0,strictly_tighter=0)
for a,b in product(range(-10,11),repeat=2):
    for margin in range(1,22):
        phase=margin*margin>a*a+b*b;box=margin>abs(a)+abs(b)
        assert not box or phase
        P['cases']+=1;P['phase_certified']+=phase;P['box_certified']+=box;P['additional']+=phase and not box;P['strictly_tighter']+=a*b!=0
res={'seed':20261214,'A_shared_residual':A,'B_conditioned_ranking':B,'C_continuing_geometry':C,'D_negative_controls':D,'E_affine_transport':E,'E2_feasible_affine_transport':E2,'F_phase_support':P,'assertion_failures':0}
Path(__file__).with_name('chiasma_pass_iv_results.json').write_text(json.dumps(res,indent=2)+'\n')
print(json.dumps(res,indent=2))
