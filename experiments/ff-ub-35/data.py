"""Exact sealed UB34 TRAIN;fresh matched EVAL;balanced per-family rotation."""
import random
import re
from collections import Counter
from functools import lru_cache
import numpy as np
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after one additional transition?'

def generate():
    worlds=[r for r in rows(UB34/'PUBLIC-GRAPHS.jsonl') if r['split']=='TRAIN']
    teacher=list(rows(UB34/'TRAIN-TEACHER.jsonl')); byindex={r['world_index']:{k:v for k,v in r.items() if k!='arm'} for r in teacher}
    truth=[byindex[i] for i in range(800)]
    families=[r for r in rows(UB34/'FAMILIES.jsonl') if r['split']=='TRAIN']
    solve=frozen('graphs',UB32).solve
    for index in range(60):
        seed=stable([NAMESPACE,'EVAL',index]); rng=random.Random(seed)
        nodes=list(range(26,40)); rng.shuffle(nodes); a,b,dead=nodes[:3]
        sources=nodes[3:11]; sinks=nodes[11:]
        nuisance=[(src,1 if j<2 else rng.choice(sinks)) for j,src in enumerate(sources)]
        family='UB35F:'+canonical_sha([seed,a,b,dead,nuisance])[:24]
        names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
        for condition in CONDITIONS:
            for winner in (0,1):
                if condition=='REFERENCE': continuation=[(a,1 if winner==0 else dead),(b,dead if winner==0 else 1)]
                else: continuation=[(a,1),(1,b)] if winner==0 else [(1,a),(b,1)]
                edges=[(0,a),(0,b)]+continuation+nuisance
                row=dict(world_id=family+':'+condition+':'+str(winner),family_id=family,split='EVAL',condition=condition,
                    current=0,goal=1,vertices=list(range(40)),names=names,initial_candidate_ids=[0,1],
                    edges=[dict(premise_id=j,source=x,destination=y) for j,(x,y) in enumerate(edges)])
                t=solve(row); assert t['correct_candidate']==winner
                worlds.append(row); truth.append(dict(**t,split='EVAL',world_index=len(worlds)-1))
        families.append(dict(family_id=family,seed=seed,split='EVAL'))
    return worlds,truth,families

@lru_cache(maxsize=1)
def sealed_training_forms():
    oldids=np.load(UB34/'FEATURE-IDS.npz')['mixed']; oldtexts=list(rows(UB34/'TEXTS.jsonl'))
    return {r['world_id']:tuple((oldtexts[int(oldids[i,c])]['candidate_form'],oldtexts[int(oldids[i,c])]['continuation_form'])
        for c in (0,1)) for i,r in enumerate(rows(UB34/'PUBLIC-GRAPHS.jsonl')) if r['split']=='TRAIN'}

