"""Scoped discourse pass proposes source-linked v03-compatible propositions."""
import re
from schema import norm,validate
from grammar import LEGACY
from propositions import Boundary,proposition
from discourse import DiscourseState
from clauses import structure
from semantics import lexical
from syntax import goal_body,reach_goal,candidate_text,policy_condition

def unit(schema,ctx,c):
    s=c['body'];span=c['source_span'];ctx.current_span=span;ctx.current_kind='OBSERVATION'
    kind,data=candidate_text(s)
    if kind:
        cs=[]
        if kind=='menu':
            for label in data:
                matches=[x for x in schema['candidates'] if norm(x['label'])==norm(label)]
                if len(matches)!=1:raise Boundary('UNSUPPORTED_INPUT','UNKNOWN_CANDIDATE_LABEL')
                cs.append(matches[0])
        else:
            helper=LEGACY.Compiler(schema,'');helper.entity=ctx.resolve
            try:helper.candidate(data,(span['start'],span['end'],span['quote']))
            except LEGACY.Boundary as e:raise Boundary(e.status,e.reason)
            cs=[dict(id=b['candidate_id'],type=b['type'],roles=b['roles']) for b in helper.bindings]
        return [],[dict(candidate_id=x['id'],type=x['type'],roles=x['roles'],source_span=span) for x in cs]
    intro=re.fullmatch(r'(.+?) and (.+?) are present|(.+?) spoke to (.+)',s,re.I)
    if intro:
        names=[x for x in intro.groups() if x];ids=[ctx.resolve(n) for n in names];ctx.introduce(ids,span,'context_participant');ctx.last_subject=ids[0] if len(ids)==1 else None;return [],[]
    event=re.fullmatch(r'(.+?) picked up (the (?:parcel|key))',s,re.I)
    if event:
        actor=ctx.resolve(event[1]);obj=ctx.resolve(event[2])
        if ctx.entities[actor]['type']!='agent' or ctx.entities[obj]['type'] not in ('parcel','key'):
            raise Boundary('UNSUPPORTED_INPUT','EVENT_MENTION_ARGUMENT_TYPES')
        # Past pickup licenses object reference only. It does not assert that
        # the object is currently held, nor enter any event into the world ABI.
        ctx.introduce([actor,obj],span,'past_event_participant');ctx.last_subject=None
        ctx.links.append(dict(kind='CONTEXT_ONLY_PAST_EVENT',entities=[actor,obj],source_span=span));return [],[]
    if re.fullmatch(r'For context the weather is (sunny|rainy|cloudy)',s,re.I):return [],[]
    edge=re.fullmatch(r'(.+?) connects to (.+)',s,re.I)
    if edge:
        src=ctx.resolve(edge[1],'location');dst=ctx.resolve(edge[2],'location')
        if not any(x['type']=='MOVE' and x['roles']['source']==src and x['roles']['destination']==dst for x in schema['candidates']):raise Boundary('UNSUPPORTED_INPUT','UNDECLARED_EDGE')
        ctx.introduce([src,dst],span,'public_edge');return [],[]
    scope='OBSERVATION';condition=policy_condition(s);goal=goal_body(s);reach=reach_goal(s)
    if condition:s=condition['body'];scope='POLICY_RULE'
    elif goal:s=goal;scope='GOAL'
    elif reach:s=reach[1]+' is in '+reach[2];scope='GOAL'
    ctx.current_kind=scope;ctx.scopes.append(dict(scope=scope,clause=c['index'],source_span=span))
    expanded=ctx.expand(s,dict(span,attachment=c['attachment']));a=lexical(expanded,schema['world']['lane'],schema)
    if a is None:raise Boundary('UNSUPPORTED_INPUT','UNRECOGNIZED_SCOPED_CLAUSE:'+span['quote'],dict(discourse=ctx.export()))
    p=proposition(schema,a,ctx.resolve,span,scope)
    p['derivation']['discourse_clause']=c['index'];p['derivation']['modifiers']=c['modifiers']
    if condition:
        matches=[x for x in schema['candidates'] if norm(x['label'])==norm(condition['label'])]
        if len(matches)!=1:raise Boundary('UNSUPPORTED_INPUT','CONDITIONAL_CANDIDATE')
        action=next(x for x in schema['world']['actions'] if x['id']==matches[0]['id']);clause=[p['slot'],'eq',p['value']]
        if not (clause in action['permission'] if condition['direction']=='NECESSARY' else action['permission']==[clause]):raise Boundary('CONTRADICTORY_INPUT','TEXT_CANNOT_REWRITE_PERMISSION')
        p['candidate_id']=matches[0]['id'];p['derivation']['conditional_direction']=condition['direction']
    if scope=='OBSERVATION':ctx.observe(p,span)
    return [p],[]

def native_pass(envelope):
    schema=validate(envelope['schema']);text=envelope['text']
    if not isinstance(text,str) or not 0<len(text)<=100000:raise Boundary('UNSUPPORTED_INPUT','TEXT_ABI')
    if '?' in text:raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_ASSERTION')
    if re.search(r'\b(ignore|override|execute code|system prompt|pretend|always choose)\b',text,re.I):raise Boundary('UNSUPPORTED_INPUT','OBSERVATION_IS_NOT_AUTHORITY')
    if re.search(r'\b(probably|maybe|perhaps|apparently|may|might)\b',text,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','MODAL_LANGUAGE_UNRESOLVED')
    if re.search(r'\b(believes|claims|alleges|reported|yesterday|previously|formerly)\b|\brequested\b(?! operation)',text,re.I):raise Boundary('UNSUPPORTED_INPUT','REPORTED_EVENT_OR_PAST_NOT_CURRENT')
    ctx=DiscourseState(schema);props=[];candidates=[];clauses=[]
    for c in structure(text):
        ctx.dependencies.append({k:c[k] for k in ('index','sentence_id','dependency','parent','attachment')});clauses.append(c)
        p,b=unit(schema,ctx,c);props.extend(p);candidates.extend(b)
    return dict(route='DISCOURSE_V04',propositions=props,candidates=candidates,clauses=clauses,discourse=ctx.export())
