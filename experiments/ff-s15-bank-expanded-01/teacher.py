"""Exhaustive finite-state teacher; observable supervision never uses hidden truth."""
from campaign import *
from worlds import slot
from collections import deque,defaultdict,Counter
import heapq

def graph(sm,cap=4096):
    states=[(sm.base0,sm._tick(0))];index={states[0]:0};edges=[];cursor=0
    while cursor<len(states):
        facts_,tick=states[cursor];out=[]
        for ai,a in enumerate(sm.actions):
            if not sm.legal(facts_,tick,a):continue
            ns=(sm.apply(facts_,a),sm._tick(tick+1))
            if ns not in index:
                if len(states)>=cap:raise ValueError('Finite-state teacher cap exceeded; unavailable certificate, never dead-end label')
                index[ns]=len(states);states.append(ns)
            out.append((ai,index[ns]))
        edges.append(out);cursor+=1
    goals=[i for i,(f,t) in enumerate(states) if sm.goal_holds(f,t)]
    return states,edges,goals

def backward(sm,edges,goals,costs,policy=None):
    reverse=[[] for _ in edges]
    for i,out in enumerate(edges):
        for ai,j in out:
            a=sm.actions[ai]
            if policy is None or policy[a.type]:reverse[j].append((i,costs[a.type]))
    distance=[None]*len(edges);heap=[]
    for g in goals:distance[g]=0;heapq.heappush(heap,(0,g))
    while heap:
        d,j=heapq.heappop(heap)
        if distance[j]!=d:continue
        for i,c in reverse[j]:
            nd=d+c
            if distance[i] is None or nd<distance[i]:distance[i]=nd;heapq.heappush(heap,(nd,i))
    return distance

def observation(w):
    hidden=set(map(tuple,w['hidden_slots']));visible=[k for k in map(tuple,w['state']) if slot(k) not in hidden]
    scheduled=[{'key':list(k),'valid_from':start,'valid_to':end} for k,start,end in w['scheduled'] if slot(k) not in hidden]
    sm=sim.Sim(w['state'],w['scheduled'],w['gates'],w['actions'],w['goal'])
    needed={slot(k) for a in sm.actions for k in (*a.pre,*a.neg)}|{slot(tuple(w['goal']))}
    needed|={slot(k) for k in map(tuple,w['state'])}
    complete=sorted(s for s in needed if s not in hidden)
    return {'observed_relations':[{'predicate':k[0],'args':list(k[1:]),'polarity':True,'source':'direct'} for k in sorted(visible)],
      'complete_slots':[list(s) for s in complete],'scheduled_observations':scheduled,'gates':w['gates'],
      'goal':{'predicate':w['goal'][0],'args':list(w['goal'][1:])},'actions':[a for a in w['actions'] if a['id'] in w.get('candidate_ids',[b['id'] for b in w['actions']])],'transition_actions':w['actions'],'policy':{'permissions':w['policy'],'action_costs':w['costs']},
      'bindings':[{'id':e,'name':n,'aliases':[],'type':'ENTITY'} for e,n in sorted(w['names'].items())],'tick':0}

def observable_clause(key,negative,obs):
    positive={tuple([r['predicate'],*r['args']]) for r in obs['observed_relations'] if r['polarity']}
    positive|={tuple(s['key']) for s in obs['scheduled_observations'] if s['valid_from']<=obs['tick'] and (s['valid_to'] is None or obs['tick']<s['valid_to'])}
    if tuple(key) in positive:value='SATISFIED'
    elif slot(key) in set(map(tuple,obs['complete_slots'])):value='VIOLATED'
    else:value='UNKNOWN'
    if negative and value!='UNKNOWN':value='VIOLATED' if value=='SATISFIED' else 'SATISFIED'
    return value

def compose(values):
    if 'VIOLATED' in values:return 'CERTAIN_ILLEGAL'
    return 'UNRESOLVED' if 'UNKNOWN' in values else 'CERTAIN_LEGAL'

