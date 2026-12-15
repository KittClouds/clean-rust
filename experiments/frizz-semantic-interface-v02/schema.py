"""Public declarations: symbol identities and known mechanics, never observations."""
import copy
import re

PLAN={'location':('AT','agent'),'key':('HAS_KEY','agent'),'door_open':('OPEN','door'),
      'parcel_held':('HELD','parcel'),'delivered':('DELIVERED','parcel'),'permit':('MOVEMENT_AUTHORIZED','agent')}
POLICY={'authenticated':('AUTHENTICATED','agent'),'eligible':('ELIGIBLE','agent'),
        'consent':('CONSENT','agent'),'refunded':('REFUNDED','agent'),'verified':('VERIFIED','agent')}
MAPS={'planning':PLAN,'policy_tools':POLICY}
ROLES={'TAKE_KEY':['agent','key'],'OPEN':['agent','door'],'TAKE_PARCEL':['agent','parcel'],
       'REQUEST_PERMIT':['agent'],'MOVE':['agent','source','destination'],'DELIVER':['agent','parcel'],
       'WAIT':['agent'],'LOGIN':['agent'],'VERIFY':['agent'],'REQUEST_CONSENT':['agent'],
       'REFUND':['agent','procedure'],'LOGOUT':['agent']}

def norm(s):return re.sub(r'\s+',' ',s.casefold().strip())

def declare(frame,names,labels):
    """Corpus builder helper: uses only the supplied public frame and independent names."""
    base=copy.deepcopy(frame)
    for key in ('observation','complete_slots','goal','offered_actions'):base.pop(key)
    entities=[dict(id='agent',type='agent',name=names['agent'],aliases=['the robot','the agent'] if frame['lane']=='planning' else ['the customer','the account holder'])]
    if frame['lane']=='planning':
        entities += [dict(id=k,type=k,name=names[k],aliases=['the '+alias]) for k,alias in (('key','key'),('door','passage'),('parcel','parcel'))]
        entities += [dict(id='loc_'+str(v),type='location',name=names['locations'][v],aliases=[]) for v in frame['domains'][frame['slots'].index('location')]]
    candidates=[]
    for a,label in zip(frame['actions'],labels):
        kind=a['type'];roles={'agent':'agent'}
        if kind not in ROLES:raise ValueError('UNSUPPORTED_ACTION:'+kind)
        if kind in ('TAKE_KEY',):roles['key']='key'
        if kind=='OPEN':roles['door']='door'
        if kind in ('TAKE_PARCEL','DELIVER'):roles['parcel']='parcel'
        if kind=='MOVE':
            s=frame['slots'].index('location')
            src=next(v for i,op,v in a['preconditions'] if i==s and op=='eq')
            dst=next(v for i,v in a['effects'] if i==s)
            roles.update(source='loc_'+str(src),destination='loc_'+str(dst))
        if kind=='REFUND':roles['procedure']=a['id'].split(':',1)[1]
        candidates.append(dict(id=a['id'],label=label,type=kind,roles=roles))
    return dict(world=base,entities=entities,candidates=candidates,primary_agent='agent',
                locations={str(v):'loc_'+str(v) for v in frame['domains'][0]} if frame['lane']=='planning' else {})

def validate(schema):
    if set(schema)!={'world','entities','candidates','primary_agent','locations'}:raise ValueError('SCHEMA_ENVELOPE_FIELDS')
    w=schema['world'];lane=w.get('lane')
    if lane not in MAPS:raise ValueError('UNSUPPORTED_LANE')
    if any(k in w for k in ('initial','observation','complete_slots','goal','offered_actions','targets','decision')):raise ValueError('PUBLIC_BOUNDARY')
    if set(w['slots'])-set(MAPS[lane]):raise ValueError('UNSUPPORTED_SLOT')
    if len(w['slots'])!=len(w['domains']) or len(set(w['slots']))!=len(w['slots']):raise ValueError('SLOT_ABI')
    for slot,domain in zip(w['slots'],w['domains']):
        if not domain or any(type(v) is not int or not 0<=v<=255 for v in domain):raise ValueError('DOMAIN_ABI')
        if slot!='location' and set(domain)-{0,1}:raise ValueError('NONBOOLEAN_ATTRIBUTE')
    entities=schema['entities'];ids={e['id'] for e in entities}
    if len(ids)!=len(entities):raise ValueError('DUPLICATE_ENTITY')
    for e in entities:
        if set(e)!={'id','type','name','aliases'} or e['type'] not in ('agent','location','key','door','parcel'):raise ValueError('ENTITY_ABI')
        if any(not isinstance(v,str) or not v.strip() for v in [e['name']]+e['aliases']):raise ValueError('ENTITY_NAMES')
    by_id={e['id']:e for e in entities}
    if lane=='planning':
        for kind in ('key','door','parcel'):
            if sum(e['type']==kind for e in entities)!=1:raise ValueError('SINGLE_RESOURCE_SLOT_ABI:'+kind)
    if by_id.get(schema['primary_agent'],{}).get('type')!='agent':raise ValueError('PRIMARY_AGENT')
    actions={a['id']:a for a in w['actions']}
    cs=schema['candidates'];labels=[norm(c['label']) for c in cs]
    if len(set(labels))!=len(labels) or {c['id'] for c in cs}!=set(actions) or len(cs)!=len(actions):raise ValueError('CANDIDATE_IDENTITIES')
    for c in cs:
        a=actions[c['id']]
        if set(c)!={'id','label','type','roles'} or c['type']!=a['type'] or set(c['roles'])!=set(ROLES.get(c['type'],[])):raise ValueError('CANDIDATE_ROLES')
        if c['roles']['agent']!=schema['primary_agent']:raise ValueError('CANDIDATE_AGENT')
        for role,eid in c['roles'].items():
            if role=='procedure':
                if eid not in ('standard','reviewed','express'):raise ValueError('PROCEDURE')
            elif by_id.get(eid,{}).get('type')!=('location' if role in ('source','destination') else role):raise ValueError('ROLE_TYPE')
        if c['type']=='MOVE':
            slot=w['slots'].index('location')
            src=next(v for i,op,v in a['preconditions'] if i==slot and op=='eq')
            dst=next(v for i,v in a['effects'] if i==slot)
            if schema['locations'].get(str(src))!=c['roles']['source'] or schema['locations'].get(str(dst))!=c['roles']['destination']:raise ValueError('MOVE_ROLE_MECHANICS')
    if lane=='planning':
        domain=w['domains'][w['slots'].index('location')]
        if set(schema['locations'])!={str(v) for v in domain} or len(set(schema['locations'].values()))!=len(domain) or any(by_id.get(eid,{}).get('type')!='location' for eid in schema['locations'].values()):raise ValueError('LOCATION_BINDINGS')
    elif schema['locations']:raise ValueError('UNSUPPORTED_LOCATIONS')
    return schema

