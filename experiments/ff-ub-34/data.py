"""Matched outgoing/incident teaching families, public rendering and split audit."""
import random
import re
from collections import Counter
import numpy as np
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after one additional transition?'

def generate():
    solve=frozen('graphs',UB32).solve
    worlds=[]; truth=[]; families=[]
    for split,count,pool in (('TRAIN',200,range(2,20)),('EVAL',60,range(26,40))):
        for index in range(count):
            seed=stable([NAMESPACE,split,index]); rng=random.Random(seed)
            nodes=list(pool); rng.shuffle(nodes); a,b,dead=nodes[:3]
            sources=nodes[3:11]; sinks=nodes[11:]
            nuisance=[(src,1 if j<2 else rng.choice(sinks)) for j,src in enumerate(sources)]
            family='UB34F:'+canonical_sha([seed,a,b,dead,nuisance])[:24]
            names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
            for condition in CONDITIONS:
                for winner in (0,1):
                    if condition=='REFERENCE': continuation=[(a,1 if winner==0 else dead),(b,dead if winner==0 else 1)]
                    else: continuation=[(a,1),(1,b)] if winner==0 else [(1,a),(b,1)]
                    edges=[(0,a),(0,b)]+continuation+nuisance
                    row=dict(world_id=family+':'+condition+':'+str(winner),family_id=family,split=split,condition=condition,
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

def retrieve(row,candidate):
    # Identical incident retrieval in both arms. Reference graphs happen to have
    # outgoing continuations; no condition,goal,direction or target selects them.
    return frozen('interface',UB32).retrieve({**row,'condition':'INCIDENT'},candidate)

def catalog(worlds):
    language=frozen('language',UB26)
    texts=[]; lookup={}; ids={v:np.full((len(worlds),2),-1,np.int32) for v in VIEWS}; receipts=[]
    for i,row in enumerate(worlds):
        for v in VIEWS if row['split']=='EVAL' else ('mixed',):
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
    assert len(worlds)==1040 and len(families)==260
    assert QUESTION==frozen('interface',UB31).QUESTION
    oldseeds={r['seed'] for root in (UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33) for r in rows(root/'FAMILIES.jsonl')}
    assert not oldseeds&{r['seed'] for r in families}
    public=frozen('interface',UB32); language=frozen('language',UB26)
    textsets={s:set() for s in ('TRAIN','EVAL')}; graphsets={s:set() for s in ('TRAIN','EVAL')}; census=Counter(); labels={}
    for start in range(0,len(worlds),4):
        ref0,ref1,inc0,inc1=worlds[start:start+4]
        assert len({r['family_id'] for r in (ref0,ref1,inc0,inc1)})==1
        assert [truth[start+j]['correct_candidate'] for j in range(4)]==[0,1,0,1]
        for row in (ref1,inc0,inc1):
            assert row['edges'][:2]==ref0['edges'][:2] and row['names']==ref0['names']
            assert row['edges'][4:]==ref0['edges'][4:]
        for v in VIEWS if ref0['split']=='EVAL' else ('mixed',):
            for c in (0,1):
                assert len({forms(r,c,v) for r in (ref0,ref1,inc0,inc1)})==1
                a=texts[int(ids[v][start+2,c])]; b=texts[int(ids[v][start+3,c])]
                assert a['candidate_fact']==b['candidate_fact'] and a['text']!=b['text']
                assert sorted(re.findall(r'\w+',a['text']))==sorted(re.findall(r'\w+',b['text']))
            for j,row in enumerate((ref0,ref1,inc0,inc1)):
                flags=[]
                for c in (0,1):
                    fid=int(ids[v][start+j,c]); record=texts[fid]; y=int(c==truth[start+j]['correct_candidate'])
                    assert public.direction_rule(record)==bool(y)
                    assert labels.setdefault(fid,y)==y
                    textsets[row['split']].add(record['text'])
                    census[row['split'],row['condition'],record['candidate_form'],record['continuation_form'],y]+=1
                    flags.append(public.goal_mention(record))
                    e=retrieve(row,c); assert e==retrieve({**row,'goal':39,'condition':'IGNORED'},c)
                    assert e['premise_id'] not in (0,1)
                assert sum(flags)==(2 if row['condition']=='INCIDENT' else 1)
        for j,row in enumerate((ref0,ref1,inc0,inc1)):
            graphsets[row['split']].add(canonical_sha(row['edges']))
            for c in (0,1):
                e=retrieve(row,c)
                if truth[start+j]['correct_candidate']==c:
                    assert retrieve((ref0,ref1,inc0,inc1)[j%2],c)==e
    assert not textsets['TRAIN']&textsets['EVAL'] and not graphsets['TRAIN']&graphsets['EVAL']
    support={str((condition,a,b)):census['TRAIN',condition,a,b,1] for condition in CONDITIONS for a in FORMS for b in FORMS}
    assert min(support.values())>=10
    for condition in CONDITIONS:
        for a in FORMS:
            for b in FORMS: assert census['TRAIN',condition,a,b,0]==census['TRAIN',condition,a,b,1]
    prior={r['text'] for r in rows(UB33/'TEXTS.jsonl')}
    return dict(status='PASS_BEFORE_FIT',families=dict(TRAIN=200,EVAL=60),worlds_each_condition=dict(TRAIN=400,EVAL=120),
        unique_texts={s:len(x) for s,x in textsets.items()},unique_graphs={s:len(x) for s,x in graphsets.items()},
        TRAIN_EVAL_text_graph_family_seed_overlap=0,coordinate_ranges=dict(TRAIN=[2,19],EVAL=[26,39]),
        per_arm_TRAIN_role_form_support_per_label=support,all_nine_forms_present_balanced_labels=True,
        conflicting_text_labels=0,initial_edges_goals_names_nuisance_syntax_and_positive_packets_matched=True,
        incident_pair_word_multisets_identical=True,retrieval_identical_and_goal_independent=True,
        exact_text_matches_to_UB33={s:len(x&prior) for s,x in textsets.items()},
        scope='Fresh family/world identities;local contexts may recur in prior diagnostic EVAL caches;not new grammar or new fork motif',
        protected_evaluation_opened=False)

def schedule():
    return np.stack([np.random.default_rng(stable([NAMESPACE,'epoch',e])).permutation(200).astype(np.int32) for e in range(200)])
