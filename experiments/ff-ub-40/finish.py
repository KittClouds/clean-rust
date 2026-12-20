"""Complete matched-fit, independent graph/proof and metric replay before seal."""
import time
import numpy as np
from common import *

def closure_choice(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    choices=[c for c in (0,1) if reach[row['edges'][c]['destination'],row['goal']]]
    assert len(choices)==1; return choices[0]

def replay():
    from data import populations,catalogs,replacement_schedule,history_syntax,audit
    from extract import encode
    from run import fit
    from predict import compute
    from score import calculate,committed
    check_freeze(); verify_parent(); committed()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    pop=populations(); tr,te,aug,lin,fresh,truth,fam,hist,ht=pop
    texts,ids=catalogs(tr,te,aug,lin,fresh,hist); flags=replacement_schedule(tr,lin); syntax=history_syntax(hist)
    for name,values in (('TRAIN-PUBLIC.jsonl',tr),('TRAIN-TEACHER.jsonl',te),('TRAIN-DERIVED-PUBLIC.jsonl',aug),
        ('TRAIN-LINEAGE.jsonl',lin),('PUBLIC-GRAPHS.jsonl',fresh),('EVAL-ORACLE.jsonl',truth),('FAMILIES.jsonl',fam),
        ('HISTORICAL-PUBLIC.jsonl',hist),('HISTORICAL-ORACLE.jsonl',ht),('HISTORICAL-SYNTAX.jsonl',syntax)):
        assert values==list(rows(OUT/name)),name
    for name,value in ids.items(): assert np.array_equal(value,np.load(OUT/(name+'-STATE-IDS.npy')))
    assert np.array_equal(flags,np.load(OUT/'TERMINAL-SCHEDULE.npy'))
    assert audit(pop,texts,ids,flags,syntax)==read(OUT/'INPUT-AUDIT.json')
    for source,target in (('ROOT-SCHEDULE.npy','ROOT-SCHEDULE.npy'),('SELECTOR-INITIAL.pt','SELECTOR-INITIAL.pt'),
        ('SELECTOR-SCALER.npz','SELECTOR-SCALER.npz'),('TEACHING-RENDER-SCHEDULE.npy','RENDER-SCHEDULE.npy')):
        assert sha(UB28/source)==sha(OUT/target)
    refits={arm:fit(arm,replay=True) for arm in MODELS}
    assert refits['CONTROL']['initial_state_sha256']==refits['TEACHING']['initial_state_sha256']
    deltas={}
    for a in FORMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); prior=np.load(UB28/(a+'-FEATURES.npy'),mmap_mode='r')
        assert np.array_equal(raw[:len(prior)],prior)
        sample=sorted(range(len(raw)),key=lambda i:stable(['UB40-replay',a,i]))[:24]
        fresh_raw,_=encode(a,sample)
        delta=max(float(np.max(np.abs(fresh_raw[i]-raw[i]))) for i in sample); assert delta<=1e-4
        deltas[a]=delta
    pred,logits,scores,_=compute(); saved_scores=np.load(OUT/'CATALOG-SCORES.npz'); logit_deltas={}
    for arm in MODELS: assert np.array_equal(saved_scores[arm],scores[arm])
    for name,values in pred.items():
        file=name.replace('|','-'); assert values==list(rows(OUT/(file+'-PREDICTIONS.jsonl')))
        delta=float(np.max(np.abs(logits[name]-np.load(OUT/(file+'-LOGITS.npy')))))
        assert delta<=1e-6; logit_deltas[name]=delta
    m,e=calculate(pred,logits,scores)
    assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    certificates=0
    proofcheck=frozen('finish',UB39).check_certificate
    for arm in MODELS:
        for c in CONDITIONS:
            name=arm+'|FRESH|'+c; good=[]; edge_correct=stop_correct=0
            for wi,(row,t,p) in enumerate(zip(fresh,truth,pred[name])):
                target=closure_choice(row); assert target==t['correct_candidate']
                good.append(p['valid'] and p['selected_candidate']==target)
                for branch in p['branches']: certificates+=int(proofcheck(row,branch))
                for b in t['branch_traces']:
                    current=row['edges'][b['candidate']]['destination']
                    while current!=row['goal']:
                        outgoing=[j for j,f in enumerate(row['edges']) if f['source']==current]; assert len(outgoing)<=1
                        y=outgoing[0] if outgoing else 12; chosen=int(logits[name][wi,current].argmax())
                        if y==12: stop_correct+=int(chosen==12); break
                        edge_correct+=int(chosen==y); current=row['edges'][y]['destination']
            r=m['results'][c]['fresh'][arm]
            assert sum(good)==r['correct'] and np.array(good).reshape(60,2).all(1).sum()==r['both_correct_pairs']
            assert edge_correct==r['operations']['teacher_forced']['EDGE']['correct']
            assert stop_correct==r['operations']['teacher_forced']['STOP']['correct']
            hname=arm+'|HISTORY|'+c; cm=np.zeros((3,4),int)
            for row,t,p in zip(hist,ht,pred[hname]):
                # Independent visible functional walk,not the training validator.
                current=row['start']; seen=set(); mapping={f['child']:f['parent'] for f in row['facts']}
                while current!=row['goal'] and current in mapping:
                    assert current not in seen; seen.add(current); current=mapping[current]
                label=0 if current==row['goal'] else 1 if row['complete'][current] else 2
                assert label==t['label']; cm[label,p['label']]+=1
            assert cm.tolist()==m['results'][c]['history'][arm]['confusion_TFU_by_TFU_INVALID']
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,TRAIN_derivations_replayed=200,all_teacher_targets_preserved=True,
        matched_training_replays=refits,unchanged_scaler_initial_root_render_schedule_exact=True,
        original_raw_feature_prefix_exact=True,sampled_features_per_form=24,feature_max_abs_differences=deltas,
        all_public_state_logits_and_rollouts_exact=True,logit_max_abs_differences=logit_deltas,
        all_metrics_errors_margins_and_bootstraps_exact=True,independent_fresh_and_history_condition_checks=16,
        accepted_certificates_checked=certificates,old_executor_exact=True,
        all_parent_and_backbone_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); ext=read(OUT/'EXTRACTION.json')
    fits={arm:read(OUT/(arm+'-FIT.json')) for arm in MODELS}
    taught=m['results']['mixed']['fresh']['TEACHING']; control=m['results']['mixed']['fresh']['CONTROL']
    allfresh=all(m['results'][c]['fresh']['TEACHING']['both_correct_pairs']==60 for c in CONDITIONS)
    allhist=all(m['results'][c]['history']['TEACHING']['correct']==720 for c in CONDITIONS)
    disposition='TERMINAL_DIRECTION_REPAIRED_WITH_ALL_TESTED_COMPETENCE_PRESERVED' if allfresh and allhist else 'TERMINAL_TEACHING_HAS_REMAINING_TRANSFER_OR_RETENTION_RESIDUAL'
    lines=['# FF-UB-40: the terminal direction lesson','', '**'+disposition+'**','',
        f"Fresh mixed worlds: teaching {taught['correct']}/120 and {taught['both_correct_pairs']}/60 complete pairs; matched control {control['correct']}/120 and {control['both_correct_pairs']}/60 pairs. Two98434-parameter selectors use identical initialization, scaler, root order, grammar schedule and2,600 updates. Only the terminal teaching menus change. The control reproduces sealed UB28 direction-taught parameters exactly.",'',
        '## TRAIN-derived intervention and conserved budget','',
        'The original800 TRAIN roots /200 families,1,600 teacher states, initialization, TRAIN scaler, ROOT-SCHEDULE and UB28 TEACHING render schedule are retained. Both arms see original, contains and passive grammar on exactly the same exposures. Both optimize the original per-root mean next-premise CE with AdamW lr0.001/weight-decay0.01, seed20261016, dropout0.1 and fixed final epoch200. Each fit uses160,000 root exposures and320,000 decision exposures in2,600 updates. No auxiliary role label, contrastive loss, architecture change, extra step, threshold change or backbone update is introduced.','',
        'Each of200 complete-record terminal roots supplies one derived public TRAIN case. The disconnected edge distractor→Goal is replaced, at the same premise ID, by Goal→terminal. This remains a strict acyclic functional graph. All original labels, completeness flags, current/goal identities, teacher paths and target IDs are independently preserved. Only the terminal decision menu uses the derived context; all earlier decision menus, partial-record cases and positive edge examples remain byte-equivalent. No EVAL family or UB39 error record becomes a training example.','',
        'The fixed complete-record subset contributes200 terminal menus per epoch for200epochs. Therefore40,000 of80,000 STOP exposures are replaced and40,000 original partial-record STOP exposures remain. All240,000 edge-decision exposures are unchanged, including valid Current→Goal examples. Complete records were selected before fitting because Goal→terminal plus acyclicity can change conclusions under a partial record; this avoids relabeling or weakening the historical uncertainty semantics. No additional examples or optimizer updates are added.','',
        f"Replaced STOP exposures by grammar: {a['replaced_STOP_by_form']}. TRAIN-LINEAGE.jsonl preserves parent/derived identities and the sole fact edit for each case. The original raw feature catalog is retained as an exact prefix; new inputs are appended. The original scaler is never refitted. Feature preparation took {ext['total_seconds']:.3f}s.",'',
        'The newly taught negative is `Entity0 immediately contains Entity1.` (Goal→Current, STOP). The preserved positive is `Entity1 immediately contains Entity0.` (Current→Goal, select). These are controlled canonical patterns now explicitly supervised. Later success on them is not unseen-local-text or unseen-grammar generalization. The frozen encoder independently reads one premise plus the fixed question; new surrounding contexts mean different menus and trajectories, not joint document-context processing.','',
        '## Prospective evaluation and execution contract','',
        'Sixty fresh paired families /120 three-transition worlds are generated under the unchanged UB39 public reachability contract and frozen before fitting. There is no prior family-seed or complete-graph overlap. Paired worlds reverse terminal direction, switching the successful branch. Mixed menus have four premises per taught form; three uniform forms are preservation controls. The pointwise question, current0/goal1 coordinates, all12 candidates, learned STOP, rejecting executor, two-branch enumeration and conservative whole-world rule remain unchanged. Both branch results must validate; errors receive no fallback. No selector is queried at the initial fork.','',
        'The already-inspected sealed UB28 historical720 roots /180 families at depths3–5 provide functional-containment regression. Each family has positive complete/partial controls and unreachable FALSE/UNKNOWN siblings. Three uniform conditions and an input-only fixed mixed assignment reuse those same families. This is historical regression, not fresh generalization evidence. Protected evaluation stays unopened.','',
        'Both final checkpoints and all public-state logits/rollouts are frozen and committed before the scoring worker reads the new EVAL oracle. Synthetic generator preparation validates labels separately. No EVAL-driven checkpoint, margin calibration, schedule selection or repair occurs.','',
        '## Fresh complete worlds and local operations','',
        '| Condition | Control worlds /120 | Teaching worlds /120 | Control pairs /60 | Teaching pairs /60 | Control STOP /120 | Teaching STOP /120 | Teaching edges /360 |',
        '|---|---:|---:|---:|---:|---:|---:|---:|']
    for c,r in m['results'].items():
        x=r['fresh']['CONTROL']; y=r['fresh']['TEACHING']
        lines.append(f"| {c} | {x['correct']} | {y['correct']} | {x['both_correct_pairs']} | {y['both_correct_pairs']} | {x['operations']['teacher_forced']['STOP']['correct']} | {y['operations']['teacher_forced']['STOP']['correct']} | {y['operations']['teacher_forced']['EDGE']['correct']} |")
    ci=m['results']['mixed']['teaching_minus_control']['fresh']
    lines+=['',f"Mixed accuracy gain {100*ci['accuracy_CI']['estimate']:+.2f}pp,95% paired-family bootstrap [{100*ci['accuracy_CI']['lo95']:+.2f},{100*ci['accuracy_CI']['hi95']:+.2f}]. Complete-pair-rate gain {100*ci['pair_CI']['estimate']:+.2f}pp,[{100*ci['pair_CI']['lo95']:+.2f},{100*ci['pair_CI']['hi95']:+.2f}]. Intervals use5,000 whole-family resamples. All views share60 independent units.",'',
        '## Learned STOP and edge margins','',
        '| Arm / form | STOP logit | Incoming Goal→Current score | STOP minus incoming | Valid Current→Goal minus STOP |',
        '|---|---:|---:|---:|---:|']
    for arm in MODELS:
        for form,r in m['critical_canonical_packets'][arm].items():
            lines.append(f"| {arm} / {form} | {r['STOP']:.6f} | {r['incoming_goal_premise']:.6f} | {r['STOP_minus_incoming']:.6f} | {r['valid_outward_minus_STOP']:.6f} |")
    lines+=['','These canonical scores are constant for identical pointwise inputs. They measure whether STOP beats the incoming goal premise while the valid outward premise continues to beat STOP. Both the learned STOP bias and premise scores can change; this experiment does not attribute the effect to only one coordinate or parameter. METRICS.json additionally reports gold-edge-minus-STOP, STOP-minus-best-premise, and STOP-minus-incoming-goal distributions across all teacher-forced fresh decisions, alongside first failures, proofs and by-form counts.','',
        '## Historical functional-containment retention','',
        '| Condition | Control /720 | Teaching /720 | Teaching complete families /180 | Teaching TRUE/FALSE/UNKNOWN recall |',
        '|---|---:|---:|---:|---|']
    for c,r in m['results'].items():
        x=r['history']['CONTROL']; y=r['history']['TEACHING']
        recalls='/'.join(f'{v:.2%}' for v in y['recall_TFU'])
        lines.append(f"| {c} | {x['correct']} | {y['correct']} | {y['families_all_correct']} | {recalls} |")
    lines+=['','Historical metrics retain depth3/4/5 support, full TFU/INVALID confusion, edge and STOP margins, and family-bootstrap teaching-minus-control intervals. Closed-world/UNKNOWN decisions remain programmed from public completeness after the learned STOP; this repair concerns operation termination rather than learning the epistemic algebra.','',
        '## Training receipts, replay and bounded conclusion','',
        '| Arm | Updates | Replaced STOP exposures | Fit seconds | Peak CUDA allocated bytes | Final original/derived TRAIN accuracy by form |',
        '|---|---:|---:|---:|---:|---|']
    for arm,r in fits.items():
        last=r['training_curve'][-1]
        lines.append(f"| {arm} | {r['updates']} | {r['replaced_STOP_exposures']} | {r['seconds']:.3f} | {r['cuda_peak_allocated_bytes']} | {last['TRAIN_original_accuracy']} / {last['TRAIN_derived_terminal_accuracy']} |")
    lines+=['','The control’s final parameter tensors exactly match UB28 TEACHING. The candidate comparison therefore isolates terminal-menu teaching within a fixed architecture, objective, initialization, scaler and exposure/update budget. Fresh-world repair would demonstrate integration of the taught stopping distinction into a reusable local operation; it would not establish unrestricted grammatical reasoning, novel canonical-direction transfer or learned planning. Any remaining failures are retained rather than repaired after EVAL.','',
        'Inference cost receipts here cover cached-vector head scoring. Encoding and sequential architecture are unchanged from UB39; this phase does not rerun its online latency experiment or claim a new serving speed.','',
        'Fresh-process replay regenerates every TRAIN derivation, replacement schedule, fresh family, historical mapping and feature catalog; verifies unchanged labels/paths/positives; repeats both2,600-update fits and checks exact weights/curves; re-encodes24 vectors per form; reproduces all logits, rollouts, margins, errors and bootstrap intervals; independently checks fresh reachability, accepted branch certificates and historical outcomes. Original artifacts remain unchanged.','',
        f'Frozen model `{REVISION}`; UB28 parent `{UB28_MANIFEST}`; UB39 parent `{UB39_MANIFEST}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json bind this package.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as h: h.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,all_fresh_conditions_perfect=allfresh,all_historical_conditions_preserved=allhist,
        mixed_teaching_pairs=taught['both_correct_pairs'],mixed_control_pairs=control['both_correct_pairs'],
        critical_negative_now_taught=True,matched_control_exact_UB28=True,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-40',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parents=dict(UB28=UB28_MANIFEST,UB39=UB39_MANIFEST),parameters_per_head=98434,updates_per_arm=2600,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-40-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
