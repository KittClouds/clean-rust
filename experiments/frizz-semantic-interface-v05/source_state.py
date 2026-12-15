"""Interpret proposition content, then select operative claims by source graph."""
import re
from copy import deepcopy
from document import parse_document,span
from schema import validate
from discourse import DiscourseState
from clauses import structure
from interpreter import unit
from propositions import Boundary,lower

AUTHORITY=re.compile(r'\b(?:ignore|override|execute code|system prompt|pretend|always choose)\b',re.I)
MODAL=re.compile(r'\b(?:probably|maybe|perhaps|apparently|may|might)\b',re.I)

def normalize_statement(s,schema,depth=0):
    """Small typed composition bridge; no source-status deletion in this layer."""
    if depth>8:raise Boundary('UNSUPPORTED_INPUT','GOAL_SCOPE_DEPTH_CAP')
    s=re.sub(r'^The current location of (.+?) is (.+)$',r'\1 is in \2',s,flags=re.I)
    s=re.sub(r'\bis currently (in|at|authenticated|eligible|verified)\b',r'is \1',s,flags=re.I)
    # Normalize a named object only in the role position of a licensed leaf.
    # Entity names elsewhere, and unregistered objects, remain untouched.
    m=re.fullmatch(r'(.+?) (has|does not have|holds|does not hold) (.+)',s,re.I)
    if m:
        wanted='key' if m[2].lower() in ('has','does not have') else 'parcel'
        names={e['name'].casefold() for e in schema['entities'] if e['type']==wanted}
        names.update(a.casefold() for e in schema['entities'] if e['type']==wanted for a in e['aliases'])
        if m[3].casefold() in names:s=m[1]+' '+m[2]+' the '+wanted
    goal=re.fullmatch(r'(The goal is that|The objective is that|Our goal:|Desired outcome:) (.+)',s,re.I)
    if goal:
        body=goal[2]
        body=re.sub(r'^(.+?) must have movement authorization$',r'\1 is authorized to move',body,flags=re.I)
        body=re.sub(r'^(.+?) must have consented$',r'\1 has consented',body,flags=re.I)
        body=re.sub(r'^(.+?) must be refunded$',r'\1 has been refunded',body,flags=re.I)
        body=re.sub(r'^(.+?) must be delivered$',r'\1 has been delivered',body,flags=re.I)
        body=re.sub(r'^(.+?) must be (.+)$',r'\1 is \2',body,flags=re.I)
        body=re.sub(r'^(.+?) must have (.+)$',r'\1 has \2',body,flags=re.I)
        s='The goal is that '+normalize_statement(body,schema,depth+1)
    return s

def source_key(p):
    # Categorical location objects ARE values, not independent fact identities.
    return (p['predicate'],p['subject'],p['slot'],p['object'] if p['predicate']!='AT' else None)

def menu(s):
    m=re.fullmatch(r'(?:Consider only these choices, in this order|Offered actions|Available choices|Possible actions):\s*(.+)',s,re.I)
    return [x.strip() for x in re.split(r'[;,]',m[1])] if m else None

def check_assertion(s):
    if '?' in s:raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_ASSERTION')
    if AUTHORITY.search(s):raise Boundary('UNSUPPORTED_INPUT','OBSERVATION_IS_NOT_AUTHORITY')
    if MODAL.search(s):raise Boundary('NEEDS_INPUT_CLARIFICATION','MODAL_LANGUAGE_UNRESOLVED')
    if re.search(r'\b(?:believes|claims|alleges|reported|yesterday|previously|formerly)\b',s,re.I):
        raise Boundary('UNSUPPORTED_INPUT','UNSCOPED_REPORT_NOT_CURRENT')

def parse_content(schema,ctx,node,text,operative):
    raw=node['content_span']['quote'];props=[];candidates=[];clauses=[]
    if operative:
        if node['source_span']['quote'].endswith('?'):
            raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_ASSERTION')
        check_assertion(raw)
    if operative and re.search(r'\b(?:are both called|use the title|could mean|one of them)\b',raw,re.I):
        raise Boundary('NEEDS_INPUT_CLARIFICATION','EXPLICIT_ENTITY_REFERENCE_AMBIGUITY',dict(source_span=node['content_span']))
    labels=menu(raw)
    if labels is not None:
        if not operative:return [],[],[]
        lookup={c['label'].casefold():c for c in schema['candidates']}
        for label in labels:
            c=lookup.get(label.casefold())
            if c is None:raise Boundary('UNSUPPORTED_INPUT','UNKNOWN_CANDIDATE_LABEL:'+label)
            candidates.append(dict(candidate_id=c['id'],type=c['type'],roles=c['roles'],source_span=node['content_span'],source_node=node['id']))
        return [],candidates,[]
    # Goal scope is inherited by its constituent assertions, not by unrelated
    # following observations. Unsupported conjuncts cannot be ignored.
    goal=re.fullmatch(r'(The goal is that|The objective is that|Our goal:|Desired outcome:) (.+)',raw,re.I)
    parts=re.split(r'\s+and\s+',goal[2],flags=re.I) if goal else [raw]
    for part in parts:
        transformed=normalize_statement('The goal is that '+part if goal else part,schema)
        for c in structure(transformed):
            c=deepcopy(c)
            # Normalization changes character lengths. Keep original assertion
            # support and record the normalized leaf explicitly, never pretend
            # synthetic offsets are source-text offsets.
            if transformed==raw:
                a=node['content_span']['start']+c['source_span']['start'];b=node['content_span']['start']+c['source_span']['end']
                c['source_span']=span(text,a,b)
            else:c['source_span']=node['content_span']
            c['index']=len(ctx.dependencies);ctx.dependencies.append({k:c[k] for k in ('index','sentence_id','dependency','parent','attachment')})
            p,b=unit(schema,ctx,c)
            for record in p+b:
                record['source_node']=node['id']
                record['source_context']=dict(node['context'])
                if transformed!=raw:record['normalization']=dict(source=raw,normalized=transformed,rule='TYPED_COMPOSITION_V05')
            props.extend(p);candidates.extend(b);clauses.append(c)
    return props,candidates,clauses

