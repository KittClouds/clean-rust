"""Freeze data, protocol, all executable source and unchanged production bytes."""
import ast
import shutil
import subprocess
import sys
from common import *
from data import generate,catalog,audit

def main():
    import numpy as np
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds); checks=audit(worlds,truth,families,texts,ids)
    train=[]
    for t in truth:
        if t['split']!='TRAIN': continue
        for view in VIEWS[:-1]:
            for candidate in (0,1):
                train.append(dict(split='TRAIN',family_id=t['family_id'],world_index=t['world_index'],
                    view=view,candidate=candidate,feature_id=int(ids[view][t['world_index'],candidate]),
                    label=int(candidate==t['correct_candidate'])))
    assert len(train)==4320
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,values in (('PUBLIC-GRAPHS.jsonl',worlds),('FAMILIES.jsonl',families),('TEXTS.jsonl',texts),
        ('TRAIN-TEACHER.jsonl',train),('EVAL-ORACLE.jsonl',[t for t in truth if t['split']=='EVAL']),
        ('RETRIEVAL-RECEIPT.jsonl',receipts)): jsonl(OUT/name,values)
    with (OUT/'FEATURE-IDS.npz').open('xb') as f: np.savez(f,**ids)
    shutil.copy2(UB31/'LOOKAHEAD-head.pt',OUT/'SCORER-head.pt')
    shutil.copy2(UB31/'TRAIN-SCALER.npz',OUT/'TRAIN-SCALER.npz')
    write(OUT/'INPUT-AUDIT.json',checks)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',command=[sys.executable,'-B',str(HERE/'tests.py')],
        exit_code=tests.returncode,stdout=tests.stdout,stderr=tests.stderr,tests=3))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-33',status='FROZEN_BEFORE_FITTING_AND_NEW_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB31=UB31_MANIFEST,UB32=UB32_MANIFEST),model_revision=REVISION,population=checks,
        input='Exact UB31 question768D plus joint two-fact768D;exact UB31 TRAIN scaler;incident retrieval from UB32 unchanged',
        diagnostic=dict(parameters=1537,objective='meanBCEWithLogits+.5*||W||^2/N',C=1,
            optimizer='CPU FP64 LBFGS,strong_wolfe,max_iter1000,max_eval1250,tol_grad1e-7,tol_change1e-9',
            initialization='Zero weights and bias',threshold=0,TRAIN_examples=4320,
            family_weighting='Equal36 supervised packets per TRAIN family;all nine forms;no mixed duplicate loss'),
        endpoints=['EVAL local BA/accuracy/macroF1 per grammar combination','Menu argmax accuracy per nine uniform-combination views and mixed',
            'Both-correct paired worlds,any switch,both wrong','Frozen UB31 menu metrics on identical packets','False certainty not applicable to binary direction task'],
        baselines='Goal mentions tie;input-only finite direction rule correctness ceiling;production scalar has no calibrated absolute binary threshold',
        prediction_boundary='Commit probe and production scores before reading EVAL oracle;no EVAL fitting,calibration or selection',
        bootstrap=dict(unit='independent family',replicates=5000,seed=SEED),
        cache_policy='Reuse exact sealed UB31 text features only;new text uses unchanged UB31 extraction kernel',
        replay_tolerances=dict(features_absolute=1e-4,scores_absolute=1e-6,probe_refit_absolute=1e-10),
        limits='Taught constructions only;single initial valid outward edge and structural incident retrieval already supply the join. Decoding cannot isolate general two-edge composition from continuation direction in this restricted population. No production repair,no learned search,no unseen grammar claim.',
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',checks,flush=True)

if __name__=='__main__': main()
