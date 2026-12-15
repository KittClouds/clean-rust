"""Lossless structural segmentation followed by frozen learned proposals.

No predicate grammar, entity filter, or admission runs in this module. Every
raw segment, including rejected documents, retains offsets and role proposals.
"""
from bridge import call
def span(text,a,b):return dict(start=a,end=b,quote=text[a:b])
def segments(text):
    if not isinstance(text,str) or not 0<len(text)<=100000:raise ValueError('TEXT_ABI')
    out=[];a=0;quote=None;escaped=False
    for i,c in enumerate(text):
        if escaped:escaped=False;continue
        if c=='\\':escaped=True;continue
        if c in ('"','“','”'):
            if quote is None:quote='”' if c=='“' else c
            elif c==quote:quote=None
        decimal=c=='.' and i>0 and i+1<len(text) and text[i-1].isdigit() and text[i+1].isdigit()
        if quote is None and (c in '\n:' or c in '.!?' and not decimal):
            out.append(span(text,a,i+1));a=i+1
    if a<len(text):out.append(span(text,a,len(text)))
    assert ''.join(s['quote'] for s in out)==text
    return out,quote is not None
def trim(text,s):
    a,b=s['start'],s['end']
    while a<b and text[a].isspace():a+=1
    while a<b and text[b-1].isspace():b-=1
    return span(text,a,b)
