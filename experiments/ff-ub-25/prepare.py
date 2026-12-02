"""Freeze the new task and all public-state features without an inference oracle."""
import ast
import shutil
from collections import Counter

import numpy as np

from common import *
from worlds import generate,coordinates,premise_text,direct_input,NODES,PREMISES
from oracle import solve,validate
from executor import execute,verify_proof


def feature_catalog(public):
    # Deliberately enumerate EVERY public current entity, not a teacher/generator path.
    ids=np.full((len(public),NODES,PREMISES),-1,np.int32); texts=[]; index={}
    for wi,row in enumerate(public):
        for current in range(NODES):
            if current==row['goal']: continue  # public goal-equality termination
            frame=coordinates(row,current)
            for j,fact in enumerate(row['facts']):
                a=int(frame[fact['child']][6:]); b=int(frame[fact['parent']][6:]); key=(a,b)
                if key not in index:
                    index[key]=len(texts); texts.append(premise_text(a,b))
                ids[wi,current,j]=index[key]
    return texts,ids


def tests(public,truth):
    labels=[]; stop_rejections=0; wrong_rejections=0
    for row,expected in zip(public,truth):
        label,trace=solve(row); assert label==expected['expected_label']; labels.append(label)
        transitions=sum(not s['stop'] for s in trace)
        assert transitions==expected['depth']
        successors=validate(row)
        result=execute(row,lambda c:successors[c][1] if c in successors else PREMISES)
        assert result['label']==label and verify_proof(row,result)
        stopped=execute(row,lambda c:PREMISES)
        assert stopped['label']==3 and not stopped['valid']; stop_rejections+=1
        bad=next(f['premise_id'] for f in row['facts'] if f['child']!=row['start'])
        rejected=execute(row,lambda c:bad)
        assert rejected['label']==3 and not rejected['valid']; wrong_rejections+=1
        if label==2:
            terminal=trace[-1]['current']
            # Two compatible hidden completions: no parent versus parent=goal.
            assert terminal not in successors
            possible={**row,'facts':row['facts']+[dict(premise_id=PREMISES,child=terminal,parent=row['goal'])]}
            assert solve(possible)[0]==0
    assert Counter(labels)=={0:1000,1:500,2:500}
    return dict(oracle_label_and_depth_checks=len(public),oracle_executor_agreements=len(public),
        false_STOP_rejections=stop_rejections,wrong_premise_rejections=wrong_rejections,
        unknown_TRUE_completion_witnesses=500)


