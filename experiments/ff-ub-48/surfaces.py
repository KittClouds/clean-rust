"""Input-only moving Current and off-current Entity0 binding challenge."""
import re
from common import *
from runtime import coordinates,language

def decoy(row,current):
    return next(f['child'] for f in row['facts']
                if f['child'] not in (current,row['goal']) and f['parent'] not in (current,row['goal']))

def mapping(row,current,anchor):
    base={k:int(v[6:]) for k,v in coordinates(row,current).items()}
    if anchor==0:return {k:'Entity'+str(v) for k,v in base.items()}
    # Assign 0 to a visible noncurrent subject, not to the queried source.
    d=decoy(row,current); old=base[d]
    result=dict(base);result[current]=anchor;result[d]=0
    collision=next((k for k,v in base.items() if v==anchor and k not in (current,d)),None)
    if collision is not None:result[collision]=old
    assert len(set(result.values()))==40 and result[row['goal']]==1
    return {k:'Entity'+str(v) for k,v in result.items()}

def packets(row,current,anchor,condition):
    m=mapping(row,current,anchor)
    question=f'Which premise gives the immediate container of Entity{anchor}? The goal is Entity1.'
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*len(row['facts'])
    result=[]
    for j,f in enumerate(row['facts']):
        r=language().render(int(m[f['child']][6:]),int(m[f['parent']][6:]),forms[j])
        r['question']=question;r['text']='Premise: '+r['fact']+'\nQuestion: '+question
        result.append(dict(premise_id=f['premise_id'],form=forms[j],**r))
    return result

def signature(tokenizer,p):
    b=tokenizer(p['text'],truncation=False,return_offsets_mapping=True)
    pieces=[]
    for match in re.finditer(r'Entity\d+',p['text']):
        pieces.append(dict(name=match.group(),span=list(match.span()),positions=[i for i,(a,z) in enumerate(b['offset_mapping']) if z>match.start() and a<match.end()]))
    return dict(token_ids=b['input_ids'],offsets=[list(o) for o in b['offset_mapping']],length=len(b['input_ids']),
                identifiers=pieces,signature=[len(b['input_ids']),[len(x['positions']) for x in pieces]],truncation=False)

def roundtrip(row,current,anchor):
    m=mapping(row,current,anchor);reverse={int(v[6:]):k for k,v in m.items()};checks=0
    for form in FORMS:
        for f,p in zip(row['facts'],packets(row,current,anchor,form)):
            numbers=list(map(int,re.findall(r'Entity(\d+)',p['fact'])))
            if form=='contains':numbers.reverse()
            assert tuple(reverse[n] for n in numbers)==(f['child'],f['parent'])
            assert list(map(int,re.findall(r'Entity(\d+)',p['question'])))==[anchor,1]
            checks+=1
    if anchor!=0:
        d=decoy(row,current);assert m[d]=='Entity0' and d!=current
    return checks
