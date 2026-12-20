"""Autodidact Dive: reduced controls, NOT native GRIMOIRE or independent holdout qualification.
Requires AD-law-development-control.py beside this file. Stdlib only.
"""
import importlib.util as iu, itertools as it, collections as co, functools as ft, json, time, random, hashlib
from pathlib import Path
P=Path(__file__).parent
spec=iu.spec_from_file_location('ad',P/'AD-law-development-control.py'); a=iu.module_from_spec(spec);spec.loader.exec_module(a)

def guard_control():
    worlds,_=a.sigfn(3); levels,_,sig=a.enumerate_terms(3,7)
    full=(1<<64)-1; classical=sum(1<<i for i,w in enumerate(worlds) if all(sum(x)==1 for x in w))
    terms=sorted(sum(levels,[]),key=lambda t:(a.size(t),t)); reps={}; pairs=[]
    for t in terms:
        p,n=sig(t); k=(p&classical,n&classical)
        if k not in reps: reps[k]=t;continue
        r=reps[k]; rp,rn=sig(r);eq=full^((p^rp)|(n^rn))
        if eq!=full:pairs.append((t,r,eq))
    # The guard grammar is declared: rectangular products of nonempty subsets of the four states.
    # Truth-table verifier supplies counterexamples to a proposed rectangle, never the hidden equality mask to the selector.
    atom_masks=[[sum(1<<i for i,w in enumerate(worlds) if (1<<(2*w[j][0]+w[j][1]))&m) for m in range(16)] for j in range(3)]
    guards=[]
    for masks in it.product(range(1,16),repeat=3):
        bits=atom_masks[0][masks[0]]&atom_masks[1][masks[1]]&atom_masks[2][masks[2]]
        cost=sum(m!=15 for m in masks); guards.append((bits,masks,cost))
    guards.sort(key=lambda g:(-g[0].bit_count(),g[2],g[1])); cache={}; records=[]
    for t,r,eq in pairs:
        if eq not in cache:
            bad=0; trials=0
            for bits,masks,cost in guards:
                if bits&bad:continue
                trials+=1; violation=bits&~eq
                if not violation:break
                bad|=violation&-violation
            assert bits and not bits&~eq
            # Verify largest coverage within chosen guard grammar, not a global optimum over all guard languages.
            assert bits.bit_count()==max(g[0].bit_count() for g in guards if not g[0]&~eq)
            # Oracle-based exact domain cover diagnostic, separate from CEGIS single-guard acquisition.
            residual=eq; cover=[]
            safe=[g for g in guards if not g[0]&~eq]
            while residual:
                g=max(safe,key=lambda g:((g[0]&residual).bit_count(),-g[2])); assert g[0]&residual
                cover.append(g[1]);residual&=~g[0]
            cache[eq]={'valid_assignments':eq.bit_count(),'largest_guard_assignments':bits.bit_count(),'guard_masks':masks,'verifier_calls':trials,'counterexamples':bad.bit_count(),'greedy_exact_cover_rectangles':len(cover)}
        records.append({'lhs':a.fmt(t),'rhs':a.fmt(r),**cache[eq]})
    return {'false_universal_classical_pairs':len(pairs),'distinct_equality_domains':len(cache),'max_guard_exact_domains':sum(x['largest_guard_assignments']==x['valid_assignments'] for x in cache.values()),'mean_coverage_single_guard':sum(x['largest_guard_assignments']/x['valid_assignments'] for x in records)/len(records),'mean_counterexamples':sum(x['counterexamples'] for x in records)/len(records),'max_counterexamples':max(x['counterexamples'] for x in records),'mean_cover_rectangles':sum(x['greedy_exact_cover_rectangles'] for x in records)/len(records),'records':records}

class BDD:
    def __init__(self,order):self.rank={v:i for i,v in enumerate(order)};self.nodes=[None,None];self.unique={};self.cache={}
    def node(self,v,l,h):
        if l==h:return l
        k=(v,l,h)
        if k not in self.unique:self.unique[k]=len(self.nodes);self.nodes.append(k)
        return self.unique[k]
    def var(self,v):return self.node(v,0,1)
    def apply(self,o,x,y):
        if x>y:x,y=y,x
        if x==y:return x
        if x<2:return (y if x else 0) if o==2 else (1 if x else y)
        k=(o,x,y)
        if k in self.cache:return self.cache[k]
        v,l,h=self.nodes[x];w,ll,hh=self.nodes[y]
        if self.rank[v]<self.rank[w]:z=self.node(v,self.apply(o,l,y),self.apply(o,h,y))
        elif self.rank[v]>self.rank[w]:z=self.node(w,self.apply(o,x,ll),self.apply(o,x,hh))
        else:z=self.node(v,self.apply(o,l,ll),self.apply(o,h,hh))
        self.cache[k]=z;return z
    def reachable(self,roots):
        seen=set(); todo=list(roots)
        while todo:
            x=todo.pop()
            if x<2 or x in seen:continue
            seen.add(x);todo+=list(self.nodes[x][1:])
        return len(seen)
    def ev(self,x,world):
        while x>=2:
            (i,j),l,h=self.nodes[x];x=h if world[i][j] else l
        return x

