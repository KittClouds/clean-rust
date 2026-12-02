"""Stable semantic IR and ABI lowering; no surface-language matching here."""
import copy
from schema import MAPS

class Boundary(Exception):
    def __init__(self,status,reason,details=None):self.status=status;self.reason=reason;self.details=details or {}

def proposition(schema,atom,resolve,span,scope='OBSERVATION'):
    w=schema['world'];slot=atom['slot']
    if slot not in w['slots'] or slot not in MAPS[w['lane']]:raise Boundary('UNSUPPORTED_INPUT','UNREPRESENTABLE_PREDICATE:'+slot)
    predicate,owner=MAPS[w['lane']][slot];subject=resolve(atom['subject'],atom['kind'] or owner)
    obj=None;actor=subject;value=atom['value']
    if slot=='location':
        obj=resolve(atom['object'],'location');value=next(int(v) for v,e in schema['locations'].items() if e==obj)
    elif atom.get('object'):
        obj=resolve(atom['object'],atom['object_kind'])
    if slot=='key':obj=next(e['id'] for e in schema['entities'] if e['type']=='key')
    if slot=='parcel_held':
        if atom['kind']=='agent':subject=resolve('the parcel','parcel');obj=actor
        else:obj=schema['primary_agent']
    index=w['slots'].index(slot)
    if atom['knowledge']=='UNKNOWN':value=None
    if value is not None and (type(value) is not int or value not in w['domains'][index]):raise Boundary('UNSUPPORTED_INPUT','LITERAL_DOMAIN')
    return dict(ir_version='FRIZZ_PROPOSITION_V03',predicate=predicate,subject=subject,object=obj,value=value,slot=index,
        polarity='NEGATIVE' if value==0 and slot!='location' else 'AFFIRMATIVE' if value is not None else 'UNSPECIFIED',
        epistemic_status=atom['knowledge'],scope=scope,source_span=span,
        derivation=dict(rule=atom['rule'],negation_depth=atom['negation'],discourse_subject=actor))

def lower(schema,props,candidates):
    frame=copy.deepcopy(schema['world']);observation={};unknown=set();goals=[]
    for p in props:
        if p['scope'] not in ('OBSERVATION','GOAL'):continue
        key=str(p['slot']);value=p['value']
        if p['scope']=='GOAL':
            if value is None:raise Boundary('NEEDS_INPUT_CLARIFICATION','UNKNOWN_GOAL')
            goals.append([p['slot'],'eq',value]);continue
        if value is None:
            if key in observation:raise Boundary('CONTRADICTORY_INPUT','KNOWN_AND_UNKNOWN')
            unknown.add(key)
        else:
            if key in unknown or key in observation and observation[key]!=value:raise Boundary('CONTRADICTORY_INPUT','CONFLICTING_ASSERTIONS')
            observation[key]=value
    if not goals or not candidates:raise Boundary('NEEDS_INPUT_CLARIFICATION','MISSING_GOAL_OR_CANDIDATES')
    seen={}
    for i,op,v in goals:
        if i in seen and seen[i]!=v:raise Boundary('CONTRADICTORY_INPUT','CONFLICTING_GOALS')
        seen[i]=v
    ids=[c['candidate_id'] for c in candidates]
    if len(set(ids))!=len(ids):raise Boundary('CONTRADICTORY_INPUT','DUPLICATE_OFFERED_CANDIDATE')
    frame.update(observation=observation,complete_slots=sorted(observation,key=int),goal=list({tuple(g):g for g in goals}.values()),offered_actions=ids)
    missing=[i for i in range(len(frame['slots'])) if str(i) not in observation]
    return frame,dict(unknown_slots=missing,explicit_unknown_slots=sorted(map(int,unknown)),
                      omitted_slots=[i for i in missing if str(i) not in unknown])
