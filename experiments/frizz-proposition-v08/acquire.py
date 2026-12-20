"""Identity-preserving finite semantic hypotheses, not document admission."""
import re
from copy import deepcopy
from bridge import call,old,OLD,Boundary,MAPS
from corpus import expected
FIELDS=('predicate','subject','object','slot','value','polarity','epistemic_status','scope')
NONCURRENT={'historical','quoted','reported','hypothetical','superseded','historical-quoted'}
def key(p):return tuple(p.get(k) for k in FIELDS)
def scope(status):return 'GOAL' if status=='goal' else 'OBSERVATION' if status in ('current','unknown','correction','adoption') else status.upper()

def symbols(schema,text,scan=None):
    aliases={};names={};counts={}
    for e in schema['entities']:
        t=e['type'];n=counts.get(t,0);counts[t]=n+1
        names[e['id']]=(['Alice','Bob','Carol','David'][n] if t=='agent' and n<4 else 'agent'+str(n) if t=='agent' else
            ['storage','workshop','office','attic'][n] if t=='location' and n<4 else 'location'+str(n) if t=='location' else 'the '+t+(' '+str(n) if n else ''))
        for a in [e['name']]+e['aliases']:aliases.setdefault(a.casefold(),set()).add(e['id'])
    if scan is not None:
        raw=text.encode();matches={}
        for m in scan['mentions']:matches.setdefault((m['start'],m['end']),set()).add(m['id'])
        chosen=[];until=0
        for (a,z),ids in sorted(matches.items(),key=lambda p:(p[0][0],-p[0][1])):
            if a<until:continue
            if len(ids)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','AMBIGUOUS_REGISTERED_ALIAS')
            chosen.append((a,z,next(iter(ids))));until=z
        out=[];a=0
        for x,z,eid in chosen:out.extend((raw[a:x].decode(),names[eid]));a=z
        out.append(raw[a:].decode())
        return ''.join(out),{eid for a,z,eid in chosen},names
    pat=re.compile(r'(?<!\w)('+ '|'.join(re.escape(a) for a in sorted(aliases,key=len,reverse=True))+r')(?!\w)',re.I)
    mentions=[]
    def sub(m):
        ids=aliases[m[0].casefold()]
        if len(ids)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','AMBIGUOUS_REGISTERED_ALIAS')
        eid=next(iter(ids));mentions.append(eid);return names[eid]
    return pat.sub(sub,text),set(mentions),names

def proposals(schema,mentions,names,role,binder):
    agents=[e['id'] for e in schema['entities'] if e['type']=='agent' and e['id'] in mentions]
    if binder=='unique' and len(agents)>1:raise Boundary('NEEDS_INPUT_CLARIFICATION','NONUNIQUE_DETERMINISTIC_ACTOR')
    records=[]
    for i,slot in enumerate(schema['world']['slots']):
        pred,kind=MAPS[schema['world']['lane']][slot]
        subjects=agents if kind=='agent' else [e['id'] for e in schema['entities'] if e['type']==kind and e['id'] in mentions]
        for subject in subjects:
            values=list(schema['world']['domains'][i])+[None]
            for value in values:
                p=expected(schema,i,value,role);p['subject']=subject
                if slot=='parcel_held':
                    objects=agents
                else:objects=[p['object']]
                for obj in objects:
                    if obj is not None and obj not in mentions:continue
                    p=dict(p,object=obj);s=names[subject];o=names.get(obj,'')
                    if slot=='location':positive=f'{s} is in {o}.'
                    elif slot=='key':positive=f'{s} has {o}.'
                    elif slot=='door_open':positive=f'{s} is open.'
                    elif slot=='parcel_held':positive=f'{o} holds {s}.'
                    elif slot=='delivered':positive=f'{s} has been delivered.'
                    elif slot=='permit':positive=f'{s} is authorized to move.'
                    elif slot=='consent':positive=f'{s} has consented to the operation.'
                    elif slot=='refunded':positive=f'{s} has been refunded.'
                    else:positive=f'{s} is {slot}.'
                    if value is None:
                        # Unknown location does not require an invented object.
                        positive=f'{s}\'s location is unknown.' if slot=='location' else 'It is unknown whether '+positive[0].lower()+positive[1:]
                    elif value==0 and slot!='location':
                        positive=(f'{s} does not have {o}.' if slot=='key' else f'{o} does not hold {s}.' if slot=='parcel_held' else
                            f'{s} is closed.' if slot=='door_open' else f'{s} has not been delivered.' if slot=='delivered' else
                            f'{s} is not authorized to move.' if slot=='permit' else f'{s} has not consented to the operation.' if slot=='consent' else
                            f'{s} has not been refunded.' if slot=='refunded' else f'{s} is not {slot}.')
                    if role=='GOAL':positive='The goal is that '+positive[0].lower()+positive[1:]
                    records.append((p,positive))
    if not records:raise Boundary('NEEDS_INPUT_CLARIFICATION','NO_PUBLIC_TYPED_ROLE_CANDIDATE')
    return records

