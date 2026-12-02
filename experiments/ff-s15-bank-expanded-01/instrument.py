"""Independent transitions and observation-firewall checks for every root."""
from campaign import *
from teacher import compose,observable_clause
from worlds import slot
import heapq

def reference_distance(w,policy=False,weighted=False):
    """Independent forward Dijkstra, with explicit tick-local observation refresh."""
    bounds=[b for _,a,z in w['scheduled'] for b in (a,z) if b is not None];tcap=max(bounds,default=-1)+1
    initial=(frozenset(map(tuple,w['state'])),0);cost={initial:0};heap=[(0,0,initial)];serial=0
    schedkeys={tuple(k) for k,_,_ in w['scheduled']}
    while heap:
        d,_,node=heapq.heappop(heap)
        if cost[node]!=d:continue
        base,t=node;active={tuple(k) for k,a,b in w['scheduled'] if a<=t and (b is None or t<b)}
        st=refsim.state_of(base,active)
        if tuple(w['goal']) in refsim.to_keys(st):return d
        for raw in w['actions']:
            if policy and not w['policy'][raw['type']]:continue
            if not refsim.legal(st,raw,w['gates']):continue
            ns=(frozenset(refsim.to_keys(refsim.apply(st,raw))-schedkeys),min(t+1,tcap))
            nd=d+(w['costs'][raw['type']] if weighted else 1)
            if ns not in cost or nd<cost[ns]:cost[ns]=nd;serial+=1;heapq.heappush(heap,(nd,serial,ns))
    return None

def verify_distances(w,t):
    if not w['required_hidden']:
        assert reference_distance(w)==t['global']['remaining_distance']
        assert reference_distance(w,True,True)==t['global']['remaining_cost']
    return True

def verify(w,obs,t):
    sm=sim.Sim(w['state'],w['scheduled'],w['gates'],w['actions'],w['goal'])
    state=refsim.state_of(w['state'],sm.active[sm._tick(0)])
    chosen=[a for a in w['actions'] if a['id'] in w.get('candidate_ids',[b['id'] for b in w['actions']])]
    assert len(t['candidates'])==len(chosen)
    assert [a['candidate_id'] for a in t['candidates']]==[a['id'] for a in chosen]
    for raw,c in zip(chosen,t['candidates']):
        legal=refsim.legal(state,raw,w['gates'])
        assert legal==c['canonical']['legal'],('reference legality',raw)
        assert all(p['canonical_pass'] for p in c['clauses'])==legal
        values=[observable_clause((p['predicate'],*p['args']),p['negative'],obs) for p in c['clauses']]
        assert compose(values)==c['observable_legality']
        if legal:
            expected=sm.apply(sm.base0,sm.by_id[raw['id']])
            actual=refsim.to_keys(refsim.apply(state,raw))
            # refsim state includes scheduled observations; compare static worlds
            # exactly, and scheduled worlds after removing time-local scheduled keys.
            scheduled_keys={tuple(k) for k,_,_ in w['scheduled']}
            assert set(actual)-scheduled_keys==set(expected)-scheduled_keys,('effect parity',raw)
        if not w['required_hidden']:assert c['observable_legality']!='UNRESOLVED'
        else:
            assert not any(c['canonical_training_available'].values())
            assert not any(p['canonical_pass_training_available'] for p in c['clauses'])
    assert set(t['capability_axes'])==set(AXES)
    hidden=set(map(tuple,w['hidden_slots']))
    assert not hidden.intersection(map(tuple,obs['complete_slots']))
    assert all(slot((r['predicate'],*r['args'])) not in hidden for r in obs['observed_relations'])
    assert all(slot(tuple(s['key'])) not in hidden for s in obs['scheduled_observations'])
    assert t['certificate']['finite_space_exhausted']
    assert len(set(map(slot,map(tuple,w['state']))))==len(w['state']), 'Contradictory exclusive slot'
    return True
