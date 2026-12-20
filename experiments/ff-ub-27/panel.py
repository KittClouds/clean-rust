"""Fresh public snapshots; truth generation is never imported by predictor."""
import random
from collections import Counter
from common import *

def shape(edges):
    children={i:[] for i in range(40)}; parents={}
    for a,b in edges:
        assert a!=b and a not in parents
        parents[a]=b; children[b].append(a)
    visiting=set()
    def tree(n):
        assert n not in visiting
        visiting.add(n); value='('+''.join(sorted(tree(c) for c in children[n]))+')'; visiting.remove(n)
        return value
    # Exact rooted-forest isomorphism code, including the isolated public entities.
    return '|'.join(sorted(tree(n) for n in range(40) if n not in parents))

def role(fact):
    return 0 if fact['child']==0 else 1 if fact['parent']==0 else 2

def generate():
    menus=[]; families=[]; probe=[]; truth=[]
    for split,count,pool in (('TRAIN',120,list(range(2,20))),('EVAL',60,list(range(26,40)))):
        for fi in range(count):
            seed=stable([NAMESPACE,split,fi]); rng=random.Random(seed)
            family='UB27F:'+canonical_sha([NAMESPACE,split,fi])[:24]
            family_shapes=[]
            for kind in ('supported','terminal'):
                nodes=rng.sample(pool,13)
                if split=='TRAIN':
                    order=nodes[:13]; order[5 if kind=='supported' else 12]=0
                    edges=list(zip(order[:-1],order[1:]))
                else:
                    # Unique outgoing parent; multiple incoming distractors, not multiple usable steps.
                    a,b,c,d,e=nodes[:5]
                    if kind=='supported': edges=[(a,0),(c,0),(0,b),(b,d),(d,e)]
                    else: edges=[(a,0),(c,0),(b,0),(d,0),(e,0)]
                    targets=[0,b,d,e] if kind=='supported' else [0,a,b,c,d,e]
                    for child in nodes[5:12]: edges.append((child,rng.choice(targets)))
                assert len(edges)==12
                signature=shape(edges); family_shapes.append(canonical_sha(signature))
                rng.shuffle(edges)
                row=dict(case_id=family+':'+kind,family_id=family,split=split,current=0,goal=1,
                    names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)],
                    facts=[dict(premise_id=j,child=a,parent=b) for j,(a,b) in enumerate(edges)])
                menu_index=len(menus); menus.append(row)
                labels=[role(f) for f in row['facts']]; outgoing=[j for j,y in enumerate(labels) if y==0]
                assert len(outgoing)==(1 if kind=='supported' else 0)
                truth.append(dict(case_id=row['case_id'],family_id=family,split=split,kind=kind,
                    menu_index=menu_index,roles=labels,selected=outgoing[0] if outgoing else 12,
                    graph_shape=signature))
                if kind=='supported':
                    for y in range(3):
                        candidate=rng.choice([j for j,label in enumerate(labels) if label==y])
                        probe.append(dict(family_id=family,split=split,menu_index=menu_index,candidate=candidate,label=y))
            families.append(dict(family_id=family,split=split,seed=seed,shape_sha256=family_shapes))
    assert len(menus)==360 and len(probe)==540
    return menus,families,probe,truth
