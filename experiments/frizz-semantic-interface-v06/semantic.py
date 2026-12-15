"""Compact learned proposition choices. Hypotheses define ABI, not input grammar."""
import re
from ancestor import MODULES,call
from nli import model
Boundary=MODULES['propositions'].Boundary
TEXT={
 'key':('The agent does not have the key.','The agent has the key.'),
 'door_open':('The door is closed.','The door is open.'),
 'parcel_held':('The parcel is not held by the agent.','The parcel is held by the agent.'),
 'delivered':('The parcel has not been delivered.','The parcel has been delivered.'),
 'permit':('The agent is not authorized to move.','The agent is authorized to move.'),
 'authenticated':('The agent is not authenticated.','The agent is authenticated.'),
 'eligible':('The agent is not eligible.','The agent is eligible.'),
 'consent':('The agent has not consented.','The agent has consented.'),
 'refunded':('The agent has not been refunded.','The agent has been refunded.'),
 'verified':('The agent is not verified.','The agent is verified.')}
def normalize(text,schema):
    """Only declared aliases and IDs are normalized; no new entity inferred."""
    aliases={};mentions=[]
    for e in schema['entities']:
        for name in [e['name']]+e['aliases']:
            aliases.setdefault(name.casefold(),[]).append(e)
    pattern=re.compile(r'(?<!\w)('+ '|'.join(re.escape(x) for x in sorted(aliases,key=len,reverse=True))+r')(?!\w)',re.I)
    def replace(m):
        es=aliases[m[0].casefold()]
        if len(es)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','NONUNIQUE_REGISTERED_ALIAS')
        e=es[0];mentions.append(e['id'])
        return 'the '+e['type'] if e['type']!='location' else 'site'+str(next(k for k,v in schema['locations'].items() if v==e['id']))
    return pattern.sub(replace,text),mentions
def choices(schema,scope,unknown=False):
    records=[]
    for i,name in enumerate(schema['world']['slots']):
        if unknown:
            records.append((i,None,"The agent's location is unknown." if name=='location' else 'It is unknown whether '+TEXT[name][1][0].lower()+TEXT[name][1][1:]))
            continue
        if name=='location':
            for v in schema['world']['domains'][i]:records.append((i,v,'The agent is in site'+str(v)+'.'))
        else:
            for v in schema['world']['domains'][i]:records.append((i,v,TEXT[name][v]))
    if scope=='GOAL':records=[(i,v,'The goal is that '+h[0].lower()+h[1:]) for i,v,h in records]
    return records
def proposed(schema,ctx,source,scope,knowledge='KNOWN',threshold=.96):
    raw=source['quote'];normalized,mentions=normalize(raw,schema)
    ctx.current_span=source;ctx.current_kind=scope
    if not mentions:raise Boundary('NEEDS_INPUT_CLARIFICATION','LEARNED_FACT_HAS_NO_EXPLICIT_ENTITY')
    if any(eid!=schema['primary_agent'] and ctx.entities[eid]['type']=='agent' for eid in mentions):
        raise Boundary('UNSUPPORTED_INPUT','OTHER_ACTOR_NOT_REPRESENTABLE')
    def required_entities(slot,value):
        name=schema['world']['slots'][slot];_,kind=MODULES['schema'].MAPS[schema['world']['lane']][name]
        ids={schema['primary_agent'] if kind=='agent' else next(e['id'] for e in schema['entities'] if e['type']==kind)}
        if name=='key':ids.add(next(e['id'] for e in schema['entities'] if e['type']=='key'))
        if name=='parcel_held':ids.add(schema['primary_agent'])
        if name=='location' and value is not None:ids.add(schema['locations'][str(value)])
        return ids
    # Type/identity filtering precedes learned scoring. This is not utility-
    # based pruning and cannot select a binding from the desired decision.
    rec=[r for r in choices(schema,scope,knowledge=='UNKNOWN') if required_entities(r[0],r[1])<=set(mentions)]
    if not rec:raise Boundary('NEEDS_INPUT_CLARIFICATION','NO_EXPLICIT_TYPED_BINDING')
    scores=model().choose(normalized,[h for _,_,h in rec])
    order=sorted(range(len(rec)),key=lambda j:scores[j][1],reverse=True);j=order[0];slot,value,hyp=rec[j]
    # Scope and polarity are explicit. An absent statement is never a false one.
    opposite=max((s[1] for (i,v,h),s in zip(rec,scores) if i==slot and v!=value),default=0.)
    cross=max((s[1] for (i,v,h),s in zip(rec,scores) if i!=slot),default=0.)
    if scores[j][1]<threshold or scores[j][1]-max(opposite,cross)<.35:
        raise Boundary('UNSUPPORTED_INPUT','LEARNED_PROPOSITION_NOT_SUPPORTED',dict(source_span=source,choices=[dict(slot=i,value=v,hypothesis=h,probabilities=s) for (i,v,h),s in zip(rec,scores)]))
    if knowledge=='UNKNOWN':
        known=[r for r in choices(schema,scope) if r[0]==slot and required_entities(r[0],r[1])<=set(mentions)]
        if any(s[1]>=.96 for s in model().choose(normalized,[h for i,v,h in known])):
            raise Boundary('CONTRADICTORY_INPUT','UNKNOWN_SOURCE_CONTAINS_KNOWN_VALUE')
    name=schema['world']['slots'][slot];predicate,kind=MODULES['schema'].MAPS[schema['world']['lane']][name]
    subject=schema['primary_agent'] if kind=='agent' else next(e['id'] for e in schema['entities'] if e['type']==kind)
    required={subject};obj=None
    if name=='key':obj=next(e['id'] for e in schema['entities'] if e['type']=='key');required.add(obj)
    if name=='parcel_held':obj=schema['primary_agent'];required.add(obj)
    if name=='location' and value is not None:obj=schema['locations'][str(value)];required.add(obj)
    if not required<=set(mentions):raise Boundary('NEEDS_INPUT_CLARIFICATION','MISSING_EXPLICIT_ROLE_BINDING')
    return dict(ir_version='FRIZZ_PROPOSITION_V03',predicate=predicate,subject=subject,object=obj,value=value if knowledge=='KNOWN' else None,
        slot=slot,polarity='UNSPECIFIED' if knowledge!='KNOWN' else 'NEGATIVE' if value==0 and name!='location' else 'AFFIRMATIVE',
        epistemic_status=knowledge,scope=scope,source_span=source,
        derivation=dict(rule='FROZEN_NLI_COMPACT_CHOICE_V06',negation_depth=0,discourse_subject=schema['primary_agent'],normalized=normalized,
            hypothesis=hyp,support_probabilities=scores[j],opposite_entailment=opposite,cross_predicate_entailment=cross,
            shared_proposal_support_model=True,not_a_deterministic_entailment_certificate=True))
