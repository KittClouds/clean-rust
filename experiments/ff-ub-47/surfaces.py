"""Public-only world renderers and score-only crossed packet renderers."""
import re
from functools import lru_cache
from common import stable,read,OUT,FORMS
from runtime import coordinates,language

SURFACES=('A','F','U','N')
CELLS=('Q0_P0','Q80_P80','Q0_P80','Q80_P0')

@lru_cache(maxsize=1)
def familiar_alias():return read(OUT/'FAMILIAR-ANCHOR-SELECTION.json')['selected_alias']

def first_nonquery(row,current):
    return next(entity for f in row['facts'] for entity in (f['child'],f['parent']) if entity not in (current,row['goal']))

def mapping(row,current,surface,familiar=None):
    base=coordinates(row,current)
    if surface=='LEGACY':return base
    f=familiar_alias() if familiar is None else familiar
    ca=f if surface=='F' else 80 if surface=='U' else 0
    shift=1+stable(['FF45-B-rotation-v01',row['family_id'],current,row['goal']])%37
    target=first_nonquery(row,current) if surface=='N' else None
    result={}
    for entity,name in base.items():
        n=int(name[6:]);alias=ca if n==0 else 1 if n==1 else 42+(n-2+shift)%38
        if entity==target:alias=82
        result[entity]='Entity'+str(alias)
    assert len(set(result.values()))==40
    return result

def renamed(text,permutation):
    return re.sub(r'Entity(\d+)',lambda m:'Entity'+str(permutation.get(int(m.group(1)),int(m.group(1)))),text)

def swap_packet(packet,a,b):
    return {k:renamed(v,{a:b,b:a}) for k,v in packet.items()}

def cross_packet(packet,q,p):
    fact=renamed(packet['fact'],{0:80,80:0}) if p==80 else packet['fact']
    question=renamed(packet['question'],{0:80,80:0}) if q==80 else packet['question']
    return dict(fact=fact,question=question,text='Premise: '+fact+'\nQuestion: '+question)

def packets(row,current,surface,condition,familiar=None):
    m=mapping(row,current,surface,familiar);ca=int(m[current][6:])
    question=f'Which premise gives the immediate container of Entity{ca}? The goal is Entity1.'
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*len(row['facts'])
    result=[]
    for j,f in enumerate(row['facts']):
        r=language().render(int(m[f['child']][6:]),int(m[f['parent']][6:]),forms[j]);r['question']=question
        r['text']='Premise: '+r['fact']+'\nQuestion: '+question
        result.append(dict(premise_id=f['premise_id'],form=forms[j],**r))
    return result

def signature(tokenizer,packet):
    b=tokenizer(packet['text'],truncation=False,return_offsets_mapping=True,return_special_tokens_mask=True)
    offsets=b['offset_mapping'];identifiers=[]
    for match in re.finditer(r'Entity(\d+)',packet['text']):
        pieces=[i for i,(a,z) in enumerate(offsets) if z>match.start() and a<match.end()]
        identifiers.append(dict(identifier=match.group(),alias=int(match.group(1)),char_span=list(match.span()),
            token_positions=pieces,piece_count=len(pieces)))
    a=len('Premise: ');z=a+len(packet['fact']);q=len('Premise: '+packet['fact']+'\nQuestion: ')
    premise=[i for i,(x,y) in enumerate(offsets) if y>a and x<z and not b['special_tokens_mask'][i]]
    question=[i for i,(x,y) in enumerate(offsets) if y>q and not b['special_tokens_mask'][i]]
    assert len(b['input_ids'])<=2048 and premise and question
    return dict(token_ids=b['input_ids'],token_offsets=[list(v) for v in offsets],length=len(b['input_ids']),
        identifiers=identifiers,premise_token_positions=premise,question_token_positions=question,
        truncation=False,count_signature=[len(b['input_ids']),[v['piece_count'] for v in identifiers]])

def select_familiar(tokenizer):
    templates=[language().render(a,b,form) for form in FORMS for a,b in ((0,42),(42,0),(43,44))]
    baseline=[signature(tokenizer,r) for r in templates];ranks=[]
    for alias in range(2,40):
        values=[signature(tokenizer,swap_packet(r,0,alias)) for r in templates]
        mismatches=sum(a['count_signature']!=b['count_signature'] for a,b in zip(baseline,values))
        length_difference=sum(abs(a['length']-b['length']) for a,b in zip(baseline,values))
        ranks.append(dict(alias=alias,signature_mismatches=mismatches,total_token_length_difference=length_difference))
    selected=min(ranks,key=lambda r:(r['signature_mismatches'],r['total_token_length_difference'],abs(r['alias']-17),r['alias']))
    return dict(selected_alias=selected['alias'],selected_criteria=selected,candidates=ranks,
        rule='Minimize9 template count-signature mismatches,then total length difference,then distance to17,then integer. Tokenizer only;no model scores.',
        templates=templates,model_contact=False)
