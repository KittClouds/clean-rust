"""Prospectively freeze one matched terminal-direction teaching comparison."""
import ast
import shutil
import subprocess
import sys
import numpy as np
from common import *
from data import populations,catalogs,replacement_schedule,history_syntax,audit

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    pop=populations(); tr,te,aug,lin,fresh,truth,fam,hist,ht=pop
    texts,ids=catalogs(tr,te,aug,lin,fresh,hist); flags=replacement_schedule(tr,lin); syntax=history_syntax(hist)
    result=audit(pop,texts,ids,flags,syntax)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,values in (('TRAIN-PUBLIC.jsonl',tr),('TRAIN-TEACHER.jsonl',te),('TRAIN-DERIVED-PUBLIC.jsonl',aug),
        ('TRAIN-LINEAGE.jsonl',lin),('PUBLIC-GRAPHS.jsonl',fresh),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',fam),
        ('HISTORICAL-PUBLIC.jsonl',hist),('HISTORICAL-ORACLE.jsonl',ht),('HISTORICAL-SYNTAX.jsonl',syntax)):
        jsonl(OUT/name,values)
    for a in FORMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    for name,value in ids.items(): save_npy(OUT/(name+'-STATE-IDS.npy'),value)
    save_npy(OUT/'TERMINAL-SCHEDULE.npy',flags)
    for source,target in (('ROOT-SCHEDULE.npy','ROOT-SCHEDULE.npy'),('SELECTOR-INITIAL.pt','SELECTOR-INITIAL.pt'),
        ('SELECTOR-SCALER.npz','SELECTOR-SCALER.npz'),('TEACHING-RENDER-SCHEDULE.npy','RENDER-SCHEDULE.npy')):
        shutil.copy2(UB28/source,OUT/target)
    write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=4,stdout=tests.stdout,stderr=tests.stderr))
    write(OUT/'TEACHING-DECISION.json',dict(status='RESOLVED_BEFORE_FIT_AND_EVAL',
        chosen_subset='All200 complete-record terminal TRAIN roots;200 exposures each',
        excluded_subset='Partial-record terminals remain unchanged',
        reason='In an acyclic containment world,Goal->terminal may exclude terminal->Goal even with incomplete records. Restrict derived cases to complete records so original root labels remain semantically valid.',
        replaced_STOP_exposures=40000,retained_original_STOP_exposures=40000,additional_updates=0))
    write(OUT/'MODEL-FACING-ABI.json',dict(identity='UB28-POINTWISE-QUERY-PREMISE-AND-STOP-UNCHANGED',
        text='Premise: {fact}\nQuestion: Which premise gives the immediate container of Entity0? The goal is Entity1.',
        coordinates='Exact old current0,goal1,other public ordinals in ascending order',
        pooling='Final-layer question mean768 + single-premise mean768;frozen UltraBERT and exact original TRAIN scaler',
        architecture='98434parameters:1536->64 GELU/dropout.1->1 plus learned STOP scalar',
        operation='Score all12 visible premises and STOP;no mask,join labels,auxiliary role loss or symbolic selector',
        teacher_only=['gold next-premise ID','STOP target','TRAIN-derived world lineage','root/step indices'],
        diagnostic_only=['EVAL label','branch witness','family ID','counterfactual group'],
        executor='Exact old rejecting executor;fresh two-branch enumeration and endpoint comparison unchanged from39',
        protected_evaluation_opened=False))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-40',status='FROZEN_BEFORE_FITTING_AND_NEW_EVAL_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB28=UB28_MANIFEST,UB39=UB39_MANIFEST),model_revision=REVISION,population=result,
        matched_training=dict(models=list(MODELS),updates_each=2600,epochs=200,root_exposures=160000,decision_exposures=320000,
            root_schedule='Byte-identical UB28/UB25',render_schedule='Byte-identical UB28 TEACHING schedule in both arms;all three forms',
            initialization='Byte-identical UB25 original initialization',seed=SEED,
            scaler='Byte-identical original TRAIN scaler,no refit',optimizer='AdamW,lr.001,weight_decay.01',
            objective='Exact per-root mean next-premise CE;no auxiliary loss',selection='Fixed final epoch200,no EVAL selection',
            CONTROL='Original UB28 direction-taught distribution;must reproduce sealed UB28 TEACHING weights exactly',
            TEACHING='Only eligible terminal menu swapped to TRAIN-derived Goal->terminal fact on50% of STOP exposures;all targets,positives and nonterminal menus unchanged',
            replacement_schedule='Every complete-record terminal TRAIN menu uses its derived context;partial terminals untouched. Exactly200 of400 STOP examples per epoch,40000 across200epochs.'),
        primary='Fresh mixed and reversed-active STOP,edge accuracy,complete worlds and both-world pairs',
        preservation='Original/passive fresh worlds and sealed historical720 functional-containment roots under all three uniform forms plus fixed mixed syntax',
        margins='Gold next-premise score minus learned STOP for edges;STOP minus best premise and incoming Goal->current score for terminals',
        prediction_boundary='Freeze both final heads;commit all fresh/historical public-state logits and rollouts before scoring new EVAL oracle',
        bootstrap=dict(unit='independent paired fresh family or four-root historical family',replicates=5000,seed=SEED),
        feature_policy='Preserve complete UB28 raw-feature catalog as exact prefix;append new texts only;hash-verified cache reuse,no scaler recomputation',
        replay_tolerances=dict(features_absolute=1e-4,checkpoint_parameters=0,scores_absolute=1e-6),
        limits='Critical canonical negative now explicitly taught;fresh menu/world repair,not unseen local text or grammar. Local pointwise encoding does not jointly read surrounding premises. Branch logic remains programmed.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',result,flush=True)

if __name__=='__main__': main()
