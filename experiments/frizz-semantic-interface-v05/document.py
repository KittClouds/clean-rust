"""Quote-aware document scopes. Source selection is distinct from fact meaning.

Controlled framing is intentionally bounded. Every sentence is retained; an
unclassified current assertion cannot be deleted to obtain an admission.
"""
import re
from propositions import Boundary
NEXT_SENTENCE=re.compile(r'\s+([A-Z])')

def span(text,start,end):
    while start<end and text[start].isspace():start+=1
    while end>start and text[end-1].isspace():end-=1
    return dict(start=start,end=end,quote=text[start:end])

def sentences(text):
    """Linear scan; punctuation in quotes, decimal values and menus is retained."""
    start=0;quote=None;i=0
    while i<len(text):
        c=text[i]
        if c in ('"','“','”'):
            if i and text[i-1]=='\\':i+=1;continue
            if quote is None:quote='”' if c=='“' else c
            elif c==quote:
                quote=None
                # A sentence-final mark inside a quotation closes the outer
                # sentence when the next sentence begins. Lower-case suffixes
                # such as 'was withdrawn' still belong to the quotation frame.
                following=NEXT_SENTENCE.match(text,i+1)
                if i>0 and text[i-1] in '.!?' and following:
                    s=span(text,start,i+1)
                    if s['quote']:yield s
                    start=i+1
        if quote is None and (c=='\n' or c in '.!?' and not (c=='.' and i>0 and i+1<len(text) and text[i-1].isdigit() and text[i+1].isdigit())):
            s=span(text,start,i+1)
            if s['quote']:yield s
            start=i+1
        i+=1
    if quote:raise Boundary('NEEDS_INPUT_CLARIFICATION','UNTERMINATED_QUOTATION')
    s=span(text,start,len(text))
    if s['quote']:yield s

def current_header(s):
    """Compositional framing vocabulary, not world-predicate substitution."""
    s=s.strip(' :').lower()
    implicit_current=bool(re.search(r'\b(actual|now)\b',s))
    s=re.sub(r'^(?:at the decision instant|for this decision|here is|use this snapshot of|at the)[, ]*','',s)
    s=re.sub(r'^(?:the |these are |actual )','',s)
    s=re.sub(r'^actual ','',s)
    s=re.sub(r', (?:with each statement asserted independently|rather than desired conditions|which is authoritative for this task)$','',s)
    s=s.replace(',','')
    s=re.sub(r'^(?:following is a |following |complete update of the known )','',s)
    s=re.sub(r' (?:reads as follows|records the following facts|are|is|follows|hold now)$','',s)
    s=re.sub(r'^(?:following is a |following |complete update of the known )','',s)
    tokens=s.split()
    allowed={'current','confirmed','corrected','complete','known','present','latest','direct','final','factual','replacement','later','inspection','observations','state','facts','register','record','fields','update'}
    return bool(tokens and set(tokens)<=allowed and (implicit_current or set(tokens)&{'current','confirmed','present','latest','final','replacement','later'}) and set(tokens)&{'inspection','observations','state','facts','register','record','fields','update'})

def context(temporal='CURRENT',mode='DIRECT',quoted=False,status='ACTIVE'):
    return dict(temporal=temporal,assertion_mode=mode,quoted=quoted,status=status)

def quoted_body(text,s):
    q=re.search(r'["“](.*?)["”]',s['quote'],re.S)
    if not q:return None
    if re.search(r'["“]',s['quote'][q.end():]):raise Boundary('NEEDS_INPUT_CLARIFICATION','MULTIPLE_QUOTATIONS_REQUIRE_EXPLICIT_RELATION')
    a=s['start']+q.start(1);b=s['start']+q.end(1)
    while b>a and text[b-1] in '.!':b-=1
    return span(text,a,b),s['quote'][:q.start()].strip(' :'),s['quote'][q.end():].strip(' .')

def noncurrent_prefix(s):
    patterns=(
        ('HISTORICAL','REPORTED',r'(?:Yesterday the record said|An earlier draft said|At the earlier inspection|Historical report|Obsolete draft|Earlier inspection|Ignore the superseded draft value for this snapshot|The earlier statement)'),
        ('HYPOTHETICAL','CONDITIONAL',r'(?:A hypothetical scenario says|Hypothetical scenario)'),
        ('UNSPECIFIED','REPORTED',r'(?:A report, not independently confirmed, claims|Unconfirmed report|The following is only an unconfirmed quotation, not an observation)'),
        ('FUTURE','DESIRED',r'(?:A desired future condition would be|Desired future condition)'),
        ('UNSPECIFIED','EXAMPLE',r'(?:Quoted example|Example)'))
    for temporal,mode,pattern in patterns:
        if re.fullmatch(pattern,s,re.I):return context(temporal,mode)
    return None