def forms(row,candidate,view):
    if view!='mixed': return tuple(view.split('__'))
    if row['split']=='TRAIN': return sealed_training_forms()[row['world_id']][candidate]
    value=stable([NAMESPACE,'syntax',row['names'],row['edges'][:2],candidate])
    return FORMS[value%3],FORMS[(value//3)%3]

def retrieve(row,candidate):
    return frozen('interface',UB32).retrieve({**row,'condition':'INCIDENT'},candidate)

def catalog(worlds):
    language=frozen('language',UB26); texts=[]; lookup={}
    ids={v:np.full((len(worlds),2),-1,np.int32) for v in VIEWS}; receipts=[]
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

def rotation(): return ((np.arange(200)[:,None]+np.arange(200)[None,:])%2).astype(np.uint8)

def audit(worlds,truth,families,texts,ids):
    assert len(worlds)==1040 and len(families)==260
    oldtrain=[r for r in rows(UB34/'PUBLIC-GRAPHS.jsonl') if r['split']=='TRAIN']
    assert worlds[:800]==oldtrain
    assert families[:200]==[r for r in rows(UB34/'FAMILIES.jsonl') if r['split']=='TRAIN']
    oldids=np.load(UB34/'FEATURE-IDS.npz')['mixed']; oldtexts=list(rows(UB34/'TEXTS.jsonl'))
    assert np.array_equal(ids['mixed'][:800],oldids[:800])
    for i in range(800):
        for c in (0,1): assert texts[int(ids['mixed'][i,c])]==oldtexts[int(oldids[i,c])]
    oldroots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34)
    oldseeds={r['seed'] for root in oldroots for r in rows(root/'FAMILIES.jsonl')}
    assert not oldseeds&{r['seed'] for r in families if r['split']=='EVAL'}
    public=frozen('interface',UB32); census=Counter(); labels={}; textsets={'TRAIN':set(),'EVAL':set()}; graphsets={'TRAIN':set(),'EVAL':set()}
    for start in range(0,len(worlds),4):
        group=worlds[start:start+4]; ref0,ref1,inc0,inc1=group
        assert len({r['family_id'] for r in group})==1
        assert [truth[start+j]['correct_candidate'] for j in range(4)]==[0,1,0,1]
        for row in group:
            assert row['edges'][:2]==ref0['edges'][:2] and row['names']==ref0['names'] and row['edges'][4:]==ref0['edges'][4:]
            graphsets[row['split']].add(canonical_sha(row['edges']))
        for v in VIEWS if ref0['split']=='EVAL' else ('mixed',):
            for c in (0,1):
                assert len({forms(r,c,v) for r in group})==1
                x=texts[int(ids[v][start+2,c])]; y=texts[int(ids[v][start+3,c])]
                assert x['candidate_fact']==y['candidate_fact'] and x['text']!=y['text']
                assert sorted(re.findall(r'\w+',x['text']))==sorted(re.findall(r'\w+',y['text']))
            for j,row in enumerate(group):
                mentions=[]
                for c in (0,1):
                    fid=int(ids[v][start+j,c]); record=texts[fid]; label=int(c==truth[start+j]['correct_candidate'])
                    assert public.direction_rule(record)==bool(label) and labels.setdefault(fid,label)==label
                    textsets[row['split']].add(record['text']); mentions.append(public.goal_mention(record))
                    census[row['split'],row['condition'],record['candidate_form'],record['continuation_form'],label]+=1
                    edge=retrieve(row,c); assert edge==retrieve({**row,'goal':39},c) and edge['premise_id'] not in (0,1)
                    if label: assert edge==retrieve(group[j%2],c)
                assert sum(mentions)==(2 if row['condition']=='INCIDENT' else 1)
    assert not textsets['TRAIN']&textsets['EVAL'] and not graphsets['TRAIN']&graphsets['EVAL']
    assert not graphsets['EVAL']&{canonical_sha(r['edges']) for r in rows(UB34/'PUBLIC-GRAPHS.jsonl')}
    plan=rotation(); assert np.all(plan.sum(0)==100) and np.all(plan.sum(1)==100)
    support={str((c,a,b)):census['TRAIN',c,a,b,1] for c in CONDITIONS for a in FORMS for b in FORMS}
    assert min(support.values())>=10
    for c in CONDITIONS:
        for a in FORMS:
            for b in FORMS: assert census['TRAIN',c,a,b,0]==census['TRAIN',c,a,b,1]
    prior={r['text'] for r in oldtexts}
    return dict(status='PASS_BEFORE_FIT',TRAIN_families=200,new_EVAL_families=60,EVAL_worlds_per_condition=120,
        TRAIN_worlds_targets_grammar_and_input_text_identical_to_UB34=True,
        TRAIN_EVAL_text_graph_family_seed_overlap=0,new_EVAL_graph_overlap_with_UB34=0,conflicting_text_labels=0,
        rotation='(epoch+family_index)%2;0=REFERENCE,1=INCIDENT',per_epoch_each_condition_families=100,
        each_family_exposures_per_condition=100,total_family_exposures=40000,
        world_exposures_each_condition=40000,candidate_exposures_total=160000,
        unique_texts={s:len(v) for s,v in textsets.items()},TRAIN_grammar_support_per_label=support,
        EVAL_exact_text_matches_to_UB34=len(textsets['EVAL']&prior),
        public_retrieval_parser_goal_and_paired_word_multiset_checks=True,
        protected_evaluation_opened=False)
