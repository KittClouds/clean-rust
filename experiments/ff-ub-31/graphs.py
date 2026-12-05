"""Fully observed two-step forks; scorer truth only, never model inputs."""
import random
from collections import deque
from common import *

def solve(row):
    adj=[[] for _ in range(40)]
    for e in row['edges']: adj[e['source']].append((e['destination'],e['premise_id']))
    successes=[]; witnesses=[]
    for candidate in (0,1):
        first=row['edges'][candidate]; queue=deque([(first['destination'],[candidate])]); seen={first['destination']}; path=None
        while queue:
            node,proof=queue.popleft()
            if node==row['goal']: path=proof; break
            for dest,pid in adj[node]:
                if dest not in seen: seen.add(dest); queue.append((dest,proof+[pid]))
        if path is not None: successes.append(candidate); witnesses.append(path)
    assert len(successes)==1 and len(witnesses[0])==2
    return dict(world_id=row['world_id'],family_id=row['family_id'],split=row['split'],
        correct_candidate=successes[0],witness=witnesses[0])

def generate():
    worlds=[]; targets=[]; families=[]
    for split,count,pool in (('TRAIN',200,list(range(2,20))),('EVAL',60,list(range(26,40)))):
        for index in range(count):
            seed=stable([NAMESPACE,split,index]); rng=random.Random(seed); nodes=list(pool); rng.shuffle(nodes)
            a,b,dead=nodes[:3]; remaining=nodes[3:]; sources=remaining[:8]; sinks=remaining[8:]
            assert len(sinks)>=3
            nuisance=[]
            # Some disconnected goal mentions prevent whole-graph goal-name presence from selecting a branch.
            for j,source in enumerate(sources):
                dest=1 if j<2 else rng.choice(sinks)
                nuisance.append((source,dest))
            names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
            family='UB31F:'+canonical_sha([seed,a,b,dead,nuisance])[:24]
            for winner in (0,1):
                edges=[(0,a),(0,b),(a,1 if winner==0 else dead),(b,dead if winner==0 else 1)]+nuisance
                row=dict(world_id=family+':'+canonical_sha([seed,winner])[:12],family_id=family,split=split,
                    current=0,goal=1,names=names,vertices=list(range(40)),initial_candidate_ids=[0,1],
                    edges=[dict(premise_id=j,source=x,destination=y) for j,(x,y) in enumerate(edges)])
                target=solve(row); assert target['correct_candidate']==winner
                worlds.append(row); targets.append(dict(**target,world_index=len(worlds)-1))
            families.append(dict(family_id=family,split=split,seed=seed))
    assert len(worlds)==520 and len(families)==260
    return worlds,targets,families
