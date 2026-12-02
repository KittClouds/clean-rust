"""All-conjunct accounting with exact Unicode source provenance."""
import re
from ancestor import call,old,Boundary
from native import span
from review import extract,key

def _ranges(text):
    """Split only unquoted sentence/list separators and explicit conjunctions."""
    quote=None;start=0;i=0
    while i<len(text):
        c=text[i]
        if c=='“' and quote is None:quote='”'
        elif c=='”' and quote=='”':quote=None
        elif c=='"':quote=None if quote=='"' else '"' if quote is None else quote
        if quote is None:
            conjunction=re.match(r'\s+and\s+',text[i:],re.I)
            if c in '.;\n' or conjunction:
                yield start,i
                i+=len(conjunction[0]) if conjunction else 1;start=i;continue
        i+=1
    yield start,len(text)

def parts(row):
    text=row['text'];out=[];last_subject=None;previous_end=0
    goal=bool(re.match(r'^(?:the )?(?:goal|objective) is ',text.strip(),re.I))
    for start,end in _ranges(text):
        while start<end and text[start].isspace():start+=1
        while end>start and text[end-1].isspace():end-=1
        if start==end:continue
        if any(c in text[previous_end:start] for c in '.;\n'):last_subject=None
        previous_end=end
        original=text[start:end];value=original;inherited=None
        # Narrow, explicit same-subject copular conjunction; never cross a sentence.
        if last_subject and re.fullmatch(r'(?:not )?(?:authenticated|verified|eligible|refunded)',value,re.I):
            value=last_subject+' is '+value;inherited=last_subject
        m=re.match(r'^(.+?) is (?:not )?(?:authenticated|verified|eligible|refunded)$',value,re.I)
        if m:last_subject=m[1]
        else:last_subject=None
        child=dict(row,text=original,source_span=span(row,start,end));child.pop('scan',None)
        if inherited:
            # Synthetic subject expansion is explicit metadata, not changed evidence.
            child['interpretation_text']=value;child['inherited_subject']=inherited
        if goal and row['source_status'] in ('NEUTRAL_UNSPECIFIED','current','unknown','correction','adoption','goal'):child['source_status']='goal'
        out.append(child)
    return out

def menu(row):
    schema=row['schema'];text=row['text'];matches=[]
    for c in schema['candidates']:
        for m in re.finditer(r'(?<!\w)'+re.escape(c['label'])+r'(?!\w)',text,re.I):matches.append((m.start(),m.end(),c))
    matches.sort(key=lambda m:m[0]);residual=text
    for start,end,c in reversed(matches):residual=residual[:start]+residual[end:]
    # Only list delimiters plus one explicit list heading can be nonsemantic.
    residual=re.sub(r'^\s*(?:(?:the )?(?:offered|available|candidate) actions|candidates)(?: (?:are|offered))?\s*[:\-]?','',residual,flags=re.I)
    residual=re.sub(r'\band\b','',residual,flags=re.I)
    residual=re.sub(r'[\s,;:.\-•\[\]()]+','',residual)
    duplicate=len({c['id'] for a,b,c in matches})!=len(matches)
    if residual or not matches or duplicate:
        return dict(status='UNSUPPORTED_INPUT',propositions=[],candidates=[],issues=['UNACCOUNTED_OR_DUPLICATE_MENU_CONTENT'],trace=dict(residual=residual))
    return dict(status='EXTRACTED',propositions=[],issues=[],candidates=[dict(candidate_id=c['id'],type=c['type'],roles=c['roles'],source_span=span(row,a,b)) for a,b,c in matches],trace=dict(all_material_accounted=True))

def composed(row,provider):
    try:old('schema','validate',row['schema'])
    except (Boundary,ValueError,KeyError,TypeError) as e:return dict(status='UNSUPPORTED_INPUT',propositions=[],candidates=[],issues=['INVALID_PUBLIC_SCHEMA'],trace=dict(error=str(e)))
    if row.get('scan',{}).get('issues'):return dict(status='UNSUPPORTED_INPUT',propositions=[],candidates=[],issues=['SOURCE_ENCODING_OR_QUOTATION'],constituents=[])
    if row.get('kind')=='menu' or row['source_status']=='offered-actions':
        if provider in ('explicit','reviewed'):return menu(row)
        return call('compose','menu',row)
    if row.get('kind','atomic')=='atomic':return extract(row,provider)
    children=parts(row);attempts=[];props=[]
    for child in children:
        got=extract(child,provider)
        if child.get('interpretation_text'):
            for p in got['propositions']:p['binding_evidence']=dict(inherited_subject=child['inherited_subject'],parent_span=row['source_span'])
        attempts.append(dict(text=child['text'],source_span=child['source_span'],**got));props.extend(got['propositions'])
    failed=[a for a in attempts if a['status']!='EXTRACTED']
    if failed or not children:
        status='UNSUPPORTED_INPUT' if len(children)>1 else failed[0]['status'] if failed else 'UNSUPPORTED_INPUT'
        return dict(status=status,propositions=[],partial_propositions=props,candidates=[],issues=['UNSUPPORTED_CONSTITUENT'],constituents=attempts,all_material_accounted=False)
    seen={}
    for p in props:
        identity=(p['scope'],p['predicate'],p['subject'],None if p['predicate']=='AT' else p['object'])
        if identity in seen and seen[identity]!=p['value']:
            return dict(status='CONTRADICTORY_INPUT',propositions=[],candidates=[],issues=['CONFLICTING_LITERAL_OR_KNOWLEDGE'],constituents=attempts,all_material_accounted=True)
        seen[identity]=p['value']
    return dict(status='EXTRACTED',propositions=props,candidates=[],issues=[],constituents=attempts,all_material_accounted=True)
