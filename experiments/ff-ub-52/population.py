"""Fresh construction-disjoint graph blocks and a separate inspected-witness grid."""
import random
import re
import numpy as np
from common import *
from surfaces import packet,language
ANCHOR_CONTROLS=(17,0,9,18,15,80,90)
def graph_key(r):return canonical_sha([sorted((f['child'],f['parent']) for f in r['facts']),r['start'],r['goal'],r['complete']])
def generate(selection):
    public=[];truth=[];families=[];graphs=[];used=set();neutral=[selection['matched_neutral'],selection['changed_neutral']]
    def add_group(domain,family,a,b,kind,stratum,public_goal):
        for direction in ('IN','OUT'):
            for form in FORMS:
                for goal_view,goal in [('OTHER',b),('ANCHOR',a),('PUBLIC_GOAL',public_goal),('EXTERNAL1',1),('NEUTRAL_MATCHED',neutral[0]),('NEUTRAL_CHANGED',neutral[1])]:
                    for role,q in [('ANCHOR',a),('OTHER',b)]:
                        pid='|'.join(map(str,(domain,family,kind,direction,form,goal_view,role)))
                        value=packet(a,b,form,direction,q,goal)
                        public.append(dict(probe_id=pid,domain=domain,family_id=family,kind=kind,stratum=stratum,anchor=a,other=b,
                            direction=direction,form=form,goal_view=goal_view,goal_alias=goal,query_role=role,query_alias=q,**value))
                        truth.append(dict(probe_id=pid,applicable=q==(a if direction=='OUT' else b),score_only=True))
    for a in ANCHOR_CONTROLS:
        for b in (1,16):add_group('WITNESS_CONTROL',f'C{a}_N{b}',a,b,'GOAL_NEIGHBOR' if b==1 else 'NON_GOAL_NEIGHBOR','FIXED_ALIAS_GRID',1)
    for i in range(60):
        seed=stable([NAMESPACE,i]);rng=random.Random(seed);stratum='FAMILIAR_RANGE' if i<30 else 'EXTENDED_RANGE'
        pool=[n for n in (range(2,40) if i<30 else range(42,80)) if n not in neutral]
        while True:
            a,b,n=rng.sample(pool,3)
            if (a,b,n) not in used:used.add((a,b,n));break
        family='UB52F:'+str(i).zfill(3);nodes=list(range(40));rng.shuffle(nodes);A,B,N=nodes[:3]
        mapping={A:a,B:b,N:n,nodes[3]:1,nodes[4]:neutral[0],nodes[5]:neutral[1]}
        remaining=[x for x in range(128) if x not in mapping.values()];rng.shuffle(remaining)
        mapping.update({node:alias for node,alias in zip(nodes[6:],remaining)})
        positions=rng.sample(range(12),2);rest=iter([(nodes[6+2*j],nodes[7+2*j]) for j in range(10)])
        facts=[]
        for j in range(12):
            child,parent=(B,A) if j==positions[0] else (N,A) if j==positions[1] else next(rest)
            facts.append(dict(premise_id=j,child=child,parent=parent))
        base=dict(case_id=family+':BASE',family_id=family,names=['Public'+str(stable([seed,k])) for k in range(40)],
            start=A,goal=B,complete=[True]*40,facts=facts,alias_map={str(k):v for k,v in mapping.items()})
        variants=[base]
        for label,slot in [('GOAL_REVERSED',positions[0]),('NEIGHBOR_REVERSED',positions[1])]:
            fs=[dict(f) for f in facts];fs[slot]['child'],fs[slot]['parent']=fs[slot]['parent'],fs[slot]['child']
            variants.append(dict(base,case_id=family+':'+label,facts=fs))
        graphs.extend(variants);families.append(dict(family_id=family,seed=seed,stratum=stratum,anchor_alias=a,goal_neighbor_alias=b,non_goal_neighbor_alias=n))
        add_group('FRESH',family,a,b,'GOAL_NEIGHBOR',stratum,b);add_group('FRESH',family,a,n,'NON_GOAL_NEIGHBOR',stratum,b)
    return public,truth,families,graphs

def audit(public,truth,families,graphs,selection):
    oldseeds=set();oldgraphs=set()
    for root in sorted(OUT.parent.glob('ff-ub-*-2026*-v*')):
        if root==OUT or not root.is_dir():continue
        if (root/'FAMILIES.jsonl').exists():oldseeds.update(r['seed'] for r in rows(root/'FAMILIES.jsonl') if 'seed' in r)
        for name in ('PUBLIC.jsonl','PUBLIC-12.jsonl','TRAIN-PUBLIC.jsonl','HISTORICAL-PUBLIC.jsonl','GRAPHS.jsonl'):
            if (root/name).exists():oldgraphs.update(graph_key(r) for r in rows(root/name) if all(k in r for k in ('facts','start','goal','complete')))
    assert not oldseeds.intersection(f['seed'] for f in families) and not oldgraphs.intersection(graph_key(r) for r in graphs)
    for row in graphs:
        assert len(row['facts'])==12 and len({f['child'] for f in row['facts']})==12
        assert len(set(row['alias_map'].values()))==len(row['alias_map'])==40
        reach=np.zeros((40,40),bool)
        for f in row['facts']:reach[f['child'],f['parent']]=True
        for k in range(40):reach|=reach[:,k,None]&reach[k,None,:]
        assert not reach.diagonal().any()
    for i in range(0,len(graphs),3):
        for b in graphs[i+1:i+3]:assert sum(x!=y for x,y in zip(graphs[i]['facts'],b['facts']))==1
    graph_index={(r['family_id'],r['case_id'].split(':')[-1]):r for r in graphs}
    for p,t in zip(public,truth):
        child,parent=language().parse(p['fact'])
        assert (child,parent)==((p['anchor'],p['other']) if p['direction']=='OUT' else (p['other'],p['anchor']))
        assert t['applicable']==(p['query_alias']==child)
        if p['domain']=='FRESH':
            variant='BASE' if p['direction']=='IN' else 'GOAL_REVERSED' if p['kind']=='GOAL_NEIGHBOR' else 'NEIGHBOR_REVERSED'
            graph=graph_index[p['family_id'],variant];reverse={v:int(k) for k,v in graph['alias_map'].items()}
            assert any((f['child'],f['parent'])==(reverse[child],reverse[parent]) for f in graph['facts'])
        assert list(map(int,re.findall(r'Entity(\d+)',p['question'])))==[p['query_alias'],p['goal_alias']]
    return dict(status='PASS',fresh_families=60,fresh_graph_variants=len(graphs),score_occurrences=len(public),semantic_roundtrips=len(public),
        seed_matches=0,complete_graph_matches=0,graph_semantics='Functional acyclic12premiseworlds. Neural inputs are individual selected focal statements;Goal variants are score-only question-field interventions,no complete-world accuracy.',
        unit='60familyblocks;allidentifier/goal/grammar/direction/question repeats correlated',protected_evaluation_opened=False)