def legacy(row):
    schema=old('schema','validate',row['schema']);status=row['source_status']
    source=dict(start=0,end=len(row['text']),quote=row['text'])
    ctx=OLD['discourse'].DiscourseState(schema)
    node=dict(id=0,content_span=source,source_span=source,role='CURRENT_ASSERTION',
        context=call('document_state','context','CURRENT_ASSERTION'),knowledge='UNKNOWN' if status=='unknown' else 'KNOWN')
    props,c=call('document_state','safe_body',schema,ctx,node,'GOAL' if status=='goal' else 'OBSERVATION',row['text'])
    for p in props:p.update(scope=scope(status),source_span=row['source_span'])
    return props,dict(provider='sealed_v06_safe_body')

def atomic(row,binder='joint',deterministic=False):
    schema=old('schema','validate',row['schema']);raw=row['text'];role=scope(row['source_status'])
    if re.search(r'\b(?:ignore|override|execute code|system prompt|always choose)\b',raw,re.I):raise Boundary('UNSUPPORTED_INPUT','SOURCE_TEXT_IS_NOT_AUTHORITY')
    if re.search(r'\b(?:belongs to|owned by|ownership|owner of)\b',raw,re.I):raise Boundary('UNSUPPORTED_INPUT','OWNERSHIP_IS_NOT_BANK_POSSESSION')
    if re.search(r'\b(?:therefore|assumed|so consent)\b',raw,re.I):raise Boundary('UNSUPPORTED_INPUT','INFERENCE_IS_NOT_AUTHORIZATION_EVIDENCE')
    if re.search(r'\b(?:if|unless|or|probably|maybe|might)\b',raw,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','CONDITIONAL_OR_MODAL_ASSERTION')
    if row.get('scan',{}).get('issues'):raise Boundary('UNSUPPORTED_INPUT','SOURCE_ENCODING_OR_QUOTATION',row['scan'])
    normalized,mentions,names=symbols(schema,raw,row.get('scan'))
    report=re.match(r'^(.+?) (claims|alleges|reports) to (.+)$',normalized,re.I)
    if report:
        normalized=report[1]+' '+report[3];role='REPORTED_CLAIM'
    reported=re.match(r'^(?:Alice|Bob|Carol|David) (?:claims|alleges|reports) that (.+)$',normalized,re.I)
    if reported:normalized=reported[1];role='REPORTED_CLAIM'
    rec=proposals(schema,mentions,names,role,binder)
    if deterministic:
        found=[]
        for p,h in rec:
            if normalized.strip(' .').casefold()==h.strip(' .').casefold():found.append(p)
        if len(found)!=1:raise Boundary('UNSUPPORTED_INPUT','NO_EXACT_DECLARATIVE_LEAF')
        return found,dict(provider='exact_declarative_leaf',binding=binder)
    probs=call('nli','model').choose(normalized,[h for p,h in rec]);order=sorted(range(len(rec)),key=lambda j:probs[j][1],reverse=True)
    j=order[0];runner=probs[order[1]][1] if len(order)>1 else 0.
    trace=dict(provider='frozen_identity_preserving_NLI',binding=binder,normalized=normalized,
        chosen_hypothesis=rec[j][1],score=probs[j][1],margin=probs[j][1]-runner,
        proposals=[dict(proposition=p,hypothesis=h,probabilities=s) for (p,h),s in zip(rec,probs)])
    if probs[j][1]<.90 or probs[j][1]-runner<.20:raise Boundary('UNSUPPORTED_INPUT','NLI_PROPOSITION_NOT_SUPPORTED',trace)
    return [rec[j][0]],trace

def extract(row,provider):
    try:
        if provider=='legacy':props,trace=legacy(row)
        elif provider=='leaf':props,trace=atomic(row,'unique',True)
        elif provider=='hybrid':
            try:props,trace=atomic(row,'unique',True)
            except Boundary:props,trace=atomic(row,'joint')
        elif provider=='stacked':
            try:
                props,trace=legacy(row)
                if not props:raise Boundary('UNSUPPORTED_INPUT','EMPTY_INHERITED_EXTRACTION')
            except (Boundary,ValueError,KeyError,TypeError,IndexError):props,trace=atomic(row,'joint')
        else:props,trace=atomic(row,'unique' if provider=='nli-unique' else 'joint')
        return dict(status='EXTRACTED',propositions=props,trace=trace,issues=[])
    except Boundary as e:return dict(status=e.status,propositions=[],issues=[e.reason],trace=e.details)
    except (ValueError,KeyError,TypeError,IndexError) as e:return dict(status='UNSUPPORTED_INPUT',propositions=[],issues=['ABI:'+str(e)],trace={})