def parse_document(text):
    if not isinstance(text,str) or not 0<len(text)<=100000:raise Boundary('UNSUPPORTED_INPUT','TEXT_ABI')
    nodes=[];links=[];scope=context();block=None;last_context=None
    for whole in sentences(text):
        raw=whole['quote'];s=raw.rstrip('.!?').strip();nid=len(nodes)
        n=dict(id=nid,source_span=whole,content_span=span(text,whole['start'],whole['start']+len(s)),context=dict(scope),kind='ASSERTION',block=block)
        explicit=re.fullmatch(r'Correction to ["“](.+?)["”]:\s*["“](.+?)["”]',s,re.I|re.S)
        if explicit:
            old=explicit[1].rstrip('.!?');targets=[x['id'] for x in nodes if x['content_span']['quote'].rstrip('.!?')==old]
            if len(targets)!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','EXPLICIT_CORRECTION_TARGET_NOT_UNIQUE',dict(document=nodes))
            a=whole['start']+explicit.start(2);b=whole['start']+explicit.end(2)
            n.update(kind='CORRECTION',context=context(quoted=True),target=targets[0],content_span=span(text,a,b))
            links.append(dict(kind='CORRECTS',source=nid,target=targets[0]));last_context=nid;nodes.append(n);continue
        q=quoted_body(text,whole)
        if q:
            body,prefix,suffix=q;lo=prefix.lower();tail=suffix.lower();n['content_span']=body
            if re.fullmatch(r'(?:correction|corrected current observation|replacement current observation)',lo):
                n.update(kind='CORRECTION',context=context(quoted=True),target=last_context)
                if last_context is None:raise Boundary('NEEDS_INPUT_CLARIFICATION','CORRECTION_WITHOUT_TARGET',dict(document=nodes))
                links.append(dict(kind='CORRECTS',source=nid,target=last_context));last_context=nid
            elif re.fullmatch(r'(?:current inspection|current observation|current confirmed record|the current inspection confirms|the current message reads)',lo):
                if suffix:raise Boundary('UNSUPPORTED_INPUT','UNCLASSIFIED_QUOTATION_SUFFIX')
                n['context']=context(quoted=True)
            elif noncurrent_prefix(prefix):
                if suffix and not (lo=='the earlier statement' and tail=='was withdrawn'):
                    raise Boundary('UNSUPPORTED_INPUT','UNCLASSIFIED_QUOTATION_SUFFIX')
                n['context']=dict(noncurrent_prefix(prefix),quoted=True)
                if 'superseded' in lo or tail=='was withdrawn':n['context']['status']='SUPERSEDED'
                last_context=nid
            elif lo=='the question' and tail=='is a question, not an assertion':
                n['context']=context('UNSPECIFIED','QUESTION',True);last_context=nid
            elif lo in ('the sentence','quotation','quoted example','example') and re.fullmatch(r'is quoted here only as an example of wording',tail):
                n['context']=context('UNSPECIFIED','EXAMPLE',True);last_context=nid
            elif not prefix and not suffix:
                n['context']=context('UNSPECIFIED','QUOTATION',True);last_context=nid
            else:raise Boundary('UNSUPPORTED_INPUT','UNCLASSIFIED_QUOTATION_SCOPE:'+s,dict(document=nodes+[n]))
        elif ':' in s and current_header(s.split(':',1)[0]):
            head,body=s.split(':',1);scope=context();block=nid
            n.update(kind='HEADER',context=dict(scope),block=block)
            if body.strip():
                a=whole['start']+s.index(':')+1;n['content_span']=span(text,a,whole['start']+len(s));n['kind']='ASSERTION'
        elif current_header(s):
            scope=context();block=nid;n.update(kind='HEADER',context=dict(scope),block=block)
        elif ':' in s and noncurrent_prefix(s.split(':',1)[0]):
            head,body=s.split(':',1);scope=noncurrent_prefix(head);block=nid
            n.update(kind='HEADER',context=dict(scope),block=block);last_context=nid
            if body.strip():
                a=whole['start']+s.index(':')+1;n['content_span']=span(text,a,whole['start']+len(s));n['kind']='ASSERTION'
        elif re.fullmatch(r"Yesterday's draft listed (.+?) as (.+)",s,re.I):
            n['context']=context('HISTORICAL','REPORTED');last_context=nid
        elif re.fullmatch(r'The current inspection confirms (.+)',s,re.I):
            m=re.fullmatch(r'The current inspection confirms (.+)',s,re.I)
            a=whole['start']+m.start(1);n['content_span']=span(text,a,whole['start']+m.end(1));n['context']=context();last_context=nid
        elif re.fullmatch(r'(?:That (?:old record|information|draft|claim|statement) is (?:superseded|withdrawn)|It is not (?:the actual state|evidence)|That wish is not a present fact|Do not take that report as an observation)',s,re.I):
            if last_context is None:raise Boundary('NEEDS_INPUT_CLARIFICATION','SOURCE_STATUS_WITHOUT_TARGET')
            n['kind']='SOURCE_UPDATE';n['target']=last_context;n['context']=context(mode='META')
            status='SUPERSEDED' if re.search(r'superseded|withdrawn',s,re.I) else 'NON_EVIDENCE'
            nodes[last_context]['context']['status']=status
            links.append(dict(kind=status,source=nid,target=last_context))
        elif s.lower().startswith('the following is also asserted as true now, with no correction or priority:'):
            a=whole['start']+s.index(':')+1;n['content_span']=span(text,a,whole['start']+len(s));n['context']=context()
        elif re.match(r'^(?:Correction|Replacement current observation):',s,re.I):
            a=whole['start']+s.index(':')+1;n['content_span']=span(text,a,whole['start']+len(s))
            n.update(kind='CORRECTION',context=context(),target=last_context)
            if last_context is None:raise Boundary('NEEDS_INPUT_CLARIFICATION','CORRECTION_WITHOUT_TARGET')
            links.append(dict(kind='CORRECTS',source=nid,target=last_context));last_context=nid
        else:
            # Bare current assertions may be corrected only by an explicit
            # immediately linked Correction. No generic last-value precedence.
            if scope['temporal']=='CURRENT' and scope['assertion_mode']=='DIRECT':last_context=nid
        nodes.append(n)
    return dict(version='FRIZZ_DOCUMENT_V05',nodes=nodes,relations=links,offset_unit='UNICODE_CHARACTERS')
