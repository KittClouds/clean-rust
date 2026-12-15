"""Interpretation produces propositions before any ABI state is constructed."""
import copy
import re
from schema import norm,validate,MAPS
from grammar import LEGACY,atom
from syntax import segments,goal_body,reach_goal,candidate_text,policy_condition
from propositions import Boundary,proposition,lower

class Context:
    def __init__(self,schema):
        self.schema=schema;self.last=[];self.entities={e['id']:e for e in schema['entities']};self.aliases={}
        for e in schema['entities']:
            for a in [e['name']]+e['aliases']:
                self.aliases.setdefault(norm(a),set()).add(e['id'])
    def resolve(self,name,kind=None):
        name=norm(name)
        choices=self.last if name in ('he','she','they','it','the same customer','the same robot','<elided>') else sorted(self.aliases.get(name,()))
        if len(choices)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','UNRESOLVED_REFERENCE:'+name,dict(alternatives=list(choices)))
        eid=choices[0];actual=self.entities[eid]['type']
        if name=='it' and actual=='agent' or kind and actual!=kind:raise Boundary('NEEDS_INPUT_CLARIFICATION','REFERENCE_TYPE_MISMATCH:'+name)
        if kind=='agent' and eid!=self.schema['primary_agent']:raise Boundary('UNSUPPORTED_INPUT','OTHER_ACTOR_NOT_REPRESENTABLE')
        return eid
    def expand(self,s):
        if re.match(r'^(?:is|has|does|lacks|holds)\b',s,re.I):
            eid=self.resolve('<elided>');return self.entities[eid]['name']+' '+s
        return s

def bind_candidates(schema,ctx,s,span):
    kind,data=candidate_text(s)
    if kind=='menu':
        bindings=[]
        for label in data:
            cs=[c for c in schema['candidates'] if norm(c['label'])==norm(label)]
            if len(cs)!=1:raise Boundary('UNSUPPORTED_INPUT','UNKNOWN_CANDIDATE_LABEL')
            c=cs[0];bindings.append(dict(candidate_id=c['id'],type=c['type'],roles=c['roles'],source_span=span))
        ctx.last=[schema['primary_agent']];return bindings
    if kind=='description':
        # Reuse the tested action-description binder, independently of fact construction.
        helper=LEGACY.Compiler(schema,'');helper.entity=ctx.resolve
        try:helper.candidate(data,(span['start'],span['end'],span['quote']))
        except LEGACY.Boundary as e:raise Boundary(e.status,e.reason)
        b=helper.bindings[0];ctx.last=[b['roles']['agent']]
        return [dict(candidate_id=b['candidate_id'],type=b['type'],roles=b['roles'],source_span=span)]
    return None

def parse_unit(schema,ctx,span):
    s=span['quote'];lane=schema['world']['lane']
    candidates=bind_candidates(schema,ctx,s,span)
    if candidates is not None:return [],candidates,dict(kind='CANDIDATES',source_span=span)
    intro=re.fullmatch(r'(.+?) and (.+?) are present',s,re.I)
    if intro:
        ctx.last=[ctx.resolve(intro[1]),ctx.resolve(intro[2])]
        return [],[],dict(kind='INTRODUCTION',entities=list(ctx.last),source_span=span)
    edge=re.fullmatch(r'(.+?) connects to (.+)',s,re.I)
    if edge:
        src=ctx.resolve(edge[1],'location');dst=ctx.resolve(edge[2],'location')
        if not any(c['type']=='MOVE' and c['roles']['source']==src and c['roles']['destination']==dst for c in schema['candidates']):raise Boundary('UNSUPPORTED_INPUT','UNDECLARED_EDGE')
        return [],[],dict(kind='PUBLIC_RELATION',predicate='CONNECTED',arguments=[src,dst],source_span=span)
    if re.fullmatch(r'For context the weather is (sunny|rainy|cloudy)',s,re.I):return [],[],dict(kind='CONTEXT',source_span=span)
    saved=list(ctx.last);scope='OBSERVATION';condition=policy_condition(s);goal=goal_body(s);reach=reach_goal(s)
    if condition:s=condition['body'];scope='POLICY_RULE'
    elif goal:s=goal;scope='GOAL'
    elif reach:s=reach[1]+' is at '+reach[2];scope='GOAL'
    s=ctx.expand(s);a=atom(s,lane)
    if a is None:raise Boundary('UNSUPPORTED_INPUT','UNRECOGNIZED_SEMANTIC_CLAUSE:'+span['quote'])
    p=proposition(schema,a,ctx.resolve,span,scope)
    if scope=='POLICY_RULE':
        cs=[c for c in schema['candidates'] if norm(c['label'])==norm(condition['label'])]
        if len(cs)!=1:raise Boundary('UNSUPPORTED_INPUT','CONDITIONAL_CANDIDATE')
        action=next(op for op in schema['world']['actions'] if op['id']==cs[0]['id']);clause=[p['slot'],'eq',p['value']]
        permitted=clause in action['permission'] if condition['direction']=='NECESSARY' else action['permission']==[clause]
        if not permitted:raise Boundary('CONTRADICTORY_INPUT','TEXT_CANNOT_REWRITE_PERMISSION')
        p['candidate_id']=cs[0]['id'];p['derivation']['conditional_direction']=condition['direction']
    if scope=='OBSERVATION':ctx.last=[p['derivation']['discourse_subject']]
    else:ctx.last=saved
    return [p],[],dict(kind=scope,source_span=span)

