"""Versioned three-transition forks;four public pool facts,two unsupplied joins."""
import itertools
import random
import re
from collections import Counter,deque
from functools import lru_cache
import numpy as np
from common import *

QUESTION='Which initial edge from Entity0 reaches Entity1 after two additional transitions?'

def key(arm,view,order): return arm+'|'+view+'|'+order

@lru_cache(maxsize=1)
def language(): return frozen('language',UB26)

def solve(row):
    adj=[[] for _ in range(40)]
    for e in row['edges']: adj[e['source']].append((e['destination'],e['premise_id']))
    successes=[]; paths=[]
    for c in (0,1):
        queue=deque([(row['edges'][c]['destination'],[c])]); seen=set(); path=None
        while queue:
            node,proof=queue.popleft()
            if node==row['goal']: path=proof; break
            if node in seen: continue
            seen.add(node); queue.extend((dest,proof+[pid]) for dest,pid in adj[node] if dest not in seen)
        if path is not None: successes.append(c); paths.append(path)
    assert len(successes)==1 and len(paths[0])==3
    return dict(world_id=row['world_id'],family_id=row['family_id'],split=row['split'],condition='THREE_TRANSITION',
        correct_candidate=successes[0],witness=paths[0])

def permutations(count):
    allp=list(itertools.permutations(range(4))); remainder=count%24
    if remainder==8:
        tail=[tuple((j+i)%4 for j in range(4)) for i in range(4)]+[tuple((i-j)%4 for j in range(4)) for i in range(4)]
    elif remainder==12:
        tail=[p for p in allp if sum(p[i]>p[j] for i in range(4) for j in range(i+1,4))%2==0]
    else: assert remainder==0; tail=[]
    result=allp*(count//24)+tail; assert len(result)==count
    assert all(Counter(p.index(j) for p in result)=={k:count//4 for k in range(4)} for j in range(4))
    return result

def generate():
    worlds=[]; truth=[]; families=[]
    for split,count,pool in (('TRAIN',200,range(2,20)),('EVAL',60,range(26,40))):
        skeletons=[]
        for i in range(count):
            seed=stable([NAMESPACE,split,i]); rng=random.Random(seed); nodes=list(pool); rng.shuffle(nodes)
            a,b,c,d=nodes[:4]; sources=nodes[4:10]; sinks=nodes[10:]
            nuisance=[(src,1 if j<2 else rng.choice(sinks)) for j,src in enumerate(sources)]
            names=[f'N{x}' for x in rng.sample(range(100000,1000000),40)]
            skeletons.append(dict(seed=seed,a=a,b=b,c=c,d=d,nuisance=nuisance,names=names,forms=[None]*6))
        quota=permutations(count)
        rank=sorted(range(count),key=lambda i:stable(canonical_sha(['public_order',skeletons[i]['names'],skeletons[i]['seed']])))
        for j,i in enumerate(rank): skeletons[i]['permutation']=quota[j]
        for slot in range(6):
            rank=sorted(range(count),key=lambda i:stable(canonical_sha(['public_grammar',slot,skeletons[i]['names'],skeletons[i]['seed']])))
            for j,i in enumerate(rank): skeletons[i]['forms'][slot]=FORMS[j%3]
        for s in skeletons:
            a,b,c,d=(s[k] for k in ('a','b','c','d')); family='UB37F:'+canonical_sha([s['seed'],a,b,c,d,s['nuisance']])[:24]
            for winner in (0,1):
                terminal=[(c,1),(1,d)] if winner==0 else [(1,c),(d,1)]
                edges=[(0,a),(0,b),(a,c),(b,d)]+terminal+s['nuisance']
                row=dict(world_id=family+':'+str(winner),family_id=family,split=split,condition='THREE_TRANSITION',
                    current=0,goal=1,vertices=list(range(40)),names=s['names'],initial_candidate_ids=[0,1],
                    observable_pool_order=list(s['permutation']),public_statement_forms=s['forms'],
                    edges=[dict(premise_id=j,source=x,destination=y,observable_channel='INITIAL' if j<2 else 'CONTINUATION_POOL' if j<6 else 'OTHER')
                        for j,(x,y) in enumerate(edges)])
                t=solve(row); assert t['correct_candidate']==winner
                worlds.append(row); truth.append(dict(**t,world_index=len(worlds)-1))
            families.append(dict(family_id=family,split=split,seed=s['seed']))
    return worlds,truth,families

def coarse_pool(row): return sorted((e for e in row['edges'] if e['observable_channel']=='CONTINUATION_POOL'),key=lambda e:e['premise_id'])

def join_indices(row,candidate,pool):
    destination=row['edges'][candidate]['destination']
    first=[i for i,e in enumerate(pool) if destination in (e['source'],e['destination'])]; assert len(first)==1
    i=first[0]; edge=pool[i]; intermediate=edge['destination'] if edge['source']==destination else edge['source']
    second=[j for j,e in enumerate(pool) if j!=i and intermediate in (e['source'],e['destination'])]; assert len(second)==1
    return i,second[0]

def order_indices(row,candidate,pool,arm,order):
    base=tuple(row['observable_pool_order']); base=base if order=='INPUT_ORDER' else base[::-1]
    if arm=='SHARED_POOL': return base
    first,second=join_indices(row,candidate,pool); other=1-candidate; a,b=join_indices(row,other,pool)
    result=(first,second,a,b); assert sorted(result)==list(range(4)); return result

def grammar(row,candidate,view):
    if view!='mixed': a,b=view.split('__'); return a,(b,)*4
    return row['public_statement_forms'][candidate],tuple(row['public_statement_forms'][2:6])

def catalog(worlds):
    lang=language(); texts=[]; lookup={}; receipts=[]
    ids={key(a,v,o):np.full((len(worlds),2),-1,np.int32) for a in ARMS for v in VIEWS for o in ORDERS}
    for i,row in enumerate(worlds):
        pool=coarse_pool(row); assert len(pool)==4
        for view in VIEWS if row['split']=='EVAL' else ('mixed',):
            for order in ORDERS if row['split']=='EVAL' else ('INPUT_ORDER',):
                for candidate in (0,1):
                    e=row['edges'][candidate]; cf,pf=grammar(row,candidate,view)
                    fact=lang.render(e['source'],e['destination'],cf)['fact']
                    more=[lang.render(e['source'],e['destination'],pf[j])['fact'] for j,e in enumerate(pool)]
                    for arm in ARMS:
                        selected=order_indices(row,candidate,pool,arm,order); statements=[fact]+[more[j] for j in selected]
                        prefixes=['Premise: ']+[f'Continuation {j}: ' for j in range(1,5)]; spans=[]; text=''
                        for prefix,sentence in zip(prefixes,statements):
                            text+=prefix; start=len(text); text+=sentence; spans.append([start,len(text)]); text+='\n'
                        text+='Question: '; qstart=len(text); text+=QUESTION
                        r=dict(text=text,candidate_fact=fact,continuation_facts=[more[j] for j in selected],question=QUESTION,
                            evidence_spans=spans,question_start=qstart,candidate_form=cf,continuation_forms=[pf[j] for j in selected])
                        if text not in lookup: lookup[text]=len(texts); texts.append(r)
                        ids[key(arm,view,order)][i,candidate]=lookup[text]
                        first,second=join_indices(row,candidate,pool); base=order_indices(row,candidate,pool,'SHARED_POOL',order)
                        receipts.append(dict(world_index=i,view=view,order=order,arm=arm,candidate=candidate,
                            ordered_pool_premise_ids=[pool[j]['premise_id'] for j in selected],matching_position=selected.index(first),
                            shared_pool_premise_ids=[pool[j]['premise_id'] for j in base],
                            terminal_position=selected.index(second),shared_matching_position=base.index(first),
                            shared_terminal_position=base.index(second)))
    return texts,ids,receipts

def text_rule(record):
    lang=language(); source,destination=lang.parse(record['candidate_fact']); pool=list(map(lang.parse,record['continuation_facts']))
    return source==0 and any(a==destination and any(u==b and v==1 for u,v in pool) for a,b in pool)

def audit(worlds,truth,families,texts,ids,receipts):
    assert len(worlds)==520 and len(families)==260
    oldroots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36)
    oldseeds={r['seed'] for root in oldroots for r in rows(root/'FAMILIES.jsonl')}
    assert not oldseeds&{r['seed'] for r in families}
    textsets={'TRAIN':set(),'EVAL':set()}; labels={}; permcounts=Counter(); grammarcounts=Counter(); positions=Counter()
    for i,row in enumerate(worlds):
        pool=coarse_pool(row); assert pool==coarse_pool({**row,'goal':39,'initial_candidate_ids':[1,0]})
        if i%2==0:
            other=worlds[i+1]; assert row['family_id']==other['family_id']
            assert [j for j in range(12) if row['edges'][j]!=other['edges'][j]]==[4,5]
            assert row['observable_pool_order']==other['observable_pool_order'] and row['public_statement_forms']==other['public_statement_forms']
            permcounts[row['split'],tuple(row['observable_pool_order'])]+=1
            for slot,form in enumerate(row['public_statement_forms']): grammarcounts[row['split'],slot,form]+=1
        for c in (0,1): assert join_indices(row,c,pool)==join_indices({**row,'goal':39},c,pool)
        for view in VIEWS if row['split']=='EVAL' else ('mixed',):
            for order in ORDERS if row['split']=='EVAL' else ('INPUT_ORDER',):
                shared=[texts[int(ids[key('SHARED_POOL',view,order)][i,c])] for c in (0,1)]
                assert shared[0]['continuation_facts']==shared[1]['continuation_facts']
                for c in (0,1):
                    a,b=[texts[int(ids[key(arm,view,order)][i,c])] for arm in ARMS]
                    assert a['candidate_fact']==b['candidate_fact'] and sorted(a['continuation_facts'])==sorted(b['continuation_facts'])
                    assert len(a['text'])==len(b['text']) and sorted(re.findall(r'\w+',a['text']))==sorted(re.findall(r'\w+',b['text']))
                    for arm,r in zip(ARMS,(a,b)):
                        fid=int(ids[key(arm,view,order)][i,c]); good=int(c==truth[i]['correct_candidate'])
                        assert text_rule(r)==bool(good) and labels.setdefault(fid,good)==good
                        textsets[row['split']].add(r['text'])
                        assert sum(bool(re.search(r'\bEntity1\b',s)) for s in r['continuation_facts'])==2
                        if i%2==0:
                            r2=texts[int(ids[key(arm,view,order)][i+1,c])]
                            assert r['candidate_fact']==r2['candidate_fact'] and sorted(re.findall(r'\w+',r['text']))==sorted(re.findall(r'\w+',r2['text']))
        if row['split']=='EVAL':
            for v in VIEWS: assert np.array_equal(ids[key('JOIN_ORDERED',v,'INPUT_ORDER')][i],ids[key('JOIN_ORDERED',v,'REVERSED_ORDER')][i])
    for r in receipts:
        split=worlds[r['world_index']]['split']; good=r['candidate']==truth[r['world_index']]['correct_candidate']
        if r['arm']=='JOIN_ORDERED': assert (r['matching_position'],r['terminal_position'])==(0,1)
        if r['arm']=='SHARED_POOL' and r['view']=='mixed' and r['order']=='INPUT_ORDER' and good:
            positions[split,'middle',r['matching_position']]+=1; positions[split,'terminal',r['terminal_position']]+=1
    for split,count in (('TRAIN',200),('EVAL',60)):
        assert len([k for k in permcounts if k[0]==split])==24
        for role in ('middle','terminal'):
            assert all(positions[split,role,j]==count//2 for j in range(4))
        for slot in range(6): assert max(grammarcounts[split,slot,f] for f in FORMS)-min(grammarcounts[split,slot,f] for f in FORMS)<=1
    assert not textsets['TRAIN']&textsets['EVAL']
    train_graphs={canonical_sha(r['edges']) for r in worlds if r['split']=='TRAIN'}
    assert not train_graphs&{canonical_sha(r['edges']) for r in worlds if r['split']=='EVAL'}
    return dict(status='PASS_BEFORE_FIT',task='THREE-TRANSITION-TWO-BRANCH-v1',TRAIN_families=200,EVAL_families=60,
        TRAIN_worlds=400,EVAL_worlds=120,graph_edges=12,pool_edges=4,pooled_statements=5,
        unique_texts={s:len(v) for s,v in textsets.items()},TRAIN_EVAL_text_graph_seed_overlap=0,conflicting_text_labels=0,
        shared_pool_candidate_independent=True,arms_same_five_statements_and_word_multisets=True,
        positive_control_two_incidence_joins_goal_and_direction_blind=True,pair_changes_only_terminal_directions=True,
        all24_permutations_present_both_splits=True,permutation_family_census={str(k):v for k,v in sorted(permcounts.items())},
        correct_middle_and_terminal_positions_balanced={str(k):v for k,v in sorted(positions.items())},
        per_edge_grammar_marginals_balanced={str(k):v for k,v in sorted(grammarcounts.items())},protected_evaluation_opened=False)
