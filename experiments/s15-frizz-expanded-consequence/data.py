"""Masked consequence tensors; observable features and teacher labels stay separate."""
from common import *
from spans import WORLD_FIELDS

NUMERIC=('remaining_distance','remaining_environment_cost','remaining_policy_cost')
GOAL=('goal_added','goal_removed','goal_progressing')
EFFECT=('actual_facts_added','actual_facts_removed','effects_add','effects_remove')

def vocabulary():
    # Fit symbolic vocabularies only on public TRAIN fields, never gold effects.
    predicates=set();types=set();roles=set()
    for b in batches('TRAIN'):
        v=b['views'][0]
        predicates.update(k[0] for k in effect_universe(v))
        for a in v['actions']:types.add(a['type']);roles.update(a['args'])
    return {'predicates':sorted(predicates),'action_types':sorted(types),'argument_roles':sorted(roles)}

def labels(b,keys):
    candidates=b['targets']['candidates'];n=len(candidates);f=len(keys)
    numeric=torch.zeros(n,3);numeric_mask=torch.zeros(n,3,dtype=torch.bool)
    goal=torch.zeros(n,3);legal=torch.zeros(n,dtype=torch.bool)
    effects=torch.zeros(n,f,4);reach=torch.zeros(n,3)
    statuses=[];index={tuple(k):i for i,k in enumerate(keys)}
    for j,c in enumerate(candidates):
        d=c['supervised_canonical'];legal[j]=d.get('legal',False)
        statuses.append(c['observable_legality'])
        if not legal[j]:continue
        for k,field in enumerate(NUMERIC):
            if field not in d:raise ValueError('legal successor target missing '+field)
            if d[field] is not None:numeric[j,k]=d[field];numeric_mask[j,k]=True
        for k,field in enumerate(GOAL):goal[j,k]=d[field]
        reach[j]=torch.tensor([d['dead_end'],d['remaining_policy_cost'] is None,d['remaining_distance']==0])
        for k,field in enumerate(EFFECT):
            for fact in d[field]:effects[j,index[tuple(fact)],k]=1
    return {'numeric':numeric,'numeric_mask':numeric_mask,'goal':goal,
        'legal_successor_mask':legal,'effects':effects,'reach':reach,
        'permission':torch.tensor([c['observable_permission'] for c in candidates],dtype=torch.bool),
        'edge_cost':torch.tensor([b['views'][0]['policy']['action_costs'][a['type']] for a in b['views'][0]['actions']],dtype=torch.float32),
        'observable_legality':statuses,'selected_action_id':b['targets']['selected_action_id'],
        'selected_action_mask':b['targets']['selected_action_mask'],
        'optimal_action_ids':b['targets']['optimal_action_ids'],'optimal_set_mask':b['targets']['optimal_set_mask']}

def observable_features(v,cached,vocab):
    # All symbolic lookup keys originate in model_inputs; unseen DEV values map
    # to explicit UNK, rather than expanding the vocabulary after scoring.
    keys=effect_universe(v);entities=v['bindings']
    ids=[e['id'] for e in entities]
    predicate={p:i+1 for i,p in enumerate(vocab['predicates'])}
    action={p:i+1 for i,p in enumerate(vocab['action_types'])}
    role={p:i+1 for i,p in enumerate(vocab['argument_roles'])}
    ix={name:i for i,name in enumerate(ids)}
    fact_entity=torch.zeros(len(keys),4,1024,dtype=torch.float16)
    fact_presence=torch.zeros(len(keys),4,dtype=torch.bool)
    for j,key in enumerate(keys):
        if len(key)>5:raise ValueError('unqualified fact arity')
        for k,arg in enumerate(key[1:]):
            if arg in ix:fact_entity[j,k]=cached['entity'][ix[arg]];fact_presence[j,k]=True
    args=torch.zeros(len(v['actions']),4,1024,dtype=torch.float16)
    arg_roles=torch.zeros(len(v['actions']),4,dtype=torch.long)
    presence=torch.zeros(len(v['actions']),4,dtype=torch.bool)
    for j,a in enumerate(v['actions']):
        if len(a['args'])>4:raise ValueError('unqualified argument count')
        for k,(name,value) in enumerate(sorted(a['args'].items())):
            arg_roles[j,k]=role.get(name,0)
            if value in ix:args[j,k]=cached['entity'][ix[value]];presence[j,k]=True
    return {'candidate':cached['candidate'],'world':cached['world'],
        'world_kind':torch.tensor([WORLD_FIELDS.index(k) for k in cached['world_types']]),
        'goal':cached['goal'],'global':cached['global'],'argument':args,
        'argument_role':arg_roles,'argument_presence':presence,
        'action_type':torch.tensor([action.get(a['type'],0) for a in v['actions']]),
        'fact_entity':fact_entity,'fact_presence':fact_presence,
        'fact_predicate':torch.tensor([predicate.get(k[0],0) for k in keys]),
        'fact_keys':keys}

def assemble(b,cached,vocab):
    if cached['root_id']!=b['root_id']:raise ValueError('cache root mismatch')
    ids=[a['id'] for a in b['views'][0]['actions']]
    if cached['candidate_ids']!=ids:raise ValueError('candidate ABI mismatch')
    views=[]
    for v,c in zip(b['views'],cached['views'],strict=True):
        if c['text_sha256']!=hashlib.sha256(v['input_text'].encode()).hexdigest():raise ValueError('cache text mismatch')
        views.append(observable_features(v,c,vocab))
    return {'root_id':b['root_id'],'family_id':b['family_id'],'candidate_ids':ids,
        'inputs':views,'teachers':labels(b,views[0]['fact_keys'])}

def stream(split,vocab):
    # Mmap one immutable extraction chunk at a time, avoid a giant RAM dataset.
    iterator=iter(batches(split));seen=0
    for p in sorted((CACHE/split).glob('*.pt')):
        if int(p.stem)!=seen:raise ValueError('noncontiguous extraction chunks')
        for cached in load(p):
            b=next(iterator);yield assemble(b,cached,vocab);seen+=1
    expected={'TRAIN':42000,'DEV':6900}[split]
    if seen!=expected:raise ValueError('incomplete extraction population '+str(seen))
