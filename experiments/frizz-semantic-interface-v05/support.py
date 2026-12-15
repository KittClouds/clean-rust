"""Separate certificate walker, not a call to the proposing interpreter.

Lexical/type reducers are shared. External references, not shared code,
measure semantic fidelity; this is explicitly not an entailment oracle.
"""
import re
from schema import norm
from grammar import LEGACY
from clauses import structure
from discourse import DiscourseState
from semantics import lexical
from syntax import candidate_text,goal_body,reach_goal,policy_condition
from propositions import Boundary,proposition,lower

def validate_support(envelope,proposal):
    text=envelope['text'];schema=envelope['schema']
    for record in proposal['propositions']+proposal['candidates']:
        span=record['source_span'];s=span['start'];e=span['end']
        if type(s) is not int or type(e) is not int or not 0<=s<e<=len(text) or text[s:e]!=span['quote']:
            raise Boundary('UNSUPPORTED_INPUT','SOURCE_SPAN_MISMATCH')
    ctx=DiscourseState(schema);props=[];candidates=[];clauses=[]
    for c in structure(text):
        clauses.append(c);ctx.dependencies.append({k:c[k] for k in ('index','sentence_id','dependency','parent','attachment')})
        s=c['body'];span=c['source_span'];ctx.current_span=span;ctx.current_kind='OBSERVATION'
        kind,data=candidate_text(s)
        if kind:
            if kind=='menu':
                cs=[]
                for label in data:
                    matching=[x for x in schema['candidates'] if norm(x['label'])==norm(label)]
                    if len(matching)!=1:raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_CANDIDATE_LABEL')
                    cs.append(matching[0])
            else:
                helper=LEGACY.Compiler(schema,'');helper.entity=ctx.resolve
                try:helper.candidate(data,(span['start'],span['end'],span['quote']))
                except LEGACY.Boundary as e:raise Boundary(e.status,e.reason)
                cs=[dict(id=x['candidate_id'],type=x['type'],roles=x['roles']) for x in helper.bindings]
            candidates.extend(dict(candidate_id=x['id'],type=x['type'],roles=x['roles'],source_span=span) for x in cs);continue
        intro=re.fullmatch(r'(.+?) and (.+?) are present|(.+?) spoke to (.+)',s,re.I)
        if intro:
            ids=[ctx.resolve(x) for x in intro.groups() if x];ctx.introduce(ids,span,'context_participant');ctx.last_subject=ids[0] if len(ids)==1 else None;continue
        event=re.fullmatch(r'(.+?) picked up (the (?:parcel|key))',s,re.I)
        if event:
            actor=ctx.resolve(event[1]);obj=ctx.resolve(event[2])
            if ctx.entities[actor]['type']!='agent' or ctx.entities[obj]['type'] not in ('parcel','key'):raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_EVENT_MENTION')
            ctx.introduce([actor,obj],span,'past_event_participant');ctx.last_subject=None
            ctx.links.append(dict(kind='CONTEXT_ONLY_PAST_EVENT',entities=[actor,obj],source_span=span));continue
        if re.fullmatch(r'For context the weather is (sunny|rainy|cloudy)',s,re.I):continue
        edge=re.fullmatch(r'(.+?) connects to (.+)',s,re.I)
        if edge:
            src=ctx.resolve(edge[1],'location');dst=ctx.resolve(edge[2],'location')
            if not any(x['type']=='MOVE' and x['roles']['source']==src and x['roles']['destination']==dst for x in schema['candidates']):raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_EDGE')
            ctx.introduce([src,dst],span,'public_edge');continue
        condition=policy_condition(s);goal=goal_body(s);reach=reach_goal(s);scope='OBSERVATION'
        if condition:s=condition['body'];scope='POLICY_RULE'
        elif goal:s=goal;scope='GOAL'
        elif reach:s=reach[1]+' is in '+reach[2];scope='GOAL'
        ctx.current_kind=scope;ctx.scopes.append(dict(scope=scope,clause=c['index'],source_span=span))
        atom=lexical(ctx.expand(s,dict(span,attachment=c['attachment'])),schema['world']['lane'],schema)
        if atom is None:raise Boundary('UNSUPPORTED_INPUT','SOURCE_DOES_NOT_ENTAIL_PROPOSITION')
        p=proposition(schema,atom,ctx.resolve,span,scope);p['derivation'].update(discourse_clause=c['index'],modifiers=c['modifiers'])
        if condition:
            matching=[x for x in schema['candidates'] if norm(x['label'])==norm(condition['label'])]
            if len(matching)!=1:raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_RULE_BINDING')
            action=next(x for x in schema['world']['actions'] if x['id']==matching[0]['id']);clause=[p['slot'],'eq',p['value']]
            if not (clause in action['permission'] if condition['direction']=='NECESSARY' else action['permission']==[clause]):raise Boundary('CONTRADICTORY_INPUT','UNENTAILED_PERMISSION_RULE')
            p['candidate_id']=matching[0]['id'];p['derivation']['conditional_direction']=condition['direction']
        props.append(p)
        if scope=='OBSERVATION':ctx.observe(p,span)
    if proposal!=dict(route='DISCOURSE_V04',propositions=props,candidates=candidates,clauses=clauses,discourse=ctx.export()):
        raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_PROPOSITION_REFERENCE_OR_SCOPE')
    return lower(schema,props,candidates)
