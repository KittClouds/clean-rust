"""A new controlled functional-containment task, not a mutation of BANK semantics."""
import random

from common import *

NODES=40
PREMISES=12


def generate():
    public=[]; truth=[]; families=[]
    jobs=[('TRAIN',d,i) for d in (1,2) for i in range(100)]
    jobs += [('EVAL',d,i) for d in (1,2,3,4,5) for i in range(60)]
    for split,depth,index in jobs:
        seed=stable([NAMESPACE,split,depth,index]); rng=random.Random(seed)
        ids=list(range(NODES)); rng.shuffle(ids)
        chain=ids[:depth+1]; incoming,decoy_child,decoy_goal=ids[depth+1:depth+4]
        edges=list(zip(chain[:-1],chain[1:]))
        edges += [(incoming,chain[0]),(decoy_child,decoy_goal)]
        rest=iter(ids[depth+4:])
        while len(edges)<PREMISES: edges.append((next(rest),next(rest)))
        rng.shuffle(edges)
        # These are observable local identity ordinals, unrelated to paths or labels.
        names=[f'N{x}' for x in rng.sample(range(100000,1000000),NODES)]
        assert len(set(names))==NODES
        family='UB25F:'+canonical_sha([seed,edges])[:24]
        families.append(dict(family_id=family,split=split,depth=depth,seed=seed,
            queried_inference_depth=depth,global_longest_chain=depth+1))
        for kind,goal in (('positive_control',chain[-1]),('unreachable_goal',decoy_goal)):
            for contract in ('complete','partial'):
                row_id=f'{family}:{kind}:{contract}'
                complete=[True]*NODES
                if contract=='partial': complete[chain[-1]]=False
                row=dict(case_id=row_id,family_id=family,split=split,names=names,
                    facts=[dict(premise_id=i,child=a,parent=b) for i,(a,b) in enumerate(edges)],
                    complete=complete,start=chain[0],goal=goal)
                public.append(row)
                truth.append(dict(case_id=row_id,family_id=family,split=split,depth=depth,kind=kind,
                    contract=contract,expected_label=0 if kind=='positive_control' else 1 if contract=='complete' else 2))
    return public,truth,families


def coordinates(row,current):
    order=list(dict.fromkeys([current,row['goal']]+list(range(NODES))))
    return {entity:f'Entity{i}' for i,entity in enumerate(order)}


def premise_text(a,b):
    fact=f'Entity{a} is immediately inside Entity{b}.'
    question='Which premise gives the immediate container of Entity0? The goal is Entity1.'
    return dict(text='Premise: '+fact+'\nQuestion: '+question,fact=fact,question=question)


def direct_input(row):
    mapping=coordinates(row,row['start'])
    facts=[f"{mapping[f['child']]} is immediately inside {mapping[f['parent']]}." for f in row['facts']]
    factblock=' '.join(facts)
    complete=', '.join(mapping[i] for i,v in enumerate(row['complete']) if v)
    intro='Containment is strict and transitive. Each entity has at most one immediate container.'
    inventory='Public entities: '+', '.join(mapping[i] for i in range(NODES))+'.'
    closure='Immediate-container records are complete for: '+complete+'. Other records are incomplete.'
    observation=' '.join((intro,inventory,factblock,closure))
    question='Is Entity0 transitively inside Entity1?'
    text='Observation: '+observation+'\nQuestion: '+question
    start=len('Observation: '+intro+' '+inventory+' ')
    return dict(text=text,question_start=len('Observation: '+observation+'\nQuestion: '),
        evidence_start=start,evidence_end=start+len(factblock+' '+closure))
