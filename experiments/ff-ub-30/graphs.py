"""New directed-reachability instrument. Never imported by prediction worker."""
import random
from collections import deque
from common import *

def witness(edges,start,goal):
    adjacency=[[] for _ in range(40)]
    for pid,a,b in edges: adjacency[a].append((b,pid))
    queue=deque([(start,[])]); seen={start}
    while queue:
        current,path=queue.popleft()
        if current==goal: return path
        for target,pid in adjacency[current]:
            if target not in seen: seen.add(target); queue.append((target,path+[pid]))
    return None

def oracle(row):
    edges=[(e['premise_id'],e['source'],e['destination']) for e in row['edges']]
    out=[]; paths={}
    for pid in (0,1):
        edge=row['edges'][pid]; assert edge['source']==row['current']
        path=witness(edges,edge['destination'],row['goal'])
        if path is not None: out.append(pid); paths[str(pid)]=[pid]+path
    assert len(out)==1
    return dict(world_id=row['world_id'],family_id=row['family_id'],correct_initial_candidate=out[0],
        reaching_path=paths[str(out[0])],branch_reaches_goal=[int(k) in out for k in (0,1)])

def generate():
    worlds=[]; families=[]; targets=[]
    for depth in (3,4,5):
        for index in range(20):
            seed=stable([NAMESPACE,depth,index]); rng=random.Random(seed)
            pool=list(range(2,40)); rng.shuffle(pool)
            a,b=pool[:2]; cursor=2
            amids=pool[cursor:cursor+depth-2]; cursor+=depth-2
            bmids=pool[cursor:cursor+depth-2]; cursor+=depth-2
            dead=pool[cursor]; cursor+=1
            families_id='UB30F:'+canonical_sha([seed,a,b,amids,bmids])[:24]
            names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
            common=[(0,a),(0,b)]
            filler=[]
            while len(common)+2*(depth-1)+len(filler)<12:
                filler.append((pool[cursor],pool[cursor+1])); cursor+=2
            for winner in (0,1):
                path_a=[a]+amids+[1 if winner==0 else dead]
                path_b=[b]+bmids+[dead if winner==0 else 1]
                edges=common+list(zip(path_a[:-1],path_a[1:]))+list(zip(path_b[:-1],path_b[1:]))+filler
                row=dict(world_id=f'{families_id}:world{winner}',family_id=families_id,
                    current=0,goal=1,names=names,vertices=list(range(40)),
                    edges=[dict(premise_id=i,source=x,destination=y) for i,(x,y) in enumerate(edges)],
                    initial_candidate_ids=[0,1],observation_contract='FULLY_OBSERVED_DIRECTED_GRAPH')
                target=oracle(row); assert target['correct_initial_candidate']==winner
                assert len(target['reaching_path'])==depth
                worlds.append(row); targets.append(dict(**target,world_index=len(worlds)-1,depth=depth))
            families.append(dict(family_id=families_id,seed=seed,goal_path_depth=depth))
    return worlds,targets,families

def test():
    edges=[(0,0,2),(1,0,3),(2,2,1),(3,3,4)]
    assert witness(edges,2,1)==[2] and witness(edges,3,1) is None
    reversed_edges=[(p,b,a) for p,a,b in edges]
    assert witness(reversed_edges,2,1) is None
    # Branching is allowed here; it is deliberately excluded by the old contract.
    assert sum(a==0 for _,a,b in edges)==2
    return dict(BFS_positive_negative_and_direction_tests=True,nonfunctional_fork_allowed=True)
