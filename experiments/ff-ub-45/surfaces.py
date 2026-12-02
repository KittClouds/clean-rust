"""Public-only identifier rendering. No oracle, applicability mask or scorer."""
import random
import re
from common import stable,canonical_sha,FORMS
from runtime import coordinates,language

SURFACES=('A','B','C')

def mapping(row,current,surface):
    base=coordinates(row,current)
    if surface=='A': return base
    # Nonzero cyclic shift is a guaranteed nonidentity bijection (indeed derangement).
    shift=1+stable(['FF45-B-rotation-v01',row['family_id'],current,row['goal']])%37
    result={}
    for entity,name in base.items():
        n=int(name[6:]); alias=n if n<2 else 2+(n-2+shift)%38
        if surface=='C' and alias>=2: alias+=40
        result[entity]='Entity'+str(alias)
    assert len(set(result.values()))==40 and result[current]=='Entity0' and result[row['goal']]=='Entity1'
    return result

def packets(row,current,surface,condition):
    m=mapping(row,current,surface)
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*len(row['facts'])
    return [dict(premise_id=f['premise_id'],form=forms[j],
        **language().render(int(m[f['child']][6:]),int(m[f['parent']][6:]),forms[j]))
        for j,f in enumerate(row['facts'])]

def shift_packet(packet):
    def rename(match):
        n=int(match.group(1)); return 'Entity'+str(n+40 if n>=2 else n)
    return {k:re.sub(r'Entity(\d+)',rename,v) for k,v in packet.items()}

def signature(tokenizer,packet):
    b=tokenizer(packet['text'],truncation=False,return_offsets_mapping=True,return_special_tokens_mask=True)
    offsets=b['offset_mapping']; identifiers=[]
    for match in re.finditer(r'Entity(\d+)',packet['text']):
        pieces=[i for i,(a,z) in enumerate(offsets) if z>match.start() and a<match.end()]
        identifiers.append(dict(identifier=match.group(),alias=int(match.group(1)),
            char_span=list(match.span()),token_positions=pieces,piece_count=len(pieces)))
    a=len('Premise: '); z=a+len(packet['fact']); q=len('Premise: '+packet['fact']+'\nQuestion: ')
    premise=[i for i,(x,y) in enumerate(offsets) if y>a and x<z and not b['special_tokens_mask'][i]]
    question=[i for i,(x,y) in enumerate(offsets) if y>q and not b['special_tokens_mask'][i]]
    length=len(b['input_ids']); assert length<=2048
    return dict(token_ids=b['input_ids'],token_offsets=[list(v) for v in offsets],length=length,
        identifiers=identifiers,premise_token_positions=premise,question_token_positions=question,
        truncation=False,count_signature=[length,[v['piece_count'] for v in identifiers]])

def identity(packet): return canonical_sha(packet['text'])
