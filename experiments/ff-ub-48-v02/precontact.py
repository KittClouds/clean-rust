"""Prospective freeze before feature extraction, fitting or evaluation contact."""
import ast
import shutil
from common import *
from population import generate,train_states,audit
from catalog import training,evaluation

def main():
    import numpy as np
    from transformers import AutoTokenizer
    assert not OUT.exists();verify_parent()
    for file in HERE.glob('*.py'):ast.parse(file.read_text(encoding='utf-8'))
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True,trust_remote_code=True)
    public,truth,families=generate();states,schedule=train_states();result=audit(public,truth,families,states,schedule)
    train_catalog,train_batches,ids=training(tokenizer,states);eval_catalog,eval_batches=evaluation(tokenizer,public)
    # Entire critical identifiers and held-out query inputs remain absent from TRAIN derivations.
    import re
    assert not any(re.search(r'container of Entity(?:17|90)\?',r['text']) for r in train_catalog)
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),
                       ('TRAIN-DERIVED-STATES.jsonl',states),('TRAIN-CATALOG.jsonl',train_catalog),('EVAL-CATALOG.jsonl',eval_catalog),
                       ('TRAIN-SOURCE-BATCHES.jsonl',train_batches),('EVAL-SOURCE-BATCHES.jsonl',eval_batches)):
        jsonl(OUT/name,value)
    save_npy(OUT/'ANCHOR-SCHEDULE.npy',schedule);save_npy(OUT/'MOVING-STATE-IDS.npy',ids)
    for name in ('TRAIN-PUBLIC.jsonl','TRAIN-TEACHER.jsonl','TRAIN-LINEAGE.jsonl','TRAIN-DERIVED-PUBLIC.jsonl',
        'TRAIN-STATE-IDS.npy','AUGMENTED-STATE-IDS.npy','ROOT-SCHEDULE.npy','RENDER-SCHEDULE.npy','TERMINAL-SCHEDULE.npy',
        'SELECTOR-SCALER.npz','SELECTOR-INITIAL.pt'):
        shutil.copy2(UB40/name,OUT/name)
    shutil.copy2(UB40/'TEACHING-head.pt',OUT/'UB40-head.pt')
    for form in FORMS:shutil.copy2(UB40/(form+'-FEATURES.npy'),OUT/(form+'-FEATURES.npy'))
    for name in ('HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','STATISTICS-DEPENDENCY-RECEIPT.json'):
        shutil.copy2(UB47/name,OUT/name)
    for n in COUNTS:
        for tag in ('PUBLIC','ORACLE'):shutil.copy2(UB47/(f'UB42-{tag}-{n}.jsonl'),OUT/(f'UB42-{tag}-{n}.jsonl'))
    write(OUT/'INPUT-AUDIT.json',result)
    replay={}
    for domain,batches in (('TRAIN',train_batches),('EVAL',eval_batches)):
        replay[domain]=sorted(g['group_id'] for kind in ('KNOWN_R','NEW_R_SOURCE') for g in
            sorted((x for x in batches if x['provenance']==kind),key=lambda x:stable([NAMESPACE,'replay',domain,x['identity']]))[:64])
    write(OUT/'REPLAY-SAMPLE.json',replay)
    plan=dict(identity='FF-UB-48',status='FROZEN_BEFORE_FEATURE_EXTRACTION_AND_FITTING',parent=UB47_MANIFEST,
        primary='MOVING held-out familiar17 AND held-out unseen90 mixed paired correctness,60 independent families each',
        arms=dict(CONTROL='Reproduce UB40 TEACHING exactly',MOVING='Same800roots/1600states;renderCurrent0,9,80 by fixed root/epoch rotation'),
        teaching_anchors=list(ANCHORS),evaluation_groups=GROUPS,heldout_query_inputs_in_TRAIN=False,
        exposure_schedule='(epoch + hash(namespace,anchor,publicRootCaseID)) mod3;root members share anchor;does not use decision labels',
        budget=dict(epochs=200,updates=2600,root_exposures=160000,decision_exposures=320000,parameters=98434),
        optimizer=dict(name='AdamW',lr=.001,weight_decay=.01),seed=SEED,loss='Original per-root mean menu cross-entropy',
        selection='Fixed final epoch200;no EVAL model selection,threshold tuning or repair',
        scaling='Original UB28 scaler byte-identical;no refitting',
        decoy='Shifted query assigns Entity0 to first public nuisance subject disconnected from Current/Goal. Current0 control retains same semantic distractor under its canonical nonzero alias. This is an input-only injective permutation,not an applicability mask.',
        surface='Nonquery identifiers otherwise historical2..39;Goal1. Reframe Current and decoy consistently at every visited state.',
        arithmetic='Canonical R only. Known packets inherit UB47 complete batches and slots;new inputs hash-sort into fixed4-row source batches with natural padding and explicit filler. Original64-row evaluation head;FP32 TF32off.',
        feature_custody='TRAIN extraction and fitting finish,checkpoints commit,then EVAL extraction. Public tokenizer audits happen before fitting. Historical local-text overlap is not excluded and must be reported.',
        population=dict(independent_groups=5,families_per_group=60,total_families=300,initial_decisions_per_arm=2400,grammar=list(CONDITIONS)),
        strong_pass='All MOVING groups mixed60/60,all shifted Entity0decoys rejected,canonical historical competence preserved. Additional all-grammar robustness reported separately.',
        dispositions=['GENERALIZED_MOVING_CURRENT_REPAIR_SUPPORTED','TAUGHT_ANCHOR_REPAIR_ONLY','PARTIAL_MOVING_CURRENT_REPAIR','HEAD_ONLY_REPAIR_UNSUCCESSFUL','CANONICAL_PRESERVATION_REGRESSION'],
        statistics=dict(bootstrap_resamples=5000,seed=stable([NAMESPACE,'bootstrap']),unit='whole families within each independent group;keep arm/sibling/grammar together',interval='95% exact Clopper-Pearson for paired families'),
        regressions='Canonical720 historical functional roots and UB42 nested12/24/36 menus under4views;report separately',
        replay='Recreate both fits exactly,regenerate inputs/manifests,predeclared sampled R encoder batches,all scores/traces/metrics;independent hash validation',
        protected_evaluation_opened=False,backbone_updates=0,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-48',artifact=str(OUT),freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),
        generation='300new families in5 independent groups;originalTRAIN roots rerendered',fitting='Two heads authorized after freeze;no backbone fitting',
        selection='Fixed epoch200 and anchors,public-only schedules',thresholding=False,diagnostic_inspection='Tokenizer/semantic audits only',protected_evaluation='CLOSED'))
    print('FF48_FROZEN',result,'TRAIN',len(train_catalog),len(train_batches),'EVAL',len(eval_catalog),len(eval_batches),flush=True)

if __name__=='__main__':main()
