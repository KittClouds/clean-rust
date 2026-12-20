"""Incident retrieval does not filter edge direction or inspect reachability."""
import re
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after one additional transition?'

def retrieve(row,candidate):
    destination=row['edges'][candidate]['destination']
    available=[e for e in row['edges'] if e['premise_id'] not in row['initial_candidate_ids']]
    if row['condition']=='REFERENCE': selected=[e for e in available if e['source']==destination]
    else: selected=[e for e in available if destination in (e['source'],e['destination'])]
    assert len(selected)==1
    return selected[0]

def forms(row,candidate,view):
    if view!='mixed': assert view in FORMS; return view,view
    value=stable([NAMESPACE,'forms',canonical_sha(dict(names=row['names'],initial=row['edges'][:2],candidate=candidate))])
    return FORMS[value%3],FORMS[(value//3)%3]

def render(row,candidate,view):
    language=frozen('language',UB26); e=row['edges'][candidate]; c=retrieve(row,candidate)
    a,b=forms(row,candidate,view)
    fact=language.render(e['source'],e['destination'],a)['fact']
    more=language.render(c['source'],c['destination'],b)['fact']
    assert language.parse(fact)==(e['source'],e['destination'])
    assert language.parse(more)==(c['source'],c['destination'])
    text='Premise: '+fact+'\nContinuation: '+more+'\nQuestion: '+QUESTION
    start=len('Premise: '); end=start+len(fact)
    mstart=len('Premise: '+fact+'\nContinuation: '); mend=mstart+len(more)
    qstart=len('Premise: '+fact+'\nContinuation: '+more+'\nQuestion: ')
    return dict(text=text,candidate_fact=fact,continuation_fact=more,question=QUESTION,
        candidate_span=[start,end],continuation_span=[mstart,mend],question_start=qstart,
        candidate_form=a,continuation_form=b)

def goal_mention(record): return bool(re.search(r'\bEntity1\b',record['continuation_fact']))

def direction_rule(record):
    language=frozen('language',UB26)
    source,destination=language.parse(record['candidate_fact'])
    a,b=language.parse(record['continuation_fact'])
    return source==0 and a==destination and b==1

def bag(record): return sorted(re.findall(r'\w+',record['text']))
