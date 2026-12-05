"""Independent forward-planner replay of every available candidate consequence."""
from campaign import *
from instrument import reference_distance
from concurrent.futures import ProcessPoolExecutor,as_completed
from collections import Counter
import time

def shard(relative):
    counts=Counter()
    for r in rows(OUT/relative):
        w=r['canonical_world'];t=r['teacher'];base=set(map(tuple,w['state']));scheduled=[(tuple(k),a,b) for k,a,b in w['scheduled']]
        active0={k for k,a,b in scheduled if a<=0 and (b is None or 0<b)}
        active1={k for k,a,b in scheduled if a<=1 and (b is None or 1<b)}
        state=refsim.state_of(base,active0);initialgoal=tuple(w['goal']) in base|active0
        for c in t['candidates']:
            if not c['canonical']['legal'] or not c['canonical_training_available']['legal']:continue
            raw=next(a for a in w['actions'] if a['id']==c['candidate_id'])
            # Independent successor update; scheduled predicates are time channels,
            # not persisted base state. Shift all schedule bounds by one tick.
            schedkeys={k for k,_,_ in scheduled}
            static=set(refsim.to_keys(refsim.apply(state,raw)))-schedkeys
            successor={**w,'state':list(static),'scheduled':[(k,a-1,None if b is None else b-1) for k,a,b in scheduled]}
            d=reference_distance(successor);cost=reference_distance(successor,True,True);env=reference_distance(successor,False,True)
            actual=c['canonical'];assert actual['remaining_distance']==d
            assert actual['remaining_policy_cost']==cost;assert actual['remaining_environment_cost']==env
            post=static|active1
            assert digest(actual['actual_facts_added'])==digest(sorted(post-(base|active0)))
            assert digest(actual['actual_facts_removed'])==digest(sorted((base|active0)-post))
            goal=tuple(w['goal']) in post
            assert actual['goal_added']==(not initialgoal and goal)
            assert actual['goal_removed']==(initialgoal and not goal)
            assert actual['dead_end']==(d is None)
            assert actual['goal_progressing']==(t['global']['remaining_distance'] is not None and d is not None and d<t['global']['remaining_distance'])
            expected=(not initialgoal and w['policy'][raw['type']] and t['global']['remaining_cost'] is not None and cost is not None and w['costs'][raw['type']]+cost==t['global']['remaining_cost'])
            assert actual['optimal']==expected;counts['candidate_consequences']+=1
        counts['roots']+=1
    return counts

def main():
    start=time.time();counts=Counter();paths=[p for p in read(OUT/'LINEAGE-MANIFEST.json')['files'] if p.startswith('targets/')]
    with ProcessPoolExecutor(max_workers=4) as pool:
        for i,f in enumerate(as_completed([pool.submit(shard,p) for p in paths])):
            counts.update(f.result())
            if i%10==0:print(json.dumps({'successor_shards':i+1,'total':len(paths),'seconds':round(time.time()-start,1)}),flush=True)
    write(OUT/'SUCCESSOR-REPLAY.json',{'status':'PASS','fresh_process':True,'counts':dict(counts),'independent':'refsim candidate apply, then forward Dijkstra per available legal successor for unit-step/environment-cost/policy-cost, goal effects, dead ends, progress and optimal membership','unavailable_partial_canonical_targets':'masked, not scored for learner accountability','seconds':time.time()-start})
    print(json.dumps(read(OUT/'SUCCESSOR-REPLAY.json')))

if __name__=='__main__':main()