def scaling():
    rows=[]
    for m in [2,4,6,8,10,12]:
        # AND of m disjoint OR pairs; 2m four-valued inputs. BDD ordering deliberately varied.
        for ordering in ['paired','separated']:
            order=[(i,j) for i in (list(range(2*m)) if ordering=='paired' else list(range(0,2*m,2))+list(range(1,2*m,2))) for j in [0,1]]
            b=BDD(order); t=time.perf_counter();p=1;n=0
            for i in range(0,2*m,2):
                p=b.apply(2,p,b.apply(3,b.var((i,0)),b.var((i+1,0))))
                n=b.apply(3,n,b.apply(2,b.var((i,1)),b.var((i+1,1))))
            dt=time.perf_counter()-t
            rng=random.Random(20261215+m); worlds=(it.product(list(it.product(range(2),repeat=2)),repeat=2*m) if m==2 else (tuple((rng.randrange(2),rng.randrange(2)) for _ in range(2*m)) for _ in range(256)))
            for w in worlds:
                assert b.ev(p,w)==all(w[i][0] or w[i+1][0] for i in range(0,2*m,2))
                assert b.ev(n,w)==any(w[i][1] and w[i+1][1] for i in range(0,2*m,2))
            rows.append({'pairs':m,'variables':2*m,'ordering':ordering,'truth_table_assignments':4**(2*m),'reachable_nodes_both_planes':b.reachable([p,n]),'allocated_nonterminal_nodes':len(b.nodes)-2,'apply_cache_entries':len(b.cache),'seconds_diagnostic':dt,'checks':256})
    return rows

def norm(t,rules):
    if t[0]==0:return t
    cs=[norm(c,rules) for c in t[1:]]; t=a.neg(cs[0]) if t[0]==1 else a.binop(t[0],*cs)
    for l,r in rules:
        if l[0]!=t[0]:continue
        e=next(a.matches(l,t,{}),None)
        if e is not None:
            def sub(x):return e[x[1]] if x[0]==0 else a.neg(sub(x[1])) if x[0]==1 else a.binop(x[0],sub(x[1]),sub(x[2]))
            u=sub(r);assert a.size(u)<a.size(t);return norm(u,rules)
    return t

def au(t,u):
    # atomic-only holes; no arbitrary subtree or operator holes. Canonicalized commutative operands.
    env={}
    def rec(x,y):
        if x[0]==y[0]==0:
            k=x,y
            if k not in env:env[k]=a.var(len(env))
            return env[k]
        if x[0]!=y[0]:raise ValueError
        cs=[rec(i,j) for i,j in zip(x[1:],y[1:])]
        return a.neg(cs[0]) if x[0]==1 else a.binop(x[0],*cs)
    try:return rec(t,u)
    except ValueError:return None

def abstraction():
    w,_=a.sigfn(3);l,_,s=a.enumerate_terms(3,5);r1,_=a.learn(l,s,w);l,_,s=a.enumerate_terms(3,7,r1);r2,_=a.learn(l,s,w,r1)
    # Constructed opportunity families; NOT evidence of generalization to arbitrary task distributions.
    def forms(i,op):
        x,y,z=[a.var(i+j) for j in range(3)];other=5-op
        return a.binop(op,x,a.binop(other,y,z)),a.binop(other,a.binop(op,x,y),a.binop(op,x,z))
    histories=[(forms(10*i,op)[0],forms(10*i+3,op)[1]) for op in [2,3] for i in range(24)]
    evals=[forms(1000+10*i,op) for op in [2,3] for i in range(24)]
    # Negative controls not equivalent to target mechanism: simple ternary same-connective terms.
    negative=[a.binop(op,a.var(2000+3*i),a.binop(op,a.var(2001+3*i),a.var(2002+3*i))) for op in [2,3] for i in range(24)]
    factoring=[(l,r) for l,r in r2 if a.fmt(l) in ['((a&b)|(a&c))','((a|b)&(a|c))']]; assert len(factoring)==2
    out={}
    for label,rules in [('raw',[]),('freeze_gen1',r1),('learned_gen2',r2),('supplied_factor_only',factoring),('ablate_factor',[x for x in r2 if x not in factoring]),('reset',[]),('restore_gen2',r2)]:
        pats=set();matched=0
        for x,y in histories:
            p=au(norm(x,rules),norm(y,rules))
            if p is not None and a.size(p)>1:pats.add(p);matched+=1
        def admits(t):return any(next(a.matches(p,norm(t,rules),{}),None) is not None for p in pats)
        out[label]={'cross_form_pairs_with_pattern':matched,'patterns':sorted(map(a.fmt,pats)),'heldout_forms_covered':sum(admits(t) for pair in evals for t in pair),'negative_forms_covered':sum(map(admits,negative))}
    assert out['learned_gen2']==out['restore_gen2'] and out['raw']==out['reset']
    return {'training_pairs':len(histories),'heldout_forms':2*len(evals),'negative_forms':len(negative),'arms':out}

