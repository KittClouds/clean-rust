"""Fresh replay of fixed TRAIN,rotation,one fit,three heads,and co-primary metrics."""
import time
import numpy as np
from common import *

def closure_oracle(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    valid=[c for c in (0,1) if reach[row['edges'][c]['destination'],row['goal']]]
    assert len(valid)==1; return valid[0]

def firsterrors(m):
    return {v:{c:{a:r['by_correct_packet_grammar'] for a,r in arms.items()}
        for c,arms in conditions.items()} for v,conditions in m['views'].items()}

def replay():
    from data import generate,catalog,audit,rotation
    from extract import encode
    from run import fit
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    assert [r for r in truth if r['split']=='EVAL']==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert texts==list(rows(OUT/'TEXTS.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    assert receipts==list(rows(OUT/'RETRIEVAL-RECEIPT.jsonl'))
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for v in VIEWS: assert np.array_equal(ids[v],np.load(OUT/'FEATURE-IDS.npz')[v])
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate']
    for n in ('TRAIN-TEACHER.jsonl','SCORER-INITIAL.pt','TRAIN-SCALER.npz','FAMILY-SCHEDULE.npy','CONTROL-head.pt','TEACHING-head.pt'):
        assert sha(OUT/n)==sha(UB34/n)
    plan=rotation(); assert np.array_equal(plan,np.load(OUT/'NEGATIVE-ROTATION.npy'))
    assert (plan.sum(0)==100).all() and (plan.sum(1)==100).all()
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); prior=np.load(UB34/'FEATURES.npy',mmap_mode='r')
    parentids=np.load(UB34/'FEATURE-IDS.npz')['mixed'][:800]
    assert np.array_equal(raw[ids['mixed'][:800]],prior[parentids])
    fitreceipt=fit(replay=True)
    sample=sorted(range(len(raw)),key=lambda i:stable(['UB35-replay',i]))[:32]
    fresh,lengths,_=encode(sample); delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
    assert delta<=1e-4 and np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    pred,_=compute(); saved=dict(np.load(OUT/'PREDICTIONS.npz'))
    differences={a:float(np.max(np.abs(pred[a]-saved[a]))) for a in ARMS}
    assert max(differences.values())<=1e-6
    m,e=calculate(pred); assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    assert firsterrors(m)==read(OUT/'FIRST-ERRORS-BY-GRAMMAR.json')
    checked=0; independent_joint={a:np.ones(60,bool) for a in ARMS}
    for view in VIEWS:
        for condition in CONDITIONS:
            selected=[r for r in truth if r['split']=='EVAL' and r['condition']==condition]
            for arm in ARMS:
                correct=both=wrong=switches=0; margins=[]; joint=[]
                for start in range(0,120,2):
                    flags=[]; choices=[]
                    for t in selected[start:start+2]:
                        wi=t['world_index']; z=pred[arm][ids[view][wi]]; y=closure_oracle(worlds[wi])
                        p=int(z.argmax()); flags.append(p==y); choices.append(p); margins.append(float(z[y]-z[1-y]))
                    correct+=sum(flags); both+=int(all(flags)); wrong+=int(not any(flags)); switches+=int(choices[0]!=choices[1]); joint.append(all(flags))
                r=m['views'][view][condition][arm]
                assert (correct,both,wrong,switches)==(r['correct'],r['both_correct_pairs'],r['both_wrong_pairs'],r['choice_changed_pairs'])
                assert min(margins)==r['correct_minus_other_margin']['minimum']
                if view=='mixed': independent_joint[arm]&=joint
                checked+=1
    for arm in ARMS:
        assert int(independent_joint[arm].sum())==m['joint_mixed'][arm]['all_four_mixed_worlds_correct']
    return dict(status='PASS',fresh_process=True,public_graphs_regenerated=1040,independent_transitive_closure_agreements=1040,
        exact_sealed_TRAIN_worlds_text_grammar_targets_and_1600_feature_exposures_preserved=True,
        shared_scaler_initialization_family_schedule_and_comparators_byte_identical=True,
        balanced_rotation_replayed=True,candidate_training_replay=fitreceipt,
        feature_rows_reencoded=32,feature_max_abs_difference=delta,prediction_max_abs_differences=differences,
        all_metrics_errors_first_grammar_failures_and_bootstraps_exact=True,independent_menu_and_switch_checks=checked,
        independent_joint_family_checks=3,all_parent_and_backbone_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); f=read(OUT/'TWO_NEGATIVE-FIT.json')
    ext=read(OUT/'EXTRACTION.json'); costs=read(OUT/'INFERENCE-COST.json')
    complete=all(m['views'][v][c]['TWO_NEGATIVE']['both_correct_pairs']==60 for v in VIEWS for c in CONDITIONS)
    primary=all(m['views']['mixed'][c]['TWO_NEGATIVE']['both_correct_pairs']==60 for c in CONDITIONS)
    if complete: disposition='TWO_NEGATIVE_CURRICULUM_SURVIVES'
    elif primary: disposition='CO_PRIMARY_JOINT_REPAIR_WITH_SYNTAX_RESIDUAL'
    else: disposition='TWO_NEGATIVE_JOINT_REPAIR_INCOMPLETE'
    lines=['# FF-UB-35: the two-negative curriculum','',
        '**'+disposition+'**','',
        'One new 98,433-parameter scorer is trained with the original menu-CE objective and frozen UltraBERT. Its only training intervention is a prespecified rotation between the two negative constructions. The two UB34 comparators are copied and remain frozen.','',
        '## Exact continuity and exposure budget','',
        'All 200 TRAIN families, 800 stored world variants, teacher records, grammar assignments, positive and negative sentences, initial net weights, TRAIN-only shared scaler, and family-order schedule come from sealed UB34. The stored variants comprise 400 reference and 400 incident worlds; only one paired construction per family is used each epoch. Every TRAIN feature vector is byte-identical to its UB34 raw vector. No scaler is refitted. The original model/dropout RNG seed 20261016 is retained deliberately.','',
        'The rotation is (epoch + family_index) mod 2, with 0=REFERENCE and 1=INCIDENT. Every epoch visits 100 families under each construction; every family receives 100 epochs under each. Both siblings remain together and follow the same original family order. The budget is 200 epochs, 1,400 updates, 40,000 family exposures, 80,000 world exposures and 160,000 candidate exposures. Each construction receives exactly half of that exposure. No extra cases are added to an update.','',
        'The head remains 1536→64 GELU/dropout 0.1→1. AdamW uses learning rate 0.001 and weight decay 0.01. Initialization and final-epoch selection follow UB34 exactly. There is no auxiliary role/direction label, contrastive loss, rule installation, fallback or backbone update. TRAIN curves evaluate both stored constructions, but only the scheduled construction contributes to each update.','',
        '## Instrument and data controls','',
        'Incident retrieval, the finite statement grammar, query, role coordinates and joint pooling are unchanged: final contextual question mean 768D plus the union-of-two-fact-token mean 768D. The retriever joins the initial candidate destination to one observed incident continuation without testing goal reachability or direction. Only public text enters UltraBERT and only the standardized vector enters the head. Metadata, graph labels and path witnesses remain outside prediction.','',
        f"The new EVAL panel contains 60 independent families and 120 worlds per condition, with reference/incident siblings matched within family. TRAIN and EVAL exact graphs, rendered texts and family seeds are disjoint. EVAL nonquery coordinates 26–39 are outside TRAIN coordinates 2–19. There are {a['unique_texts']['TRAIN']} unique TRAIN texts and {a['unique_texts']['EVAL']} unique EVAL texts. {a['EVAL_exact_text_matches_to_UB34']} EVAL texts recur in the historical UB34 catalog; fresh families are not a claim of novel local patterns or unseen grammar.",'',
        'Co-primary endpoints are mixed-syntax REFERENCE and INCIDENT paired-choice performance. The joint endpoint requires all four corresponding worlds to be correct for a family. Nine uniform grammar-combination views are prespecified secondary diagnostics; all views reuse the same 60 family units. Predictions from all three frozen heads are committed before reading the new EVAL oracle.','',
        'Preflight found that recomputing the old syntax hash after sorted-key JSON loading changed dictionary insertion order and thus TRAIN assignments. The failed source and receipt are preserved under engineering-preflight-v00. Before fitting, the loader was corrected to reuse sealed public TRAIN grammar assignments directly. Exact text/ID/feature equality is verified. No scientific scoring occurred during that repair.','',
        '## Co-primary results on the same fresh families','',
        '| Head | Reference choices /120 | Reference pairs /60 | Incident choices /120 | Incident pairs /60 | All four worlds correct /60 |',
        '|---|---:|---:|---:|---:|---:|']
    for arm in ARMS:
        r=m['views']['mixed']['REFERENCE'][arm]; i=m['views']['mixed']['INCIDENT'][arm]; j=m['joint_mixed'][arm]
        lines.append(f"| {arm} | {r['correct']} | {r['both_correct_pairs']} | {i['correct']} | {i['both_correct_pairs']} | {j['all_four_mixed_worlds_correct']} |")
    lines+=['','Pairs count only correct branch switches in both worlds. Any switch and both-wrong counts are separate. The two co-primary conditions must succeed together; a gain in one does not cancel a loss in the other.','']
    for condition in CONDITIONS:
        for baseline in ('CONTROL','TEACHING'):
            r=m['paired_candidate_minus_comparators']['mixed'][condition][baseline]; d=r['accuracy']; p=r['both_correct']
            lines.append(f"- {condition}, candidate minus {baseline}: accuracy {100*d['estimate']:+.2f} pp, 95% family-bootstrap interval [{100*d['lo95']:+.2f}, {100*d['hi95']:+.2f}]; both-correct-pair rate {100*p['estimate']:+.2f} pp, interval [{100*p['lo95']:+.2f}, {100*p['hi95']:+.2f}].")
    lines+=['','Intervals use 5,000 paired resamples over the 60 family units. A perfect-score bootstrap interval is a description of this finite panel, not proof of zero population error.','',
        '## Grammar competition and margins','',
        '| Candidate / continuation | Reference CONTROL /120 | Reference TEACHING /120 | Reference TWO_NEGATIVE /120 | Incident CONTROL /120 | Incident TEACHING /120 | Incident TWO_NEGATIVE /120 |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for view in VIEWS:
        r=m['views'][view]; values=[r[c][arm]['correct'] for c in CONDITIONS for arm in ARMS]
        lines.append('| '+view.replace('__',' / ')+' | '+' | '.join(str(v) for v in values)+' |')
    lines+=['','The margin is correct-candidate score minus the other score. These are relative menu scores, not calibrated binary direction probabilities.','',
        '| Condition, mixed view | Head | Minimum margin | Mean margin |',
        '|---|---|---:|---:|']
    for condition in CONDITIONS:
        for arm in ARMS:
            z=m['views']['mixed'][condition][arm]['correct_minus_other_margin']
            lines.append(f"| {condition} | {arm} | {z['minimum']:.6f} | {z['mean']:.6f} |")
    lines+=['','METRICS.json retains margin quantiles, paired correctness, inverted switches, per-family outcomes and every comparison. FIRST-ERRORS-BY-GRAMMAR.json groups by the correct packet’s candidate/continuation grammar, records support and margins, and records the first failed menu in frozen EVAL order plus the selected wrong packet’s grammar. Null means no error in that cell. ERRORS.jsonl keeps all failed menus and input packets. There is no multi-step rollout here; first error refers to this indexed first-choice task.','',
        '## Training, costs and replay','']
    last=f['training_curve'][-1]
    for condition in CONDITIONS:
        r=last[condition]
        lines.append(f"- Final {condition} TRAIN: {r['TRAIN_accuracy']:.2%} accuracy and {r['TRAIN_both_correct_pairs']}/200 both-correct pairs.")
    lines+=['',f"One candidate fit used {f['updates']} updates in {f['seconds']:.3f} seconds; peak training CUDA allocation was {f['peak_cuda_allocated_bytes']} bytes. There are 98,433 newly trained parameters, two frozen 98,433-parameter comparator heads and a frozen 151,032,576-parameter UltraBERT. No comparator is retrained.",'',
        f"Feature preparation reused {ext['cache_hits']} sealed exact-text vectors and encoded {ext['newly_encoded']} new texts in {ext['seconds']:.3f} seconds including cache handling/loading; new-encoding peak CUDA allocation was {ext.get('new_extraction',{}).get('peak_cuda_allocated_bytes',0)} bytes. Raw features occupy {(OUT/'FEATURES.npy').stat().st_size} bytes.",'']
    for arm in ARMS:
        c=costs['arms'][arm]; lines.append(f"- {arm} cached-vector GPU scoring: {c['seconds']:.6f} seconds for {c['unique_inputs']} rows. Dispatch/load-order effects are included; these are run receipts, not end-to-end service benchmarks.")
    lines+=['','Fresh-process replay regenerates graphs, labels, grammar, retrievals and the balanced rotation; verifies unchanged TRAIN and comparator/scaler/schedule bytes; retrains the candidate with the identical 1,400 updates and compares weights/curves exactly; re-encodes 32 vectors; reproduces all three predictions, metrics, errors, grammar summaries and bootstrap intervals. Independent transitive closure checks all 1,040 graphs; separate arithmetic checks 60 condition/view/head groups and joint family outcomes. Protected evaluation stays unopened.','',
        '## Disposition and limits','',
        f"The candidate solves all four mixed-syntax worlds in {m['joint_mixed']['TWO_NEGATIVE']['all_four_mixed_worlds_correct']}/60 families, and every condition/grammar view in {m['joint_mixed']['TWO_NEGATIVE']['all_conditions_and_all_grammar_views_correct']}/60 families. This distinguishes joint competence from shifting errors between the two negative types.",'',
        'A successful mixed curriculum shows that the original scalar menu objective can accommodate both supported negative distinctions within the fixed budget. An incomplete result would not by itself establish an architectural limit. Retrieval already supplies the join, and continuation direction plus goal relevance suffice in this bounded setting. These results do not establish generic relational composition, unseen-grammar transfer, learned search or planning.','',
        f'Frozen UB34 manifest: `{UB34_MANIFEST}`. Model revision: `{REVISION}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json bind this package.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as h: h.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,co_primary_joint=primary,all_grammar_joint=complete,
        newly_trained_heads=1,comparators_frozen=True,scaler_refitted=False,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-35',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB34_MANIFEST,newly_trained_heads=1,parameters_per_head=98433,updates=1400,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-35-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
