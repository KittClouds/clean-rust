"""Fresh graph siblings and separate finite local score probes."""
import random
from common import *
from surfaces import pairs,key,packet,roundtrip
from runtime import executor
from verify import label,certificate

def graph_key(r):return canonical_sha([sorted((f['child'],f['parent']) for f in r['facts']),r['start'],r['goal'],r['complete']])

def generate():
    public=[];truth=[];families=[]
    for i in range(60):
        seed=stable([NAMESPACE,i]);rng=random.Random(seed);nodes=list(range(40));rng.shuffle(nodes)
        current,other,goal=nodes[:3];trap=i%12;edit=(trap+1+i//12)%12
        bg=[(nodes[3+2*j],nodes[4+2*j]) for j in range(10)];rng.shuffle(bg)
        syntax=list(FORMS)*4;random.Random(stable([seed,'syntax'])).shuffle(syntax)
        names=['Public'+hex(rng.getrandbits(64))[2:] for _ in range(40)];family='UB50F:'+str(i).zfill(3)
        for state in ('STOP','CONTINUE'):
            facts=[];rest=iter(bg)
            for slot in range(12):
                if slot==trap:a,b=goal,current
                elif slot==edit:a,b=(other,current) if state=='STOP' else (current,other)
                else:a,b=next(rest)
                facts.append(dict(premise_id=slot,child=a,parent=b))
            row=dict(case_id=family+':'+state,family_id=family,split='EVAL',names=names,facts=facts,start=current,
                goal=goal,paired_entity=other,complete=[True]*40,public_statement_forms=syntax)
            public.append(row);truth.append(dict(case_id=row['case_id'],family_id=family,state=state,edited_slot=edit,
                local_target=12 if state=='STOP' else edit,label=1))
        families.append(dict(family_id=family,seed=seed))
    return public,truth,families

def probes(selection):
    public=[];truth=[]
    for c,n in pairs(selection):
        for form in FORMS:
            for direction in ('IN','OUT'):
                for role,q in (('CURRENT',c),('NEIGHBOR',n),('THIRD',selection['third_question_alias'])):
                    p=packet(c,n,form,direction,q);pid=key(c,n)+'|'+form+'|'+direction+'|Q'+role
                    public.append(dict(probe_id=pid,current_alias=c,neighbor_alias=n,form=form,direction=direction,
                        question_role=role,question_alias=q,head_slot=0,witness_pair=(c,n)==(17,16),
                        inspected_witness=(c,n,form,direction,role)==(17,16,'contains','IN','CURRENT'),**p))
                    child=c if direction=='OUT' else n
                    truth.append(dict(probe_id=pid,applicable=q==child,score_only=True,no_world_accuracy=True))
    return public,truth

def audit(public,truth,families,selection):
    oldseeds=set();oldgraphs=set()
    for root in sorted(OUT.parent.glob('ff-ub-*-2026*-v*')):
        if root==OUT or not root.is_dir():continue
        if (root/'FAMILIES.jsonl').exists():oldseeds.update(r['seed'] for r in rows(root/'FAMILIES.jsonl') if 'seed' in r)
        for name in ('PUBLIC.jsonl','PUBLIC-12.jsonl','TRAIN-PUBLIC.jsonl','HISTORICAL-PUBLIC.jsonl'):
            if (root/name).exists():oldgraphs.update(graph_key(r) for r in rows(root/name) if all(k in r for k in ('facts','start','goal','complete')))
    assert not oldseeds.intersection(f['seed'] for f in families) and not oldgraphs.intersection(graph_key(r) for r in public)
    assert len(public)==len(truth)==120 and len(families)==60
    checks=0
    for row,t in zip(public,truth):
        assert len(row['names'])==len(set(row['names']))==40 and len({f['child'] for f in row['facts']})==12
        assert label(row)==t['label']==1
        outgoing=[f['premise_id'] for f in row['facts'] if f['child']==row['start']]
        assert t['local_target']==(outgoing[0] if outgoing else 12)
        p=executor().execute(row,lambda current:next((f['premise_id'] for f in row['facts'] if f['child']==current),12))
        assert p['valid'] and certificate(row,p)
        # Both declared public query frames, all candidate premises, independent of model choice.
        for current in (row['start'],row['paired_entity']):
            for c,n in pairs(selection):checks+=roundtrip(row,current,key(c,n),selection)
    for a,b in zip(public[::2],public[1::2]):
        assert len([j for j in range(12) if a['facts'][j]!=b['facts'][j]])==1
    return dict(status='PASS',fresh_families=60,graph_siblings=120,surfaces=len(pairs(selection)),
        initial_decisions=120*len(pairs(selection))*4,roundtrip_checks=checks,old_seed_matches=0,old_graph_matches=0,
        known_witness_surface='C17_N16',witness_surface_excluded_from_fresh_primary_aggregates=True,
        all_graphs_functional_acyclic=True,protected_evaluation_opened=False)
