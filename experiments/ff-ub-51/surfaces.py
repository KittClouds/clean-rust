"""Controlled local packet and paired-role renderers; no neural applicability masks."""
import re
from functools import lru_cache
from common import *
from runtime import coordinates,language

def packet(c,n,form,direction,q=None):
    child,parent=(c,n) if direction=='OUT' else (n,c)
    p=language().render(child,parent,form);q=c if q is None else q
    p['question']=f'Which premise gives the immediate container of Entity{q}? The goal is Entity1.'
    p['text']='Premise: '+p['fact']+'\nQuestion: '+p['question'];return p

def signature(tokenizer,p):
    b=tokenizer(p['text'],truncation=False,return_offsets_mapping=True);pieces=[]
    for m in re.finditer(r'Entity\d+',p['text']):
        positions=[i for i,(a,z) in enumerate(b['offset_mapping']) if z>m.start() and a<m.end()]
        pieces.append(dict(identifier=m.group(),char_span=list(m.span()),positions=positions))
    assert len(b['input_ids'])<=2048
    return dict(token_ids=b['input_ids'],offsets=[list(o) for o in b['offset_mapping']],length=len(b['input_ids']),
        identifiers=pieces,signature=[len(b['input_ids']),[len(p['positions']) for p in pieces]],truncation=False)

@lru_cache(maxsize=1)
def aliases():return read(OUT/'ALIAS-SELECTION.json')

def pairs(selection=None):
    s=aliases() if selection is None else selection
    return [(c,n) for c in s['currents'] for n in s['neighbors']]

def key(c,n):return 'C'+str(c)+'_N'+str(n)

def mapping(row,current,surface,selection=None):
    if surface=='LEGACY':return coordinates(row,current)
    s=aliases() if selection is None else selection;c,n=map(int,re.findall(r'\d+',surface))
    # Both public query participants are enumerated. Remaining aliases never depend on correctness.
    partner=row['paired_entity'] if current!=row['paired_entity'] else row['start']
    assert current!=row['goal'] and partner not in (current,row['goal'])
    other=[v for v in range(40) if v not in (current,partner,row['goal'])]
    rotation=stable([NAMESPACE,'background',row['family_id']])%37
    reserved=s['background_aliases'];names=reserved[rotation:]+reserved[:rotation]
    result={current:'Entity'+str(c),partner:'Entity'+str(n),row['goal']:'Entity1'}
    result.update({entity:'Entity'+str(alias) for entity,alias in zip(other,names)})
    assert len(result)==len(set(result.values()))==40
    return result

def packets(row,current,surface,condition,selection=None):
    m=mapping(row,current,surface,selection);ca=int(m[current][6:])
    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*len(row['facts'])
    result=[]
    for f,form in zip(row['facts'],forms):
        p=language().render(int(m[f['child']][6:]),int(m[f['parent']][6:]),form)
        p['question']=f'Which premise gives the immediate container of Entity{ca}? The goal is Entity1.'
        p['text']='Premise: '+p['fact']+'\nQuestion: '+p['question'];result.append(dict(premise_id=f['premise_id'],form=form,**p))
    return result

def roundtrip(row,current,surface,selection):
    m=mapping(row,current,surface,selection);reverse={int(v[6:]):k for k,v in m.items()};checks=0
    for form in FORMS:
        for f,p in zip(row['facts'],packets(row,current,surface,form,selection)):
            a,b=map(int,re.findall(r'Entity(\d+)',p['fact']))
            if form=='contains':a,b=b,a
            assert (reverse[a],reverse[b])==(f['child'],f['parent']);checks+=1
    return checks
