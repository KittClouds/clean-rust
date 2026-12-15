"""Freeze retrieval, inputs, budgets and independent paired evaluation."""
import ast
import shutil
from collections import Counter
import numpy as np
from common import *
from graphs import generate,solve
from interface import render,retrieve,forms

def catalog(worlds):
    texts=[]; lookup={}; ids={a:np.empty((len(worlds),2),np.int32) for a in ARMS}; receipts=[]
    for wi,row in enumerate(worlds):
        for candidate in (0,1):
            for arm in ARMS:
                record=render(row,candidate,arm); key=record['text']
                if key not in lookup: lookup[key]=len(texts); texts.append(record)
                ids[arm][wi,candidate]=lookup[key]
                receipts.append(dict(world_index=wi,candidate_id=candidate,arm=arm,
                    retrieved_premise_id=retrieve(row,candidate,arm)['premise_id'],fact_budget=1,
                    forms=list(forms(row,candidate))))
    return texts,ids,receipts

def audit(worlds,truth,families,texts,ids):
    assert len(worlds)==520 and len(families)==260
    assert not {f['seed'] for f in families}&{r['seed'] for root in (UB25,UB26,UB27,UB28,UB29,UB30) for r in rows(root/'FAMILIES.jsonl')}
    trainids=set(); evalids=set(); syntax=Counter()
    for arm in ARMS:
        for i,row in enumerate(worlds):
            (trainids if row['split']=='TRAIN' else evalids).update(map(int,ids[arm][i]))
    assert not trainids&evalids
    for i in range(0,len(worlds),2):
        a,b=worlds[i:i+2]; assert a['family_id']==b['family_id']
        changed=[j for j in range(12) if a['edges'][j]!=b['edges'][j]]; assert changed==[2,3]
        assert [truth[i]['correct_candidate'],truth[i+1]['correct_candidate']]==[0,1]
        assert np.array_equal(ids['CONTROL'][i],ids['CONTROL'][i+1])
        assert all(ids['LOOKAHEAD'][i,j]!=ids['LOOKAHEAD'][i+1,j] for j in (0,1))
        for j in (0,1):
            assert retrieve(a,j,'LOOKAHEAD')['source']==a['edges'][j]['destination']
            assert retrieve(a,j,'CONTROL')==retrieve(b,j,'CONTROL')
            assert forms(a,j)==forms(b,j)
            # Relabeling/removing the endpoint question cannot affect retrieval.
            altered={**a,'goal':39}
            for arm in ARMS: assert retrieve(a,j,arm)==retrieve(altered,j,arm)
            record=texts[ids['LOOKAHEAD'][i,j]]
            syntax[(a['split'],record['candidate_form'],record['continuation_form'])]+=1
    return dict(TRAIN_families=200,TRAIN_worlds=400,EVAL_families=60,EVAL_worlds=120,
        paired_counterfactuals=True,complete_goal_path_depth=2,graph_edges=12,candidate_choices=2,
        retrieved_facts_per_candidate_each_arm=1,all_retrievals_input_only=True,
        control_inputs_equal_within_every_pair=True,lookahead_inputs_change_within_every_pair=True,
        matching_statement_forms_across_arms=True,TRAIN_EVAL_local_text_overlap=0,
        TRAIN_unique_texts=len(trainids),EVAL_unique_texts=len(evalids),unique_texts=len(texts),
        syntax_family_census={str(k):v for k,v in syntax.items()},prior_seed_overlap=0,protected_evaluation_opened=False)

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds); checks=audit(worlds,truth,families,texts,ids)
    schedule=np.stack([np.random.default_rng(stable([NAMESPACE,'epoch',e])).permutation(200).astype(np.int32) for e in range(200)])
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,r in (('PUBLIC-GRAPHS.jsonl',worlds),('FAMILIES.jsonl',families),('TEXTS.jsonl',texts),('RETRIEVAL-RECEIPT.jsonl',receipts),
        ('TRAIN-TEACHER.jsonl',[t for t in truth if t['split']=='TRAIN']),('EVAL-ORACLE.jsonl',[t for t in truth if t['split']=='EVAL'])):
        jsonl(OUT/n,r)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    save_npy(OUT/'FAMILY-SCHEDULE.npy',schedule)
    shutil.copy2(UB25/'SELECTOR-INITIAL.pt',OUT/'SCORER-INITIAL.pt')
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'TASK-CONTRACT.json',dict(identity='DIRECTED-REACHABILITY-FORK-v1',population='Exactly two-transition fully observed forks;one initial edge uniquely reaches the goal',
        language='Existing inside/contains/contained-by edge aliases retained from UB30;fixed new goal-reaching query shared by both arms',
        retrieval='One observed immediate outgoing edge from candidate.destination,using public source equality only. No graph search,goal-match filter,reachability answer or path witness selects it.',
        control='One unrelated observed edge from the same graph with identical fact-count and matched syntax;public source exclusion prevents a true branch continuation;selection unchanged across paired swaps',
        input='Initial candidate sentence+one retrieved sentence+fixed current/goal question. Final joint query768D+mean of candidate/continuation token states768D.',
        outputs='Two-way first-step scalar-score choice. STOP is ineligible because every root has one reachable branch. No old/new executor is run.',
        attribution='Structural source/destination retrieval join is programmed. Only the new scalar readout is learned. This is not learned search or a planning engine.',protected_evaluation_opened=False))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-31',status='FROZEN_BEFORE_FITTING_AND_NEW_EVAL_SCORING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB28=UB28_MANIFEST,UB30=UB30_MANIFEST),model_revision=REVISION,population=checks,
        architecture='Same98433parameter1536->64 GELU/dropout.1->1 scorer in both arms;no STOP parameter for this two-valid-choice task;frozen151032576parameter UltraBERT',
        training=dict(epochs=200,updates_each=1400,families_per_batch=32,worlds_per_full_batch=64,
            family_exposures_each=40000,world_exposures_each=80000,candidate_exposures_each=160000,
            objective='Two-candidate CE averaged per world;both paired siblings always in the same minibatch',
            optimizer='AdamW',lr=.001,weight_decay=.01,initialization='Same UB25 random initial net weights,STOP entry omitted',
            scaling='One shared TRAIN-only scaler over equally weighted raw features from both arms,all400 TRAIN worlds,two candidates each;no labels used',
            selection='Fixed epoch200,no EVAL-dependent selection or threshold fitting',root_order='Same paired-family schedule and random/dropout seed in both arms'),
        primary='EVAL paired first-choice switch and both-correct pairs;per-world accuracy;candidate margins;60 family units',
        controls='Equal-width unrelated-fact learned scorer;untrained input-only goal-name rule on retrieved fact;fixed shortest/longest token-budget rules;scorer-only full-graph oracle',
        prediction_boundary='Commit both frozen heads predictions and cheap-rule outputs before parsing EVAL oracle labels. No graph/oracle enters prediction.',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        replay_tolerances=dict(features_absolute=1e-4,checkpoint_parameters=0,scores_absolute=1e-6),
        limits='All finite statement forms taught;nonquery coordinates2-19 TRAIN,26-39 EVAL;no unseen-grammar claim. Retrieval supplies the relational join. Goal-string presence can solve this deliberately minimal one-hop population;no neural superiority to rules or learned multi-step search is claimed.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