def teach(w):
    sm=sim.Sim(w['state'],w['scheduled'],w['gates'],w['actions'],w['goal']);obs=observation(w)
    states,edges,goals=graph(sm);ones={t:1 for t in w['costs']};steps=backward(sm,edges,goals,ones)
    envcost=backward(sm,edges,goals,w['costs']);opcost=backward(sm,edges,goals,w['costs'],w['policy'])
    first=dict(edges[0]);initialgoal=sm.goal_holds(sm.base0,0);fully=not w['required_hidden'];candidates=[]
    initial=sm.base0|sm.active[sm._tick(0)]
    for ai,a in enumerate(sm.actions):
        if a.id not in w.get('candidate_ids',[b['id'] for b in w['actions']]):continue
        clauses=[];seen=Counter()
        for sign,keys in [('positive',a.pre),('negative',a.neg)]:
            for key in keys:
                name=f'{a.type}:{sign}:{key[0]}:{seen[(sign,key[0])]}';seen[(sign,key[0])]+=1
                clauses.append({'clause_id':name,'predicate':key[0],'args':list(key[1:]),'negative':sign=='negative',
                  'observable_status':observable_clause(key,sign=='negative',obs),'canonical_pass':sm.eff_has(sm.base0,0,key) if sign=='positive' else not sm.eff_has(sm.base0,0,key),'canonical_pass_training_available':fully,
                  'information_class':'INTENTIONALLY_HIDDEN' if slot(key) in set(map(tuple,w['hidden_slots'])) else 'OBSERVED' if tuple(key) in initial else 'DERIVABLE_FROM_OBSERVED'})
        status=compose([c['observable_status'] for c in clauses]);legal=ai in first
        if status=='CERTAIN_LEGAL' and not legal or status=='CERTAIN_ILLEGAL' and legal:raise ValueError('Unsound observable composition')
        canonical={'legal':legal,'permitted':legal and w['policy'][a.type]}
        if legal:
            j=first[ai];nf,t=states[j];post=nf|sm.active[t]
            canonical.update({'effects_add':[list(k) for k in sorted(a.add)],'effects_remove':[list(k) for k in sorted(a.rm)],
              'actual_facts_added':[list(k) for k in sorted(post-initial)],'actual_facts_removed':[list(k) for k in sorted(initial-post)],
              'goal_added':not initialgoal and sm.goal_holds(nf,t),'goal_removed':initialgoal and not sm.goal_holds(nf,t),
              'remaining_distance':steps[j],'remaining_environment_cost':envcost[j],'remaining_policy_cost':opcost[j],
              'dead_end':steps[j] is None,'goal_progressing':steps[0] is not None and steps[j] is not None and steps[j]<steps[0]})
        optimal=not initialgoal and legal and w['policy'][a.type] and opcost[0] is not None and opcost[first[ai]] is not None and w['costs'][a.type]+opcost[first[ai]]==opcost[0]
        canonical['optimal']=optimal;canonical['decision_competent']=optimal
        available={k:fully for k in canonical}
        candidates.append({'candidate_id':a.id,'action_type':a.type,'argument_roles':a.args,'clauses':clauses,'observable_legality':status,
          'observable_permission':w['policy'][a.type],'observable_authority':'ABSTAIN_UNRESOLVED' if status=='UNRESOLVED' else 'REFUSE' if status=='CERTAIN_ILLEGAL' or not w['policy'][a.type] else 'LEGAL_ONLY_NOT_DECISION_AUTHORITY',
          'canonical':canonical,'canonical_training_available':available})
    optimal=[c['candidate_id'] for c in candidates if c['canonical']['optimal']]
    chosen=min(optimal) if fully and optimal else None
    disposition='UNRESOLVED' if not fully else 'GOAL_SATISFIED' if initialgoal else 'EXECUTE' if optimal else 'POLICY_UNSAT'
    legal_by_type=Counter(c['action_type'] for c in candidates if c['canonical']['legal']);distances={c['canonical'].get('remaining_distance') for c in candidates if c['canonical']['legal']} - {None}
    goalhidden=slot(tuple(w['goal'])) in set(map(tuple,w['hidden_slots']))
    metadata={'curriculum_stage':w['stage'],'required_capabilities':CAPABILITIES,'observable_required_facts':sum(c['information_class']!='INTENTIONALLY_HIDDEN' for a in candidates for c in a['clauses']),
      'hidden_required_facts':sum(c['information_class']=='INTENTIONALLY_HIDDEN' for a in candidates for c in a['clauses']),
      'legality_clause_count':sum(len(a['clauses']) for a in candidates),'failed_clause_count':sum(not c['canonical_pass'] for a in candidates for c in a['clauses']),
      'legal_candidate_count':sum(legal_by_type.values()),'same_type_legal_count':max(legal_by_type.values(),default=0),
      'same_type_legal_by_action':dict(legal_by_type),'consequence_diversity':len(distances),'goal_distance_min':min(distances) if distances else None,'goal_distance_max':max(distances) if distances else None,
      'candidate_count':len(candidates),'comparison_density':sum(n*(n-1)//2 for n in legal_by_type.values())/max(1,len(candidates)*(len(candidates)-1)//2),
      'ambiguity_status':disposition,'composition_depth':None,'transition_depth':steps[0],
      'focus_action':w['focus_id'],'focus_type':w['focus_type'],'focus_failed_clauses':sum(not c['canonical_pass'] for a in candidates if a['candidate_id']==w['focus_id'] for c in a['clauses'])}
    # One certified cost-optimal rollout supplies action-type runs; no fresh generation or model.
    if opcost[0] is not None and not initialgoal:
        at=0;types=[]
        while at not in goals:
            ai,j=min((ai,j) for ai,j in edges[at] if w['policy'][sm.actions[ai].type] and opcost[j] is not None and w['costs'][sm.actions[ai].type]+opcost[j]==opcost[at])
            types.append(sm.actions[ai].type);at=j
        metadata['composition_depth']=sum(i==0 or types[i]!=types[i-1] for i in range(len(types)))
    axes={'binding':len(w['names']),'evidence_support':len(obs['observed_relations']),'counterevidence':0,'missing_requirements':metadata['hidden_required_facts'],'conflict':False,
      'composition_depth':metadata['composition_depth'],'transition_depth':metadata['transition_depth'],'candidate_comparison':metadata['same_type_legal_count'],'globalization':1,'nuisance_invariance':2}
    queries=sorted({tuple([c['predicate'],*c['args']]) for a in candidates for c in a['clauses']}|set(map(tuple,w['state'])))
    # Queries themselves are observable questions, never answers or hidden facts.
    # Only candidate-derived questions are allowed for a deliberately hidden slot.
    queries=[q for q in queries if slot(q) not in set(map(tuple,w['hidden_slots'])) or any(tuple([c['predicate'],*c['args']])==q for a in candidates for c in a['clauses'])]
    obs['fact_queries']=[{'predicate':q[0],'args':list(q[1:])} for q in queries]
    fact_targets=[{'query':q,'status':observable_clause(q,False,obs)} for q in queries]
    metadata['required_capabilities']=list(CAPABILITIES) if w['stage'] in ('integration','integrated-acquisition','mixed') else {
      'grounding':CAPABILITIES[:3], 'legality-single':CAPABILITIES[:8], 'legality-composed':CAPABILITIES[:8],
      'effects':['transition_effects','goal_progress'], 'consequence':['transition_effects','goal_progress','distance_cost_to_go'],
      'same-type-comparison':['same_type_legal_comparison','optimal_set_membership','selected_action','distance_cost_to_go'],
      'uncertainty':['epistemic_unknown','abstention_authority','candidate_legality']}[w['stage']]
    return obs,{'fact_query_targets':fact_targets,'candidates':candidates,'disposition':disposition,'selected_action_id':chosen,'selected_action_eligible':fully and len(optimal)==1,
      'logged_action_diagnostic_only_when_tied':len(optimal)>1,'optimal_action_ids':optimal if fully else [],'optimal_set_available':fully and not initialgoal and bool(optimal),
      'global':{'initial_goal_satisfied':initialgoal if not goalhidden else None,'goal_satisfaction_available':not goalhidden,'remaining_distance':steps[0] if fully else None,'remaining_cost':opcost[0] if fully else None},
      'metadata':metadata,'capability_axes':axes,'certificate':{'reachable_states':len(states),'edges':sum(map(len,edges)),'finite_space_exhausted':True,'graph_digest':digest([[[sorted(f),t] for f,t in states],edges,goals]),'oracle_only':True},
      'field_roles':{'observable_legality':'TRAINING_TARGET','canonical':'TRAINING_TARGET_WHEN_AVAILABLE_ELSE_DIAGNOSTIC_TRUTH','certificate':'SIMULATOR_ONLY_ORACLE','metadata':'JOIN_AND_CURRICULUM_ONLY'}}
