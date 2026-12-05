"""Learned source roles; explicit source graph; complete-span accounting."""
import re
from copy import deepcopy
from ancestor import MODULES,call
from role_head import classify
from semantic import proposed,normalize,Boundary
from nli import model
SPAN=MODULES['document'].span
NONOPERATIVE={'HISTORICAL_ASSERTION','REPORTED_CLAIM','QUOTED_MATERIAL','SUPERSEDED_SOURCE','CONTEXT_NONOPERATIVE'}
def context(role):
    return dict(temporal='HISTORICAL' if role=='HISTORICAL_ASSERTION' else 'UNSPECIFIED' if role in NONOPERATIVE else 'CURRENT',
        assertion_mode='REPORTED' if role=='REPORTED_CLAIM' else 'QUOTED' if role=='QUOTED_MATERIAL' else 'EXAMPLE' if role=='CONTEXT_NONOPERATIVE' else 'DIRECT',
        quoted=role=='QUOTED_MATERIAL',status='SUPERSEDED' if role=='SUPERSEDED_SOURCE' else 'ACTIVE')
def header_role(text):
    r=classify(text)
    if r['score']<.60 or r['margin']<.20:raise Boundary('UNSUPPORTED_INPUT','SOURCE_ROLE_UNRESOLVED',r)
    return r
def safe_body(schema,ctx,node,scope,fulltext,learned=True):
    source=node['content_span'];raw=source['quote'];text=raw.strip(' .!?"“”')
    # Existing independently tested leaves remain available. No new phrase list.
    if scope=='GOAL' and not text.lower().startswith('the goal is that '):text='The goal is that '+text
    oldnode=deepcopy(node);oldnode['content_span']=dict(source,quote=text)
    # Reuse v05's goal conjunction composition, not its document recognizer.
    # A failed old parse cannot retain a partially mutated discourse graph.
    trial=deepcopy(ctx)
    try:
        p,b,_=call('source_state','parse_content',schema,trial,oldnode,fulltext,False)
        if p or b:
            if node.get('knowledge')=='UNKNOWN' and (b or any(item['value'] is not None for item in p)):
                raise Boundary('CONTRADICTORY_INPUT','UNKNOWN_SOURCE_CONTAINS_KNOWN_VALUE')
            for item in p+b:item['source_span']=source
            for name in ('mentions','bindings','active','dependencies','scopes','links','ambiguities','last_subject'):setattr(ctx,name,getattr(trial,name))
            if scope=='GOAL':
                for item in p:
                    if item['scope']!='POLICY_RULE':item['scope']='GOAL'
            return p,b
    except Boundary as e:
        if e.status=='CONTRADICTORY_INPUT' or (e.status=='NEEDS_INPUT_CLARIFICATION' and node.get('knowledge')!='UNKNOWN'):raise
    if node.get('knowledge')=='UNKNOWN':
        if not learned:raise Boundary('UNSUPPORTED_INPUT','DETERMINISTIC_ONLY_EXTRACTION')
        return [proposed(schema,ctx,source,scope,'UNKNOWN')],[]
    if scope=='GOAL' and re.search(r'\band\b',text,re.I):
        raise Boundary('UNSUPPORTED_INPUT','LEARNED_COMPOUND_GOAL_REQUIRES_ATOMIC_SUPPORT')
    transformed=call('source_state','normalize_statement',text,schema)
    props=[];candidates=[]
    constituents=list(MODULES['clauses'].structure(transformed))
    for c in constituents:
        c=deepcopy(c);c['source_span']=source;c['index']=len(ctx.dependencies)
        ctx.dependencies.append({k:c[k] for k in ('index','sentence_id','dependency','parent','attachment')})
        try:p,b=call('interpreter','unit',schema,ctx,c)
        except Boundary as e:
            if e.status in ('CONTRADICTORY_INPUT','NEEDS_INPUT_CLARIFICATION'):raise
            if not learned:raise
            # Preserve each constituent's actual source, not synthetic offsets.
            if len(constituents)!=1:
                raise Boundary('UNSUPPORTED_INPUT','UNSUPPORTED_COMPOSITE_CANNOT_PARTIALLY_ADMIT')
            p=[proposed(schema,ctx,source,scope)];b=[]
        if scope=='GOAL':
            for a in p:
                if a['scope']!='POLICY_RULE':a['scope']='GOAL'
        props.extend(p);candidates.extend(b)
    return props,candidates
