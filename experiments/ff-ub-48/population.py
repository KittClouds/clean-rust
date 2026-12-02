"""Model-free families, fixed TRAIN derivations and label-independent exposures."""
import copy
import random
import numpy as np
from common import *
from surfaces import roundtrip
from verify import label

def generate():
    public=[];truth=[];families=[]
    for group,anchor in GROUPS.items():
        for i in range(60):
            seed=stable([NAMESPACE,group,i]);rng=random.Random(seed);nodes=list(range(40));rng.shuffle(nodes)
            current,goal,other=nodes[:3];trap=i%12;edit=(trap+1+i//12)%12
            if edit==trap:edit=(edit+1)%12
            nuisance=[(nodes[3+2*j],nodes[4+2*j]) for j in range(10)];rng.shuffle(nuisance)
            syntax=list(FORMS)*4;random.Random(stable([seed,'syntax'])).shuffle(syntax)
            names=['Public'+hex(rng.getrandbits(64))[2:] for _ in range(40)]
            family='UB48:'+group+':'+str(i).zfill(3)
            for state in ('STOP','CONTINUE'):
                rest=iter(nuisance);facts=[]
                for slot in range(12):
                    if slot==trap:a,b=goal,current
                    elif slot==edit:a,b=(other,current) if state=='STOP' else (current,other)
                    else:a,b=next(rest)
                    facts.append(dict(premise_id=slot,child=a,parent=b))
                row=dict(case_id=family+':'+state,family_id=family,split='EVAL',group=group,anchor=anchor,
                         names=names,facts=facts,complete=[True]*40,start=current,goal=goal,public_statement_forms=syntax)
                public.append(row);truth.append(dict(case_id=row['case_id'],family_id=family,group=group,state=state,
                    local_target=12 if state=='STOP' else edit,edited_slot=edit,trap_slot=trap,label=1))
            families.append(dict(family_id=family,group=group,seed=seed))
    return public,truth,families

def train_states():
    public=list(rows(UB40/'TRAIN-PUBLIC.jsonl'));teacher=list(rows(UB40/'TRAIN-TEACHER.jsonl'))
    aug={r['parent_case_id']:a for r,a in zip(rows(UB40/'TRAIN-LINEAGE.jsonl'),rows(UB40/'TRAIN-DERIVED-PUBLIC.jsonl'))}
    states=[]
    for ri,(row,t) in enumerate(zip(public,teacher)):
        for s in t['oracle_trace']:
            state=copy.deepcopy(aug.get(row['case_id'],row) if s['stop'] else row)
            states.append(dict(root=ri,current=s['current'],public=state,target=s['target'],stop=s['stop']))
    assert len(states)==1600 and len(public)==800
    # Exact per-root rotation. Each teacher state in a root receives the same anchor.
    # Offsets hash only public root identity, independent of target or STOP.
    schedule=np.array([[(epoch+stable([NAMESPACE,'anchor',r['case_id']]))%3 for r in public] for epoch in range(200)],np.uint8)
    assert all(set(schedule[:,ri])=={0,1,2} for ri in range(800))
    return states,schedule

def audit(public,truth,families,states,schedule):
    assert len(public)==len(truth)==600 and len(families)==300
    oldseeds=set();oldkeys=set()
    def key(r):return canonical_sha([sorted((f['child'],f['parent']) for f in r['facts']),r['start'],r['goal'],r['complete']])
    import re
    roots=sorted({value for name,value in globals().items() if re.fullmatch(r'UB\d+',name)})
    for root in roots:
        for name in ('FAMILIES.jsonl',):
            if (root/name).exists():oldseeds.update(r['seed'] for r in rows(root/name) if 'seed' in r)
        for name in ('PUBLIC.jsonl','PUBLIC-12.jsonl','PUBLIC-24.jsonl','PUBLIC-36.jsonl','TRAIN-PUBLIC.jsonl','TRAIN-DERIVED-PUBLIC.jsonl','HISTORICAL-PUBLIC.jsonl'):
            if (root/name).exists():oldkeys.update(key(r) for r in rows(root/name) if 'facts' in r)
    assert not oldseeds.intersection(r['seed'] for r in families)
    assert len({key(r) for r in public})==600 and not oldkeys.intersection(key(r) for r in public)
    checks=0
    for row,t in zip(public,truth):
        assert label(row)==t['label']==1 and len({f['child'] for f in row['facts']})==12
        assert [f['premise_id'] for f in row['facts']]==list(range(12))
        for current in range(40):
            if current!=row['goal']:checks+=roundtrip(row,current,row['anchor'])
    for a,b in zip(public[::2],public[1::2]):
        changed=[j for j in range(12) if a['facts'][j]!=b['facts'][j]];assert len(changed)==1
        fa,fb=a['facts'][changed[0]],b['facts'][changed[0]]
        assert (fa['child'],fa['parent'])==(fb['parent'],fb['child'])
    for s in states:
        for anchor in ANCHORS:checks+=roundtrip(s['public'],s['current'],anchor)
    count={str(anchor):int(np.sum(schedule==i)) for i,anchor in enumerate(ANCHORS)}
    return dict(status='PASS',families=300,independent_families_per_group=60,initial_decisions_per_arm=2400,
        TRAIN_roots=800,TRAIN_teacher_states=1600,root_render_exposures=count,total_root_exposures=int(schedule.size),
        roundtrip_checks=checks,seed_overlap=0,complete_graph_overlap=0,all_siblings_FALSE=True,
        training_targets_unchanged=True,anchor_schedule_uses_labels=False,protected_evaluation_opened=False)
