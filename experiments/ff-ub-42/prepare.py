"""Prospective freeze of nested-menu pressure, one unmodified frozen selector."""
import ast
import shutil
import subprocess
import sys
from common import *
from data import generate,catalogs,audit

def main():
    for path in HERE.glob('*.py'): ast.parse(path.read_text(encoding='utf-8'))
    assert not OUT.exists(); verify_parent()
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    public,truth,families=generate(); texts,ids=catalogs(public); result=audit(public,truth,families,texts,ids)
    OUT.mkdir(); (OUT/'source').mkdir()
    for p in HERE.glob('*.py'): shutil.copy2(p,OUT/'source'/p.name)
    for n in COUNTS:
        jsonl(OUT/('PUBLIC-'+str(n)+'.jsonl'),public[n]); jsonl(OUT/('EVAL-ORACLE-'+str(n)+'.jsonl'),truth[n])
        save_npy(OUT/('N'+str(n)+'-STATE-IDS.npy'),ids[n])
    jsonl(OUT/'FAMILIES.jsonl',families)
    for a in FORMS: jsonl(OUT/(a+'-TEXTS.jsonl'),texts[a])
    for source,target in (('TEACHING-head.pt','UB40-head.pt'),('SELECTOR-SCALER.npz','SELECTOR-SCALER.npz')):
        shutil.copy2(UB40/source,OUT/target)
    write(OUT/'MODEL-FREEZE.json',dict(identity='UNCHANGED_UB40_TEACHING',training_updates=0,parameters=98434,
        artifacts={n:sha(OUT/n) for n in ('UB40-head.pt','SELECTOR-SCALER.npz')},model_revision=REVISION,
        scaler_refitted=False,head_selection=False,threshold_selection=False))
    write(OUT/'INPUT-AUDIT.json',result)
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',tests=5,stdout=tests.stdout,stderr=tests.stderr))
    write(OUT/'MODEL-FACING-ABI.json',dict(identity='UB40_POINTWISE_INPUT_UNCHANGED_VARIABLE_MENU_WIDTH',
        text='Premise: {fact}\nQuestion: Which premise gives the immediate container of Entity0? The goal is Entity1.',
        feature='Final-layer question768+single-premise768;original TRAIN scaler',
        head='1536->64->1,learned scalar STOP;98434 parameters unchanged',
        candidate_counts=list(COUNTS),STOP_index='len(public facts):12,24,36;scalar value unchanged',
        coordinates='Exact old current0,goal1,other public ordinals ascending;all40 entities retained',
        pooling='Independent candidate encoding;no whole-menu contextual encoding or applicability mask',
        executor='Byte-identical rejecting executor with its existing variable len(facts) STOP index',
        scorer_only=['family','state','local target','graph closure','oracle trace'],protected_evaluation_opened=False))
    selected=sorted(families,key=lambda f:stable([NAMESPACE,'benchmark-family',f['family_id']]))[:6]
    write(OUT/'DESIGN-FREEZE.json',dict(identity='FF-UB-42',status='FROZEN_BEFORE_NEW_EVAL_INFERENCE',
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},
        input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()},
        parents=dict(UB40=UB40_MANIFEST,UB41=UB41_MANIFEST),model_revision=REVISION,namespace=NAMESPACE,seed=SEED,
        training_updates=0,model_or_threshold_selection=False,population=result,
        primary='Mixed-menu both sibling local actions correct/60 at12,24,36 candidates;retention across all sizes',
        fixed_views=list(CONDITIONS),paired_states='Same incoming Goal->Current trap;Other->Current reverses toCurrent->Other',
        intervention='Append two input-only12-premise blocks;original12facts/slots/grammar/question/coordinates/scores remain exact',
        added_distractors='Each block:8 distinct-source incomingCurrent,2 incomingGoal,2 incomingOther;no added sourceCurrent orOther',
        graph_contract='Forty entities;acyclic strictly functional graph;36edges remains within39edge maximum;both sibling final outcomesFALSE',
        invariants=['Every retained pointwise packet and scalar score exact across nested sizes','Unchanged sibling packets andSTOP exact',
            'Terminal STOP margin nonincreasing','CONTINUE winning margin nonincreasing','Strongest invalid score nondecreasing'],
        metrics=['both sibling correctness','STOP andCONTINUE separately','strongest incorrect score and ID','both winning margins',
            'first added invalid score aboveSTOP','first observed false-positive selection','secondary uncorrected rollouts','latency and passes'],
        bootstrap=dict(unit='60 independent families,all sibling/size/grammar conditions kept together',replicates=5000,seed=SEED),
        feature_policy='Exact UB41 text/raw-feature prefix,append only needed public contexts,no scaler change',
        benchmark=dict(family_ids=[f['family_id'] for f in selected],grammar='mixed',repeats=3,warmups=1,
            model_resident=True,cached_features_used=False,batch_size=4,timing='Render through synchronized action selection',
            maximum_score_delta_vs_cache=1e-4,require_exact_action_agreement=True),
        prediction_boundary='Commit every count/view raw score and uncorrected rollout before new EVAL oracle metric scoring',
        replay_tolerances=dict(raw_features_absolute=1e-4,cached_scores_absolute=1e-6),
        limits='Curated finite-grammar40entity menu-pressure test,not arbitrary graph-size or iid extreme-value extrapolation;many canonical local packets reused',
        protected_evaluation_opened=False))
    print('MENU_PRESSURE_DESIGN_FROZEN',result,flush=True)

if __name__=='__main__': main()
