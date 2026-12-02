"""Proposition support, then ABI lowering. Never uses intended reference meanings.

Native checks replay local syntax reductions and typed argument bindings, not the
full interpreter. Lexical rules are shared and explicitly not independent truth evidence.
Historical compatibility checks are disclosed separately from expanded semantic admission.
"""
from grammar import LEGACY
import re
from interpreter import Context
from schema import norm
from grammar import atom
from syntax import segments,goal_body,reach_goal,candidate_text,policy_condition
from propositions import lower,Boundary,proposition

def validate_support(envelope,proposal):
    text=envelope['text'];schema=envelope['schema']
    for record in proposal['propositions']+proposal['candidates']:
        span=record['source_span']
        if type(span['start']) is not int or type(span['end']) is not int or not 0<=span['start']<span['end']<=len(text) or text[span['start']:span['end']]!=span['quote']:
            raise Boundary('UNSUPPORTED_INPUT','SOURCE_SPAN_MISMATCH')
    if proposal['route']=='SEALED_V02_COMPATIBILITY':
        old=LEGACY.compile_input(envelope)
        if old['interpretation_status']!='INTERPRETATION_VALID':raise Boundary('UNSUPPORTED_INPUT','HISTORICAL_SUPPORT_MISMATCH')
        # The legacy adapter contains no new lexical admission. Independent corpus
        # semantics are assessed externally, not counted as runtime proof here.
        from interpreter import legacy_ir
        props,candidates=legacy_ir(schema,old)
        if props!=proposal['propositions'] or candidates!=proposal['candidates']:raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_LEGACY_PROPOSITION')
        return old['typed_frame'],dict(unknown_slots=old['metadata']['unknown_slots'],explicit_unknown_slots=[i for i in old['metadata']['unknown_slots'] if i not in old['metadata']['omitted_slots']],omitted_slots=old['metadata']['omitted_slots'])
    ctx=Context(schema);props=[];candidates=[];units=[]
    for span in segments(text):
        # A separate certificate checker, not a call to the interpreter's parse_unit.
        s=span['quote'];kind,data=candidate_text(s)
        if kind:
            if kind=='menu':
                cs=[]
                for label in data:
                    matches=[c for c in schema['candidates'] if norm(c['label'])==norm(label)]
                    if len(matches)!=1:raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_CANDIDATE_LABEL')
                    cs.append(matches[0])
            else:
                helper=LEGACY.Compiler(schema,'');helper.entity=ctx.resolve
                try:helper.candidate(data,(span['start'],span['end'],span['quote']))
                except LEGACY.Boundary as e:raise Boundary(e.status,e.reason)
                cs=[dict(id=c['candidate_id'],type=c['type'],roles=c['roles']) for c in helper.bindings]
            candidates.extend(dict(candidate_id=c['id'],type=c['type'],roles=c['roles'],source_span=span) for c in cs)
            ctx.last=[schema['primary_agent']];units.append(dict(kind='CANDIDATES',source_span=span));continue
        intro=re.fullmatch(r'(.+?) and (.+?) are present',s,re.I)
        if intro:
            ctx.last=[ctx.resolve(intro[1]),ctx.resolve(intro[2])]
            units.append(dict(kind='INTRODUCTION',entities=list(ctx.last),source_span=span));continue
        edge=re.fullmatch(r'(.+?) connects to (.+)',s,re.I)
        if edge:
            src=ctx.resolve(edge[1],'location');dst=ctx.resolve(edge[2],'location')
            if not any(c['type']=='MOVE' and c['roles']['source']==src and c['roles']['destination']==dst for c in schema['candidates']):raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_EDGE')
            units.append(dict(kind='PUBLIC_RELATION',predicate='CONNECTED',arguments=[src,dst],source_span=span));continue
        if re.fullmatch(r'For context the weather is (sunny|rainy|cloudy)',s,re.I):
            units.append(dict(kind='CONTEXT',source_span=span));continue
        scope='OBSERVATION';condition=policy_condition(s);goal=goal_body(s);reach=reach_goal(s);saved=list(ctx.last)
        if condition:s=condition['body'];scope='POLICY_RULE'
        elif goal:s=goal;scope='GOAL'
        elif reach:s=reach[1]+' is at '+reach[2];scope='GOAL'
        a=atom(ctx.expand(s),schema['world']['lane'])
        if a is None:raise Boundary('UNSUPPORTED_INPUT','SOURCE_DOES_NOT_ENTAIL_PROPOSITION')
        p=proposition(schema,a,ctx.resolve,span,scope)
        if condition:
            matches=[c for c in schema['candidates'] if norm(c['label'])==norm(condition['label'])]
            if len(matches)!=1:raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_RULE_BINDING')
            action=next(op for op in schema['world']['actions'] if op['id']==matches[0]['id']);clause=[p['slot'],'eq',p['value']]
            valid=clause in action['permission'] if condition['direction']=='NECESSARY' else action['permission']==[clause]
            if not valid:raise Boundary('CONTRADICTORY_INPUT','UNENTAILED_PERMISSION_RULE')
            p['candidate_id']=matches[0]['id'];p['derivation']['conditional_direction']=condition['direction']
        props.append(p);units.append(dict(kind=scope,source_span=span));ctx.last=[p['derivation']['discourse_subject']] if scope=='OBSERVATION' else saved
    if props!=proposal['propositions'] or candidates!=proposal['candidates'] or units!=proposal['units']:
        raise Boundary('UNSUPPORTED_INPUT','UNENTAILED_PROPOSITION_OR_SCOPE')
    return lower(schema,proposal['propositions'],proposal['candidates'])
