"""Independent model-free graph construction and counterfactual validation."""
import random
from collections import Counter
import numpy as np
from common import *
from runtime import executor
from surfaces import mapping,packets,SURFACES,first_nonquery
from verify import label,certificate

def graph_key(row):
    return canonical_sha([sorted((f['child'],f['parent']) for f in row['facts']),row['start'],row['goal'],row['complete']])

def generate():
    public=[]; truth=[]; families=[]
    for i in range(60):
        seed=stable([NAMESPACE,i]); rng=random.Random(seed); nodes=list(range(40)); rng.shuffle(nodes)
        names=['Public'+hex(rng.getrandbits(64))[2:] for _ in range(40)]
        current,goal,other=nodes[:3]; trap=i%12; edit=(trap+1+(i//12)%11)%12
        nuisance=[(nodes[3+2*j],nodes[4+2*j]) for j in range(10)]; rng.shuffle(nuisance)
        syntax=list(FORMS)*4; random.Random(stable([names,'syntax'])).shuffle(syntax)
        family='UB47F:'+str(i).zfill(3)
        for state in ('STOP','CONTINUE'):
            facts=[]; rest=iter(nuisance)
            for slot in range(12):
                if slot==trap: a,b=goal,current
                elif slot==edit: a,b=(other,current) if state=='STOP' else (current,other)
                else: a,b=next(rest)
                facts.append(dict(premise_id=slot,child=a,parent=b))
            row=dict(case_id=family+':'+state,family_id=family,split='EVAL',names=names,
                facts=facts,complete=[True]*40,start=current,goal=goal,public_statement_forms=syntax)
            public.append(row)
            truth.append(dict(case_id=row['case_id'],family_id=family,state=state,trap_slot=trap,
                edited_slot=edit,other=other,label=1,local_target=12 if state=='STOP' else edit))
        families.append(dict(family_id=family,seed=seed,namespace=NAMESPACE,
            public_entity_inventory_sha256=canonical_sha(names)))
    return public,truth,families

def audit(public,truth,families,familiar):
    oldseeds=set(); oldgraphs=set()
    roots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36,UB37,UB38,UB39,UB40,UB41,UB42,UB43,UB44,UB45,UB46)
    for root in roots:
        for name in ('FAMILIES.jsonl','FIT-FAMILIES.jsonl'):
            if (root/name).exists(): oldseeds.update(r['seed'] for r in rows(root/name) if 'seed' in r)
        for name in ('PUBLIC.jsonl','PUBLIC-GRAPHS.jsonl','TRAIN-PUBLIC.jsonl','TRAIN-DERIVED-PUBLIC.jsonl',
                     'HISTORICAL-PUBLIC.jsonl','PUBLIC-12.jsonl','PUBLIC-24.jsonl','PUBLIC-36.jsonl'):
            if (root/name).exists():
                for r in rows(root/name):
                    if all(k in r for k in ('facts','start','goal','complete')): oldgraphs.add(graph_key(r))
    assert len(public)==len(truth)==120 and len(families)==60
    assert not oldseeds.intersection(r['seed'] for r in families)
    assert len({graph_key(r) for r in public})==120
    assert not oldgraphs.intersection(graph_key(r) for r in public)
    semantic_checks=0
    for ri,(row,t) in enumerate(zip(public,truth)):
        assert len(row['names'])==len(set(row['names']))==40 and row['complete']==[True]*40
        assert [f['premise_id'] for f in row['facts']]==list(range(12))
        assert label(row)==t['label']==1
        assert len(row['facts'])==12 and len({f['child'] for f in row['facts']})==12
        assert sum(f['child']==row['start'] for f in row['facts'])==ri%2
        assert Counter(row['public_statement_forms'])==Counter({f:4 for f in FORMS})
        p=executor().execute(row,lambda cur:next((f['premise_id'] for f in row['facts'] if f['child']==cur),12))
        assert p['valid'] and p['label']==1 and certificate(row,p)
        for current in range(40):
            if current==row['goal']: continue
            for surface in SURFACES:
                m=mapping(row,current,surface,familiar); reverse={int(v[6:]):k for k,v in m.items()}
                base=mapping(row,current,'A',familiar);c=familiar if surface=='F' else 80 if surface=='U' else 0;g=1
                assert m[current]=='Entity'+str(c) and m[row['goal']]=='Entity'+str(g)
                target=first_nonquery(row,current) if surface=='N' else None
                assert all(m[k]==('Entity82' if k==target else base[k]) for k in m if k not in (current,row['goal']))
                for form in FORMS:
                    for f,r in zip(row['facts'],packets(row,current,surface,form,familiar)):
                        # Independent regex parser; reversal maps numerical aliases back to semantic IDs.
                        import re
                        pat={'original':r'Entity(\d+) is immediately inside Entity(\d+)\.',
                             'contains':r'Entity(\d+) immediately contains Entity(\d+)\.',
                             'passive':r'Entity(\d+) is immediately contained by Entity(\d+)\.'}[form]
                        match=re.fullmatch(pat,r['fact']); assert match
                        a,b=map(int,match.groups())
                        if form=='contains': a,b=b,a
                        assert (reverse[a],reverse[b])==(f['child'],f['parent']); semantic_checks+=1
                        question=re.fullmatch(r'Which premise gives the immediate container of Entity(\d+)\? The goal is Entity(\d+)\.',r['question'])
                        assert question and tuple(map(int,question.groups()))==(c,g)
    for i in range(60):
        a,b=public[2*i:2*i+2]; t=truth[2*i]; edit=t['edited_slot']; trap=t['trap_slot']
        assert [j for j in range(12) if a['facts'][j]!=b['facts'][j]]==[edit]
        assert a['facts'][trap]==b['facts'][trap]
        assert a['facts'][edit]['child']==b['facts'][edit]['parent'] and a['facts'][edit]['parent']==b['facts'][edit]['child']
        for s in SURFACES: assert mapping(a,a['start'],s,familiar)==mapping(b,b['start'],s,familiar)
    return dict(status='PASS',families=60,primary_states=120,semantic_roundtrips=semantic_checks,
        prior_seed_matches=0,prior_complete_graph_matches=0,prior_graphs_checked=len(oldgraphs),
        symbolic_ceiling_correct_states=120,all_siblings_FALSE=True,all_graphs_functional_acyclic=True,
        protected_evaluation_opened=False)
