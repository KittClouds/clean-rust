"""Label-blind incidence and question contrast; no relation-direction parser."""
import re

ENTITY=re.compile(r'\bEntity[0-9]+\b')
QUESTION=re.compile(r'Which premise gives the immediate container of (Entity[0-9]+)\? The goal is (Entity[0-9]+)\.')

def alternate(packet):
    match=QUESTION.fullmatch(packet['question'])
    assert match is not None,'QUESTION_ABI'
    current,goal=match.groups()
    names=ENTITY.findall(packet['fact'])
    assert len(names)==2 and len(set(names))==2,'TWO_DISTINCT_ENTITY_ABI'
    if current not in names:return None
    other=names[1] if names[0]==current else names[0]
    question=f'Which premise gives the immediate container of {other}? The goal is {goal}.'
    return dict(fact=packet['fact'],question=question,text='Premise: '+packet['fact']+'\nQuestion: '+question)

def choose(values):
    """None means incidence-ineligible. STOP wins zero ties; lower ID wins positive ties."""
    choice=len(values);best=0.0
    for i,value in enumerate(values):
        if value is not None and value>best:choice,best=i,value
    return choice
