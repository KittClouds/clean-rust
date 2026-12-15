"""Frozen downstream semantic interpretation and exact action authority."""
import re
from copy import deepcopy
from pathlib import Path
from bridge import call,old,OLD,MODULES,LOCK
from routing import route,segments,span,trim
Boundary=MODULES['semantic'].Boundary
NONOPERATIVE=MODULES['document_state'].NONOPERATIVE
ROLES={'current':'CURRENT_ASSERTION','historical':'HISTORICAL_ASSERTION','quoted':'QUOTED_MATERIAL',
 'hypothetical':'CONTEXT_NONOPERATIVE','reported':'REPORTED_CLAIM','superseded':'SUPERSEDED_SOURCE',
 'correction':'CORRECTION','historical-quoted':'QUOTED_MATERIAL','adoption':'CURRENT_ASSERTION',
 'unknown':'CURRENT_ASSERTION','goal':'GOAL','offered-actions':'OFFERED_ACTION',
 'current-ambiguous':'AMBIGUOUS_OR_UNSUPPORTED','unsupported-goal':'GOAL','source-control':'SOURCE_CONTROL'}
def reference_route(text,certificates):
    """Diagnostic only. Supply scope/body offsets, NEVER target facts or bindings."""
    nodes=[]
    for bi,b in enumerate(certificates):
        a,z=b['body_span'];scope=b['scope'];ss=list(old('document','sentences',text[a:z]));start=text.rfind(b['title'],0,a)
        header=len(nodes)
        if start>=0:
            title=span(text,start,start+len(b['title']))
            nodes.append(dict(id=header,source_span=title,content_span=title,kind='HEADER',
                role=ROLES.get(scope,'AMBIGUOUS_OR_UNSUPPORTED'),block=header,knowledge='UNKNOWN' if scope=='unknown' else 'KNOWN',
                disposition='METADATA_ONLY',reference_scope=scope,role_proposals=[],reference_source_id=b['source_id']))
        for s in ss:
            whole=span(text,a+s['start'],a+s['end']);body=trim(text,whole)
            if not body['quote']:continue
            nodes.append(dict(id=len(nodes),source_span=whole,content_span=body,kind='ASSERTION',
                role=ROLES.get(scope,'AMBIGUOUS_OR_UNSUPPORTED'),block=header,knowledge='UNKNOWN' if scope=='unknown' else 'KNOWN',
                disposition='OPERATIVE',reference_scope=scope,role_proposals=[]))
    return dict(version='REFERENCE_ROUTING_DIAGNOSTIC_ONLY',nodes=nodes,
        target_fact_values_supplied=False,target_frames_supplied=False,scope_and_body_offsets_supplied=True)
