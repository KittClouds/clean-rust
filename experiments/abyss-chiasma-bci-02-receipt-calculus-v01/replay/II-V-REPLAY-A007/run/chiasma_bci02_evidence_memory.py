"""Receipt Calculus II. Exploratory finite anchor evidence, exact integer sets.
Authority toggles are simulated applicability, not real permission handling.
Run without -O. No external dependencies. Seed 20261219.
"""
from random import Random
from collections import Counter
from itertools import product
from pathlib import Path
import json,hashlib,copy
N=16; R=8; SEED=20261219

def trace(model,z,t):
    for a in model['maps'][:t]: z=a[z]
    return z

def raw_allowed(model,z,r):
    t,table=model['receipts'][r];return bool(table[trace(model,z,t)])

def oracle(model,active,t):
    # Independently replay every candidate anchor's concrete historical states.
    good=set()
    for z in range(N):
        states=[z]
        for a in model['maps'][:t]:states.append(a[states[-1]])
        if all(model['receipts'][j][1][states[model['receipts'][j][0]]] for j in active):good.add((z,states[-1]))
    return good

class Body:
    def __init__(self,model):
        self.model=model; self.current=list(range(N));self.t=0;self.exclusions=[];self.active=set();self.blockers=[set() for _ in range(N)]
    def advance(self):
        self.current=[self.model['maps'][self.t][z] for z in self.current];self.t+=1
        j=len(self.exclusions);epoch,table=self.model['receipts'][j];assert epoch==self.t
        self.exclusions.append(tuple(z for z in range(N) if not table[self.current[z]]))
    def toggle(self,j):
        assert j<len(self.exclusions)
        if j in self.active:
            self.active.remove(j)
            for z in self.exclusions[j]:self.blockers[z].remove(j)
        else:
            self.active.add(j)
            for z in self.exclusions[j]:self.blockers[z].add(j)
        return len(self.exclusions[j])
    def feasible(self):return {(z,self.current[z]) for z in range(N) if not self.blockers[z]}
    def proof(self):
        # Exact output set certificate: one feasible witness per present output;
        # one live blocker per anchor whose output is absent.
        w={}; b={};g=self.model['task']
        for z,x in self.feasible():w.setdefault(g[x],z)
        for z,x in enumerate(self.current):
            if g[x] not in w:b[z]=min(self.blockers[z])
        return {'t':self.t,'w':w,'b':b}

def verify(model,active,t,p):
    # No use of Body, its incidence or blocker counts. Verify all required coverage.
    try:
        if p['t']!=t or set(p)!= {'t','w','b'}:return False
        w,b=p['w'],p['b'];g=model['task']
        if any(not isinstance(z,int) or not 0<=z<N or g[trace(model,z,t)]!=v or not all(raw_allowed(model,z,r) for r in active) for v,z in w.items()):return False
        required={z for z in range(N) if g[trace(model,z,t)] not in w}
        return set(b)==required and all(r in active and not raw_allowed(model,z,r) for z,r in b.items())
    except (KeyError,TypeError,IndexError,ValueError):return False

def check(body,cnt):
    exact=oracle(body.model,body.active,body.t);assert body.feasible()==exact
    p=body.proof();assert verify(body.model,body.active,body.t,p)
    out={body.model['task'][x] for z,x in exact};assert set(p['w'])==out
    cnt['states']+=1;cnt['invalid']+=not out;cnt['established']+=len(out)==1;cnt['unknown']+=len(out)>1
    return p,exact,out

