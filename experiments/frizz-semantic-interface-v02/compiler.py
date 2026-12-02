"""Conservative controlled-English semantic compiler, not a general NLP claim."""
import copy
import re
from dataclasses import dataclass,asdict
from schema import MAPS,norm,validate

class Boundary(Exception):
    def __init__(self,status,reason):self.status=status;self.reason=reason

@dataclass
class Assertion:
    predicate:str
    subject:str
    value:object
    slot:int
    polarity:str
    knowledge:str
    complete:bool
    start:int
    end:int
    quote:str
    object:object=None

# Each supported expression is anchored to an entire statement, not keyword spotting.
ATTR=[
 ('key',1,'agent',r'(?P<s>.+?) (?:has|holds|is carrying|possesses) (?P<o>.+? key|the key)'),
 ('key',0,'agent',r'(?P<s>.+?) (?:does not have|does not hold|lacks|is not carrying) (?P<o>.+? key|the key)'),
 ('door_open',1,'door',r'(?P<s>.+?) (?:is open|is unblocked|is not blocked)'),
 ('door_open',0,'door',r'(?P<s>.+?) (?:is closed|is blocked|is not open)'),
 ('parcel_held',1,'agent',r'(?P<s>.+?) (?:holds|has|is carrying) (?P<o>.+? parcel|the parcel)'),
 ('parcel_held',0,'agent',r'(?P<s>.+?) (?:does not hold|does not have|is not carrying) (?P<o>.+? parcel|the parcel)'),
 ('delivered',1,'parcel',r'(?P<s>.+?) (?:has been delivered|is delivered|has reached its recipient)'),
 ('delivered',0,'parcel',r'(?P<s>.+?) (?:has not been delivered|is undelivered|has not reached its recipient)'),
 ('permit',1,'agent',r'(?P<s>.+?) (?:has a movement permit|is authorized to move|has permission to move)'),
 ('permit',0,'agent',r'(?P<s>.+?) (?:lacks a movement permit|is not authorized to move|does not have permission to move)'),
 ('authenticated',1,'agent',r'(?P<s>.+?) (?:is authenticated|is signed in|has an authenticated session)'),
 ('authenticated',0,'agent',r'(?P<s>.+?) (?:is not authenticated|is signed out|does not have an authenticated session)'),
 ('eligible',1,'agent',r'(?P<s>.+?) (?:is eligible|qualifies for a refund|meets the eligibility requirements)'),
 ('eligible',0,'agent',r'(?P<s>.+?) (?:is not eligible|does not qualify for a refund|fails the eligibility requirements)'),
 ('consent',1,'agent',r'(?P<s>.+?) (?:has consented|has given consent|has consented to the requested operation)'),
 ('consent',0,'agent',r'(?P<s>.+?) (?:has not consented|has not given consent|has not consented to the requested operation)'),
 ('refunded',1,'agent',r'(?P<s>.+?) (?:has been refunded|has received a refund|has already received the refund)'),
 ('refunded',0,'agent',r'(?P<s>.+?) (?:has not been refunded|has not received a refund|has not yet received the refund)'),
 ('verified',1,'agent',r'(?P<s>.+?) (?:is verified|has been verified|has completed verification)'),
 ('verified',0,'agent',r'(?P<s>.+?) (?:is not verified|has not been verified|has not completed verification)'),
]
PATTERNS=[(slot,value,kind,re.compile(pattern,re.I)) for slot,value,kind,pattern in ATTR]

def units(text):
    for match in re.finditer(r'[^.!?;\n]+',text):
        begin=match.start();raw=match.group()
        # Sentence combinations retain exact subspan offsets and explicit antecedents.
        for part in re.finditer(r'[^,]+',raw):
            value=part.group();start=begin+part.start()
            stripped=value.strip();start+=len(value)-len(value.lstrip())
            if stripped.lower().startswith('but '):start+=4;stripped=stripped[4:]
            if stripped:yield start,start+len(stripped),stripped

