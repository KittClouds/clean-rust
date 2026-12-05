"""New paired public reachability worlds; exact old local and pooled ABIs."""
from collections import Counter
from functools import lru_cache
import random
import numpy as np
from common import *
from runtime import branch_row,frame,local_records,language,execute_world

def generate():
    parent=frozen('data',UB37); parent.NAMESPACE=NAMESPACE
    allworlds,_,allfamilies=parent.generate()
    worlds=[r for r in allworlds if r['split']=='EVAL']; families=[r for r in allfamilies if r['split']=='EVAL']
    for row in worlds+families:
        row['family_id']=row['family_id'].replace('UB37F:','UB39F:')
        if 'world_id' in row: row['world_id']=row['world_id'].replace('UB37F:','UB39F:')
    for i in range(0,len(worlds),2):
        row=worlds[i]; syntax=list(FORMS)*4
        # No terminal direction, path, target, current state or goal enters syntax.
        seed=stable(canonical_sha([NAMESPACE,'syntax',row['names'],row['edges'][:4]]))
        random.Random(seed).shuffle(syntax)
        for twin in worlds[i:i+2]: twin['public_statement_forms']=syntax
    truth=[]
    for i,row in enumerate(worlds):
        t=parent.solve(row); traces=[]
        for c in (0,1):
            branch=branch_row(row,c); current=branch['start']; trace=[]; visited=set()
            while current!=branch['goal']:
                assert current not in visited; visited.add(current)
                outgoing=[j for j,f in enumerate(branch['facts']) if f['child']==current]; assert len(outgoing)<=1
                target=outgoing[0] if outgoing else 12
                trace.append(dict(current=current,target=target,stop=target==12,operation=len(trace)+1))
                if target==12: break
                current=branch['facts'][target]['parent']
            assert len(trace)==2
            traces.append(dict(candidate=c,reaches_goal=current==branch['goal'],trace=trace))
        truth.append(dict(**t,world_index=i,branch_traces=traces))
    return worlds,truth,families

def local_catalog(worlds):
    pairs=[]; lookup={}; ids=np.full((len(worlds),40,12),-1,np.int32)
    for wi,row in enumerate(worlds):
        for current in range(40):
            if current in (row['current'],row['goal']): continue
            mapping=frame(row,current)
            for j,e in enumerate(row['edges']):
                pair=(int(mapping[e['source']][6:]),int(mapping[e['destination']][6:]))
                if pair not in lookup: lookup[pair]=len(pairs); pairs.append(pair)
                ids[wi,current,j]=lookup[pair]
    texts={a:[language().render(x,y,a) for x,y in pairs] for a in FORMS}
    return texts,ids

def pooled_catalog(worlds):
    parent=frozen('data',UB37); parent.ARMS=('SHARED_POOL',); parent.VIEWS=POOLED_VIEWS
    return parent.catalog(worlds)[:2]