def run():
    rng=Random(SEED); static=Counter();dynamic=Counter();example=None
    for k in range(64):
        maps=[];receipts=[];planted=rng.randrange(N)
        for t in range(1,R+1):
            a=list(range(N));rng.shuffle(a)
            if k%4==0 and t in (4,8):a=[x%8 for x in a]
            planted=a[planted];maps.append(a)
            table=[rng.random()<.72 for _ in range(N)]
            if (t+k)%5!=0:table[planted]=True
            receipts.append((t,table))
        model={'maps':maps,'receipts':receipts,'task':[rng.randrange(3) for _ in range(N)]}
        # All authority contexts, Gray order toggles exactly one receipt per step.
        b=Body(model)
        for _ in range(R):b.advance()
        prev=0
        for i in range(1<<R):
            gray=i^(i>>1)
            if i:static['incidence_updates']+=b.toggle((gray^prev).bit_length()-1)
            prev=gray;check(b,static)
        # Separate trajectory: operations fixed, receipt authority can be removed/restored.
        b=Body(model);p,old,oldout=check(b,dynamic)
        for t in range(R):
            b.advance();b.toggle(t);p,old,oldout=check(b,dynamic);dynamic['append_events']+=1
        for j in range(64):
            r=rng.randrange(R);retract=r in b.active;oldp=p;oldactive=set(b.active)
            cost=b.toggle(r);dynamic['incidence_updates']+=cost
            p,new,newout=check(b,dynamic);dynamic['toggle_events']+=1
            dynamic['retractions']+=retract;dynamic['readmissions']+=not retract
            oldz={z for z,x in old};newz={z for z,x in new}
            assert oldz<=newz if retract else newz<=oldz
            dynamic['anchor_resurrection_events']+=bool(newz-oldz)
            dynamic['resurrected_anchors']+=len(newz-oldz)
            dynamic['current_region_changes']+={x for z,x in old}!={x for z,x in new}
            dynamic['output_set_changes']+=oldout!=newout
            survived=verify(model,b.active,b.t,oldp);dynamic['old_certificate_survives']+=survived
            dynamic['same_answer_old_proof_fails']+=oldout==newout and not survived
            dynamic['invalid_to_feasible']+=not old and bool(new)
            if example is None and oldout==newout and not survived:
                example={'model':k,'old_active':sorted(oldactive),'new_active':sorted(b.active),'old_proof':oldp,'new_proof':p,'output':sorted(newout)}
            # Specific malformed proofs: change epoch; omit blocker; revoke a cited blocker;
            # omitted output by removing witness (required exclusion coverage then fails).
            q=copy.deepcopy(p);q['t']+=1;assert not verify(model,b.active,b.t,q);dynamic['wrong_epoch_rejected']+=1
            if p['b']:
                q=copy.deepcopy(p);z=next(iter(q['b']));rr=q['b'].pop(z);assert not verify(model,b.active,b.t,q);dynamic['missing_blocker_rejected']+=1
                assert not verify(model,b.active-{rr},b.t,p);dynamic['revoked_premise_rejected']+=1
            if p['w']:
                q=copy.deepcopy(p);q['w'].pop(next(iter(q['w'])));assert not verify(model,b.active,b.t,q);dynamic['missing_witness_rejected']+=1
            old,oldout=new,newout
    # Named obstruction: histories with identical current feasible set, different response to same revocation.
    # X={good,bad}, receipt a excludes bad in both; b excludes bad only in first.
    def feasible(exclusions,active):return {0,1}-set().union(*(exclusions[i] for i in active))
    A=[{1},{1}];B=[{1},set()];assert feasible(A,{0,1})==feasible(B,{0,1})=={0};assert feasible(A,{1})=={0} and feasible(B,{1})=={0,1}
    # Minimal supporting environments: one of two distinct receipts per bad world.
    labels={k:len(list(product((0,1),repeat=k))) for k in range(1,11)}
    return {'seed':SEED,'models':64,'anchors_per_model':N,'receipts_per_model':R,'all_contexts':dict(static),'dynamic':dict(dynamic),'named_same_answer_invalid_proof':example,'minimal_support_family_counts':labels,'limitations':'Same-author independent raw replay and certificate verifier; finite known anchor universe, deterministic immutable historical transformations, simulated receipt applicability, no authenticated authority or native performance. Blocker index retains full incidence, not compressed archival custody.'}
if __name__=='__main__':
    out=run();Path(__file__).with_name('chiasma_bci02_evidence_memory_results.json').write_text(json.dumps(out,indent=2)+'\n');print(json.dumps(out,indent=2))