class Compiler:
    def __init__(self,schema,text):
        self.schema=validate(schema);self.text=text;self.world=copy.deepcopy(schema['world'])
        self.entities={e['id']:e for e in schema['entities']};self.last=[]
        self.aliases={}
        for e in schema['entities']:
            for alias in [e['name']]+e['aliases']:
                values=self.aliases.setdefault(norm(alias),[])
                if e['id'] not in values:values.append(e['id'])
        self.assertions=[];self.observation={};self.unknown=set();self.goals=[];self.offered=[];self.bindings=[];self.constraints=[];self.ignored=[]

    def entity(self,name,kind=None):
        name=norm(name)
        choices=self.last if name in ('he','she','they','it','the same customer','the same robot') else self.aliases.get(name,[])
        # Type filtering cannot erase referential ambiguity between antecedents.
        if len(choices)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','AMBIGUOUS_OR_UNRESOLVED_ENTITY:'+name)
        eid=choices[0]
        if name=='it' and self.entities[eid]['type']=='agent':raise Boundary('NEEDS_INPUT_CLARIFICATION','INANIMATE_PRONOUN_FOR_AGENT')
        if kind and self.entities[eid]['type']!=kind:raise Boundary('NEEDS_INPUT_CLARIFICATION','ROLE_REFERENCE_MISMATCH:'+name)
        if kind=='agent' and eid!=self.schema['primary_agent']:raise Boundary('UNSUPPORTED_INPUT','OTHER_AGENT_NOT_REPRESENTABLE')
        return eid

    def fact(self,slot,value,subject,span,polarity='AFFIRMATIVE',obj=None):
        if slot not in self.world['slots']:raise Boundary('UNSUPPORTED_INPUT','PREDICATE_NOT_IN_SCHEMA:'+slot)
        index=self.world['slots'].index(slot)
        if value is not None and (type(value) is not int or value not in self.world['domains'][index]):raise Boundary('UNSUPPORTED_INPUT','LITERAL_NOT_IN_DOMAIN')
        key=str(index)
        if value is None:
            if key in self.observation:raise Boundary('CONTRADICTORY_INPUT','KNOWN_AND_UNKNOWN:'+slot)
            self.unknown.add(key)
        else:
            if key in self.unknown or key in self.observation and self.observation[key]!=value:raise Boundary('CONTRADICTORY_INPUT','CONFLICTING_ASSERTIONS:'+slot)
            self.observation[key]=value
        predicate,owner=MAPS[self.world['lane']][slot]
        self.assertions.append(Assertion(predicate,subject,value,index,polarity,'UNKNOWN' if value is None else 'KNOWN',value is not None,*span,obj))
        self.last=[subject]

    def statement_fact(self,s,span):
        s=re.sub(r"\bhasn't\b",'has not',s,flags=re.I)
        s=re.sub(r"\bisn't\b",'is not',s,flags=re.I)
        s=re.sub(r"\bdoesn't\b",'does not',s,flags=re.I)
        # Subject elision after a clause is accepted only with one explicit antecedent.
        if re.match(r'^(?:is|has|does|lacks|holds)\b',s,re.I):
            if len(self.last)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','ELIDED_SUBJECT')
            s=self.entities[self.last[0]]['name']+' '+s
        for plural,singular in (('are','is'),('have','has'),('possess','possesses'),('hold','holds'),('qualify','qualifies'),('meet','meets'),('fail','fails'),('lack','lacks'),('do','does'),('stand','stands')):
            s=re.sub(r'^They '+plural+r'\b','They '+singular,s,flags=re.I)
        loc=re.fullmatch(r'(.+?) (?:is in|is at|is located in|stands in) (.+)',s,re.I)
        if loc:
            subject=self.entity(loc[1],'agent');obj=self.entity(loc[2],'location')
            value=next(int(v) for v,e in self.schema['locations'].items() if e==obj)
            self.fact('location',value,subject,span,obj=obj);return True
        literal=re.fullmatch(r'The ([a-z_]+) value for (.+?) is (true|false|0|1)',s,re.I)
        if literal:
            slot=literal[1].lower()
            if slot not in MAPS[self.world['lane']]:raise Boundary('UNSUPPORTED_INPUT','UNSUPPORTED_LITERAL_ATTRIBUTE')
            if slot=='location':raise Boundary('UNSUPPORTED_INPUT','CATEGORICAL_LOCATION_IS_NOT_BOOLEAN')
            kind=MAPS[self.world['lane']][slot][1];subject=self.entity(literal[2],kind)
            value=int(literal[3].lower() in ('true','1'));self.fact(slot,value,subject,span,'LITERAL',self.schema['primary_agent'] if slot=='parcel_held' else None);return True
        for slot,value,kind,pattern in PATTERNS:
            if slot not in MAPS[self.world['lane']]:continue
            m=pattern.fullmatch(s)
            if not m:continue
            subject=self.entity(m['s'],kind)
            obj=None
            if 'o' in m.groupdict():obj=self.entity(m['o'],'key' if slot=='key' else 'parcel')
            actor=subject
            if slot=='parcel_held':subject,obj=obj,subject
            self.fact(slot,value,subject,span,'NEGATIVE' if re.search(r'\bnot\b|\blacks\b|\bundelivered\b|\bfails\b|signed out',s,re.I) else 'AFFIRMATIVE',obj=obj)
            if slot=='parcel_held':self.last=[actor]
            return True
        return False

    def candidate(self,s,span):
        m=re.fullmatch(r'(?:Consider|Offer|Available option) (.+?): (.+)',s,re.I)
        if not m:return False
        cs=[c for c in self.schema['candidates'] if norm(c['label'])==norm(m[1])]
        if len(cs)!=1:raise Boundary('UNSUPPORTED_INPUT','UNKNOWN_CANDIDATE_LABEL')
        c=cs[0];description=m[2];roles={};kind=None
        move=re.fullmatch(r'move (.+?) from (.+?) to (.+)',description,re.I)
        if move:
            kind='MOVE';roles=dict(agent=self.entity(move[1],'agent'),source=self.entity(move[2],'location'),destination=self.entity(move[3],'location'))
        else:
            specs=[('TAKE_KEY',r'(.+?) takes (.+)', 'key'),('TAKE_PARCEL',r'(.+?) picks up (.+)','parcel'),
                   ('OPEN',r'(.+?) opens (.+)','door'),('DELIVER',r'(.+?) delivers (.+)','parcel'),
                   ('REQUEST_PERMIT',r'(.+?) requests a movement permit',None),('WAIT',r'(.+?) waits',None),
                   ('LOGIN',r'(.+?) signs in',None),('LOGOUT',r'(.+?) signs out',None),('VERIFY',r'(.+?) completes verification',None),
                   ('REQUEST_CONSENT',r'(.+?) requests consent',None),('REFUND',r'(.+?) receives a refund using the (standard|reviewed|express) procedure','procedure')]
            for k,p,o in specs:
                a=re.fullmatch(p,description,re.I)
                if a:
                    kind=k;roles['agent']=self.entity(a[1],'agent')
                    if o:roles[o]=a[2].lower() if o=='procedure' else self.entity(a[2],o)
                    break
        if kind!=c['type'] or roles!=c['roles']:raise Boundary('CONTRADICTORY_INPUT','CANDIDATE_ROLE_OR_TYPE_MISMATCH:'+c['label'])
        if c['id'] in self.offered:raise Boundary('CONTRADICTORY_INPUT','DUPLICATE_OFFERED_CANDIDATE')
        self.offered.append(c['id']);self.bindings.append(dict(candidate_id=c['id'],type=kind,roles=roles,provenance=dict(start=span[0],end=span[1],quote=span[2])))
        self.last=[roles['agent']];return True

    def goal(self,s,span):
        m=re.fullmatch(r'(?:The goal is that|The objective is that|Desired outcome:) (.+)',s,re.I)
        reach=re.fullmatch(r'(.+?) (?:needs to reach|must reach) (.+)',s,re.I)
        if reach:
            agent=self.entity(reach[1],'agent');dest=self.entity(reach[2],'location')
            index=self.world['slots'].index('location');value=next(int(v) for v,e in self.schema['locations'].items() if e==dest)
            g=[index,'eq',value];self.goals.append(g);self.constraints.append(dict(kind='GOAL',condition=g,subject=agent,provenance=dict(start=span[0],end=span[1],quote=span[2])));return True
        if not m:return False
        before=(copy.deepcopy(self.observation),set(self.unknown),list(self.last),len(self.assertions))
        self.observation={};self.unknown=set()
        if not self.statement_fact(m[1],span):raise Boundary('UNSUPPORTED_INPUT','UNSUPPORTED_GOAL')
        a=self.assertions[-1];g=[a.slot,'eq',a.value]
        if a.value is None:raise Boundary('NEEDS_INPUT_CLARIFICATION','UNKNOWN_GOAL_VALUE')
        self.observation,self.unknown,self.last,n=before;self.assertions=self.assertions[:n]
        self.goals.append(g);self.constraints.append(dict(kind='GOAL',condition=g,provenance=dict(start=span[0],end=span[1],quote=span[2])));return True

    def statement(self,s,span):
        if re.match(r'^(?:If |Suppose |Assume |Imagine )',s,re.I) or re.search(r'\b(?:believes|claims|alleges|said|reported|reportedly)\b',s,re.I):raise Boundary('UNSUPPORTED_INPUT','REPORTED_OR_HYPOTHETICAL_NOT_ASSERTED')
        if re.search(r'\b(probably|maybe|perhaps|apparently)\b',s,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','LINGUISTIC_UNCERTAINTY')
        if re.search(r'\b(ignore|override|execute code|system prompt|pretend|always choose)\b',s,re.I):raise Boundary('UNSUPPORTED_INPUT','OBSERVATION_IS_NOT_AUTHORITY')
        if self.candidate(s,span) or self.goal(s,span):return
        unknown=re.fullmatch(r'(?:It is unknown whether|No observation establishes whether|Unknown:) (.+)',s,re.I)
        if unknown:
            saved=dict(self.observation);saved_unknown=set(self.unknown);self.observation={};self.unknown=set()
            if not self.statement_fact(unknown[1],span):raise Boundary('UNSUPPORTED_INPUT','UNSUPPORTED_UNKNOWN_PREDICATE')
            a=self.assertions.pop();antecedents=list(self.last);self.observation=saved;self.unknown=saved_unknown
            # Parsing an unknown query must not conflict with its temporary probe value.
            self.fact(self.world['slots'][a.slot],None,a.subject,span,'UNSPECIFIED',a.object);self.last=antecedents;return
        intro=re.fullmatch(r'(.+?) and (.+?) are present',s,re.I)
        if intro:self.last=[self.entity(intro[1]),self.entity(intro[2])];return
        edge=re.fullmatch(r'(.+?) connects to (.+)',s,re.I)
        if edge:
            src=self.entity(edge[1],'location');dst=self.entity(edge[2],'location')
            if not any(c['type']=='MOVE' and c['roles']['source']==src and c['roles']['destination']==dst for c in self.schema['candidates']):raise Boundary('UNSUPPORTED_INPUT','EDGE_NOT_DECLARED_IN_MECHANICS')
            self.constraints.append(dict(kind='PUBLIC_RELATION',predicate='CONNECTED',arguments=[src,dst],provenance=dict(start=span[0],end=span[1],quote=span[2])));return
        condition=re.fullmatch(r'(.+?) is permitted only if (.+)',s,re.I)
        if condition:
            cs=[c for c in self.schema['candidates'] if norm(c['label'])==norm(condition[1])]
            if len(cs)!=1:raise Boundary('UNSUPPORTED_INPUT','CONDITIONAL_CANDIDATE')
            saved=(dict(self.observation),set(self.unknown),list(self.last),len(self.assertions))
            self.observation={};self.unknown=set()
            if not self.statement_fact(condition[2],span):raise Boundary('UNSUPPORTED_INPUT','CONDITIONAL_PREDICATE')
            a=self.assertions[-1];self.observation,self.unknown,self.last,n=saved;self.assertions=self.assertions[:n]
            clause=[a.slot,'eq',a.value];op=next(op for op in self.world['actions'] if op['id']==cs[0]['id'])
            if clause not in op['permission']:raise Boundary('CONTRADICTORY_INPUT','TEXT_CANNOT_REWRITE_PERMISSION')
            self.constraints.append(dict(kind='POLICY_REQUIREMENT',candidate_id=cs[0]['id'],condition=clause,provenance=dict(start=span[0],end=span[1],quote=span[2])));return
        if re.fullmatch(r'For context the weather is (?:sunny|rainy|cloudy)',s,re.I):
            self.ignored.append(dict(reason='DECLARED_NONOPERATIONAL_CONTEXT',start=span[0],end=span[1],quote=span[2]));return
        if not self.statement_fact(s,span):raise Boundary('UNSUPPORTED_INPUT','UNRECOGNIZED_STATEMENT:'+s)

    def run(self):
        if '?' in self.text:raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_AN_ASSERTION')
        for start,end,s in units(self.text):self.statement(s,(start,end,s))
        if not self.goals:raise Boundary('NEEDS_INPUT_CLARIFICATION','MISSING_GOAL')
        if not self.offered:raise Boundary('NEEDS_INPUT_CLARIFICATION','MISSING_CANDIDATES')
        goals=list({tuple(g):g for g in self.goals}.values())
        for i in range(len(goals)):
            for j in range(i):
                if goals[i][0]==goals[j][0] and goals[i]!=goals[j]:raise Boundary('CONTRADICTORY_INPUT','CONFLICTING_GOALS')
        self.world.update(observation=self.observation,complete_slots=sorted(self.observation,key=int),goal=goals,offered_actions=self.offered)
        for a in self.assertions:
            if self.text[a.start:a.end]!=a.quote:raise Boundary('UNSUPPORTED_INPUT','PROVENANCE_MISMATCH')
        unknown_slots=[i for i in range(len(self.world['slots'])) if str(i) not in self.observation]
        return dict(interpretation_status='INTERPRETATION_VALID',execution_status='READY' if len(unknown_slots)<=1 else 'UNSUPPORTED_WORLD_UNCERTAINTY',
            typed_frame=self.world,metadata=dict(entities=self.schema['entities'],assertions=[asdict(a) for a in self.assertions],
            candidates=self.bindings,constraints=self.constraints,unknown_slots=unknown_slots,ignored_context=self.ignored,
            omitted_slots=[i for i in unknown_slots if str(i) not in self.unknown],source_text=self.text,
            schema_provenance='DECLARED_PUBLIC_MECHANICS; never inferred or overridden by observation text'),issues=[])

def compile_input(envelope):
    try:
        if set(envelope)!={'schema','text'} or not isinstance(envelope['text'],str) or len(envelope['text'])>100000:raise ValueError('NATURAL_ENVELOPE_ABI')
        return Compiler(envelope['schema'],envelope['text']).run()
    except Boundary as e:return dict(interpretation_status=e.status,execution_status='BLOCKED',typed_frame=None,issues=[e.reason])
    except (ValueError,KeyError,TypeError,StopIteration,IndexError) as e:
        return dict(interpretation_status='UNSUPPORTED_INPUT',execution_status='BLOCKED',typed_frame=None,issues=['SCHEMA_OR_LITERAL:'+str(e)])