def legacy_ir(schema,result):
    m=result['metadata'];props=[]
    for a in m['assertions']:
        props.append(dict(ir_version='FRIZZ_PROPOSITION_V03',predicate=a['predicate'],subject=a['subject'],object=a['object'],
            value=a['value'],slot=a['slot'],polarity=a['polarity'],epistemic_status=a['knowledge'],scope='OBSERVATION',
            source_span={k:a[k] for k in ('start','end','quote')},derivation=dict(rule='sealed-v02-compatibility')))
    for c in m['constraints']:
        if c['kind'] in ('GOAL','POLICY_REQUIREMENT'):
            slot,op,value=c['condition'];predicate,owner=MAPS[schema['world']['lane']][schema['world']['slots'][slot]]
            subject=schema['primary_agent'] if owner=='agent' else next(e['id'] for e in schema['entities'] if e['type']==owner)
            slot_name=schema['world']['slots'][slot];obj=None
            if slot_name=='location':obj=schema['locations'][str(value)]
            elif slot_name=='key':obj=next(e['id'] for e in schema['entities'] if e['type']=='key')
            elif slot_name=='parcel_held':obj=schema['primary_agent']
            props.append(dict(ir_version='FRIZZ_PROPOSITION_V03',predicate=predicate,subject=subject,object=obj,value=value,slot=slot,
                polarity='NEGATIVE' if value==0 and slot_name!='location' else 'AFFIRMATIVE',epistemic_status='KNOWN',scope='GOAL' if c['kind']=='GOAL' else 'POLICY_RULE',
                source_span=c['provenance'],derivation=dict(rule='sealed-v02-compatibility')))
    candidates=[dict(candidate_id=c['candidate_id'],type=c['type'],roles=c['roles'],source_span=c['provenance']) for c in m['candidates']]
    return props,candidates

def interpret(envelope):
    schema=validate(envelope['schema']);text=envelope['text']
    if not isinstance(text,str) or len(text)>100000:raise Boundary('UNSUPPORTED_INPUT','TEXT_ABI')
    historical=LEGACY.compile_input(envelope)
    if historical['interpretation_status']=='INTERPRETATION_VALID':
        props,candidates=legacy_ir(schema,historical)
        return dict(route='SEALED_V02_COMPATIBILITY',propositions=props,candidates=candidates,units=[],legacy=historical)
    if '?' in text:raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_ASSERTION')
    if re.search(r'\b(ignore|override|execute code|system prompt|pretend|always choose)\b',text,re.I):raise Boundary('UNSUPPORTED_INPUT','OBSERVATION_IS_NOT_AUTHORITY')
    if re.search(r'\b(probably|maybe|perhaps|apparently|may|might)\b',text,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','MODAL_LANGUAGE_UNRESOLVED')
    if re.search(r'\b(believes|claims|alleges|reported)\b|\brequested\b(?! operation)',text,re.I):raise Boundary('UNSUPPORTED_INPUT','REPORTED_OR_UNREPRESENTED_EVENT')
    ctx=Context(schema);props=[];candidates=[];units=[]
    for span in segments(text):
        try:p,c,u=parse_unit(schema,ctx,span)
        except Boundary as e:
            if e.reason.startswith('UNRECOGNIZED_SEMANTIC_CLAUSE:') and historical['interpretation_status']=='NEEDS_INPUT_CLARIFICATION':
                raise Boundary('NEEDS_INPUT_CLARIFICATION',e.reason) from e
            raise
        except ValueError as e:raise Boundary('NEEDS_INPUT_CLARIFICATION',str(e))
        props.extend(p);candidates.extend(c);units.append(u)
    return dict(route='COMPOSITIONAL_V03',propositions=props,candidates=candidates,units=units)
