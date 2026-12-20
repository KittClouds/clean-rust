"""Prospectively freeze both arms, exact budgets, primary endpoint and fresh families."""
import ast
import shutil
import subprocess
import sys
import numpy as np
from common import *
from data import generate,catalog,audit,schedule

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds); checks=audit(worlds,truth,families,texts,ids)
    teacher=[dict(**t,arm=arm) for arm in ARMS for t in truth if t['split']=='TRAIN' and t['condition']==ARM_CONDITION[arm]]
    assert len(teacher)==800
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,values in (('PUBLIC-GRAPHS.jsonl',worlds),('FAMILIES.jsonl',families),('TEXTS.jsonl',texts),
        ('TRAIN-TEACHER.jsonl',teacher),('EVAL-ORACLE.jsonl',[r for r in truth if r['split']=='EVAL']),
        ('RETRIEVAL-RECEIPT.jsonl',receipts)): jsonl(OUT/n,values)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    save_npy(OUT/'FAMILY-SCHEDULE.npy',schedule())
    shutil.copy2(UB31/'SCORER-INITIAL.pt',OUT/'SCORER-INITIAL.pt')
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=3,exit_code=tests.returncode,stdout=tests.stdout,stderr=tests.stderr))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-34',status='FROZEN_BEFORE_FITTING_AND_NEW_EVAL_SCORING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parent_manifests=dict(UB31=UB31_MANIFEST,UB32=UB32_MANIFEST,UB33=UB33_MANIFEST),model_revision=REVISION,
        population=checks,architecture='Exact UB31 1536->64 GELU/dropout.1->1 scorer,98433params;frozen151032576parameter UltraBERT;no auxiliary direction labels',
        contrast='Same incident retrieval in both arms;only wrong continuation changes:branch->dead in CONTROL versus goal->branch in TEACHING. Positive packet,target,query,initial branches,nuisance facts,syntax and order remain matched.',
        training=dict(epochs=200,updates_each=1400,families_per_batch=32,worlds_per_full_batch=64,
            family_exposures_each=40000,world_exposures_each=80000,candidate_exposures_each=160000,
            objective='Two-candidate menu CE per world;both sibling worlds share minibatch;no local role/direction loss',
            optimizer='AdamW',lr=.001,weight_decay=.01,initialization='Exact shared UB31 random initial net weights',
            scaler='One TRAIN-only mean/std over equally weighted candidate features in both400-world TRAIN arms;EVAL rows have zero scaler weight',
            sampling='Identical paired-family schedule,dropout/random seed,syntax assignment and exposure budget across arms',
            syntax='Input-only mixed forms fixed per family/candidate;all nine combinations and both labels supported',
            selection='Fixed final epoch200;no EVAL-driven rescue or checkpoint selection'),
        primary='Mixed-syntax EVAL INCIDENT both-correct family pairs and correct branch switches;per-world accuracy',
        regression='Same fresh families with outgoing REFERENCE continuations;all nine uniform grammar-combination views are secondary diagnostics',
        success='Primary TEACHING improves both-correct incident pairs versus CONTROL while preserving outgoing-reference accuracy;report magnitudes and paired family intervals,not only isolated direction metrics',
        prediction_boundary='Freeze checkpoints and shared scaler;commit both heads scores before parsing EVAL oracle',
        bootstrap=dict(unit='independent matched family',replicates=5000,seed=SEED),
        cache_policy='Exact-text raw features from sealed UB33 or UB31;new text uses unchanged UB31 extraction kernel',
        replay_tolerances=dict(features_absolute=1e-4,checkpoint_parameters=0,scores_absolute=1e-6),
        limits='Fresh families and disjoint TRAIN/EVAL coordinates/texts,not unseen grammar or necessarily new historical local contexts. Retrieval supplies join;conditional continuation direction suffices. No learned general composition/search claim.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