def route(text,schema=None):
    raw,unclosed=segments(text);nodes=[]
    # Phase one completes on the ENTIRE document before downstream admission.
    for i,s in enumerate(raw):
        content=trim(text,s);q=content['quote']
        n=dict(id=i,source_span=s,content_span=content,role_proposals=[],disposition='UNRESOLVED',kind='RAW')
        if not q:n.update(kind='WHITESPACE',disposition='ACCOUNTED_SEPARATOR');nodes.append(n);continue
        try:
            if schema is not None:
                from route_head import predict
                n['role_proposals'].append(dict(span=content,**predict(q,schema)))
                if ':' in q:
                    lead,tail=q.split(':',1);end=content['start']+q.index(':')+1
                    n['role_proposals'].append(dict(span=span(text,content['start'],end),**predict(lead,schema)))
                    n['prefix_body']=span(text,end,content['end'])
                nodes.append(n);continue
            r=call('role_head','classify',q.rstrip(':'));n['role_proposals'].append(dict(span=content,**r))
            hypotheses=['This text is a heading introducing the following statements.',
                        'This text asserts a fact about an entity.',
                        'This text describes a required outcome.',
                        'This text lists available action choices.']
            scores=call('nli','model').choose(q,hypotheses)
            n['structural_proposal']=dict(zip(('heading','fact','goal','menu'),(v[1] for v in scores)))
            # A colon is merely an extra segmentation proposal, never admission.
            if ':' in q:
                lead,tail=q.split(':',1);end=content['start']+q.index(':')+1
                p=call('role_head','classify',lead)
                n['role_proposals'].append(dict(span=span(text,content['start'],end),**p))
                n['prefix_body']=span(text,end,content['end'])
        except ValueError as e:n['proposal_issue']=str(e)
        nodes.append(n)
    # A structural separator proposes a boundary; it is NOT a compulsory
    # semantic boundary. Offer a composite to learning before leaf extraction.
    if schema is not None:
        from route_head import predict
        for i,n in enumerate(nodes[:-1]):
            if not n['content_span']['quote'].endswith(':'):continue
            nxt=nodes[i+1]
            if '\n' in n['source_span']['quote'] or nxt['kind']=='WHITESPACE' or '\n' in nxt['source_span']['quote'][:1]:continue
            prefix=n['role_proposals'][-1] if n['role_proposals'] else {}
            if prefix.get('label','').startswith('HEADER_') and prefix.get('score',0)>=.70 and prefix.get('margin',0)>=.25:continue
            if prefix.get('label')!='BODY' or prefix.get('score',0)<.70 or prefix.get('margin',0)<.25:continue
            whole=span(text,n['content_span']['start'],nxt['content_span']['end']);p=predict(whole['quote'],schema)
            n['composite_proposal']=dict(span=whole,**p)
            if p['label']=='BODY' and p['score']>=.70 and p['margin']>=.25:
                n['content_span']=whole;n['role_proposals'].append(dict(span=whole,**p));n.pop('prefix_body',None)
                nxt.update(kind='CONTINUATION',disposition='ACCOUNTED_IN_COMPOSITE',absorbed_by=n['id'])
    # Scope is carried through a document graph, not guessed per line alone.
    role='CURRENT_ASSERTION';block=None;knowledge='KNOWN'
    for n in nodes:
        if n['kind'] in ('WHITESPACE','CONTINUATION'):continue
        ps=n['role_proposals']
        if not ps:continue
        r=ps[-1] if 'prefix_body' in n else ps[0]
        if 'label' in r:
            # The proposed source graph supplies context to the frozen model.
            # A contextual BODY proposal can attach an uncertain fragment to
            # an established block; it cannot fabricate a new header/role.
            if block is not None and (r['score']<.70 or r['margin']<.25):
                header=nodes[block];ctx=header['content_span']['quote'].rstrip(' :')+'\n'+n['content_span']['quote']
                try:
                    contextual=predict(ctx,schema);n['contextual_proposal']=dict(**contextual,source_block=block,
                        context_spans=[header['content_span'],n['content_span']])
                    if (r['score']<.70 or r['margin']<.25) and contextual['label']=='BODY' and contextual['score']>=.90 and contextual['margin']>=.35:
                        r=contextual
                except ValueError as e:n['contextual_issue']=str(e)
            if r['score']<.70 or r['margin']<.25:continue
            heading=r['label'].startswith('HEADER_')
            if heading:
                role=r['label'][7:];knowledge='UNKNOWN' if role=='WORLD_UNKNOWN' else 'KNOWN'
                block=n['id'];n.update(kind='HEADER',role=role,block=block,knowledge=knowledge,disposition='METADATA_ONLY')
                if 'prefix_body' in n and n['prefix_body']['quote'].strip():n.update(kind='ASSERTION',content_span=trim(text,n['prefix_body']),disposition='OPERATIVE')
            else:n.update(kind='ASSERTION',role=role,block=block,knowledge=knowledge,disposition='OPERATIVE')
            n['scope_context']=dict(previous_span=n['id']-1 if n['id'] else None,next_span=n['id']+1 if n['id']+1<len(nodes) else None,source_block=block)
            continue
        s=n.get('structural_proposal',{})
        # Learned framing confidence, NOT absence of entity names, chooses a header.
        heading='prefix_body' in n and r['score']>=.60 and r['margin']>=.20 or (
            s.get('heading',0)>=.70 and s.get('fact',0)<.50 and r['score']>=.60 and r['margin']>=.20)
        if heading:
            role=r['role'];knowledge='UNKNOWN' if role=='WORLD_UNKNOWN' else 'KNOWN'
            if role=='WORLD_UNKNOWN':role='CURRENT_ASSERTION'
            block=n['id'];n.update(kind='HEADER',role=role,block=block,knowledge=knowledge,disposition='METADATA_ONLY')
            if 'prefix_body' in n and n['prefix_body']['quote'].strip():
                n.update(kind='ASSERTION',content_span=trim(text,n['prefix_body']),disposition='OPERATIVE')
        else:n.update(kind='ASSERTION',role=role,block=block,knowledge=knowledge,disposition='OPERATIVE')
        n['scope_context']=dict(previous_span=n['id']-1 if n['id'] else None,next_span=n['id']+1 if n['id']+1<len(nodes) else None,source_block=block)
    return dict(version='FRIZZ_RAW_ROUTING_V07',offset_unit='unicode-codepoint',nodes=nodes,
        accounting=dict(characters=len(text),covered=sum(n['source_span']['end']-n['source_span']['start'] for n in nodes),complete=True),
        unterminated_quote=unclosed,learned_proposals_before_grammar=True,backbone_updates=False)