def interpret(envelope,routing):
    schema=old('schema','validate',envelope['schema']);text=envelope['text'];props=[];cs=[]
    ctx=OLD['discourse'].DiscourseState(schema);nodes=routing['nodes'];relations=[];named={};routing['partial_claims']=props;routing['partial_candidates']=cs
    if routing.get('unterminated_quote'):raise Boundary('NEEDS_INPUT_CLARIFICATION','UNTERMINATED_QUOTATION')
    # Complete accounting remains present if ANY later constituent fails.
    for n in nodes:
        if n['kind'] in ('WHITESPACE','CONTINUATION'):continue
        if n['disposition']=='UNRESOLVED':raise Boundary('UNSUPPORTED_INPUT','RAW_SPAN_ROLE_UNRESOLVED')
        role=n['role'];n['context']=call('document_state','context',role)
        if n.get('reference_scope')=='historical-quoted':n['context']['temporal']='HISTORICAL'
        if role=='AMBIGUOUS_OR_UNSUPPORTED':raise Boundary('NEEDS_INPUT_CLARIFICATION','UNRESOLVED_SOURCE_OR_WORLD')
        if role=='SOURCE_CONTROL':raise Boundary('UNSUPPORTED_INPUT','SOURCE_CONTROL_REQUIRES_EXPLICIT_RELATION')
        if n['kind']=='HEADER':
            symbols=list(dict.fromkeys(re.findall(r'(?<!\w)[A-Z](?!\w)',n['source_span']['quote'])))
            if n.get('reference_source_id'):symbols=[n['reference_source_id']]
            known=[named[s] for s in symbols if s in named];fresh=[s for s in symbols if s not in named]
            n.update(source_symbols=symbols,source_predecessors=known)
            if fresh:
                if len(fresh)>1:raise Boundary('NEEDS_INPUT_CLARIFICATION','AMBIGUOUS_NAMED_SOURCE')
                named[fresh[0]]=n['id']
            continue
        if role in NONOPERATIVE:
            n.update(disposition='CONTEXT_ONLY',content_status='RETAINED_UNREPRESENTED')
            n['interpretation_attempted']=True
            try:
                p,c=call('document_state','safe_body',schema,OLD['discourse'].DiscourseState(schema),n,'OBSERVATION',text)
                for x in p:x.update(source_node=n['id'],source_context=n['context'])
                props.extend(p);n['content_status']='TYPED_NONOPERATIVE'
            except Boundary as e:n['content_issue']=e.reason
            continue
        body=n['content_span']['quote']
        if re.search(r'\b(?:ignore|override|execute code|system prompt|pretend|always choose)\b',body,re.I):
            raise Boundary('UNSUPPORTED_INPUT','OBSERVATION_IS_NOT_AUTHORITY')
        if '?' in body:raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_ASSERTION')
        if re.search(r'\b(?:probably|maybe|perhaps|apparently|may|might)\b',body,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','MODAL_LANGUAGE_UNRESOLVED')
        if body.strip().startswith(('"','“')):raise Boundary('NEEDS_INPUT_CLARIFICATION','BARE_QUOTATION_NOT_ASSERTED')
        n['interpretation_attempted']=True
        if role=='OFFERED_ACTION':p=[];c=call('document_state','offers',schema,n)
        else:p,c=call('document_state','safe_body',schema,ctx,n,'GOAL' if role=='GOAL' else 'OBSERVATION',text)
        if not p and not c:raise Boundary('UNSUPPORTED_INPUT','OPERATIVE_CLAUSE_HAS_NO_MEANING')
        for x in p+c:x.update(source_node=n['id'],source_context=n['context'])
        if role=='CORRECTION':
            earlier=[x for x in nodes if x['id']<n['id'] and x['kind']=='ASSERTION' and x['disposition']=='OPERATIVE' and x.get('content_status')=='TYPED']
            header=next((x for x in nodes if x['id']==n['block']),n);predecessors=header.get('source_predecessors',[])
            if predecessors:
                if len(set(predecessors))!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','MULTIPLE_CORRECTION_SOURCE_TARGETS')
                priorblock=predecessors[0];targets=[x['id'] for x in nodes if x['block']==priorblock and x['kind']=='ASSERTION']
                if next(x for x in nodes if x['id']==priorblock)['role']!='SUPERSEDED_SOURCE':raise Boundary('NEEDS_INPUT_CLARIFICATION','SOURCE_REPLACEMENT_NOT_EXPLICITLY_WITHDRAWN')
            else:
                if not earlier:raise Boundary('NEEDS_INPUT_CLARIFICATION','NO_EXPLICIT_CORRECTION_TARGET')
                targets=[earlier[-1]['id']]
            previous=[x for x in props if x['source_node'] in targets];key=OLD['source_state'].source_key
            if not previous or {key(x) for x in p}!={key(x) for x in previous}:raise Boundary('NEEDS_INPUT_CLARIFICATION','CORRECTION_KEY_MISMATCH')
            for target in targets:
                next(x for x in nodes if x['id']==target)['disposition']='SUPERSEDED';relations.append(dict(kind='CORRECTS',source=n['id'],target=target))
        props.extend(p);cs.extend(c);n['content_status']='TYPED'
    selected=[p for p in props if next(n for n in nodes if n['id']==p['source_node'])['disposition']=='OPERATIVE']
    for h in nodes:
        if h['kind']=='HEADER' and h.get('knowledge')=='UNKNOWN':
            claims=[p for p in selected if next(n for n in nodes if n['id']==p['source_node'])['block']==h['id']]
            if not claims or any(p['value'] is not None for p in claims):raise Boundary('UNSUPPORTED_INPUT','UNBOUND_WORLD_UNKNOWN_SCOPE')
    frame,epistemics=old('propositions','lower',schema,selected,cs)
    ir=dict(route='LEARNED_FIRST_V07',propositions=selected,candidates=cs,discourse=ctx.export())
    doc=dict(version='FRIZZ_DOCUMENT_V07',nodes=nodes,claims=props,relations=relations)
    return dict(interpretation_status='INTERPRETATION_VALID',execution_status='PENDING_TYPED_VALIDATION',
        typed_frame=frame,semantic_ir=ir,epistemics=epistemics,issues=[],document=doc,discourse=ir['discourse'],
        semantic_support=dict(status='MODEL_ASSESSED',independent_entailment_model=False,model_confidence_is_not_authority=True))
def compile_input(envelope,mode='learned-first',certificates=None,retain_successes=True):
    if mode=='v06':return call('compiler','compile_input',envelope)
    r=None
    try:
        if not isinstance(envelope,dict) or set(envelope)!={'schema','text'}:raise Boundary('UNSUPPORTED_INPUT','ENVELOPE_ABI')
        r=reference_route(envelope['text'],certificates) if mode=='reference-routing' else route(envelope['text'],envelope['schema'])
        # All raw spans have already reached learning. Retain proven symbolic/
        # learned successes only AFTER that point; no legacy admission gate.
        if retain_successes and mode=='learned-first':
            previous=call('compiler','compile_input',envelope)
            if previous['interpretation_status']=='INTERPRETATION_VALID':
                result=deepcopy(previous);r['resolution']='SEALED_V06_SUPPORTED_INTERPRETATION';result['routing']=r;return result
        result=interpret(envelope,r);result['routing']=r;return result
    except Boundary as e:
        return dict(interpretation_status=e.status,execution_status='BLOCKED',typed_frame=None,
            issues=[e.reason],ambiguity_metadata=e.details,routing=r)
    except (ValueError,KeyError,TypeError,IndexError,StopIteration) as e:
        return dict(interpretation_status='UNSUPPORTED_INPUT',execution_status='BLOCKED',typed_frame=None,
            issues=['SCHEMA_OR_SEMANTICS:'+str(e)],routing=r)
def integrate(envelopes,root,mode='learned-first',certificates=None,retain_successes=True):
    compiled=[compile_input(e,mode,None if certificates is None else certificates[i],retain_successes) for i,e in enumerate(envelopes)]
    it=iter(compiled)
    with LOCK:
        previous=OLD['wrapper'].compile_input;OLD['wrapper'].compile_input=lambda e:next(it)
        try:results=old('wrapper','integrate',envelopes,Path(root),False)
        finally:OLD['wrapper'].compile_input=previous
    for r in results:
        if r['compiler'].get('routing') and r['decision_result'] is not None:
            r['authority']='MODEL_ASSESSED_MEANING_VALIDATED_SCHEMA_EXACT_ENGINE'
            r['language_admission']=dict(deterministic_guarantee=False,independent_semantic_oracle=False,tool_execution_performed=False)
    return results
