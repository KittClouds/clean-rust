"""New public reference/incident pairs and scorer-only reachability oracle."""
import random
from collections import deque
from common import *

def solve(row):
    adj=[[] for _ in range(40)]
    for e in row['edges']: adj[e['source']].append((e['destination'],e['premise_id']))
    winners=[]; paths=[]
    for candidate in (0,1):
        queue=deque([(row['edges'][candidate]['destination'],[candidate])]); seen=set(); found=None
        while queue:
            node,path=queue.popleft()
            if node==row['goal']: found=path; break
            if node in seen: continue
            seen.add(node)
            queue.extend((dest,path+[pid]) for dest,pid in adj[node] if dest not in seen)
        if found is not None: winners.append(candidate); paths.append(found)
    assert len(winners)==1 and len(paths[0])==2
    return dict(world_id=row['world_id'],family_id=row['family_id'],condition=row['condition'],
        correct_candidate=winners[0],witness=paths[0])

def generate():
    worlds=[]; truth=[]; families=[]
    for index in range(60):
        seed=stable([NAMESPACE,index]); rng=random.Random(seed); nodes=list(range(26,40)); rng.shuffle(nodes)
        a,b,dead=nodes[:3]; remainder=nodes[3:]; sources=remainder[:8]; sinks=remainder[8:]
        nuisance=[(src,1 if j<2 else rng.choice(sinks)) for j,src in enumerate(sources)]
        names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
        family='UB32F:'+canonical_sha([seed,a,b,dead,nuisance])[:24]
        for condition in CONDITIONS:
            for winner in (0,1):
                if condition=='REFERENCE': continuation=[(a,1 if winner==0 else dead),(b,dead if winner==0 else 1)]
                else: continuation=[(a,1),(1,b)] if winner==0 else [(1,a),(b,1)]
                edges=[(0,a),(0,b)]+continuation+nuisance
                row=dict(world_id=family+':'+canonical_sha([condition,winner,seed])[:12],family_id=family,condition=condition,
                    current=0,goal=1,vertices=list(range(40)),names=names,initial_candidate_ids=[0,1],
                    edges=[dict(premise_id=j,source=x,destination=y) for j,(x,y) in enumerate(edges)])
                t=solve(row); assert t['correct_candidate']==winner
                worlds.append(row); truth.append(dict(**t,world_index=len(worlds)-1))
        families.append(dict(family_id=family,seed=seed))
    assert len(worlds)==240 and len(families)==60
    return worlds,truth,families
