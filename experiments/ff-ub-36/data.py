"""Three-statement packets;shared coarse pool versus association-supplying order."""
import random
import re
from functools import lru_cache
from collections import Counter
import numpy as np
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after one additional transition?'

@lru_cache(maxsize=1)
def language(): return frozen('language',UB26)

def key(arm,view,order): return arm+'|'+view+'|'+order

def generate():
    worlds=[r for r in rows(UB35/'PUBLIC-GRAPHS.jsonl') if r['split']=='TRAIN' and r['condition']=='INCIDENT']
    prior={r['world_id']:r for r in rows(UB35/'TRAIN-TEACHER.jsonl')}
    truth=[dict(world_id=r['world_id'],family_id=r['family_id'],condition='INCIDENT',split='TRAIN',
        correct_candidate=prior[r['world_id']]['correct_candidate'],witness=prior[r['world_id']]['witness'],world_index=i) for i,r in enumerate(worlds)]
    families=[r for r in rows(UB35/'FAMILIES.jsonl') if r['split']=='TRAIN']
    solve=frozen('graphs',UB32).solve
    for i in range(60):
        seed=stable([NAMESPACE,'EVAL',i]); rng=random.Random(seed); nodes=list(range(26,40)); rng.shuffle(nodes)
        a,b,dead=nodes[:3]; sources=nodes[3:11]; sinks=nodes[11:]
        nuisance=[(src,1 if j<2 else rng.choice(sinks)) for j,src in enumerate(sources)]
        family='UB36F:'+canonical_sha([seed,a,b,dead,nuisance])[:24]
        names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
        for winner in (0,1):
            edges=[(0,a),(0,b)]+([(a,1),(1,b)] if winner==0 else [(1,a),(b,1)])+nuisance
            row=dict(world_id=family+':'+str(winner),family_id=family,split='EVAL',condition='INCIDENT',
                current=0,goal=1,vertices=list(range(40)),names=names,initial_candidate_ids=[0,1],
                edges=[dict(premise_id=j,source=x,destination=y) for j,(x,y) in enumerate(edges)])
            t=solve(row); assert t['correct_candidate']==winner
            worlds.append(row); truth.append(dict(**t,split='EVAL',world_index=len(worlds)-1))
        families.append(dict(family_id=family,seed=seed,split='EVAL'))
    return worlds,truth,families

@lru_cache(maxsize=1)
def old_forms():
    ids=np.load(UB35/'FEATURE-IDS.npz')['mixed']; texts=list(rows(UB35/'TEXTS.jsonl'))
    return {r['world_id']:tuple((texts[int(ids[i,c])]['candidate_form'],texts[int(ids[i,c])]['continuation_form'])
        for c in (0,1)) for i,r in enumerate(rows(UB35/'PUBLIC-GRAPHS.jsonl')) if r['split']=='TRAIN' and r['condition']=='INCIDENT'}