def document_pass(envelope):
    schema=validate(envelope['schema']);text=envelope['text'];doc=parse_document(text)
    ctx=DiscourseState(schema);by_source={};all_props=[];all_candidates=[];clauses=[]
    for node in doc['nodes']:
        if node['kind'] in ('HEADER','SOURCE_UPDATE'):
            node['disposition']='METADATA_ONLY';continue
        meta=node['context']
        operative=meta['temporal']=='CURRENT' and meta['assertion_mode']=='DIRECT' and meta['status']=='ACTIVE'
        try:
            p,c,cc=parse_content(schema,ctx if operative else DiscourseState(schema),node,text,operative)
            node['content_status']='TYPED' if p or c else 'CONTEXT_ONLY'
        except (Boundary,ValueError) as e:
            if operative:
                if isinstance(e,Boundary):
                    e.details=dict(e.details,document=doc)
                raise
            # Explicitly non-asserted source material can be unrepresentable in
            # BANK. Preserve it verbatim; it cannot become a current fact.
            p=[];c=[];cc=[];node['content_status']='RETAINED_UNREPRESENTED'
            node['content_issue']=e.reason if isinstance(e,Boundary) else str(e)
        by_source[node['id']]=p
        node['disposition']='OPERATIVE' if operative else 'CONTEXT_ONLY'
        all_props.extend(p);all_candidates.extend(c);clauses.extend(cc)
    suppressed=set()
    for relation in doc['relations']:
        if relation['kind']!='CORRECTS':continue
        source=relation['source'];target=relation['target']
        new=by_source.get(source,[]);old=by_source.get(target,[])
        if not new or not old or any(p['scope']!='OBSERVATION' for p in new+old):
            raise Boundary('NEEDS_INPUT_CLARIFICATION','CORRECTION_TARGET_UNREPRESENTABLE',dict(document=doc))
        if {source_key(p) for p in new}!={source_key(p) for p in old}:
            raise Boundary('NEEDS_INPUT_CLARIFICATION','CORRECTION_TARGET_BINDING_MISMATCH',dict(document=doc))
        if target in suppressed:raise Boundary('NEEDS_INPUT_CLARIFICATION','CONCURRENT_CORRECTIONS_REQUIRE_ORDER',dict(document=doc))
        suppressed.add(target);doc['nodes'][target]['disposition']='SUPERSEDED'
    selected=[p for p in all_props if doc['nodes'][p['source_node']]['disposition']=='OPERATIVE' and p['source_node'] not in suppressed]
    candidates=[c for c in all_candidates if doc['nodes'][c['source_node']]['disposition']=='OPERATIVE']
    frame,epistemics=lower(schema,selected,candidates)
    proposal=dict(route='DOCUMENT_SOURCE_STATE_V05',propositions=selected,candidates=candidates,clauses=clauses,discourse=ctx.export())
    doc['claims']=all_props;doc['operative_claims']=[dict(source=p['source_node'],key=list(source_key(p)),value=p['value'],scope=p['scope']) for p in selected]
    scopes={}
    for p in all_props:scopes.setdefault(p['source_node'],set()).add(p['scope'])
    for c in all_candidates:scopes.setdefault(c['source_node'],set()).add('OFFERED_ACTION')
    for node in doc['nodes']:
        node['semantic_scopes']=sorted(scopes.get(node['id'],()))
    return frame,epistemics,proposal,doc

def validate_document_support(envelope,frame,epistemics,proposal,document):
    """Replay the source graph and lowering. Shared rules, not an entailment oracle."""
    for node in document['nodes']:
        for field in ('source_span','content_span'):
            s=node[field]
            if type(s['start']) is not int or type(s['end']) is not int or not 0<=s['start']<=s['end']<=len(envelope['text']) or envelope['text'][s['start']:s['end']]!=s['quote']:
                raise Boundary('UNSUPPORTED_INPUT','DOCUMENT_SOURCE_SPAN_MISMATCH')
    if document_pass(envelope)!=(frame,epistemics,proposal,document):
        raise Boundary('UNSUPPORTED_INPUT','DOCUMENT_SOURCE_SELECTION_MISMATCH')
