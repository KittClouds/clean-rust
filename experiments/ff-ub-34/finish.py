"""Fresh-process replay of inputs,matched training,predictions and independent counts."""
import time
import numpy as np
from common import *

def closure_oracle(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    good=[j for j in (0,1) if reach[row['edges'][j]['destination'],row['goal']]]
    assert len(good)==1; return good[0]

def replay():
    from data import generate,catalog,audit,schedule
    from extract import encode
    from run import scaler,fit
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    assert [r for r in truth if r['split']=='EVAL']==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and texts==list(rows(OUT/'TEXTS.jsonl'))
    assert receipts==list(rows(OUT/'RETRIEVAL-RECEIPT.jsonl'))
    for v in VIEWS: assert np.array_equal(ids[v],np.load(OUT/'FEATURE-IDS.npz')[v])
    assert np.array_equal(schedule(),np.load(OUT/'FAMILY-SCHEDULE.npy'))
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate']
    teacher=list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    for r in teacher:
        t=truth[r['world_index']]; assert t['split']=='TRAIN' and t['condition']==ARM_CONDITION[r['arm']]
        for k in t: assert r[k]==t[k]
    assert sha(OUT/'SCORER-INITIAL.pt')==sha(UB31/'SCORER-INITIAL.pt')
    scale=scaler(); savedscale=np.load(OUT/'TRAIN-SCALER.npz')
    for k,value in scale.items(): assert np.array_equal(value,savedscale[k])
    trainrows=[r['world_index'] for r in teacher]; evalrows=[r['world_index'] for r in truth if r['split']=='EVAL']
    assert not set(ids['mixed'][trainrows].ravel())&set(ids['mixed'][evalrows].ravel())
    refits={a:fit(a,replay=True) for a in ARMS}
    assert refits['CONTROL']['initial_state_sha256']==refits['TEACHING']['initial_state_sha256']
    old=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    sample=sorted(range(len(old)),key=lambda i:stable(['UB34-replay',i]))[:32]
    fresh,lengths,_=encode(sample); delta=max(float(np.max(np.abs(fresh[i]-old[i]))) for i in sample)
    assert delta<=1e-4 and np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    pred,_=compute(); saved=dict(np.load(OUT/'PREDICTIONS.npz'))
    differences={a:float(np.max(np.abs(pred[a]-saved[a]))) for a in ARMS}
    assert max(differences.values())<=1e-6
    m,e=calculate(pred); assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    independently_checked=0
    for view in VIEWS:
        for condition in CONDITIONS:
            selected=[r for r in truth if r['split']=='EVAL' and r['condition']==condition]
            for arm in ARMS:
                correct=both=wrong=switches=0; margins=[]
                for start in range(0,len(selected),2):
                    flags=[]; choices=[]
                    for t in selected[start:start+2]:
                        wi=t['world_index']; z=pred[arm][ids[view][wi]]; y=closure_oracle(worlds[wi])
                        p=int(z.argmax()); flags.append(p==y); choices.append(p)
                        margins.append(float(z[y]-z[1-y]))
                    correct+=sum(flags); both+=int(all(flags)); wrong+=int(not any(flags)); switches+=int(choices[0]!=choices[1])
                r=m['views'][view][condition][arm]
                assert (correct,both,wrong,switches)==(r['correct'],r['both_correct_pairs'],r['both_wrong_pairs'],r['choice_changed_pairs'])
                assert min(margins)==r['correct_minus_other_margin']['minimum']
                independently_checked+=1
    return dict(status='PASS',fresh_process=True,public_graphs_regenerated=1040,
        independent_transitive_closure_agreements=1040,all_TRAIN_targets_replayed=len(teacher),
        data_retrieval_grammar_pairing_collision_and_split_checks_replayed=True,
        shared_TRAIN_only_scaler_exact=True,family_schedule_exact=True,matched_initialization_exact=True,
        training_replays=refits,feature_rows_reencoded=32,feature_max_abs_difference=delta,
        prediction_max_abs_differences=differences,all_metrics_errors_and_bootstraps_exact=True,
        independent_menu_and_switch_checks=independently_checked,all_parent_and_backbone_bytes_unchanged=True,
        protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); ext=read(OUT/'EXTRACTION.json')
    fits={arm:read(OUT/(arm+'-FIT.json')) for arm in ARMS}; costs=read(OUT/'INFERENCE-COST.json')
    primary=m['views']['mixed']; ti=primary['INCIDENT']['TEACHING']; ci=primary['INCIDENT']['CONTROL']
    tr=primary['REFERENCE']['TEACHING']; cr=primary['REFERENCE']['CONTROL']
    if ti['both_correct_pairs']==60 and tr['correct']>=cr['correct']: disposition='INCIDENT_DIRECTION_TEACHING_REPAIR_SURVIVES'
    elif ti['both_correct_pairs']>ci['both_correct_pairs']: disposition='PARTIAL_INCIDENT_DIRECTION_TEACHING_REPAIR'
    else: disposition='INCIDENT_DIRECTION_TEACHING_NOT_REPAIRED'
    lines=['# FF-UB-34: teaching the original scorer continuation direction','',
        '**'+disposition+'**','',
        'Two newly trained 98,433-parameter scorers use the exact UB31 architecture and menu-level cross-entropy objective. CONTROL receives an outgoing continuation to a distractor on the wrong branch. TEACHING receives a reversed incident edge from the goal to that wrong branch. Both use the same frozen UltraBERT, joint feature interface, initial weights, shared TRAIN-only scaler, optimizer, syntax assignments, family order and 1,400-update budget. No direction probe or auxiliary role loss is installed.','',
        '## Data and causal contrast','',
        '200 fresh TRAIN families and 60 fresh EVAL families each provide matched outgoing-reference and incident world pairs. Within a family the initial branches, goal, visible coordinates, nuisance facts, names, correct first choices and statement forms are held fixed. The positive candidate packet is identical across the two constructions; only the negative continuation changes. In the incident pair, reversing the two downstream directions switches the correct branch while preserving each packet’s word multiset.','',
        'Retrieval is identical in both arms: the frozen UB32 incident operation retrieves the unique noninitial observed edge touching candidate.destination, with no goal, direction or reachability filtering. On reference graphs this retrieved edge happens to be outgoing; on the incident negative it is incoming. The structural join is programmed and explicitly credited. All graphs are fully observed, acyclic, have 40 vertices and 12 facts, and have a unique two-edge goal-reaching initial choice.','',
        f"Each arm has 400 TRAIN worlds. Shared scaling uses their 1,600 equally weighted candidate exposures, never EVAL features. There are {a['unique_texts']['TRAIN']} unique TRAIN inputs and {a['unique_texts']['EVAL']} unique EVAL inputs. TRAIN nonquery coordinates 2–19 and EVAL coordinates 26–39 are disjoint; family seeds, exact graphs and TRAIN/EVAL input text do not overlap.",'',
        f"Exact local text matches to historical UB33 are disclosed: {a['exact_text_matches_to_UB33']}. Fresh family identity is not a claim of fresh local patterns. These two-edge motifs and all finite grammatical forms are supported, not unseen semantic operations.",'',
        'Training uses fixed input-only mixed syntax per family/candidate, covering all nine candidate/continuation grammatical combinations with both labels in each arm. All candidate forms are matched across arms and paired siblings. EVAL mixed syntax is primary; the nine uniform-combination views are fixed secondary diagnostics on the same families.','',
        '## Model-facing contract and fit','',
        'The exact UB31 joint text consists of an initial candidate, one continuation and the fixed current/goal question. Final-layer question-token mean 768D is concatenated with the union-of-fact-token mean 768D. Only public text enters the frozen encoder; only the standardized 1,536D vector enters the scorer. Family/split metadata, parsed edges, correct direction, witnesses, hidden truth and full graphs do not enter prediction.','',
        'Each scorer is 1536→64→1 with GELU and dropout 0.1. AdamW uses learning rate 0.001 and weight decay 0.01. The same random initial UB31 net weights are loaded into both arms, with the same RNG/dropout seed. Each of 200 epochs visits 200 paired families in the same order, in batches of 32 families (last batch 8), giving 1,400 updates, 40,000 family exposures, 80,000 world exposures and 160,000 candidate exposures per arm. The fixed final epoch is selected without EVAL feedback.','',
        '| Arm | Final TRAIN worlds /400 | Both-correct TRAIN pairs /200 | Updates | Fit seconds |',
        '|---|---:|---:|---:|---:|']
    for arm,f in fits.items():
        r=f['training_curve'][-1]
        lines.append(f"| {arm} | {round(r['TRAIN_accuracy']*400)} | {r['TRAIN_both_correct_pairs']} | {f['updates']} | {f['seconds']:.3f} |")
    lines+=['','FIT files retain all sampled training curves, optimizer settings, initial/final tensor digests, scaler hashes, exposure counts, runtime and CUDA allocation peaks. Both checkpoint identities and the scaler are frozen before prediction; predictions are committed before EVAL oracle scoring.','',
        '## Primary fresh-family comparison','',
        '| Condition | CONTROL worlds /120 | TEACHING worlds /120 | CONTROL both-correct /60 | TEACHING both-correct /60 |',
        '|---|---:|---:|---:|---:|']
    for condition in CONDITIONS:
        c=primary[condition]['CONTROL']; t=primary[condition]['TEACHING']
        lines.append(f"| {condition} | {c['correct']} | {t['correct']} | {c['both_correct_pairs']} | {t['both_correct_pairs']} |")
    lines+=['','Both-correct counts require the correct branch in both paired worlds; an inverted switch is a failure. Any switches and both-wrong counts are retained separately.','']
    for condition in CONDITIONS:
        r=m['paired_teaching_minus_control']['mixed'][condition]
        d=r['accuracy']; p=r['both_correct']
        lines.append(f"- {condition}: TEACHING minus CONTROL accuracy {100*d['estimate']:+.2f} pp, paired 95% family-bootstrap interval [{100*d['lo95']:+.2f}, {100*d['hi95']:+.2f}]; both-correct-pair rate {100*p['estimate']:+.2f} pp, interval [{100*p['lo95']:+.2f}, {100*p['hi95']:+.2f}].")
    lines+=['','Each interval resamples the same 60 independent matched family units with 5,000 replicates. Ten views reuse those families, not independent replications. A degenerate perfect-score bootstrap interval describes this finite sample and does not establish zero population error.','',
        '## Grammar diagnostics','',
        '| Candidate / continuation | Incident CONTROL /120 | Incident TEACHING /120 | Incident CONTROL pairs /60 | Incident TEACHING pairs /60 | Reference CONTROL /120 | Reference TEACHING /120 |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for v in VIEWS:
        r=m['views'][v]; c=r['INCIDENT']['CONTROL']; t=r['INCIDENT']['TEACHING']
        lines.append(f"| {v.replace('__',' / ')} | {c['correct']} | {t['correct']} | {c['both_correct_pairs']} | {t['both_correct_pairs']} | {r['REFERENCE']['CONTROL']['correct']} | {r['REFERENCE']['TEACHING']['correct']} |")
    lines+=['','METRICS.json includes every condition/view/arm margin, family accuracy, correct and inverted switch counts, same-candidate score responses, and paired comparisons. ERRORS.jsonl retains every failed menu and its input packets. These scalar scores have no calibrated absolute binary threshold, so isolated direction accuracy is not invented for the menu-CE heads.','',
        'A goal-name rule solves the outgoing-reference population (120/120, 60/60 pairs), but ties on incident packets (60/120, 0/60 pairs with fixed candidate-0 tie-breaking). The finite visible-text direction rule and a separate graph oracle solve both populations and are audited, never supplied to the learned heads.','',
        '## Interpretation','',
        'If incident choices and correct paired switches improve while outgoing-reference performance is preserved, the original menu-choice objective can acquire the missing directional behavior from the changed teaching distribution. The comparison supports this complete matched training intervention; it does not uniquely identify the learned algorithm or separate every consequence of changing the negative example.','',
        'The frozen encoder and programmed retrieval already expose a joined packet. A continuation-direction policy is sufficient in this deliberately restricted task. Success is not evidence of unrestricted two-edge composition, unseen-grammar transfer, learned search, planning, or superiority to the exact finite rules. No larger architecture, diagnostic probe installation, oracle fallback or corrected execution step is used.','',
        '## Cost, hashes and replay','',
        f"Raw feature extraction reused {ext['cache_hits']} exact sealed text vectors and encoded {ext['newly_encoded']} new inputs in {ext['seconds']:.3f} seconds including cache handling and loading. Peak new-encoding CUDA allocation was {ext.get('new_extraction',{}).get('peak_cuda_allocated_bytes',0)} bytes. The raw feature array occupies {(OUT/'FEATURES.npy').stat().st_size} bytes.",'']
    for arm in ARMS:
        lines.append(f"- {arm}: 98,433 newly trained head parameters; fit peak CUDA allocation {fits[arm]['peak_cuda_allocated_bytes']} bytes; cached-vector GPU scoring {costs['arms'][arm]['seconds']:.6f} seconds for {costs['arms'][arm]['unique_inputs']} unique input rows. These are bounded run timings, not end-to-end service latency.")
    lines+=['','Fresh-process replay regenerates every graph, label, retrieval, grammar assignment, split, schedule and input map. It recomputes the shared TRAIN-only scaler, retrains both arms for the full 1,400 updates and compares weights and curves exactly, re-encodes 32 feature rows, reproduces committed predictions and all metrics/errors/bootstrap intervals, and independently checks graph reachability plus 40 condition/view/arm menu and switch groups. REPLAY.json records numerical differences. Parent release/model bytes are checked before and after; protected evaluation remains unopened.','',
        f'Frozen model revision: `{REVISION}`. Parent UB31 manifest: `{UB31_MANIFEST}`. Parent ledger UB33 manifest: `{UB33_MANIFEST}`. RUN-MANIFEST.json binds the full package; RELEASE-IDENTITY.json binds the manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,primary_view='mixed',new_auxiliary_loss=False,
        production_architecture_unchanged=True,backbone_frozen=True,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-34',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=dict(UB31=UB31_MANIFEST,UB32=UB32_MANIFEST,UB33=UB33_MANIFEST),
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        parameters_per_trained_head=98433,updates_per_arm=1400,backbone_training_updates=0,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-34-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