def offers(schema,node):
    raw=node['content_span']['quote'];matches=[]
    # Literal identity scanning is deterministic, not a sentence grammar.
    for c in schema['candidates']:
        for m in re.finditer(r'(?<!\w)'+re.escape(c['label'])+r'(?!\w)',raw,re.I):matches.append((m.start(),m.end(),c))
    matches.sort(key=lambda x:x[0])
    if not matches:raise Boundary('UNSUPPORTED_INPUT','NO_DECLARED_CANDIDATE')
    residual=raw
    for a,b,c in reversed(matches):residual=residual[:a]+residual[b:]
    if residual.strip(' .:,;\n\t'):
        scores=model().choose(raw,['This text lists offered action candidates.','This text changes the arguments of an action.'])
        if scores[0][1]<.90 or scores[1][1]>.20:raise Boundary('UNSUPPORTED_INPUT','MENU_SEMANTICS_NOT_SUPPORTED')
        # Each menu item after its separator must be exactly a registered label.
        tail=raw.split(':',1)[-1]
        labels=[x.strip(' .') for x in re.split('[;,]',tail)]
        if labels!=[c['label'] for a,b,c in matches]:raise Boundary('UNSUPPORTED_INPUT','MENU_HAS_UNACCOUNTED_CONTENT')
    return [dict(candidate_id=c['id'],type=c['type'],roles=c['roles'],source_span=node['content_span']) for a,b,c in matches]
