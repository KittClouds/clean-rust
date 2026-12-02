"""Prospective family-disjoint two-edge packets; exact inherited retrieval/ABI."""
import random
from collections import Counter
import numpy as np
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after one additional transition?'

def generate():
    solve=frozen('graphs',UB32).solve
    worlds=[]; truth=[]; families=[]
    for split,count,pool in (('TRAIN',120,range(2,20)),('EVAL',60,range(26,40))):
        for index in range(count):
            seed=stable([NAMESPACE,split,index]); rng=random.Random(seed)
            nodes=list(pool); rng.shuffle(nodes); a,b,dead=nodes[:3]
            sources=nodes[3:11]; sinks=nodes[11:]
            nuisance=[(src,1 if j<2 else rng.choice(sinks)) for j,src in enumerate(sources)]
            family='UB33F:'+canonical_sha([seed,a,b,dead,nuisance])[:24]
            names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
            for winner in (0,1):
                edges=[(0,a),(0,b)]+([(a,1),(1,b)] if winner==0 else [(1,a),(b,1)])+nuisance
                row=dict(world_id=family+':'+str(winner),family_id=family,split=split,condition='INCIDENT',
                    current=0,goal=1,vertices=list(range(40)),names=names,initial_candidate_ids=[0,1],
                    edges=[dict(premise_id=j,source=x,destination=y) for j,(x,y) in enumerate(edges)])
                t=solve(row); assert t['correct_candidate']==winner
                worlds.append(row); truth.append(dict(**t,split=split,world_index=len(worlds)-1))
            families.append(dict(family_id=family,seed=seed,split=split))
    return worlds,truth,families

def forms(row,candidate,view):
    if view!='mixed': return tuple(view.split('__'))
    value=stable([NAMESPACE,'syntax',row['names'],row['edges'][:2],candidate])
    return FORMS[value%3],FORMS[(value//3)%3]

def catalog(worlds):
    language=frozen('language',UB26); retrieve=frozen('interface',UB32).retrieve
    texts=[]; lookup={}; ids={v:np.empty((len(worlds),2),np.int32) for v in VIEWS}; receipts=[]
    for i,row in enumerate(worlds):
        for v in VIEWS:
            for candidate in (0,1):
                edge=row['edges'][candidate]; continuation=retrieve(row,candidate); a,b=forms(row,candidate,v)
                fact=language.render(edge['source'],edge['destination'],a)['fact']
                more=language.render(continuation['source'],continuation['destination'],b)['fact']
                assert language.parse(fact)==(edge['source'],edge['destination'])
                assert language.parse(more)==(continuation['source'],continuation['destination'])
                text='Premise: '+fact+'\nContinuation: '+more+'\nQuestion: '+QUESTION
                start=len('Premise: '); mstart=len('Premise: '+fact+'\nContinuation: ')
                qstart=len('Premise: '+fact+'\nContinuation: '+more+'\nQuestion: ')
                record=dict(text=text,candidate_fact=fact,continuation_fact=more,question=QUESTION,
                    candidate_span=[start,start+len(fact)],continuation_span=[mstart,mstart+len(more)],
                    question_start=qstart,candidate_form=a,continuation_form=b)
                if text not in lookup: lookup[text]=len(texts); texts.append(record)
                ids[v][i,candidate]=lookup[text]
                receipts.append(dict(world_index=i,view=v,candidate_id=candidate,
                    retrieved_premise_id=continuation['premise_id']))
    return texts,ids,receipts

def audit(worlds,truth,families,texts,ids):
    import re
    assert len(worlds)==360 and len(families)==180
    assert QUESTION==frozen('interface',UB31).QUESTION
    parent=frozen('interface',UB32); language=frozen('language',UB26)
    oldseeds={r['seed'] for root in (UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32) for r in rows(root/'FAMILIES.jsonl')}
    assert not oldseeds&{r['seed'] for r in families}
    textsets={s:set() for s in ('TRAIN','EVAL')}; census=Counter(); labels={}; graphsets={'TRAIN':set(),'EVAL':set()}
    for i,row in enumerate(worlds):
        graphsets[row['split']].add(canonical_sha(row['edges']))
        for v in VIEWS:
            for c in (0,1):
                fid=int(ids[v][i,c]); r=texts[fid]; y=int(c==truth[i]['correct_candidate'])
                assert parent.direction_rule(r)==bool(y) and parent.goal_mention(r)
                assert labels.setdefault(fid,y)==y
                textsets[row['split']].add(r['text'])
                census[row['split'],v,y]+=1
                e=parent.retrieve(row,c); assert e==parent.retrieve({**row,'goal':39},c)
                assert e['premise_id'] not in (0,1)
        if i%2==0:
            other=worlds[i+1]; assert row['family_id']==other['family_id'] and row['split']==other['split']
            assert row['edges'][:2]==other['edges'][:2] and row['names']==other['names']
            assert [j for j in range(12) if row['edges'][j]!=other['edges'][j]]==[2,3]
            for v in VIEWS:
                for c in (0,1):
                    a=texts[int(ids[v][i,c])]; b=texts[int(ids[v][i+1,c])]
                    assert a['candidate_fact']==b['candidate_fact'] and a['text']!=b['text']
                    assert sorted(re.findall(r'\w+',a['text']))==sorted(re.findall(r'\w+',b['text']))
                    assert forms(row,c,v)==forms(other,c,v)
    assert not textsets['TRAIN']&textsets['EVAL'] and not graphsets['TRAIN']&graphsets['EVAL']
    assert all(census[s,v,0]==census[s,v,1] for s in ('TRAIN','EVAL') for v in VIEWS)
    old=list(rows(UB31/'TEXTS.jsonl')); prior=np.load(UB31/'FEATURE-IDS.npz')['LOOKAHEAD'][:400]
    oldtrain={old[int(j)]['text'] for j in prior.ravel()}
    assert not textsets['EVAL']&oldtrain
    return dict(status='PASS_BEFORE_FIT',families=dict(TRAIN=120,EVAL=60),worlds=dict(TRAIN=240,EVAL=120),
        unique_texts={s:len(x) for s,x in textsets.items()},unique_graphs={s:len(x) for s,x in graphsets.items()},
        TRAIN_EVAL_text_graph_family_seed_overlap=0,EVAL_production_TRAIN_text_overlap=0,
        coordinate_ranges=dict(TRAIN=[2,19],EVAL=[26,39]),query_coordinates=[0,1],
        packet_support={str(k):v for k,v in sorted(census.items())},conflicting_text_labels=0,
        pair_word_multisets_identical=True,paired_candidate_inputs_fixed=True,
        all_nine_forms_balanced=True,retrieval_goal_independent=True,protected_evaluation_opened=False)
