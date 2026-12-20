"""Freeze new public worlds and the unchanged UB28/UB37 assemblies."""
import ast
import shutil
import subprocess
import sys
import numpy as np
from common import *
from data import generate,local_catalog,pooled_catalog,audit

def main():
    for p in HERE.glob('*.py'): ast.parse(p.read_text(encoding='utf-8-sig'))
    assert not OUT.exists(); verify_parent()
    test=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    w,t,f=generate(); local,ids=local_catalog(w); pooled,pids=pooled_catalog(w)
    result=audit(w,t,f,local,ids,pooled,pids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for name,values in (('PUBLIC-GRAPHS.jsonl',w),('EVAL-ORACLE.jsonl',t),('FAMILIES.jsonl',f),('TEXTS.jsonl',pooled)):
        jsonl(OUT/name,values)
    for a in FORMS: jsonl(OUT/(a+'-TEXTS.jsonl'),local[a])
    save_npy(OUT/'STATE-FEATURE-IDS.npy',ids)
    with (OUT/'FEATURE-IDS.npz').open('xb') as h: np.savez(h,**pids)
    for source,target in ((UB28/'TEACHING-head.pt','SELECTOR-head.pt'),(UB28/'SELECTOR-SCALER.npz','SELECTOR-SCALER.npz'),
        (UB37/'SHARED_POOL-head.pt','SCORER-head.pt'),(UB37/'TRAIN-SCALER.npz','TRAIN-SCALER.npz')):
        shutil.copy2(source,OUT/target)
    write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=5,stdout=test.stdout,stderr=test.stderr))
    write(OUT/'MODEL-FACING-ABI.json',dict(identity='EXACT-UB28-LOCAL-SELECTOR-REUSED-UNDER-BRANCH-ENUMERATION',
        query='Which premise gives the immediate container of Entity0? The goal is Entity1.',
        local_input='One visible premise jointly encoded with exact old question;all12 individually scored;learned scalar STOP competes unchanged',
        coordinates='Exact UB28:current first,goal second,then remaining public ordinal IDs in ascending order;no path or selected join',
        local_feature='Frozen final question768+single-premise768;old TRAIN-only scaler;98434parameter selector including STOP',
        pooled_comparator='Exact UB37 SHARED_POOL five-statement1536D ABI,98433parameter scorer and scaler;no refit',
        never_model_input=['family_id','world_id','oracle_trace','witness','correct_candidate','applicability_mask','graph_join','branch_result'],
        programmed=['two initial branch enumeration','public coordinate remapping','working memory','edge verification','goal detection','terminal closure','branch-result comparison'],
        executor_source_sha256=sha(HERE/'executor.py'),global_semantics='Three-transition directed reachability;Start fork is outside old global functional-containment contract',
        preserved_local_contract='Never query Start or Goal;every queried branch state has at most one outgoing edge',
        protected_evaluation_opened=False))
    artifacts={n:sha(OUT/n) for n in ('SELECTOR-head.pt','SELECTOR-SCALER.npz','SCORER-head.pt','TRAIN-SCALER.npz')}
    write(OUT/'MODEL-FREEZE.json',dict(identity='FF-UB-39',artifacts=artifacts,training_updates=0,backbone_frozen=True,
        selector_parent=UB28_MANIFEST,pooled_parent=UB37_MANIFEST,learned_STOP_retained=True))
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-39',status='FROZEN_BEFORE_NEW_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB28=UB28_MANIFEST,UB37=UB37_MANIFEST,UB38=UB38_MANIFEST),model_revision=REVISION,population=result,
        inference='No fitting;exact old selectors/scalers. Every state scores all12 premises plus unchanged learned STOP;reject invalid selection without correction. Both branch results must be valid for a whole-world choice.',
        conditions=list(CONDITIONS),pooled_orders=list(ORDERS),
        primary='Mixed grammar,public pool INPUT_ORDER:whole-world first choice and both-world family correctness;local first/second operation,terminal STOP,first failures,proof validity',
        secondary='Three uniform grammar forms and reversed four-fact pooled order;sequential invariance to excluded pool order is mechanical',
        feature_policy='Pointwise raw cache reuse only on exact hash-verified UB28 text;absent texts use pinned UB26 kernel;pooled features newly encoded with pinned UB37 kernel',
        public_state_precompute='38 non-Start/non-Goal public vertices per world,not teacher-path enumeration;all12 premises kept at every state',
        cost_benchmark=dict(worlds=12,families=6,selection='First six prospective family IDs in frozen input order',conditions=list(CONDITIONS),
            cache='Uncached online encoder/head/rollout for both assemblies,shared loaded frozen encoder;batch4;warmup first input menu and pooled pair;no oracle reads',
            report='Raw per-world timings,median/p95,encoded sequences,tokens and encoder forward batches;precomputation costs separate',
            caveat='Different supervision,encodings,engineered branch enumeration and compute budgets;not neural necessity or learned planning'),
        prediction_boundary='Commit full public-state logits and branch traces for all conditions before EVAL oracle scoring',
        bootstrap=dict(unit='paired independent family',replicates=5000,seed=SEED),
        replay_tolerances=dict(features_absolute=1e-4,scores_absolute=1e-6),training_updates=0,
        protected_evaluation_opened=False))
    print('DESIGN_FROZEN',result,flush=True)

if __name__=='__main__': main()