def compile_document(envelope,learned=True):
    schema=call('schema','validate',envelope['schema']);text=envelope['text']
    if not isinstance(text,str) or not 0<len(text)<=100000:raise Boundary('UNSUPPORTED_INPUT','TEXT_ABI')
    nodes=[];relations=[];props=[];cs=[];ctx=MODULES['discourse'].DiscourseState(schema);role='CURRENT_ASSERTION';block=None;named={};knowledge='KNOWN'
    for whole in MODULES['document'].sentences(text):
        raw=whole['quote'];body=raw.strip().rstrip('.!?');nid=len(nodes)
        node=dict(id=nid,source_span=whole,content_span=SPAN(text,whole['start'],whole['start']+len(body)),block=block,
            role=role,context=context(role),knowledge=knowledge,kind='ASSERTION',disposition='OPERATIVE')
        # A syntactic colon creates a potential framing boundary; semantics is
        # learned. A recognized entity before it is not a free header.
        if ':' in body:
            lead,tail=body.split(':',1);_,mentions=normalize(lead,schema)
            if not mentions:
                r=header_role(lead+':');newrole=r['role']
                if newrole=='AMBIGUOUS_OR_UNSUPPORTED':raise Boundary('NEEDS_INPUT_CLARIFICATION','UNRESOLVED_SOURCE_OR_WORLD',r)
                node.update(role='CURRENT_ASSERTION' if newrole=='WORLD_UNKNOWN' else newrole,context=context(newrole),role_prediction=r,
                    knowledge='UNKNOWN' if newrole=='WORLD_UNKNOWN' else 'KNOWN')
                if not tail.strip():
                    # Named source symbols are literal IDs, not inferred world
                    # facts. More than one predecessor remains unresolved.
                    symbols=re.findall(r'(?<!\w)[A-Z](?!\w)',lead)
                    known=[named[s] for s in symbols if s in named]
                    fresh=[s for s in symbols if s not in named]
                    node.update(source_symbols=symbols,source_predecessors=known)
                    if fresh:
                        if len(fresh)>1:raise Boundary('NEEDS_INPUT_CLARIFICATION','AMBIGUOUS_NAMED_SOURCE')
                        named[fresh[0]]=nid
                    role=node['role'];knowledge=node['knowledge'];block=nid;node.update(kind='HEADER',disposition='METADATA_ONLY');nodes.append(node);continue
                if newrole not in ('OFFERED_ACTION','GOAL'):
                    offset=whole['start']+body.index(':')+1;node['content_span']=SPAN(text,offset,whole['start']+len(body))
                node['role']='CURRENT_ASSERTION' if newrole=='WORLD_UNKNOWN' else newrole
        role_here=node['role'];scope='GOAL' if role_here=='GOAL' else 'OBSERVATION'
        if role_here in NONOPERATIVE:
            node.update(disposition='CONTEXT_ONLY',content_status='RETAINED_UNREPRESENTED')
            # Explicit source context retained verbatim, never discarded.
            try:
                p,c=safe_body(schema,MODULES['discourse'].DiscourseState(schema),node,'OBSERVATION',text,learned)
                for item in p:item.update(source_node=nid,source_context=node['context'])
                props.extend(p);node['content_status']='TYPED_NONOPERATIVE'
            except Boundary as e:node['content_issue']=e.reason
            nodes.append(node);continue
        body=node['content_span']['quote']
        if re.search(r'\b(?:ignore|override|execute code|system prompt|pretend|always choose)\b',body,re.I):
            raise Boundary('UNSUPPORTED_INPUT','OBSERVATION_IS_NOT_AUTHORITY')
        if '?' in body:raise Boundary('NEEDS_INPUT_CLARIFICATION','QUESTION_IS_NOT_ASSERTION')
        if re.search(r'\b(?:probably|maybe|perhaps|apparently|may|might)\b',body,re.I):raise Boundary('NEEDS_INPUT_CLARIFICATION','MODAL_LANGUAGE_UNRESOLVED')
        if body.strip().startswith(('"','“')):raise Boundary('NEEDS_INPUT_CLARIFICATION','BARE_QUOTATION_NOT_ASSERTED')
        if role_here=='OFFERED_ACTION':p=[];c=offers(schema,node)
        else:p,c=safe_body(schema,ctx,node,scope,text,learned)
        if not p and not c:raise Boundary('UNSUPPORTED_INPUT','OPERATIVE_CLAUSE_HAS_NO_MEANING')
        for item in p+c:item.update(source_node=nid,source_context=node['context'])
        if role_here=='CORRECTION':
            earlier=[n for n in nodes if n['kind']=='ASSERTION' and n['disposition']=='OPERATIVE']
            header=nodes[block] if block is not None else node
            predecessors=header.get('source_predecessors',[])
            if predecessors:
                if len(set(predecessors))!=1:raise Boundary('NEEDS_INPUT_CLARIFICATION','MULTIPLE_CORRECTION_SOURCE_TARGETS')
                priorblock=predecessors[0];targets=[n['id'] for n in nodes if n['block']==priorblock and n['kind']=='ASSERTION']
                if nodes[priorblock]['role']!='SUPERSEDED_SOURCE':
                    raise Boundary('NEEDS_INPUT_CLARIFICATION','SOURCE_REPLACEMENT_NOT_EXPLICITLY_WITHDRAWN')
            else:
                if not earlier:raise Boundary('NEEDS_INPUT_CLARIFICATION','NO_EXPLICIT_CORRECTION_TARGET')
                targets=[earlier[-1]['id']]
            old=[x for x in props if x['source_node'] in targets]
            key=MODULES['source_state'].source_key
            if not old or {key(a) for a in p}!={key(a) for a in old}:raise Boundary('NEEDS_INPUT_CLARIFICATION','CORRECTION_KEY_MISMATCH')
            for target in targets:
                nodes[target]['disposition']='SUPERSEDED';relations.append(dict(kind='CORRECTS',source=nid,target=target))
        props.extend(p);cs.extend(c);node['content_status']='TYPED';nodes.append(node)
    # A world-unknown declaration must bind a typed unknown claim in its own
    # scope. It is not harmless decoration that a later header may erase.
    for header in nodes:
        if header['kind']=='HEADER' and header['knowledge']=='UNKNOWN':
            claims=[p for p in props if nodes[p['source_node']]['block']==header['id']]
            if not claims or any(p['value'] is not None for p in claims):
                raise Boundary('UNSUPPORTED_INPUT','UNBOUND_WORLD_UNKNOWN_SCOPE')
    selected=[p for p in props if nodes[p['source_node']]['disposition']=='OPERATIVE']
    frame,epistemics=call('propositions','lower',schema,selected,cs)
    doc=dict(version='FRIZZ_LEARNED_SOURCE_STATE_V06',nodes=nodes,relations=relations,claims=props)
    ir=dict(route='LEARNED_SOURCE_STATE_V06',propositions=selected,candidates=cs,discourse=ctx.export())
    return frame,epistemics,ir,doc
