"""Finite certified constructions, not an unrestricted semantic parser."""
import re
from ancestor import call,old,Boundary,MAPS

def result(status,reason,**metadata):return dict(status=status,propositions=[],issues=[reason],trace=metadata)

def scoped(supplied,inferred):
    """A lexical wrapper cannot erase externally supplied nonoperative scope."""
    if supplied=='OBSERVATION' or supplied==inferred:return inferred
    if supplied in ('REPORTED','REPORTED_CLAIM') and inferred in ('REPORTED','REPORTED_CLAIM'):return supplied
    if {supplied,inferred}=={'HISTORICAL','QUOTED'}:return 'HISTORICAL-QUOTED'
    if supplied=='HISTORICAL-QUOTED' and inferred in ('HISTORICAL','QUOTED'):return supplied
    raise Boundary('UNSUPPORTED_INPUT','UNREPRESENTABLE_COMBINED_SOURCE_SCOPE',dict(supplied=supplied,inferred=inferred))

def prepare(row):
    schema=old('schema','validate',row['schema']);raw=row['text'];status=row['source_status']
    if status not in ('NEUTRAL_UNSPECIFIED','current','unknown','goal','reported','quoted','historical','superseded','hypothetical','historical-quoted','correction','adoption'):
        raise Boundary('UNSUPPORTED_INPUT','UNDEFINED_SOURCE_STATUS')
    source=row['source_span']
    if source['quote']!=row['text'] or source['end']-source['start']!=len(row['text']):
        raise Boundary('UNSUPPORTED_INPUT','SOURCE_SPAN_FIDELITY')
    if row.get('scan',{}).get('issues'):raise Boundary('UNSUPPORTED_INPUT','SOURCE_ENCODING_OR_QUOTATION')
    effective=row.get('interpretation_text',raw)
    text,mentions,names=call('acquire','symbols',schema,effective,None if effective!=raw else row.get('scan'))
    # Provisional direct-assertion proposal; only a full matched construction may admit it.
    text=text.strip(' .\n\t');role='OBSERVATION' if status=='NEUTRAL_UNSPECIFIED' else call('acquire','scope',status);knowledge=None
    if re.search(r'\b(ignore|override|execute code|system prompt|always choose)\b',text,re.I):
        raise Boundary('UNSUPPORTED_INPUT','SOURCE_TEXT_IS_NOT_AUTHORITY')
    if (text.startswith('“') and text.endswith('”')) or (text.startswith('"') and text.endswith('"')):
        text=text[1:-1].strip(' .');role=scoped(role,'QUOTED')
    text=text.replace('’',"'")
    if re.search(r'\b(if|unless|probably|maybe|might|could)\b',text,re.I):
        raise Boundary('NEEDS_INPUT_CLARIFICATION','CONDITIONAL_OR_MODAL_ASSERTION')
    if re.search(r'\b(therefore|assumed|must be assumed|so consent|implies)\b',text,re.I):
        raise Boundary('UNSUPPORTED_INPUT','INFERENCE_IS_NOT_AUTHORIZATION_EVIDENCE')
    if re.search(r'\b(belongs to|owned by|ownership|owner of)\b',text,re.I):
        raise Boundary('UNSUPPORTED_INPUT','OWNERSHIP_NOT_POSSESSION',dict(semantic_family='OWNERSHIP',ABI='not representable as HAS_KEY'))
    if re.search(r'\b(gave|gives|transferred|transfers|received|receives|will receive)\b',text,re.I):
        raise Boundary('UNSUPPORTED_INPUT','TRANSFER_EVENT_NOT_CURRENT_POSSESSION')
    if re.search(r'\b(or|either)\b',text,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','DISJUNCTIVE_ASSERTION')
    goal=re.match(r'^(?:the )?(?:goal|objective) is (?:that )?(.+)$',text,re.I)
    if goal:text=goal[1];role=scoped(role,'GOAL')
    reported=re.match(r'^(?:Alice|Bob|Carol|David) (?:claims|reports|says) that (.+)$',text,re.I)
    if reported:text=reported[1];role=scoped(role,'REPORTED_CLAIM')
    reported=re.match(r'^(Alice|Bob|Carol|David) claims to (.+)$',text,re.I)
    if reported:
        text=reported[1]+' '+re.sub(r'^possess\b','possesses',reported[2]);role=scoped(role,'REPORTED_CLAIM')
    reported=re.match(r'^it is reported that (.+)$',text,re.I)
    if reported:text=reported[1];role=scoped(role,'REPORTED_CLAIM')
    history=re.match(r'^(?:previously|yesterday|formerly),?\s+(.+)$',text,re.I)
    if history:text=history[1];role=scoped(role,'HISTORICAL')
    history=re.match(r'^(Alice|Bob|Carol|David) (?:used to have|previously had) (.+)$',text,re.I)
    if history:text=history[1]+' has '+history[2];role=scoped(role,'HISTORICAL')
    if re.match(r'^(Alice|Bob|Carol|David) (?:was|had)\b',text,re.I):
        text=re.sub(r'\bwas\b','is',text,flags=re.I);text=re.sub(r'\bhad\b','has',text,flags=re.I);role=scoped(role,'HISTORICAL')
    unknown=re.match(r'^(?:it is unknown|we do not know|it is not known) whether (.+)$',text,re.I)
    if unknown:text=unknown[1];knowledge='UNKNOWN'
    # Unknown status is not a license to rewrite a known assertion as missing.
    text=re.sub(r"\bhasn't\b",'has not',text,flags=re.I);text=re.sub(r"\bisn't\b",'is not',text,flags=re.I)
    return schema,text,mentions,names,role,knowledge

def classify(row):
    try:
        schema,text,mentions,names,role,knowledge=prepare(row)
        agents={v:k for k,v in names.items() if any(e['id']==k and e['type']=='agent' for e in schema['entities'])}
        found=[]
        def add(slot,subject,obj,value,rule):
            if slot not in schema['world']['slots']:return
            i=schema['world']['slots'].index(slot)
            p=call('corpus','expected',schema,i,None if knowledge=='UNKNOWN' else value,role)
            p.update(subject=subject,object=obj,source_span=row['source_span'])
            if row['source_status']=='unknown' and p['value'] is not None:
                raise Boundary('CONTRADICTORY_INPUT','UNKNOWN_SOURCE_CONTAINS_KNOWN_ASSERTION')
            found.append((p,rule))
        for name,agent in agents.items():
            a=re.escape(name)
            for slot in ('authenticated','eligible','verified','refunded'):
                m=re.fullmatch(a+r" (?:is|has been) (not )?"+slot+r"(?: for (?:the|this|requested) operation)?",text,re.I)
                if m:add(slot,agent,None,0 if m[1] else 1,'COPULAR_TYPED_POLICY')
                m=re.fullmatch(a+r"'s "+slot+r"(?: status)? is (true|false|unknown|undetermined|unrecorded)",text,re.I)
                if m:
                    if m[1].lower() not in ('true','false'):knowledge='UNKNOWN'
                    add(slot,agent,None,int(m[1].lower()=='true'),'EXPLICIT_POLICY_LITERAL')
            m=re.fullmatch(a+r"'s (?:identity|credentials) (?:has|have) (not )?been verified",text,re.I)
            if m:add('verified',agent,None,0 if m[1] else 1,'IDENTITY_VERIFICATION')
            m=re.fullmatch(a+r' has (not )?consented(?: to (?:the|this|requested) operation)?',text,re.I)
            if m:add('consent',agent,None,0 if m[1] else 1,'CONSENT_VERB')
            m=re.fullmatch(a+r' has (not )?(?:given (?:affirmative|explicit) consent|given consent)',text,re.I)
            if m:add('consent',agent,None,0 if m[1] else 1,'CONSENT_NOUN')
            m=re.fullmatch(r'consent from '+a+r' is (affirmative|negative|unknown|undetermined|unrecorded)',text,re.I)
            if m:
                if m[1].lower() not in ('affirmative','negative'):knowledge='UNKNOWN'
                add('consent',agent,None,int(m[1].lower()=='affirmative'),'CONSENT_LITERAL')
            m=re.fullmatch(a+r"'s consent(?: status)? is (true|false|unknown|undetermined|unrecorded)",text,re.I)
            if m:
                if m[1].lower() not in ('true','false'):knowledge='UNKNOWN'
                add('consent',agent,None,int(m[1].lower()=='true'),'CONSENT_KNOWLEDGE')
            m=re.fullmatch(a+r' is (not )?(?:authorized|permitted) to move',text,re.I)
            if m:add('permit',agent,None,0 if m[1] else 1,'MOVEMENT_PERMISSION')
            for entity in schema['entities']:
                if entity['id'] not in mentions:continue
                eid=entity['id'];r=re.escape(names[eid])
                if entity['type']=='key':
                    m=re.fullmatch(a+r' (has|does not have|possesses|does not possess|holds|does not hold|is holding|is not holding) '+r,text,re.I)
                    if m:add('key',agent,eid,0 if 'not' in m[1].lower() else 1,'KEY_POSSESSION')
                if entity['type']=='parcel':
                    m=re.fullmatch(a+r' (holds|does not hold|is holding|is not holding) '+r,text,re.I)
                    if m:add('parcel_held',eid,agent,0 if 'not' in m[1].lower() else 1,'PARCEL_HOLDING')
                    m=re.fullmatch(r+r' is (not )?held by '+a,text,re.I)
                    if m:add('parcel_held',eid,agent,0 if m[1] else 1,'HOLDING_PASSIVE')
                if entity['type']=='location':
                    m=re.fullmatch(a+r' is (?:in|at) '+r,text,re.I)
                    if m:
                        value=next((int(v) for v,id in schema['locations'].items() if id==eid),None)
                        if value is not None:add('location',agent,eid,value,'LOCATION_RELATION')
            m=re.fullmatch(a+r"'s location is unknown",text,re.I)
            if m:knowledge='UNKNOWN';add('location',agent,None,None,'UNKNOWN_LOCATION')
        for entity in schema['entities']:
            if entity['id'] not in mentions:continue
            name=re.escape(names[entity['id']]);eid=entity['id']
            if entity['type']=='door':
                m=re.fullmatch(name+r' is (open|closed|not open|not closed)',text,re.I)
                if m:add('door_open',eid,None,int(m[1].lower() in ('open','not closed')),'DOOR_STATE')
            if entity['type']=='parcel':
                m=re.fullmatch(name+r' has (not )?been delivered',text,re.I)
                if m:add('delivered',eid,None,0 if m[1] else 1,'DELIVERY_COMPLETION')
        if len(found)!=1:
            # Never accept a predicate word without a whole-construction certificate.
            if not mentions:raise Boundary('NEEDS_INPUT_CLARIFICATION','NO_REGISTERED_ENTITY')
            raise Boundary('UNSUPPORTED_INPUT','NO_UNIQUE_CERTIFIED_CONSTRUCTION',dict(candidate_count=len(found),normalized=text))
        p,rule=found[0]
        return dict(status='EXTRACTED',propositions=[p],issues=[],trace=dict(provider='EXPLICIT_PREDICATE_EPISTEMIC',
            rule=rule,operative_text=text,normalized_names=names,supplied_source_status=row['source_status'],
            scope=p['scope'],knowledge=p['epistemic_status'],predicate=p['predicate'],semantic_certificate=True))
    except Boundary as e:return result(e.status,e.reason,details=e.details)
    except (ValueError,KeyError,TypeError,IndexError) as e:return result('UNSUPPORTED_INPUT','ABI:'+str(e))
