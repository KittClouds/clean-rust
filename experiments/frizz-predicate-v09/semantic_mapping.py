"""Prospective mapping to Chief's independent semantic axes; no label lookup."""
from util import hashed
from ancestor import MAPS

SEMANTIC_FIELDS=('predicate','arguments','literal','polarity','knowledge','source_scope','speech_role','offered_candidate_ids')
SCOPES={'OBSERVATION':'CURRENT','GOAL':'CURRENT','REPORTED_CLAIM':'REPORTED','REPORTED':'REPORTED',
    'QUOTED':'QUOTED','HISTORICAL':'HISTORICAL','SUPERSEDED':'HISTORICAL','HYPOTHETICAL':'HYPOTHETICAL'}

def semantic_key(p):return tuple(hashed(p.get(k)) for k in SEMANTIC_FIELDS)

def primitive(row,p):
    pred=p['predicate'];s=p['subject'];o=p['object'];schema=row['schema'];primary=schema['primary_agent']
    if pred=='AT':args=dict(agent=s,**({'location':o} if o is not None else {}))
    elif pred=='HAS_KEY':args=dict(agent=s,object=o)
    elif pred=='HELD':args=dict(agent=o,object=s)
    elif pred=='OPEN':args=dict(door=s)
    elif pred=='DELIVERED':args=dict(parcel=s)
    else:args=dict(agent=s)
    scope=SCOPES.get(p['scope'],p['scope']);role='GOAL' if p['scope']=='GOAL' else 'STATE'
    knowledge=scope if scope in ('REPORTED','QUOTED','HYPOTHETICAL') else p['epistemic_status']
    index=p['slot'];slot=schema['world']['slots'][index];mapping=dict(slot=slot,index=index,operator='eq',value=p['value'])
    limitation=None
    if MAPS[schema['world']['lane']][slot][0]!=pred:limitation='PREDICATE_SLOT_MISMATCH';mapping=None
    if 'agent' in args and args['agent']!=primary:limitation='SECONDARY_AGENT_NO_BANK_SLOT'
    if p['value'] is not None and p['value'] not in schema['world']['domains'][index]:limitation='OUTSIDE_PUBLIC_DOMAIN'
    admissible=scope=='CURRENT' and role=='STATE' and knowledge=='KNOWN' and mapping is not None and limitation is None
    # Admission rubric is frozen separately from semantic acquisition.
    reasons=[]
    if limitation:reasons.append(limitation)
    if scope!='CURRENT':reasons.append('NON_CURRENT_SOURCE_SCOPE')
    if knowledge=='UNKNOWN':reasons.append('UNKNOWN_NO_LITERAL_VALUE')
    admitted=not reasons and mapping is not None
    span=p.get('source_span',row['source_span']);interval=[span['start'],span['end']]
    return dict(predicate=pred,arguments=args,literal=p['value'],polarity='POSITIVE' if p['polarity']=='AFFIRMATIVE' else p['polarity'],
        knowledge=knowledge,source_scope=scope,speech_role=role,slot_mapping=mapping,
        current_observation_admissible=admissible,bank_admission='ADMIT' if admitted else 'REVIEW',
        abi_limitation=limitation,review_reasons=reasons,
        evidence_intervals=[interval],offered_candidate_ids=[])

def project(row,got):
    props=[];seen={}
    records=got['propositions']
    if not records and got.get('constituents'):records=[p for c in got['constituents'] for p in c['propositions']]
    for p in records:
        x=primitive(row,p);k=semantic_key(x)
        if k in seen:
            existing=props[seen[k]]
            for span in x['evidence_intervals']:
                if span not in existing['evidence_intervals']:existing['evidence_intervals'].append(span)
        else:seen[k]=len(props);props.append(x)
    menu=[c['candidate_id'] for c in got.get('candidates',[])]
    if menu:
        source=row['source_span'];props.append(dict(predicate='OFFERED_MENU',arguments={},literal=None,polarity='POSITIVE',
            knowledge='KNOWN',source_scope='CURRENT',speech_role='MENU',slot_mapping=None,current_observation_admissible=False,
            bank_admission='ADMIT',abi_limitation=None,review_reasons=[],evidence_intervals=[[source['start'],source['end']]],offered_candidate_ids=menu))
    admit=got['status']=='EXTRACTED' and bool(props) and all(p['bank_admission']=='ADMIT' for p in props)
    observation={};goals=[]
    for p in props:
        m=p['slot_mapping']
        if p['current_observation_admissible']:observation[str(m['index'])]=m['value']
        if p['speech_role']=='GOAL' and m is not None:goals.append(m)
    return dict(semantic_resolution='EXACT_AUTHORED_MEANING' if got['status']=='EXTRACTED' else
        'CONFLICT' if got['status']=='CONTRADICTORY_INPUT' else 'AMBIGUOUS' if got['status']=='NEEDS_INPUT_CLARIFICATION' else 'UNRESOLVED',
        bank_admission='ADMIT' if admit else 'REVIEW',propositions=props,current_observation=observation if admit else None,
        goal_constraints=goals,offered_menu=menu,no_ACT_authority=True)

def evidence_valid(row,got):
    base=row['source_span']['start'];text=row['text']
    for p in got['propositions']:
        span=p.get('source_span',row['source_span']);a,z=span['start']-base,span['end']-base
        if not 0<=a<z<=len(text) or span['quote']!=text[a:z]:return False
    return True
