"""Freeze single-candidate curriculum and fresh co-primary evaluation before fitting."""
import ast
import shutil
import subprocess
import sys
import numpy as np
from common import *
from data import generate,catalog,audit,rotation

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    t=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds); checks=audit(worlds,truth,families,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    shutil.copytree(HERE/'preflight-v00',OUT/'engineering-preflight-v00')
    for n,values in (('PUBLIC-GRAPHS.jsonl',worlds),('FAMILIES.jsonl',families),('TEXTS.jsonl',texts),
        ('EVAL-ORACLE.jsonl',[r for r in truth if r['split']=='EVAL']),('RETRIEVAL-RECEIPT.jsonl',receipts)): jsonl(OUT/n,values)
    for n in ('TRAIN-TEACHER.jsonl','SCORER-INITIAL.pt','TRAIN-SCALER.npz','FAMILY-SCHEDULE.npy','CONTROL-head.pt','TEACHING-head.pt'):
        shutil.copy2(UB34/n,OUT/n)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    save_npy(OUT/'NEGATIVE-ROTATION.npy',rotation())
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=3,exit_code=t.returncode,stdout=t.stdout,stderr=t.stderr))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-35',status='FROZEN_BEFORE_FITTING_AND_NEW_EVAL_SCORING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        engineering_sha256={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in (OUT/'engineering-preflight-v00').rglob('*') if p.is_file()},
        parent_manifest=UB34_MANIFEST,model_revision=REVISION,population=checks,
        architecture='Exact UB31/34 98433parameter1536->64 GELU/dropout.1->1 scorer;frozen151032576parameter UltraBERT',
        fixed_training=dict(TRAIN_families=200,epochs=200,updates=1400,families_per_batch=32,
            total_family_exposures=40000,total_world_exposures=80000,total_candidate_exposures=160000,
            objective='Menu CE;paired siblings stay together;one construction per family/epoch',
            optimizer='AdamW,lr.001,weight_decay.01',initialization='Byte-identical UB34 initial net checkpoint',
            random_seed=SEED,scaler='Byte-identical shared UB34 TRAIN-only scaler;no refit',
            family_sequence='Byte-identical UB34 FAMILY-SCHEDULE.npy',
            rotation='(epoch+family_index)%2;0=REFERENCE,1=INCIDENT;100families of each per epoch;100epochs per construction per family',
            input='Exact UB34 TRAIN grammar,text and raw feature vectors;no new TRAIN worlds',
            selection='Fixed final epoch200;no EVAL-dependent tuning,threshold or checkpoint selection'),
        comparators='Two sealed UB34 head files copied unchanged;no comparator training',
        co_primary=['Fresh mixed REFERENCE both-correct family pairs and choice accuracy','Fresh mixed INCIDENT both-correct family pairs and choice accuracy'],
        joint='All four worlds correct within a matched EVAL family;report joint as well as both co-primary endpoints',
        secondary='All nine uniform grammatical combinations,margin distributions and first failed menu per correct-packet grammar;all views reuse60families',
        full_survival='All co-primary and all nine secondary choice/pair endpoints perfect on this panel;otherwise report primary or partial residuals explicitly',
        prediction_boundary='Freeze new head;commit all three heads scores before parsing EVAL oracle',
        cache_policy='Verified exact-text UB34 raw vectors take precedence so TRAIN feature bytes remain identical;new contexts use unchanged UB31 extraction kernel',
        bootstrap=dict(unit='independent paired family',replicates=5000,seed=SEED),
        replay_tolerances=dict(features_absolute=1e-4,checkpoint_parameters=0,scores_absolute=1e-6),
        limits='Fresh EVAL family/whole-graph identities;historical exact local text overlap disclosed. All grammar taught,join programmed,conditional continuation direction sufficient. No new generic composition/search claim.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