def grammar(row,candidate,view):
    if view!='mixed':
        a,b=view.split('__'); return a,(b,b)
    if row['split']=='TRAIN':
        f=old_forms()[row['world_id']]; return f[candidate][0],(f[0][1],f[1][1])
    value=stable(canonical_sha(dict(namespace=NAMESPACE,kind='grammar',names=row['names'],initial=row['edges'][:2])))
    return FORMS[(value//(3**candidate))%3],(FORMS[(value//9)%3],FORMS[(value//27)%3])

def coarse_pool(row):
    destinations={row['edges'][p]['destination'] for p in row['initial_candidate_ids']}
    result=[e for e in row['edges'] if e['premise_id'] not in row['initial_candidate_ids'] and
        (e['source'] in destinations or e['destination'] in destinations)]
    assert len(result)==2
    return sorted(result,key=lambda e:e['premise_id'])

def input_order(row,order):
    value=stable(canonical_sha(dict(namespace=NAMESPACE,kind='order',names=row['names'],initial=row['edges'][:2])))%2
    if order=='REVERSED_ORDER': value=1-value
    return (0,1) if value==0 else (1,0)

def association(row,candidate,pool):
    destination=row['edges'][candidate]['destination']
    result=[j for j,e in enumerate(pool) if destination in (e['source'],e['destination'])]
    assert len(result)==1; return result[0]

def catalog(worlds):
    lang=language(); texts=[]; lookup={}; receipts=[]
    ids={key(a,v,o):np.full((len(worlds),2),-1,np.int32) for a in ARMS for v in VIEWS for o in ORDERS}
    for i,row in enumerate(worlds):
        pool=coarse_pool(row)
        for view in VIEWS if row['split']=='EVAL' else ('mixed',):
            for order in ORDERS if row['split']=='EVAL' else ('INPUT_ORDER',):
                base=input_order(row,order)
                for candidate in (0,1):
                    edge=row['edges'][candidate]; cf,pf=grammar(row,candidate,view)
                    fact=lang.render(edge['source'],edge['destination'],cf)['fact']
                    more=[lang.render(e['source'],e['destination'],pf[j])['fact'] for j,e in enumerate(pool)]
                    for arm in ARMS:
                        selected=base if arm=='SHARED_POOL' else tuple(sorted(base,key=lambda j:j!=association(row,candidate,pool)))
                        statements=[fact]+[more[j] for j in selected]; spans=[]; text=''
                        for prefix,sentence in zip(('Premise: ','Continuation 1: ','Continuation 2: '),statements):
                            text+=prefix; start=len(text); text+=sentence; spans.append([start,len(text)]); text+='\n'
                        text+='Question: '; qstart=len(text); text+=QUESTION
                        record=dict(text=text,candidate_fact=fact,continuation_facts=[more[j] for j in selected],
                            question=QUESTION,evidence_spans=spans,question_start=qstart,candidate_form=cf,
                            continuation_forms=[pf[j] for j in selected])
                        if text not in lookup: lookup[text]=len(texts); texts.append(record)
                        ids[key(arm,view,order)][i,candidate]=lookup[text]
                        receipts.append(dict(world_index=i,view=view,order=order,arm=arm,candidate=candidate,
                            pool_premise_ids=[e['premise_id'] for e in pool],ordered_pool_premise_ids=[pool[j]['premise_id'] for j in selected],
                            matching_position=selected.index(association(row,candidate,pool)),
                            shared_matching_position=base.index(association(row,candidate,pool))))
    return texts,ids,receipts

def text_rule(record):
    lang=language(); source,destination=lang.parse(record['candidate_fact'])
    return source==0 and any(a==destination and b==1 for a,b in map(lang.parse,record['continuation_facts']))

def audit(worlds,truth,families,texts,ids,receipts):
    assert len(worlds)==520 and len(families)==260
    assert worlds[:400]==[r for r in rows(UB35/'PUBLIC-GRAPHS.jsonl') if r['split']=='TRAIN' and r['condition']=='INCIDENT']
    oldroots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35)
    assert not {r['seed'] for r in families if r['split']=='EVAL'}&{r['seed'] for root in oldroots for r in rows(root/'FAMILIES.jsonl')}
    textsets={'TRAIN':set(),'EVAL':set()}; census=Counter(); equal=Counter(); labels={}
    for i,row in enumerate(worlds):
        assert coarse_pool(row)==coarse_pool({**row,'goal':39})
        for view in VIEWS if row['split']=='EVAL' else ('mixed',):
            for order in ORDERS if row['split']=='EVAL' else ('INPUT_ORDER',):
                shared=[texts[int(ids[key('SHARED_POOL',view,order)][i,c])] for c in (0,1)]
                assert shared[0]['continuation_facts']==shared[1]['continuation_facts']
                for c in (0,1):
                    armtexts=[texts[int(ids[key(a,view,order)][i,c])] for a in ARMS]
                    x,y=armtexts
                    assert x['candidate_fact']==y['candidate_fact'] and sorted(x['continuation_facts'])==sorted(y['continuation_facts'])
                    assert sorted(re.findall(r'\w+',x['text']))==sorted(re.findall(r'\w+',y['text'])) and len(x['text'])==len(y['text'])
                    for arm,r in zip(ARMS,armtexts):
                        good=int(c==truth[i]['correct_candidate']); fid=int(ids[key(arm,view,order)][i,c])
                        assert bool(good)==text_rule(r) and labels.setdefault(fid,good)==good
                        textsets[row['split']].add(r['text'])
                        assert sum(bool(re.search(r'\bEntity1\b',s)) for s in r['continuation_facts'])==2
                        if i%2==0:
                            other=texts[int(ids[key(arm,view,order)][i+1,c])]
                            assert r['candidate_fact']==other['candidate_fact']
                            assert sorted(re.findall(r'\w+',r['text']))==sorted(re.findall(r'\w+',other['text']))
                    equal[row['split'],view,order]+=int(x['text']==y['text'])
                    census[row['split'],view,order,input_order(row,order).index(association(row,c,coarse_pool(row))),int(c==truth[i]['correct_candidate'])]+=1
        if row['split']=='EVAL':
            for v in VIEWS: assert np.array_equal(ids[key('MATCH_FIRST',v,'INPUT_ORDER')][i],ids[key('MATCH_FIRST',v,'REVERSED_ORDER')][i])
    assert not textsets['TRAIN']&textsets['EVAL']
    grammar_support=Counter()
    for r in receipts:
        if r['arm']=='MATCH_FIRST': assert r['matching_position']==0
        if worlds[r['world_index']]['split']=='TRAIN':
            record=texts[int(ids[key(r['arm'],r['view'],r['order'])][r['world_index'],r['candidate']])]
            grammar_support[r['arm'],record['candidate_form'],record['continuation_forms'][r['matching_position']],
                int(r['candidate']==truth[r['world_index']]['correct_candidate'])]+=1
    for arm in ARMS:
        for a in FORMS:
            for b in FORMS: assert grammar_support[arm,a,b,0]==grammar_support[arm,a,b,1]>0
    assert all(census['EVAL',v,o,0,1]==census['EVAL',v,o,1,1]==60 for v in VIEWS for o in ORDERS)
    oldgraphs={canonical_sha(r['edges']) for r in rows(UB35/'PUBLIC-GRAPHS.jsonl')}
    assert not oldgraphs&{canonical_sha(r['edges']) for r in worlds if r['split']=='EVAL'}
    return dict(status='PASS_BEFORE_FIT',TRAIN_families=200,TRAIN_worlds=400,EVAL_families=60,EVAL_worlds=120,
        unique_texts={s:len(v) for s,v in textsets.items()},shared_pool_candidate_independent=True,
        arms_same_three_statements_and_word_multisets=True,positive_control_matching_fact_first=True,
        balanced_correct_candidate_shared_matching_positions=True,pair_word_multisets_preserved=True,
        TRAIN_EVAL_text_overlap=0,EVAL_family_seed_and_full_graph_overlap=0,conflicting_text_labels=0,
        primary=dict(view='mixed',order='INPUT_ORDER'),secondary_orders=list(ORDERS),
        grammar='TRAIN edge-specific forms inherited;secondary nine candidate x uniform-pool forms;primary mixed pool facts may use different forms',
        TRAIN_candidate_and_matching_continuation_support={str(k):v for k,v in sorted(grammar_support.items())},
        protected_evaluation_opened=False)
