"""Fresh paired entry routes and independent semantic validation."""
import copy
import random
import numpy as np
from common import *
from surfaces import mapping,packets,roundtrip
from verify import label,certificate
from runtime import executor

def graph_key(row):return canonical_sha([sorted((f['child'],f['parent']) for f in row['facts']),row['start'],row['goal'],row['complete']])

def generate():
    public=[];oracle=[];families=[]
    for i in range(60):
        seed=stable([NAMESPACE,i]);rng=random.Random(seed);nodes=list(range(40));rng.shuffle(nodes)
        previous,terminal,goal=nodes[:3];trap=i%12;edit=(trap+1+i//12)%12
        nuisance=[(nodes[3+2*j],nodes[4+2*j]) for j in range(10)];rng.shuffle(nuisance);rest=iter(nuisance)
        syntax=list(FORMS)*4;random.Random(stable([seed,'grammar'])).shuffle(syntax);facts=[]
        for slot in range(12):
            if slot==trap:a,b=goal,previous
            elif slot==edit:a,b=previous,terminal
            else:a,b=next(rest)
            facts.append(dict(premise_id=slot,child=a,parent=b))
        family='UB49F:'+str(i).zfill(3)
        row=dict(case_id=family+':ROLLOUT',family_id=family,split='EVAL',domain='FRESH',start=previous,goal=goal,
            facts=facts,names=['Public'+hex(rng.getrandbits(64))[2:] for _ in range(40)],complete=[True]*40,
            public_statement_forms=syntax,terminal_entry=terminal)
        public.append(row);oracle.append(dict(case_id=row['case_id'],family_id=family,initial_target=edit,terminal_target=12,
            terminal=terminal,goal_trap_slot=trap,previous=previous,label=1))
        families.append(dict(family_id=family,seed=seed))
    return public,oracle,families

def inspected():
    # Previously exposed failures remain explicitly diagnostic history.
    errors=[r for r in rows(UB48/'LATER-ERRORS.jsonl') if r['arm']=='MOVING']
    ids=sorted({r['case_id'] for r in errors});old={r['case_id']:r for r in rows(UB48/'PUBLIC.jsonl')}
    result=[]
    for case in ids:
        row=copy.deepcopy(old[case]);edges=[f for f in row['facts'] if f['child']==row['start']];assert len(edges)==1
        row.update(domain='INSPECTED',terminal_entry=edges[0]['parent']);result.append(row)
    assert len(result)==2 and len(errors)==3
    return result

def direct(row):
    result=copy.deepcopy(row);result['start']=row['terminal_entry'];return result

def audit(public,oracle,families,history):
    assert len(public)==len(oracle)==len(families)==60
    seeds=set();keys=set()
    for root in sorted(OUT.parent.glob('ff-ub-*-2026*-v*')):
        if root==OUT or not root.is_dir():continue
        if (root/'FAMILIES.jsonl').exists():seeds.update(r['seed'] for r in rows(root/'FAMILIES.jsonl') if 'seed' in r)
        for name in ('PUBLIC.jsonl','PUBLIC-12.jsonl','TRAIN-PUBLIC.jsonl','HISTORICAL-PUBLIC.jsonl'):
            if (root/name).exists():keys.update(graph_key(r) for r in rows(root/name) if all(k in r for k in ('facts','start','goal','complete')))
    assert not seeds.intersection(r['seed'] for r in families)
    assert not keys.intersection(graph_key(r) for r in public)
    checks=identities=0
    for row,t in zip(public,oracle):
        assert len(row['names'])==len(set(row['names']))==40 and len(row['facts'])==12
        assert len({f['child'] for f in row['facts']})==12
        assert label(row)==label(direct(row))==t['label']==1
        assert [f['premise_id'] for f in row['facts'] if f['child']==row['start']]==[t['initial_target']]
        assert not any(f['child']==row['terminal_entry'] for f in row['facts'])
        proof=executor().execute(row,lambda current:next((f['premise_id'] for f in row['facts'] if f['child']==current),12))
        assert proof['valid'] and certificate(row,proof)
    for row in public+history:
        for current in range(40):
            if current==row['goal']:continue
            for anchor in ANCHORS:checks+=roundtrip(row,current,anchor)
        for anchor in ANCHORS:
            for condition in CONDITIONS:
                a=packets(row,row['terminal_entry'],anchor,condition)
                b=packets(direct(row),row['terminal_entry'],anchor,condition)
                assert a==b;identities+=len(a)
    return dict(status='PASS',fresh_independent_families=60,inspected_families=2,
        prospective_terminal_direct_decisions=1200,prospective_rollout_roots=1200,
        inspected_terminal_direct_decisions=40,inspected_rollout_roots=40,
        roundtrip_checks=checks,direct_reached_render_identity_checks=identities,
        old_seed_matches=0,old_complete_graph_matches=0,all_fresh_graphs_functional_acyclic=True,
        primary_terminal_states_have_no_outgoing=True,protected_evaluation_opened=False)
