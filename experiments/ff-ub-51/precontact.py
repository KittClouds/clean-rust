"""Prospective fixed-policy freeze; tokenizer-only preparation, no model loading."""
import ast
import shutil
import subprocess
import sys
from common import *
from population import generate,probes,audit
from surfaces import pairs,key,packets
from contrast import alternate
from catalog import build

def packet_occurrences(public,selection,lookup):
    for row in public:
        for c,n in pairs(selection):
            surface=key(c,n)
            for condition in CONDITIONS:
                for phase,current in (('INITIAL',row['start']),('PARTNER_QUERY',row['paired_entity'])):
                    for p in packets(row,current,surface,condition,selection):
                        a=alternate(p);r=lookup[p['text']]
                        yield dict(case_id=row['case_id'],family_id=row['family_id'],surface=surface,condition=condition,
                            phase=phase,premise_id=p['premise_id'],form=p['form'],feature_id=r['feature_id'],parent_cache_member=r['historical'],
                            incidence_eligible=a is not None,alternate_feature_id=None if a is None else lookup[a['text']]['feature_id'])

def main():
    from transformers import AutoTokenizer
    assert not OUT.exists();verify_parent()
    for p in HERE.glob('*.py'):ast.parse(p.read_text())
    tests=subprocess.run([sys.executable,'-B',str(HERE/'tests.py')],capture_output=True,text=True,check=True)
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True)
    selection=read(UB50/'ALIAS-SELECTION.json')
    public,truth,families=generate();ps,pt=probes(selection);result=audit(public,truth,families,selection)
    catalog,groups,ps,sample=build(tokenizer,public,ps,selection);lookup={r['text']:r for r in catalog}
    OUT.mkdir();(OUT/'source').mkdir()
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    for name,value in (('PUBLIC.jsonl',public),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',families),('PROBE-PUBLIC.jsonl',ps),
                       ('PROBE-ORACLE.jsonl',pt),('EVAL-CATALOG.jsonl',catalog),('EVAL-SOURCE-BATCHES.jsonl',groups),
                       ('PUBLIC-PACKET-LEDGER.jsonl',packet_occurrences(public,selection,lookup))):jsonl(OUT/name,value)
    write(OUT/'ALIAS-SELECTION.json',selection);write(OUT/'INPUT-AUDIT.json',result)
    for name in ('MOVING-head.pt','SELECTOR-SCALER.npz','HISTORICAL-PUBLIC.jsonl','HISTORICAL-ORACLE.jsonl','STATISTICS-DEPENDENCY-RECEIPT.json','INSPECTED-WITNESS.json'):
        shutil.copy2(UB50/name,OUT/name)
    for count in COUNTS:
        for tag in ('PUBLIC','ORACLE'):shutil.copy2(UB50/(f'UB42-{tag}-{count}.jsonl'),OUT/(f'UB42-{tag}-{count}.jsonl'))
    timing_families=sorted(families,key=lambda f:stable([NAMESPACE,'timing',f['family_id']]))[:12]
    write(OUT/'TIMING-SELECTION.json',dict(family_ids=[f['family_id'] for f in timing_families],surface='C18_N96',grammar='mixed',
        rule='Input-only hash rank12families,both siblings,3repetitions,one warmup perworkload/lane,counterbalancedR/Qorder'))
    write(OUT/'MODEL-FREEZE.json',dict(status='EXACT_FROZEN_UB48_MOVING_HEAD',artifacts={n:sha(OUT/n) for n in ('MOVING-head.pt','SELECTOR-SCALER.npz')},
        no_training=True,no_threshold_search=True,UB40_remains_canonical=True))
    write(OUT/'REPLAY-SAMPLE.json',dict(known_R_group_ids=sample,new_R_group_ids=[g['group_id'] for g in groups if g['provenance']=='NEW_R'],
        rule='Up to32 known complete source groups per parent by input-only hash rank,plus every new source group;each encoded twice'))
    write(OUT/'TEST-RECEIPT.json',dict(status='PASS',stdout=tests.stdout,stderr=tests.stderr))
    plan=dict(identity='FF-UB-51',status='FROZEN_BEFORE_NEURAL_CONTACT',parent=UB50_MANIFEST,
        question='Can fixed question-relative score contrasts support correct full-menu local STOP/CONTINUE decisions?',
        raw_policy='Original frozen score versus learned STOP;premise wins exact raw tie,original argmax',
        Q_policy='Extract exactly two distinct Entity-digit spans from premise with generic regex. If requested Current absent,incidence-ineligible. Otherwise Other is remaining span,irrespective of direction. Preserve Goal and template;replace only Current question span. Contrast=float64 difference of two FP32 frozen logits. Highest strictly positive contrast wins;zero/negative maximum means STOP;STOP wins zero ties;lowest candidate ID wins positive ties.',
        engineering_credit='Programmed identity-incidence gate rejects unrelated premises. It does not parse direction or choose an outgoing edge. This is a changed inference decision interface,not the unchanged original controller and not a learned relevance test.',
        absent_current='No alternate question or neural contrast;record None. Such premises cannot win Q. Raw R scores every premise,including unrelated.',
        no_eligible_margin='No competing eligible premise:STOP margin is recorded None (unbounded),not fabricated finite value',
        alternate_goal='Alternate Current can equal Goal,retaining Goal1 literally;this is a declared counterfactual question-surface intervention',
        aliases='Exact sealed FF50 selection file reused without new identifier/range search. Every local probe is inspected-catalog history;fresh graph recombination claimed separately.',
        population=result,primary='Q all35 mixed-surface both-sibling actions jointly correct families /60;R same endpoint. Also all35 cell matrices and4views. KnownC17/N16 is inspected local witness,not novel local evidence.',
        effects='Q minus R mean mixed surface-pair success with5000whole-family resamples;all sibling/surface/grammar repeats clustered',
        secondary='Uncorrected two-policy rollouts;initial errors and subsequent STOP failures separate;630finite inspected-grid probes;4320canonical regression executions perpolicy',
        symbolic='Independent graph-rule S ceiling in separate scorer after prediction commitment,never selects learned actions',
        arithmetic='Canonical R4row source provenance,1536D frozen features,originalTRAINscaler,FP32TF32off,64row head. Alternate packet placed at same candidate row,other rows zero unless eligible. No compact packing.',
        inference_collection='Identical pointwise state request shared between experiment arms to collect scores;report cached collection cost separately from genuine canonical cold request',
        timing='12input-hash families,bothsiblings,C18_N96mixed,3reps and1warmup. Resident-model canonical full-source replay R versus Q,alloriginal12plus eligiblealternate packets;deterministic sourcegroup order. Separate feature-cache head timings. CounterbalanceR/Q byfamilyindex+repeat. CUDA synchronized boundaries,peakmemory,actualsequence/batch/paddingcounts,model-load reported separately. No optimization search. Replay checks rawdataset aggregation,not identical wallclock.',
        dispositions=['RELATIVE_EVIDENCE_OPERATIONAL_TRANSFER_SUPPORTED','PAIRWISE_SIGNAL_INSUFFICIENT_FOR_FULL_MENU_POLICY'],
        release='Fresh-process full source/feature/head/prediction/statistics replay and independent hash validation before interpretation. No promotion or repair.',
        training_updates=0,backbone_updates=0,threshold_search=False,protected_evaluation_opened=False,
        source_sha256={p.name:sha(p) for p in HERE.glob('*.py')},input_sha256={p.name:sha(p) for p in OUT.iterdir() if p.is_file()})
    write(OUT/'DESIGN-FREEZE.json',plan)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-PRECONTACT.json'),dict(experiment='FF-UB-51',artifact=str(OUT),
        freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),generation='60freshpairedfamilies',selection='Fixed FF50aliases,input-onlytimingfamilies',
        fitting=False,thresholding=False,diagnostic='630inspected-grid probes',protected_evaluation='CLOSED'))
    print('FF51_FROZEN',result,'catalog',len(catalog),'groups',len(groups),'new',sum(not r['historical'] for r in catalog),flush=True)

if __name__=='__main__':main()