def operational():
    # Independent two-bit state; actions per-bit set(0), set(1), toggle. Equality of final states vs complete traces.
    actions=list(it.product(range(2),range(3))); worlds=list(it.product(range(2),repeat=2)); rows=[]
    def step(w,a):
        i,o=a;v=list(w);v[i]=o if o<2 else 1-v[i];return tuple(v)
    for a1,a2 in it.product(actions,repeat=2):
        equal=[]; trace=[]
        for w in worlds:
            x=step(w,a1);y=step(w,a2);xx=step(x,a2);yy=step(y,a1);equal.append(xx==yy);trace.append((x,xx)==(y,yy))
        predicted=a1[0]!=a2[0] or a1[1]==a2[1]
        assert all(equal)==predicted
        rows.append({'a':a1,'b':a2,'final_state_commutes':all(equal),'trace_commutes':all(trace)})
    return {'ordered_action_pairs':len(rows),'final_state_commuting':sum(x['final_state_commutes'] for x in rows),'full_trace_commuting':sum(x['trace_commutes'] for x in rows),'state_checks':len(rows)*len(worlds),'rows':rows}

def bdd_canonical_control():
    levels,_,sig=a.enumerate_terms(3,7); terms=sum(levels,[]); rows=[]
    for order in [[(i,j) for i in range(3) for j in range(2)],[(i,j) for j in range(2) for i in reversed(range(3))]]:
        b=BDD(order)
        @ft.lru_cache(None)
        def compile(t):
            if t[0]==0:return b.var((t[1],0)),b.var((t[1],1))
            p,n=compile(t[1]);
            if t[0]==1:return n,p
            q,m=compile(t[2]);return b.apply(t[0],p,q),b.apply(5-t[0],n,m)
        to_bdd={};to_sig={}
        for t in terms:
            x,y=sig(t),compile(t)
            if x in to_bdd:assert to_bdd[x]==y
            if y in to_sig:assert to_sig[y]==x
            to_bdd[x]=y;to_sig[y]=x
        rows.append({'order':order,'terms':len(terms),'semantic_classes':len(to_sig),'allocated_nodes':len(b.nodes)-2})
    return rows

def epistemic_and_provenance():
    # Same per-argument marginals, different joint feasibility, for guard x=y.
    j1={(0,0),(1,1)};j2={(0,1),(1,0)}
    assert all({w[i] for w in j1}=={w[i] for w in j2} for i in range(2))
    assert all(x==y for x,y in j1) and not any(x==y for x,y in j2)
    # Absorption in four-valued truth does not preserve derivation multiplicity in N[a,b].
    # For positive provenance of A AND (A OR B): polynomial a*a + a*b, versus a.
    checks=[]
    for x,y in it.product(range(3),repeat=2):
        lhs=x*(x+y);rhs=x
        assert bool(lhs)==bool(rhs)
        checks.append({'a':x,'b':y,'lhs_multiplicity':lhs,'rhs_multiplicity':rhs,'boolean_support_equal':True})
    return {'same_marginal_guard_worlds':[sorted(j1),sorted(j2)],'guard_entailed':[True,False], 'provenance_multiplicity_cases':len(checks),'multiplicity_differences':sum(x['lhs_multiplicity']!=x['rhs_multiplicity'] for x in checks),'checks':checks}

if __name__=='__main__':
    out={'scope':'Reduced designed diagnostics; no native K0 or claim of generalization. Guard candidates from classical-equivalent terms, BDD stress family, constructed cross-form opportunity and intervention fixtures.','prior_source_sha256':hashlib.sha256((P/'AD-law-development-control.py').read_bytes()).hexdigest()}
    for k,f in [('guards',guard_control),('symbolic_scaling',scaling),('anti_unification_intervention',abstraction),('transition_semantics',operational),('bdd_canonical_control',bdd_canonical_control),('epistemic_and_provenance',epistemic_and_provenance)]:
        t=time.perf_counter();out[k]=f();print(k,round(time.perf_counter()-t,3),flush=True)
    (P/'AD-dive-controls-results.json').write_text(json.dumps(out,indent=2)+'\n')
