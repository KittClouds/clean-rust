"""Freeze a new incident-edge ABI and a balanced goal-name trap before inference."""
import ast
import shutil
from collections import Counter
import numpy as np
from common import *
from graphs import generate,solve
from interface import render,retrieve,forms,goal_mention,direction_rule,bag,QUESTION

def catalog(worlds):
    records=[]; index={}; ids={v:np.empty((len(worlds),2),np.int32) for v in VIEWS}; receipts=[]
    for i,row in enumerate(worlds):
        for v in VIEWS:
            for candidate in (0,1):
                record=render(row,candidate,v)
                if record['text'] not in index: index[record['text']]=len(records); records.append(record)
                ids[v][i,candidate]=index[record['text']]
                receipts.append(dict(world_index=i,view=v,candidate_id=candidate,
                    retrieved_premise_id=retrieve(row,candidate)['premise_id'],fact_count=1,
                    rule='outgoing' if row['condition']=='REFERENCE' else 'incident_excluding_initial_edges'))
    return records,ids,receipts

def audit(worlds,truth,families,texts,ids):
    assert len(worlds)==240 and len(families)==60
    assert QUESTION==frozen('interface',UB31).QUESTION
    assert not {f['seed'] for f in families}&{r['seed'] for root in (UB25,UB26,UB27,UB28,UB29,UB30,UB31) for r in rows(root/'FAMILIES.jsonl')}
    syntax=Counter()
    for i in range(0,len(worlds),4):
        ref0,ref1,trap0,trap1=worlds[i:i+4]
        assert len({r['family_id'] for r in (ref0,ref1,trap0,trap1)})==1
        assert all(r['edges'][:2]==ref0['edges'][:2] and r['names']==ref0['names'] for r in (ref1,trap0,trap1))
        assert [truth[i+k]['correct_candidate'] for k in range(4)]==[0,1,0,1]
        assert [j for j in range(12) if trap0['edges'][j]!=trap1['edges'][j]]==[2,3]
        for v in VIEWS:
            for j in (0,1):
                a=texts[ids[v][i+2,j]]; b=texts[ids[v][i+3,j]]
                assert a['text']!=b['text'] and bag(a)==bag(b)
                assert goal_mention(a) and goal_mention(b)
                assert forms(ref0,j,v)==forms(trap0,j,v)==forms(trap1,j,v)
            for k,row in enumerate((ref0,ref1,trap0,trap1)):
                checks=[direction_rule(texts[ids[v][i+k,j]]) for j in (0,1)]
                assert sum(checks)==1 and checks[truth[i+k]['correct_candidate']]
                if row['condition']=='INCIDENT': assert all(goal_mention(texts[ids[v][i+k,j]]) for j in (0,1))
                else: assert sum(goal_mention(texts[ids[v][i+k,j]]) for j in (0,1))==1
        for row in (trap0,trap1):
            for j in (0,1):
                e=retrieve(row,j); dest=row['edges'][j]['destination']; assert dest in (e['source'],e['destination'])
                assert retrieve({**row,'goal':39},j)==e
                assert e['premise_id'] not in row['initial_candidate_ids']
        for j in (0,1): syntax[forms(trap0,j,'mixed')]+=1
    prior={r['text'] for r in rows(UB31/'TEXTS.jsonl')}
    old=list(rows(UB31/'TEXTS.jsonl'))
    trained_ids=set(map(int,np.load(UB31/'FEATURE-IDS.npz')['LOOKAHEAD'][:400].ravel()))
    trained={old[i]['text'] for i in trained_ids}
    assert not {r['text'] for r in texts}&trained
    return dict(status='PASS_BEFORE_INFERENCE',independent_families=60,worlds_per_condition=120,
        conditions=list(CONDITIONS),views=list(VIEWS),primary_view='mixed',facts_per_candidate=1,
        incident_both_packets_mention_goal=True,incident_paired_word_multisets_identical=True,
        all_pairs_switch_unique_correct_branch=True,reference_initial_inputs_matched=True,
        retrieval_never_filters_direction_or_goal_in_incident=True,direction_rule_agrees_all_views=True,
        unique_texts=len(texts),exact_UB31_text_matches=sum(r['text'] in prior for r in texts),
        exact_UB31_LOOKAHEAD_TRAIN_matches=0,
        mixed_syntax_candidate_census={str(k):v for k,v in syntax.items()},prior_seed_overlap=0,
        protected_evaluation_opened=False)

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds); checks=audit(worlds,truth,families,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,r in (('PUBLIC-GRAPHS.jsonl',worlds),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),
        ('TEXTS.jsonl',texts),('RETRIEVAL-RECEIPT.jsonl',receipts)):
        jsonl(OUT/n,r)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    shutil.copy2(UB31/'LOOKAHEAD-head.pt',OUT/'SCORER-head.pt')
    shutil.copy2(UB31/'TRAIN-SCALER.npz',OUT/'TRAIN-SCALER.npz')
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'INPUT-CONTRACT.json',dict(identity='INCIDENT-CONTINUATION-ABI-v1',prospective=True,
        inherited_task='DIRECTED-REACHABILITY-FORK-v1',change='Replace outgoing-source lookup with undirected incidence lookup,excluding already-supplied initial edges',
        retrieval='Collect all noninitial observed edges with candidate.destination equal to source OR destination;this panel has exactly one. No goal,reachability,direction preference or label used.',
        observation='Two fully observable two-step fork candidates;both retrieved packets mention Entity1;exactly one continuation points from branch destination to goal',
        reference='Matched UB31-style outgoing-retrieval worlds on same initial edges,names,coordinates and nuisance facts;wrong branch continues to a dead end',
        architecture='Unchanged UB31 LOOKAHEAD scorer,TRAIN scaler,query,pooling,width and frozen encoder;no STOP or executor',
        attribution='A failure is transfer under a changed retrieval contract and population. It cannot establish direction absence in the representation or identify the head’s internal mechanism.',protected_evaluation_opened=False))
    write(OUT/'MODEL-FREEZE.json',dict(artifacts={n:sha(OUT/n) for n in ('SCORER-head.pt','TRAIN-SCALER.npz')},
        parent_manifest=UB31_MANIFEST,parameters=98433,training_updates=0))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-32',status='FROZEN_BEFORE_NEW_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parent_manifest=UB31_MANIFEST,model_revision=REVISION,population=checks,
        primary='Mixed-form incident retrieval:paired both-correct,correct choice switches and per-world accuracy',
        controls='Goal-name rule ties on both candidates;finite direction checker solves from visible text;matched UB31-style reference;same three uniform forms as diagnostic controls',
        analysis='Per-view paired accuracy/margins,correct-versus-reversed score response for same candidate,sliced by continuation form;reference-minus-incident family comparison',
        cache_policy='Reuse only exact TEXTS matches from sealed UB31 features;new contexts use unchanged frozen UB31 extraction kernel',
        prediction_boundary='Commit frozen head scores and all cheap-rule outputs before parsing EVAL oracle labels. No graph/target enters scorer.',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        replay_tolerances=dict(features_absolute=1e-4,scores_absolute=1e-6),
        limits='No training,probes,calibration or rescue. Mixed/uniform views reuse60 families. Word-multiset invariance is an input property,not an equivalence of contextual token representations. No learned-search or unseen-grammar claim.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
