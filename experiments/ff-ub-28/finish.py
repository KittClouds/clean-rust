"""Fresh-process training, feature, proof and metric replay; immutable seal."""
import time
from collections import defaultdict
import numpy as np
from common import *

def replay():
    from prepare import population,catalog,render_schedules,audit
    from extract import encode
    from run import fit
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    assert sha(HERE/'executor.py')==sha(UB25/'source'/'executor.py')
    public,oracle,families=population(); texts,ids=catalog(public); renders=render_schedules(public)
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and oracle==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and np.array_equal(ids,np.load(OUT/'STATE-FEATURE-IDS.npy'))
    for model,v in renders.items(): assert np.array_equal(v,np.load(OUT/(model+'-RENDER-SCHEDULE.npy')))
    for n in ('TRAIN-TEACHER.jsonl','ROOT-SCHEDULE.npy','SELECTOR-INITIAL.pt','SELECTOR-SCALER.npz'):
        assert sha(OUT/n)==sha(UB25/n)
    assert audit(public,oracle,families,texts,ids,renders)==read(OUT/'INPUT-AUDIT.json')
    feature_deltas={}
    for a in ARMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
        sample=sorted(range(len(raw)),key=lambda i:stable(['UB28-replay',a,i]))[:24]
        fresh,_=encode(a,sample); delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
        assert delta<=1e-4,delta; feature_deltas[a]=delta
    fits={m:fit(m,replay=True) for m in MODELS}
    preds,logits,_=compute(); logit_deltas={}
    for key,pred in preds.items():
        assert pred==list(rows(OUT/(key+'-PREDICTIONS.jsonl')))
        delta=float(np.max(np.abs(logits[key]-np.load(OUT/(key+'-LOGITS.npy')))))
        assert delta<=1e-6; logit_deltas[key]=delta
    truth=list(rows(OUT/'TRAIN-TEACHER.jsonl'))+oracle
    m,errors=calculate(public,truth,preds,logits)
    assert m==read(OUT/'METRICS.json') and errors==list(rows(OUT/'ERRORS.jsonl'))
    # Independent confusion, teacher edge/STOP and complete/partial pair arithmetic.
    for key in preds:
        for d in (3,4,5):
            cm=np.zeros((3,4),int); decisions=defaultdict(int); pairs=defaultdict(dict)
            for t in oracle:
                if t['depth']!=d: continue
                wi=t['world_index']; p=preds[key][wi]; ok=p['label']==t['label']
                cm[t['label'],p['label']]+=1; pairs[t['family_id']][(t['kind'],t['contract'])]=ok
                for s in t['oracle_trace']:
                    k='STOP' if s['stop'] else 'edge'; decisions[k+'_support']+=1
                    decisions[k+'_correct']+=int(logits[key][wi,s['current']].argmax()==s['target'])
            target=m['arms'][key][str(d)]
            assert cm.tolist()==target['confusion_TFU_by_TFU_INVALID']
            assert dict(decisions)==target['teacher_forced_nextsteps']
            assert sum(v['unreachable_goal','complete'] and v['unreachable_goal','partial'] for v in pairs.values())==target['completeness_pairs_both_correct']
            assert sum(v['positive_control','complete'] and v['positive_control','partial'] for v in pairs.values())==target['positive_controls_both_correct']
    return dict(status='PASS',fresh_process=True,public_roots_regenerated=1520,new_EVAL_roots_regenerated=720,
        matched_worlds_initialization_scaler_and_root_order_exact=True,render_schedules_and_exposure_census_exact=True,
        sampled_features_per_form=24,feature_max_abs_differences=feature_deltas,training_replays=fits,
        all_rollout_traces_exact=True,logit_max_abs_differences=logit_deltas,
        all_metrics_errors_and_bootstraps_exact=True,independent_depth_confusions_steps_and_pairs=18,
        parent_and_executor_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json')
    fits={a:read(OUT/(a+'-FIT.json')) for a in MODELS}; extraction=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-28: teaching relationship direction','',
        'Two newly trained original-architecture selectors differ only in the schedule of premise wording. CONTROL receives original inside and passive contained-by forms; TEACHING also receives reversed-active contains. No role labels, role probe, applicability mask or auxiliary objective is installed. The pretrained UltraBERT encoder and the deterministic UB-25 executor remain unchanged.','',
        '## Prospective matched comparison','',
        'Both arms use the exact800 original UB-25 TRAIN roots/200 families, supported query depths1–2, exact SELECTOR-INITIAL checkpoint, exact original TRAIN scaler and exact200-epoch root schedule. The selector has98434 parameters:1536->64 GELU/dropout0.1->1 plus learned scalar STOP. AdamW uses lr0.001/weight decay0.01. Both complete2600 updates,160000 root exposures and320000 teacher-state exposures. The original loss averages next-premise CE across each root’s teacher trajectory and then across roots in a batch. There is no target/objective change.','',
        'One syntax is assigned by an input-only case-hash rotation to each root/epoch. Every teacher state and all12 candidates for that root use the assigned syntax; the correct premise ID and STOP target remain unchanged. Root order, teacher-state shapes, seed and dropout-call schedule match between arms. The TEACHING arm spends its existing budget across three forms rather than adding updates. Final epoch200 is selected prospectively for both.','',
        '| Model | Original root exposures | Passive root exposures | Reversed-active root exposures | Updates |',
        '|---|---:|---:|---:|---:|']
    for model in MODELS:
        r=audit['render_exposures'][model]['root_exposures']
        lines.append(f"| {model} | {r.get('original',0)} | {r.get('passive',0)} | {r.get('contains',0)} | 2600 |")
    lines+=['','The INPUT-AUDIT additionally gives decision and STOP exposures by form; root exposures and step exposures are distinct. The initial parameter digest and unchanged scaler hash are recorded in both FIT receipts.','',
        '## Fresh transfer population and boundary','',
        'Evaluation contains720 independent public synthetic roots in180 new seed families,60 families at each supported query depth3,4,5. Each family supplies positive TRUE controls under complete/partial contracts and an unreachable FALSE/UNKNOWN pair. All40 entities and all12 shuffled premises are retained, including an incoming-edge wrong turn and unrelated goal occurrence. All39 public non-goal current states are catalogued without consulting a gold trajectory. Evaluation seeds and full ordinal-world records are disjoint from prior panels.','',
        'Every frozen head is scored under all three forms on the same canonical worlds, candidate IDs and order. The input-only worker commits all six collections of public-state logits and complete rollout traces before parsing new evaluation oracle labels. Wrong premises and premature STOP remain INVALID; the executor never replaces a choice or supplies a missing step. Transitivity, memory, proof checks and closure-based FALSE/UNKNOWN remain programmed.','',
        f"Local contexts remain familiar: {audit['local_contexts']['TRAIN_unique']} distinct canonical TRAIN candidate contexts, {audit['local_contexts']['EVAL_unique']} on evaluation teacher states, {audit['local_contexts']['overlap']} shared. The worlds and longer executions are new; this does not establish novel local semantics or unseen grammar. All three finite syntax forms were taught to TEACHING.",'',
        '## Full valid-chain success','',
        '| Model / form | Depth3 /240 | Depth4 /240 | Depth5 /240 | All /720 |','|---|---:|---:|---:|---:|']
    for model in MODELS:
        for a in ARMS:
            r=m['arms'][model+'-'+a]
            lines.append(f"| {model} / {a} | {r['3']['correct']} | {r['4']['correct']} | {r['5']['correct']} | {r['ALL']['correct']} |")
    lines+=['','| Model / form | Edge choices /2880 | STOP /360 | FALSE/UNKNOWN pairs /180 | TRUE-control pairs /180 | Valid proof coverage /720 |',
        '|---|---:|---:|---:|---:|---:|']
    for model in MODELS:
        for a in ARMS:
            r=m['arms'][model+'-'+a]['ALL']; s=r['teacher_forced_nextsteps']
            lines.append(f"| {model} / {a} | {s['edge_correct']} | {s['STOP_correct']} | {r['completeness_pairs_both_correct']} | {r['positive_controls_both_correct']} | {r['valid_proof_coverage']['valid']} |")
    lines+=['','Teacher-forced choices test all gold decision states even after an autonomous rollout would already have failed. Full-chain success and valid-proof coverage use actual uncorrected rollouts. Conditional proof validity is guaranteed by the rejecting executor; coverage is measured. METRICS.json retains every depth confusion, margin quantile, first-error position, direction failure, family accuracy and denominator. ERRORS.jsonl retains each failed public world and complete trace.','',
        '## Paired family differences','']
    for a in ARMS:
        e=m['paired_teaching_minus_control'][a]['ALL']
        lines.append(f"- {a}: TEACHING minus CONTROL {100*e['estimate']:+.2f}pp, paired family-bootstrap95% interval [{100*e['lo95']:+.2f},{100*e['hi95']:+.2f}],180 families/5000replicates.")
    teaching=m['arms']['TEACHING-contains']['ALL']['accuracy']; control=m['arms']['CONTROL-contains']['ALL']['accuracy']
    preserved=min(m['arms']['TEACHING-'+a]['ALL']['accuracy'] for a in ('original','passive'))
    disposition='DIRECTION_TEACHING_REPAIR_SURVIVES' if teaching-control>=.1 and preserved>=.95 and teaching>=.95 else 'BOUNDED_DIRECTION_TEACHING_REPAIR_INSUFFICIENT'
    lines+=['','## Disposition','',f'**{disposition}**','']
    if disposition=='DIRECTION_TEACHING_REPAIR_SURVIVES':
        lines.append('Under this matched comparison, grammatical-direction exposure teaches the original next-premise objective to use the frozen feature surface for reversed-active selection while retaining the tested long-chain competence. This is a teaching-distribution repair of the complete selector assembly. It is not proof of unrestricted grammatical understanding, learned transitivity, causal identification of an internal word-order feature, or superiority over exact symbolic matching.')
    else:
        lines.append('This one fixed rendering-exposure intervention does not meet the recorded descriptive standard for a strong preserved directional repair. The role probe remains evidence of feature accessibility; no role objective, rescue run or architectural replacement is introduced here.')
    lines+=['','## Costs, replay and identity','']
    for model,r in fits.items():
        lines.append(f"- {model}: {r['seconds']:.3f}s training; peak CUDA allocation {r['cuda_peak_allocated_bytes']/2**20:.1f}MiB; final TRAIN accuracies {r['training_curve'][-1]['TRAIN_teacher_state_accuracy']}.")
    lines.append(f"Frozen raw-feature reuse/extraction took {extraction['total_seconds']:.3f}s. EXTRACTION.json binds cached raw rows to sealed parent files and records missing-row encoding costs. INFERENCE-COST.json records all six head/rollout timings. No backbone parameter is trained.")
    lines+=['','Fresh-process replay regenerates the new public worlds and oracle, reproduces render schedules and exposure counts, verifies exact parent TRAIN/init/scaler/root-order bytes, re-encodes24 feature rows per syntax, retrains both fixed arms and requires exact parameter/curve equality, then reproduces every logit, rollout, metric, error and paired bootstrap. Independent depth arithmetic checks18 confusion/step/pair groups. REPLAY.json records all differences. Protected evaluation stays unopened.','',
        f'UB-25 manifest:`{UB25_MANIFEST}`. UB-26:`{UB26_MANIFEST}`. UB-27:`{UB27_MANIFEST}`. Frozen model revision:`{REVISION}`. RUN-MANIFEST.json binds every package file; RELEASE-IDENTITY.json binds the manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,scope='One matched two-arm original-objective rendering-teaching experiment;all syntax taught,new longer public worlds',
        executor_modified=False,backbone_modified=False,role_labels_used=False,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start
    write(OUT/'REPLAY.json',r); report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-28',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parents=dict(UB25=UB25_MANIFEST,UB26=UB26_MANIFEST,UB27=UB27_MANIFEST),
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-28-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
