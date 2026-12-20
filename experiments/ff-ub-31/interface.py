"""Observable one-hop retrieval and matched unrelated-fact input ABI."""
import re
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after one additional transition?'

def retrieve(row,candidate,arm):
    edge=row['edges'][candidate]; destination=edge['destination']
    if arm=='LOOKAHEAD':
        selected=[e for e in row['edges'] if e['source']==destination]
        assert len(selected)==1
        return selected[0]
    assert arm=='CONTROL'
    excluded={row['current']}|{row['edges'][pid]['destination'] for pid in row['initial_candidate_ids']}
    pool=[e for e in row['edges'] if e['source'] not in excluded]
    # This pool and the initial edge are unchanged by swapping branch continuations.
    seed=stable([NAMESPACE,'unrelated',canonical_sha(dict(edge=edge,pool=pool))])
    return pool[seed%len(pool)]

def forms(row,candidate):
    # Same formats in both arms and both paired worlds; no continuation,goal,label or path in the seed.
    value=stable([NAMESPACE,'forms',canonical_sha(dict(names=row['names'],initial=row['edges'][:2],candidate=candidate))])
    return FORMS[value%3],FORMS[(value//3)%3]

def render(row,candidate,arm):
    language=frozen('language',UB26); edge=row['edges'][candidate]; continuation=retrieve(row,candidate,arm)
    candidate_form,continuation_form=forms(row,candidate)
    fact=language.render(edge['source'],edge['destination'],candidate_form)['fact']
    more=language.render(continuation['source'],continuation['destination'],continuation_form)['fact']
    assert language.parse(fact)==(edge['source'],edge['destination'])
    assert language.parse(more)==(continuation['source'],continuation['destination'])
    text='Premise: '+fact+'\nContinuation: '+more+'\nQuestion: '+QUESTION
    cstart=len('Premise: '); cend=cstart+len(fact)
    rstart=len('Premise: '+fact+'\nContinuation: '); rend=rstart+len(more)
    qstart=len('Premise: '+fact+'\nContinuation: '+more+'\nQuestion: ')
    return dict(text=text,candidate_fact=fact,continuation_fact=more,question=QUESTION,
        candidate_span=[cstart,cend],continuation_span=[rstart,rend],question_start=qstart,
        candidate_form=candidate_form,continuation_form=continuation_form)

def goal_mention(record):
    # Cheap finite-language control,not a trained reasoning module.
    return bool(re.search(r'\bEntity1\b',record['continuation_fact']))