def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); parents=verify_inputs(full=True)
    assert sha(UB23/'RUN-MANIFEST.json')==UB23_MANIFEST
    parents[UB23]=verify_parent(UB23,full=True)
    public,truth,families=generate(); preflight=tests(public,truth)
    texts,feature_ids=feature_catalog(public)
    direct=[direct_input(r) for r in public]
    assert len(public)==2000 and len(families)==500
    train_count=sum(r['split']=='TRAIN' for r in public); assert train_count==800
    assert not {r['text'] for r in direct[:train_count]} & {r['text'] for r in direct[train_count:]}
    train=[]; evaluation=[]
    for i,(row,target) in enumerate(zip(public,truth)):
        label,trace=solve(row)
        record={**target,'world_index':i,'label':label,'oracle_trace':trace}
        (train if row['split']=='TRAIN' else evaluation).append(record)
    schedule=np.stack([np.random.default_rng(stable([SEED,'epoch',e])).permutation(train_count).astype(np.int32)
                       for e in range(EPOCHS)])
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,rr in (('PUBLIC.jsonl',public),('TRAIN-TEACHER.jsonl',train),('EVAL-ORACLE.jsonl',evaluation),
        ('FAMILIES.jsonl',families),('PREMISE-TEXTS.jsonl',texts),('DIRECT-TEXTS.jsonl',direct)):
        jsonl(OUT/name,rr)
    save_npy(OUT/'STATE-FEATURE-IDS.npy',feature_ids); save_npy(OUT/'ROOT-SCHEDULE.npy',schedule)
    write(OUT/'INPUT-AUDIT.json',dict(public_roots=2000,TRAIN_roots=800,EVAL_roots=1200,
        TRAIN_families=200,EVAL_families=300,TRAIN_query_depths=[1,2],EVAL_query_depths=[1,2,3,4,5],
        eval_families_per_depth=60,entities_per_world=NODES,premises_per_world=PREMISES,
        public_currents_enumerated_per_root=NODES-1,unique_premise_contexts=len(texts),
        step_input_generation_uses_oracle_path=False,preflight=preflight,protected_evaluation_opened=False))
    write(OUT/'SEMANTICS.json',dict(identity='FUNCTIONAL-STRICT-CONTAINMENT-v1',
        relation='IN(child,parent): strict acyclic immediate containment; at most one immediate parent per entity; transitive ancestor closure is the query',
        TRUE='Goal reached after supported IN transitions',FALSE='Unreached goal and unique chain ends at publicly complete parent inventory',
        UNKNOWN='Unreached goal and chain ends without observed parent at publicly incomplete inventory; compatible positive and negative completions exist',
        invalid='Wrong premise/premature STOP/cycle yields INVALID, counted incorrect. No fallback, repair, oracle reranking or conversion to UNKNOWN.',
        memory='Current entity, goal, visited entities and supporting premise IDs; deterministic update after an accepted neural choice',
        learned='Scalar premise scorer plus one learned STOP bias; all12 observed premises retained without applicability masks',
        programmed='Entity-coordinate normalization, finite English rendering/parsing, memory update, containment transitivity, post-choice validation and closure-based FALSE/UNKNOWN',
        ancestry='New controlled task; does not redefine or mutate existing BANK CONTAINS/HOLDS semantics',
        train_depth='Maximum queried supported transitions2; STOP is a separate no-inference decision. Incoming distractor can make a global unqueried path one edge longer.',
        limits='External learned premise selection composed with programmed logic; not learned transitivity or unrestricted neural reasoning'))
    inputs={p.name:sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-25',status='FROZEN_BEFORE_ENCODER_OR_FITTING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256=inputs,
        parent_manifest_sha256={str(p):sha(p/'RUN-MANIFEST.json') for p in parents},model_revision=REVISION,
        population='800 TRAIN roots/200 families at query depths1-2;1200 public EVAL roots/300 independent families at depths1-5,60 families each',
        features='Frozen final Q768 + fact768 per current/candidate local English context; all39 non-goal current entities enumerated without oracle trajectories. Direct baseline final Q768+fact/closure768 from full observation.',
        candidate_identity='All12 public facts in shuffled observed order plus STOP13th; no applicability mask, path feature, depth, label or precomputed reachability enters selection',
        training=dict(epochs=EPOCHS,root_batch_size=64,updates_per_arm=EPOCHS*13,
            root_exposures_per_arm=EPOCHS*800,optimizer='AdamW',learning_rate=.001,weight_decay=.01,
            selection='fixed final epoch; no EVAL-driven selection or rescue',seed=SEED,
            selector_loss='Per-root mean CE over TRAIN teacher trajectory decisions, then mean over roots',
            direct_loss='One3-class CE per same TRAIN root',scaling='TRAIN-only moments; selector candidate exposures weighted by1/decisions_per_root, direct one unit/root'),
        architecture='Selector1536->64 GELU dropout.1->1 plus scalar STOP bias,98434 params; direct1536->64 GELU dropout.1->3,98563 params;151032576 frozen backbone',
        inference='Only PUBLIC, frozen features and checkpoints; no oracle/generator import. Predictor commits all public-state logits and complete rollout traces before EVAL-ORACLE scoring.',
        controls='Direct-answer classifier on same roots; untrained selector with identical executor; uniform random selector; deterministic graph evaluator ceiling',
        primary='Exact full-chain success by query depth, teacher-forced edge/STOP accuracy, first failed decision, FALSE/UNKNOWN, proof validity and valid-proof coverage',
        bootstrap=dict(unit='family',replicates=5000,seed_rule='stable([SEED,key])'),
        limitations='Constant menu/entity counts remove easy size cues, but finite grammar and role coordinates supply structure. Symbolic matching solves this task perfectly; a neural success establishes bounded reusable selection, not advantage over rules.',
        replay_tolerances=dict(features=1e-4,probabilities=1e-6),protected_evaluation_opened=False))
    print('DESIGN_FROZEN',len(public),'roots',len(texts),'candidate contexts',flush=True)


if __name__=='__main__': main()
