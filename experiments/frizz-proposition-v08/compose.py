"""Local composition, source status supplied; never infer discarded world slots."""
import re
from acquire import extract,key,FIELDS,scope
from bridge import old,Boundary,OLD

def pieces(row):
    text=row['text'];out=[];start=0
    # Quote-aware sentence boundaries come from the Rust scanner.
    ranges=row.get('scan',{}).get('parts') or [(0,len(text.encode()))]
    raw=text.encode()
    for a,z in ranges:
        sentence=raw[a:z].decode().strip()
        if not sentence:continue
        for part in re.split(r'\s+and\s+',sentence,flags=re.I):
            part=part.strip(' .;\n')
            if not part:continue
            # Only explicit shared copular subject inheritance, not an entity guess.
            if out and re.fullmatch(r'(?:not )?(?:authenticated|eligible|verified|authorized to move)',part,re.I):
                m=re.match(r'^(.+?) is ',out[-1],re.I)
                if m:part=m[1]+' is '+part
            out.append(part)
    return out

def composed(row,provider):
    if row['source_status']=='offered-actions':return menu(row)
    if row.get('scan',{}).get('issues'):return dict(status='UNSUPPORTED_INPUT',propositions=[],issues=['SOURCE_ENCODING_OR_QUOTATION'],candidates=[])
    parts=pieces(row);got=[];attempts=[]
    for part in parts:
        child=dict(row,text=part,source_span=dict(row['source_span'],quote=part));child.pop('scan',None)
        r=extract(child,provider);attempts.append(dict(text=part,**r));got.extend(r['propositions'])
    failed=[r for r in attempts if r['status']!='EXTRACTED']
    if failed:return dict(status='UNSUPPORTED_INPUT' if len(parts)>1 else failed[0]['status'],propositions=[],partial_propositions=got,issues=['UNSUPPORTED_CONSTITUENT'],constituents=attempts,candidates=[])
    seen={}
    for p in got:
        if p['scope'] not in ('OBSERVATION','GOAL'):continue
        identity=(p['scope'],p['predicate'],p['subject'],p['object'] if p['predicate']!='AT' else None)
        if identity in seen and seen[identity]!=p['value']:return dict(status='CONTRADICTORY_INPUT',propositions=[],issues=['CONFLICTING_LITERAL_OR_KNOWLEDGE'],constituents=attempts,candidates=[])
        seen[identity]=p['value']
    return dict(status='EXTRACTED',propositions=got,issues=[],constituents=attempts,candidates=[])

def menu(row):
    schema=row['schema'];text=row['text'];matches=[]
    for c in schema['candidates']:
        for m in re.finditer(r'(?<!\w)'+re.escape(c['label'])+r'(?!\w)',text,re.I):matches.append((m.start(),m.end(),c))
    matches.sort(key=lambda m:m[0]);residual=text
    for a,z,c in reversed(matches):residual=residual[:a]+residual[z:]
    # Labels are exact public identities. Framing may only delimit this list.
    intro=residual.strip(' .:,;\n\t')
    if intro:
        from bridge import call
        scores=call('nli','model').choose(intro,['The following is the list of action choices offered for this decision.','The text changes an action argument or imposes another condition.'])
        if scores[0][1]<.90 or scores[1][1]>.20:return dict(status='UNSUPPORTED_INPUT',propositions=[],candidates=[],issues=['UNACCOUNTED_MENU_LANGUAGE'])
    if not matches or len({m[2]['id'] for m in matches})!=len(matches):return dict(status='UNSUPPORTED_INPUT',propositions=[],candidates=[],issues=['MISSING_OR_DUPLICATE_CANDIDATE'])
    return dict(status='EXTRACTED',propositions=[],candidates=[dict(candidate_id=c['id'],type=c['type'],roles=c['roles'],source_span=row['source_span']) for a,z,c in matches],issues=[])

def frame(row,provider,scans):
    schema=old('schema','validate',row['schema']);props=[];candidates=[];outputs=[]
    if row['unsupported_source_selection']:return dict(status='UNSUPPORTED_INPUT',typed_frame=None,issues=['SOURCE_SELECTION_NOT_DEFINED'],blocks=[])
    for i,b in enumerate(row['blocks']):
        inp=dict(id=row['id']+':block:'+str(i),schema=schema,**b)
        inp['scan']=scans[inp['id']];r=composed(inp,provider);outputs.append(r)
        props.extend(r.get('propositions',[]));candidates.extend(r.get('candidates',[]))
    if any(r['status']!='EXTRACTED' for r in outputs):return dict(status='UNSUPPORTED_INPUT',typed_frame=None,issues=['INCOMPLETE_SELECTED_BLOCK'],blocks=outputs)
    # BANK slots are primary-agent/single-resource slots, not arbitrary actor slots.
    for p in props:
        if p['scope'] in ('OBSERVATION','GOAL') and ((p['predicate'] in ('AT','HAS_KEY','MOVEMENT_AUTHORIZED','AUTHENTICATED','ELIGIBLE','CONSENT','REFUNDED','VERIFIED') and p['subject']!=schema['primary_agent']) or (p['predicate']=='HELD' and p['object']!=schema['primary_agent'])):
            return dict(status='UNSUPPORTED_INPUT',typed_frame=None,issues=['NONPRIMARY_BINDING_NOT_REPRESENTABLE'],blocks=outputs)
    try:
        f,ep=old('propositions','lower',schema,props,candidates)
        return dict(status='INTERPRETATION_VALID',typed_frame=f,epistemics=ep,issues=[],blocks=outputs)
    except Boundary as e:return dict(status=e.status,typed_frame=None,issues=[e.reason],blocks=outputs)
