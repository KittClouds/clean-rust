"""Freeze one diagnostic instrument before feature extraction and fitting."""
import ast
import shutil
import subprocess
import sys
import numpy as np
from common import *
from data import generate,catalog,audit,fit_records,QUESTION

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    worlds,truth,families=generate(); texts,ids=catalog(worlds)
    checks=audit(worlds,truth,families,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n,values in (('PUBLIC-GRAPHS.jsonl',worlds),('FAMILIES.jsonl',families),('TEXTS.jsonl',texts),
        ('FIT-TEACHER.jsonl',fit_records(worlds,truth,ids)),('EVAL-ORACLE.jsonl',[r for r in truth if r['split']=='EVAL'])):
        jsonl(OUT/n,values)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    shutil.copy2(UB37/'SHARED_POOL-head.pt',OUT/'SCORER-head.pt')
    shutil.copy2(UB37/'TRAIN-SCALER.npz',OUT/'TRAIN-SCALER.npz')
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=4,exit_code=tests.returncode,stdout=tests.stdout,stderr=tests.stderr))
    write(OUT/'MODEL-FACING-ABI.json',dict(identity='UB37-FIVE-STATEMENT-SHARED-POOL-UNCHANGED',
        compiled_fields=['text','question_start','evidence_spans'],feature_width=1536,
        question=QUESTION,pooling='Exact pinned UB37 kernel: final-layer question mean768 + union mean of all five fact spans768',
        standardization='Byte-identical UB37 TRAIN mean/std;FP32 arithmetic then FP64 probe',
        never_model_input=['family_id','world_id','world_index','split','correct_candidate','witness','candidate_label','join_indices','paths'],
        coarse_retrieval='Same public four-fact continuation channel for both candidates;no candidate-conditioned joins',
        probe='One affine binary logit;1537 parameters;threshold0;menu unrestricted argmax',
        production='Frozen UB37 SHARED_POOL-head;98433parameters;no calibrated binary threshold',
        protected_evaluation_opened=False))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-38',status='FROZEN_BEFORE_FEATURES_FIT_AND_NEW_EVAL_SCORING',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},
        input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},parent_manifest=UB37_MANIFEST,
        model_revision=REVISION,population=checks,
        probe_fit=dict(FIT_families=200,FIT_worlds=400,permutations_per_family=24,candidate_exposures=19200,
            mixed_grammar=True,initialization='All zero affine parameters',parameters=1537,
            objective='mean BCEWithLogits+.5*||W||^2/N;bias unpenalized;fixed C1',
            optimizer='CPU FP64 LBFGS strong_wolfe;max_iter1000,max_eval1250;tol_grad1e-7,tol_change1e-9;history100',
            selection='One fixed fit;no EVAL selection;no scaler refit;no production update',
            credit='Diagnostic is explicitly taught reachability on all pool orders;not a matched production repair'),
        primary='Mixed grammar: balanced public INPUT_ORDER subset,plus all24 permutations per family;local decoding,menus,both-correct paired switches',
        secondary='Nine uniform candidate/pool grammar combinations at public and reverse order;order stability;position and grammar slices',
        family_robustness='Report fraction of EVAL families whose both worlds are correct for every one of24 permutations',
        prediction_boundary='Freeze probe and unchanged production files;commit all logits before reading EVAL oracle in scoring',
        bootstrap=dict(unit='independent paired family,all correlated orders grouped',replicates=5000,seed=SEED),
        replay_tolerances=dict(features_absolute=1e-4,probe_parameters_absolute=1e-10,scores_absolute=1e-6),
        limits='Diagnostic decodability,not internal symbolic joins,information absence,general graph search,unseen grammar or a production repair',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks['unique_texts'],checks['historical_UB37_exact_text_matches'],flush=True)

if __name__=='__main__': main()