def audit(worlds,truth,families,texts,ids,pooled,pids):
    assert len(worlds)==120 and len(families)==60
    old_geometry=frozen('worlds',UB28)
    roots=(UB25,UB26,UB27,UB28,UB29,UB30,UB31,UB32,UB33,UB34,UB35,UB36,UB37,UB38)
    previous={f['seed'] for root in roots for f in rows(root/'FAMILIES.jsonl')}
    assert not previous&{f['seed'] for f in families}
    modeltexts={a:{t['text'] for t in rows(UB28/(a+'-TEXTS.jsonl'))} for a in FORMS}
    hits={a:sum(t['text'] in modeltexts[a] for t in texts[a]) for a in FORMS}
    oldids=np.load(UB28/'STATE-FEATURE-IDS.npy',mmap_mode='r')
    train_ids={int(j) for t in rows(UB25/'TRAIN-TEACHER.jsonl') for s in t['oracle_trace'] for j in oldids[t['world_index'],s['current']]}
    train_texts={a:{r['text'] for j,r in enumerate(rows(UB28/(a+'-TEXTS.jsonl'))) if j in train_ids} for a in FORMS}
    train_hits={a:sum(r['text'] in train_texts[a] for r in texts[a]) for a in FORMS}
    perms=Counter(); labels={}; newgraphs=set()
    for i,(row,t) in enumerate(zip(worlds,truth)):
        assert row['family_id'].startswith('UB39F:')
        assert Counter(row['public_statement_forms'])=={f:4 for f in FORMS}
        assert len(row['edges'])==12 and row['goal']==1 and row['current']==0
        assert not any(e['destination']==row['current'] for e in row['edges'])
        newgraphs.add(canonical_sha(row['edges']))
        for current in range(40):
            assert frame(row,current)==old_geometry.coordinates(branch_row(row,0),current)
            outgoing=[e for e in row['edges'] if e['source']==current]
            assert len(outgoing)==(2 if current==0 else min(1,len(outgoing)))
            if current in (0,1): assert (ids[i,current]<0).all(); continue
            for a in FORMS:
                expected=local_records(row,current,a)
                assert [texts[a][int(j)] for j in ids[i,current]]==expected
                for r in expected: assert r['question']==language().QUESTION
        if i%2==0:
            twin=worlds[i+1]; assert [j for j in range(12) if row['edges'][j]!=twin['edges'][j]]==[4,5]
            assert row['public_statement_forms']==twin['public_statement_forms']
            assert row['observable_pool_order']==twin['observable_pool_order']
            perms[tuple(row['observable_pool_order'])]+=1
        for condition in CONDITIONS:
            def rule(current):
                records=local_records(row,current,condition)
                options=[j for j,r in enumerate(records) if language().parse(r['fact'])[0]==0]
                assert len(options)<=1; return options[0] if options else 12
            exact=execute_world(row,rule)
            assert exact['valid'] and exact['selected_candidate']==t['correct_candidate']
        for b in t['branch_traces']:
            assert len(b['trace'])==2
            assert b['reaches_goal']==(b['candidate']==t['correct_candidate'])
        for name,index in pids.items():
            a,b=[pooled[int(index[i,c])] for c in (0,1)]
            assert a['continuation_facts']==b['continuation_facts']
            for c,r in enumerate((a,b)):
                label=c==t['correct_candidate']; fid=int(index[i,c])
                assert labels.setdefault(fid,label)==label
                assert frozen_text_rule(r)==label
    oldgraphs={canonical_sha(r['edges']) for root in (UB37,UB38) for r in rows(root/'PUBLIC-GRAPHS.jsonl')}
    assert not oldgraphs&newgraphs and len(newgraphs)==120 and len(perms)==24
    return dict(status='PASS_BEFORE_INFERENCE',worlds=120,independent_families=60,entities=40,premises_per_menu=12,
        prior_family_seed_matches=0,prior_UB37_38_full_graph_matches=0,
        exact_UB28_question_coordinates_and_pooling=True,learned_STOP_unchanged=True,
        global_contract='Directed reachability with one fork at Start;not global functional containment',
        local_contract='Start is never queried;every non-goal branch state has at most one outgoing edge',
        public_states_enumerated_per_world=38,all_premises_scored_per_state=12,
        local_unique_contexts_per_form=len(texts['original']),UB28_exact_local_text_matches=hits,
        UB28_TRAIN_exact_local_text_matches=train_hits,UB28_TRAIN_contexts_per_form=len(train_texts['original']),
        paired_terminal_direction_switches=True,all24_primary_pool_orders_present=True,
        syntax_per_menu={f:4 for f in FORMS},syntax_shared_across_counterfactuals=True,
        pooled_unique_contexts=len(pooled),teacher_edge_decisions_per_condition=360,teacher_STOP_decisions_per_condition=120,
        oracle_ceiling_worlds_correct=120,oracle_ceiling_pairs_correct=60,protected_evaluation_opened=False)

def frozen_text_rule(record):
    # Preparation/scorer truth check only; never used by neural prediction.
    return pooled_parent().text_rule(record)

@lru_cache(maxsize=1)
def pooled_parent(): return frozen('data',UB37)
