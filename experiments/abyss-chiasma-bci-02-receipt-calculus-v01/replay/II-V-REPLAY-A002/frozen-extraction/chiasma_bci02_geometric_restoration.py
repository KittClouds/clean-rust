"""Receipt Calculus III, bounded rational 2D retraction chamber. Assertion-enabled.
Fixed anchor-coordinate halfspaces; no transform revision or Farkas certificate generator.
"""
from fractions import Fraction as Q
from itertools import combinations
from collections import Counter
from random import Random
from pathlib import Path
import json
BOX={-4:(1,0,2),-3:(-1,0,2),-2:(0,1,2),-1:(0,-1,2)}
def dot(h,p):return h[0]*p[0]+h[1]*p[1]
def vertices(rows):
    out=set()
    for a,b in combinations(rows.values(),2):
        d=a[0]*b[1]-a[1]*b[0]
        if not d:continue
        p=(Q(a[2]*b[1]-a[1]*b[2],d),Q(a[0]*b[2]-a[2]*b[0],d))
        if all(dot(h,p)<=h[2] for h in rows.values()):out.add(p)
    return out
# Independent forward clipping, canonical extreme vertices incl degenerate segment/point.
def hull(pts):
    pts=sorted(set(pts))
    if len(pts)<=1:return pts
    def cross(a,b,c):return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    def half(seq):
        h=[]
        for p in seq:
            while len(h)>=2 and cross(h[-2],h[-1],p)<=0:h.pop()
            h.append(p)
        return h
    return half(pts)[:-1]+half(reversed(pts))[:-1]
def clip(poly,h):
    if not poly:return []
    result=[]
    for p,q in zip(poly,poly[1:]+poly[:1]):
        fp=dot(h,p)-h[2];fq=dot(h,q)-h[2]
        if fp<=0:result.append(p)
        if (fp<0 and fq>0) or (fp>0 and fq<0):
            t=Q(fp,fp-fq);result.append(tuple(a+t*(b-a) for a,b in zip(p,q)))
    return hull(result)
def ref(rows):
    p=[(Q(-2),Q(-2)),(Q(2),Q(-2)),(Q(2),Q(2)),(Q(-2),Q(2))]
    for i,h in sorted(rows.items()):
        if i>=0:p=clip(p,h)
    return set(p)
def verify_imp(rows,h,lam):
    return set(lam)<=set(rows) and all(v>=0 for v in lam.values()) and all(sum(v*rows[i][j] for i,v in lam.items())==h[j] for j in (0,1)) and sum(v*rows[i][2] for i,v in lam.items())<=h[2]
def implication(rows,h):
    # Direct dual search of 0/1/2 positive terms; no optimizer shared with checker.
    a,b,c=h
    if a==b==0:return {} if c>=0 else None
    for i,p in rows.items():
        if p[0]==p[1]==0:continue
        l=Q(a,p[0]) if p[0] else Q(b,p[1]);w={i:l}
        if verify_imp(rows,h,w):return w
    for (i,p),(j,q) in combinations(rows.items(),2):
        d=p[0]*q[1]-p[1]*q[0]
        if not d:continue
        w={i:Q(a*q[1]-b*q[0],d),j:Q(p[0]*b-p[1]*a,d)}
        if verify_imp(rows,h,w):return w
    return None

def repair(archive,active,previous):
    full=BOX|{i:archive[i] for i in active};live={i:full[i] for i in previous if i in full}|BOX
    restored=[]
    for i in sorted(active-set(live)):
        if not vertices(live) or implication(live,full[i]) is None:live[i]=full[i];restored.append(i)
    # If inconsistent, retain all active rows; no compaction or claim of certified emptiness.
    if not vertices(live):return full,{},restored,0
    removed=0
    for i in sorted(set(live)-set(BOX)):
        rest={j:h for j,h in live.items() if j!=i}
        if implication(rest,live[i]) is not None:live=rest;removed+=1
    proof={i:implication(live,full[i]) for i in active-set(live)}
    assert all(p is not None for p in proof.values())
    return live,proof,restored,removed

def verify(full,live,proof):
    return set(live)<=set(full) and all(full[i]==h for i,h in live.items()) and set(BOX)<=set(live) and set(proof)==set(full)-set(live) and all(verify_imp(live,full[i],p) for i,p in proof.items())

def run():
    rng=Random(20261221);c=Counter();example=None
    for k in range(48):
        archive={i:(rng.randrange(-2,3),rng.randrange(-2,3),rng.randrange(-3,5)) for i in range(8)}
        # forced independent duplicate receipt controls and contradiction recovery
        archive[0]=(1,0,0);archive[1]=(1,0,0);archive[2]=(-1,0,-1)
        active=set();live=BOX.copy();prev=ref(live)
        for t in range(32):
            i=t if t<8 else rng.randrange(8);old_active=active.copy();old_live=live.copy()
            active.symmetric_difference_update({i});full=BOX|{j:archive[j] for j in active}
            # include newly admitted receipt directly, so restoration counts are old archived rows only
            if i in active:live[i]=archive[i]
            live,proof,restored,removed=repair(archive,active,live)
            assert verify(full,live,proof)
            exact=ref(full);assert vertices(live)==exact==vertices(full)
            c['steps']+=1;c['empty_steps']+=not exact;c['invalid_to_feasible']+=not prev and bool(exact)
            c['restored_archived_rows']+=sum(j in old_active and j not in old_live for j in restored)
            c['deletions']+=removed;c['full_row_sum']+=len(full);c['live_row_sum']+=len(live);c['final_removal_proofs']+=len(proof)
            if proof:
                j=next(iter(proof));bad=dict(proof);bad.pop(j);assert not verify(full,live,bad);c['missing_proof_rejected']+=1
                bad=dict(proof);bad[j]={999:Q(1)};assert not verify(full,live,bad);c['foreign_premise_rejected']+=1
            if example is None and i not in active and any(j in old_active and j not in old_live and j in live for j in restored):example={'model':k,'step':t,'retracted':i,'old_live':sorted(old_live),'new_live':sorted(live),'restored':restored,'archive':archive}
            prev=exact
    return {'seed':20261221,'counts':dict(c),'named_restoration':example,'limits':'bounded rational 2D fixed anchor halfspaces and synthetic applicability. No transformations within this chamber, no Farkas proof for empty case; retain all active rows if empty. Exact independent clipping and candidate vertex enumeration same author. Recheck all omitted rows, no locality/efficiency claim.'}
if __name__=='__main__':
    r=run();Path(__file__).with_name('chiasma_bci02_geometric_restoration_results.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2))
