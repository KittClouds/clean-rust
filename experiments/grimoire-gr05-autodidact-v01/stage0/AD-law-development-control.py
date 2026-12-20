"""Reduced finite four-valued propositional law acquisition; no native K0 execution.
Python 3, stdlib. Node budgets count variable and connective occurrences.
Binary AND/OR commutativity is supplied identically to every arm.
"""
import itertools as it, collections as co, functools as ft, json, random, time
from pathlib import Path

def var(i): return (0,i)
def neg(a): return (1,a)
def binop(o,a,b): return (o,*sorted((a,b)))
@ft.lru_cache(None)
def size(t): return 1 if t[0]==0 else 1+sum(map(size,t[1:]))
@ft.lru_cache(None)
def occ(t):
    if t[0]==0:return (t[1],)
    return sum(map(occ,t[1:]),())
def scalar(t,world):
    o=t[0]
    if o==0:return world[t[1]]
    a=scalar(t[1],world)
    if o==1:return a[::-1]
    b=scalar(t[2],world)
    return (a[0]&b[0],a[1]|b[1]) if o==2 else (a[0]|b[0],a[1]&b[1])

def sigfn(v):
    worlds=list(it.product(list(it.product(range(2),repeat=2)),repeat=v))
    atoms=[tuple(sum(w[i][j]<<k for k,w in enumerate(worlds)) for j in range(2)) for i in range(v)]
    @ft.lru_cache(None)
    def sig(t):
        o=t[0]
        if o==0:return atoms[t[1]]
        a=sig(t[1])
        if o==1:return a[::-1]
        b=sig(t[2]);return (a[0]&b[0],a[1]|b[1]) if o==2 else (a[0]|b[0],a[1]&b[1])
    return worlds,sig

def matches(p,t,env):
    if p[0]==0:
        i=p[1]
        if i in env:
            if env[i]==t: yield env
        else:yield {**env,i:t}
        return
    if p[0]!=t[0]:return
    if p[0]==1:yield from matches(p[1],t[1],env);return
    for a,b in ((t[1],t[2]),(t[2],t[1])) if t[1]!=t[2] else ((t[1],t[2]),):
        for e in matches(p[1],a,env):yield from matches(p[2],b,e)
def fmt(t):
    if t[0]==0:return chr(97+t[1])
    if t[0]==1:return '!'+fmt(t[1])
    return '('+fmt(t[1])+('&' if t[0]==2 else '|')+fmt(t[2])+')'

def index(rules):
    idx=co.defaultdict(list)
    for l,r in rules:idx[l[0]].append((l,r))
    return idx

def redex(t,idx):
    return any(size(l)<=size(t) and next(matches(l,t,{}),None) is not None for l,r in idx[t[0]])
def contains_redex(t,idx):return redex(t,idx) or (t[0]!=0 and any(contains_redex(c,idx) for c in t[1:]))

def enumerate_terms(v,budget,rules=(),semantic=False):
    worlds,sig=sigfn(v);idx=index(rules);levels=[[],[var(i) for i in range(v)]]
    seen={sig(t) for t in levels[1]};rows=[{'size':1,'constructed':v,'retained':v,'distinct_semantics_cumulative':len(seen)}]
    for k in range(2,budget+1):
        cand={neg(t) for t in levels[k-1]}
        for i in range(1,(k-1)//2+1):
            j=k-1-i
            for a,b in (it.combinations_with_replacement(levels[i],2) if i==j else it.product(levels[i],levels[j])):
                for o in (2,3):cand.add(binop(o,a,b))
        retained=[]
        for t in sorted(cand):
            if redex(t,idx):continue
            s=sig(t)
            if semantic and s in seen:continue
            retained.append(t);seen.add(s)
        levels.append(retained);rows.append({'size':k,'constructed':len(cand),'retained':len(retained),'distinct_semantics_cumulative':len(seen)})
    return levels,rows,sig

def learn(levels,sig,worlds,prior=()):
    terms=sum(levels,[]);groups=co.defaultdict(list)
    for t in terms:groups[sig(t)].append(t)
    # only rank-decreasing rules safe under arbitrary nonempty term substitution
    proposals=[]
    for group in groups.values():
        group.sort(key=lambda t:(size(t),t))
        for l in group:
            for r in group:
                if size(r)>=size(l):break
                if not (co.Counter(occ(r))-co.Counter(occ(l))):
                    proposals.append((l,r));break
    idx=index(prior);added=[];checked=0
    for l,r in sorted(proposals,key=lambda lr:(size(lr[0]),size(lr[1]),lr)):
        if contains_redex(l,idx):continue
        # independent scalar truth-table verification, not just bit signature equality
        assert all(scalar(l,w)==scalar(r,w) for w in worlds)
        checked+=len(worlds);idx[l[0]].append((l,r));added.append((l,r))
    return list(prior)+added, {'terms':len(terms),'semantic_classes':len(groups),'shrinking_proposals':len(proposals),'added_rules':len(added),'scalar_checks':checked,'rules':[fmt(l)+' -> '+fmt(r) for l,r in added]}

def main():
    worlds,sig=sigfn(3)
    l1,_,s1=enumerate_terms(3,5)
    r1,d1=learn(l1,s1,worlds)
    l2,rows2,s2=enumerate_terms(3,7,r1)
    r2,d2=learn(l2,s2,worlds,r1)
    l2raw,rowsraw,sraw=enumerate_terms(3,7)
    # observation-only equality risk: choose min representative per projected signature
    terms=sorted(sum(l2raw,[]),key=lambda t:(size(t),t));rng=random.Random(20261215)
    obs={"classical_only":[i for i,w in enumerate(worlds) if all(p+n==1 for p,n in w)],"eight_signed":rng.sample(range(64),8)}
    risk={}
    for label,inds in obs.items():
        mask=sum(1<<i for i in inds);groups={};count=bad=0
        for t in terms:
            s=sraw(t);k=tuple(x&mask for x in s)
            if k not in groups:groups[k]=t
            else:
                count+=1;bad+=s!=sraw(groups[k])
        risk[label]={'candidate_equalities':count,'false_universal_equalities':bad,'worlds':inds}
    arms={};signatures={}
    for name,rules,sem in [('commutativity_only',(),False),('learned_generation_1',r1,False),('learned_generations_1_2',r2,False),('exact_signature_dp',(),True),('signature_dp_plus_learned',r2,True)]:
        t0=time.perf_counter();l,rows,s=enumerate_terms(4,9,rules,sem);dt=time.perf_counter()-t0
        signatures[name]=[{s(t) for level in l[:k+1] for t in level} for k in range(1,10)]
        arms[name]={'rows':rows,'constructed':sum(r['constructed'] for r in rows),'retained':sum(r['retained'] for r in rows),'elapsed_s_diagnostic':dt}
    base=signatures['commutativity_only']
    for n,ss in signatures.items():assert ss==base,n
    result={'stage1':d1,'stage2':d2,'stage2_raw_constructed':sum(r['constructed'] for r in rowsraw),'stage2_with_prior_constructed':sum(r['constructed'] for r in rows2),'sparse_equality_risk':risk,'heldout_4_variables_size9':arms,'coverage_exact_at_each_bound':True,'scope':'pure constant-free propositional AND/OR/NOT, 3-variable training, 4-variable larger bounded census; no quantifiers, admission, native runtime or autonomous task stream.'}
    out=Path(__file__).with_name('AD-law-development-control-results.json');out.write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
if __name__=='__main__':main()
