"""Source accounting is independent of operational representability."""
import unicodedata

REASONS=('NOT_ACQUIRED','UNRESOLVED_REFERENCE','UNRESOLVED_RELATION',
         'AMBIGUOUS_MEANING','UNSUPPORTED_NESTED_SOURCE','INCOMPLETE_ASSERTION')

def significant(c):
    return not c.isspace() and unicodedata.category(c)[0] not in ('P','Z')

def build(row,claims,unresolved=None):
    base=row.get('source_span',[0,len(row['text'])])[0]
    records=[];covered=bytearray(len(row['text']))
    def mark(span):
        a,z=span
        if not base<=a<z<=base+len(covered):raise ValueError('CONSTITUENT_EXTENT')
        covered[a-base:z-base]=b'\x01'*(z-a)
    for c in claims:
        for span in c['evidence_intervals']:
            mark(span);records.append(dict(span=list(span),claim_ids=[c['id']],status='ACCOUNTED',reason=None))
    for u in unresolved or []:
        if set(u)!={'span','reason'} or u['reason'] not in REASONS:raise ValueError('UNRESOLVED_FIELDS_OR_REASON')
        mark(u['span']);records.append(dict(span=list(u['span']),claim_ids=[],status='UNRESOLVED',reason=u['reason']))
    # Account for gaps rather than dropping unknown input. This does NOT decide
    # whether a gap is framing or a factual clause; that is an acquisition job.
    i=0
    while i<len(covered):
        if covered[i]:i+=1;continue
        start=i
        while i<len(covered) and not covered[i]:i+=1
        gap=row['text'][start:i]
        if any(map(significant,gap)):
            records.append(dict(span=[base+start,base+i],claim_ids=[],status='UNRESOLVED',reason='NOT_ACQUIRED'))
    return [dict(id=f'constituent:{i}',**r) for i,r in enumerate(records)]

def validate(row,claims,records,require):
    base,end=row.get('source_span',[0,len(row['text'])]);covered=bytearray(end-base)
    claimids={c['id'] for c in claims};seen=set();accounted=set()
    for r in records:
        require(set(r)=={'id','span','claim_ids','status','reason'},'CONSTITUENT_FIELDS')
        require(r['id'] not in seen,'DUPLICATE_CONSTITUENT');seen.add(r['id'])
        a,z=r['span'];require(type(a) is int and type(z) is int and base<=a<z<=end,'CONSTITUENT_EXTENT')
        require(len(set(r['claim_ids']))==len(r['claim_ids']) and set(r['claim_ids'])<=claimids,'CONSTITUENT_CLAIM_REFERENCE')
        if r['status']=='ACCOUNTED':
            require(r['claim_ids'] and r['reason'] is None,'ACCOUNTED_WITHOUT_CLAIM')
            for cid in r['claim_ids']:
                c=next(c for c in claims if c['id']==cid)
                require(any(a<=x<y<=z for x,y in c['evidence_intervals']),'CONSTITUENT_WITHOUT_EVIDENCE')
            accounted.update(r['claim_ids'])
        else:
            require(r['status']=='UNRESOLVED' and not r['claim_ids'] and r['reason'] in REASONS,'UNRESOLVED_CONSTITUENT')
        covered[a-base:z-base]=b'\x01'*(z-a)
    require(accounted==claimids,'UNACCOUNTED_CLAIM')
    require(all(covered[i] or not significant(c) for i,c in enumerate(row['text'])),'SILENT_SOURCE_OMISSION')
