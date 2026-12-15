"""Literal controlled packets and tokenizer audit; Goal is an independent question field."""
import re
from functools import lru_cache
from common import *
@lru_cache(maxsize=1)
def language():return frozen('language',UB26)
def packet(a,b,form,direction,q,goal):
    child,parent=(a,b) if direction=='OUT' else (b,a)
    fact=language().render(child,parent,form)['fact']
    question=f'Which premise gives the immediate container of Entity{q}? The goal is Entity{goal}.'
    return dict(fact=fact,question=question,text='Premise: '+fact+'\nQuestion: '+question)
def signature(tokenizer,p):
    b=tokenizer(p['text'],truncation=False,return_offsets_mapping=True);pieces=[]
    for m in re.finditer(r'Entity\d+',p['text']):
        positions=[i for i,(a,z) in enumerate(b['offset_mapping']) if z>m.start() and a<m.end()]
        pieces.append(dict(identifier=m.group(),char_span=list(m.span()),positions=positions))
    assert len(b['input_ids'])<=2048
    return dict(token_ids=b['input_ids'],offsets=[list(o) for o in b['offset_mapping']],length=len(b['input_ids']),
        identifiers=pieces,signature=[len(b['input_ids']),[len(p['positions']) for p in pieces]],truncation=False)
