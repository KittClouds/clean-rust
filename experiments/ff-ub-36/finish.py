"""Fresh replay and sealing of the unsupplied-join/association-order comparison."""
import time
import numpy as np
from common import *
from data import key

def closure_oracle(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    valid=[c for c in (0,1) if reach[row['edges'][c]['destination'],row['goal']]]
    assert len(valid)==1; return valid[0]

def replay():
    from data import generate,catalog,audit
    from extract import encode
    from run import scaler,fit
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    assert [r for r in truth if r['split']=='TRAIN']==list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    assert [r for r in truth if r['split']=='EVAL']==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and texts==list(rows(OUT/'TEXTS.jsonl'))
    assert receipts==list(rows(OUT/'RETRIEVAL-RECEIPT.jsonl'))
    assert audit(worlds,truth,families,texts,ids,receipts)==read(OUT/'INPUT-AUDIT.json')
    savedids=np.load(OUT/'FEATURE-IDS.npz')
    for name in ids: assert np.array_equal(ids[name],savedids[name])
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate']
    for n in ('SCORER-INITIAL.pt','FAMILY-SCHEDULE.npy'): assert sha(OUT/n)==sha(UB35/n)
    scale=scaler(); savedscale=np.load(OUT/'TRAIN-SCALER.npz')
    for k,value in scale.items(): assert np.array_equal(value,savedscale[k])
    refits={a:fit(a,replay=True) for a in ARMS}
    assert refits[ARMS[0]]['initial_state_sha256']==refits[ARMS[1]]['initial_state_sha256']
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); sample=sorted(range(len(raw)),key=lambda i:stable(['UB36-replay',i]))[:32]
    fresh,lengths,_=encode(sample); delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
    assert delta<=1e-4 and np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    for view in VIEWS:
        for order in ORDERS:
            a=ids[key(ARMS[0],view,order)]; b=ids[key(ARMS[1],view,order)]; mask=(a>=0)&(b>=0)
            assert np.array_equal(lengths[a[mask]],lengths[b[mask]])
    pred,_=compute(); saved=dict(np.load(OUT/'PREDICTIONS.npz'))
    differences={a:float(np.max(np.abs(pred[a]-saved[a]))) for a in ARMS}
    assert max(differences.values())<=1e-6
    m,e=calculate(pred); assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    slices={v:{o:{a:r['slices'] for a,r in arms.items()} for o,arms in orders.items()} for v,orders in m['results'].items()}
    assert slices==read(OUT/'FAILURE-SLICES.json')
    selected=[r for r in truth if r['split']=='EVAL']; checked=0
    for view in VIEWS:
        for order in ORDERS:
            for arm in ARMS:
                correct=both=wrong=switches=0; margins=[]
                for start in range(0,120,2):
                    flags=[]; choices=[]
                    for t in selected[start:start+2]:
                        wi=t['world_index']; z=pred[arm][ids[key(arm,view,order)][wi]]; y=closure_oracle(worlds[wi])
                        choice=int(z.argmax()); flags.append(choice==y); choices.append(choice); margins.append(float(z[y]-z[1-y]))
                    correct+=sum(flags); both+=int(all(flags)); wrong+=int(not any(flags)); switches+=int(choices[0]!=choices[1])
                r=m['results'][view][order][arm]
                assert (correct,both,wrong,switches)==(r['correct'],r['both_correct_pairs'],r['both_wrong_pairs'],r['choice_changed_pairs'])
                assert min(margins)==r['correct_minus_other_margin']['minimum']; checked+=1
        for arm in ARMS:
            a=np.array([pred[arm][ids[key(arm,view,ORDERS[0])][t['world_index']]].argmax() for t in selected])
            b=np.array([pred[arm][ids[key(arm,view,ORDERS[1])][t['world_index']]].argmax() for t in selected])
            assert int((a!=b).sum())==m['pool_reversal'][view][arm]['changed_choices']
    return dict(status='PASS',fresh_process=True,public_graphs_regenerated=520,independent_transitive_closure_agreements=520,
        shared_pool_no_candidate_association_and_control_reordering_replayed=True,all_three_statement_sets_and_token_budgets_matched=True,
        common_TRAIN_only_scaler_exact=True,matched_initialization_and_family_schedule_exact=True,training_replays=refits,
        feature_rows_reencoded=32,feature_max_abs_difference=delta,prediction_max_abs_differences=differences,
        all_metrics_errors_slices_and_bootstraps_exact=True,independent_menu_and_switch_checks=checked,
        independent_reversal_checks=20,all_parent_and_backbone_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); ext=read(OUT/'EXTRACTION.json')
    fits={arm:read(OUT/(arm+'-FIT.json')) for arm in ARMS}; costs=read(OUT/'INFERENCE-COST.json')
    primary=m['results']['mixed']['INPUT_ORDER']; s=primary['SHARED_POOL']; c=primary['MATCH_FIRST']
    allshared=all(m['results'][v][o]['SHARED_POOL']['both_correct_pairs']==60 for v in VIEWS for o in ORDERS)
    if s['both_correct_pairs']==60:
        disposition='SHARED_POOL_JOIN_SURVIVES_ALL_TESTED_PRESENTATIONS' if allshared else 'SHARED_POOL_PRIMARY_JOIN_WITH_PRESENTATION_RESIDUAL'
    elif c['both_correct_pairs']==60: disposition='MISSING_JOIN_ASSOCIATION_INTERFACE_RESIDUAL'
    else: disposition='THREE_STATEMENT_JOIN_INTERFACE_NOT_FULLY_ESTABLISHED'
    lines=['# FF-UB-36: the missing join','',
        '**'+disposition+'**','',
        'Two newly trained 98,433-parameter scorers receive the same three statements: one initial candidate and both downstream continuations. SHARED_POOL receives a candidate-independent pool order. MATCH_FIRST receives the same statement set, reordered by a programmed incidence join so the continuation touching the candidate destination is first. No relevant fact is removed in either arm. Both train with the same initialization, shared TRAIN-only scaler, paired families, optimizer and 1,400-update budget.','',
        '## Input and intervention','',
        'The new three-statement ABI jointly encodes Premise, Continuation 1, Continuation 2 and the unchanged current/goal question. Final-layer question-token mean 768D and the union mean over all three statement spans 768D feed the original 1536→64 GELU/dropout 0.1→1 head. Evidence pooling includes both continuations equally; it never selects a matching span. The frozen 151,032,576-parameter UltraBERT is unchanged.','',
        'Coarse retrieval collects noninitial observed edges incident to the union of the two initial branch destinations. This is programmed structural engineering and is credited. In this population it returns exactly two edges. SHARED_POOL uses one public permutation determined by names and initial edges, shared by both candidate packets and paired worlds; its text ordering does not consult candidate association, direction, reachability or labels. MATCH_FIRST additionally supplies the association through first position, using incidence with the visible candidate destination. It supplies no direction verdict.','',
        'Both continuations mention the goal, both are supplied to each candidate, and paired worlds reverse which branch reaches it. Each same-candidate paired packet preserves its word multiset; a word-multiset-only scorer cannot solve both paired worlds. Candidate and goal coordinates remain fixed during the intervention. Character counts and encoded token counts match between arms; total attention-mask length and fact budget are controlled, while token positions deliberately change with order.','',
        'The primary view uses input-only mixed grammatical forms. Nine secondary views cross candidate form with a uniform form for both pool facts. They are not an exhaustive 27-way triple-grammar sweep; primary mixed facts may independently use different forms. A prespecified reversed-pool diagnostic changes only SHARED_POOL order. MATCH_FIRST inputs are mechanically identical under reversal; its invariance is not a new capability result.','',
        '## Populations and matched training','',
        f"The 200 TRAIN families reuse the 400 incident worlds from sealed UB35 and their edge-specific grammar assignments. EVAL comprises 60 fresh independent families, 120 paired worlds, with disjoint seeds, exact full graphs and TRAIN/EVAL local text. Nonquery coordinates 2–19 are TRAIN-only; 26–39 are EVAL-only. Unique three-statement texts: {a['unique_texts']['TRAIN']} TRAIN and {a['unique_texts']['EVAL']} EVAL. Every view and pool order reuses those same 60 evaluation family units.",'',
        'The initial checkpoint and family schedule are byte-identical to UB35. AdamW uses learning rate 0.001 and weight decay 0.01; RNG/dropout seed is shared. Each arm runs 200 epochs, 1,400 updates, 40,000 family exposures, 80,000 world exposures and 160,000 candidate exposures. Paired siblings stay together in each minibatch. One new TRAIN-only scaler is shared over equal candidate exposures from both arms; it is necessarily refitted for the changed three-statement representation. No EVAL feature contributes to it. No auxiliary role label, diagnostic probe or oracle fallback is used.','',
        '| Arm | Final TRAIN accuracy | TRAIN both-correct /200 | Updates | Fit seconds |',
        '|---|---:|---:|---:|---:|']
    for arm,f in fits.items():
        r=f['training_curve'][-1]; lines.append(f"| {arm} | {r['TRAIN_accuracy']:.2%} | {r['TRAIN_both_correct_pairs']} | {f['updates']} | {f['seconds']:.3f} |")
    lines+=['','Both heads use the fixed final epoch, with no EVAL selection or tuning. Predictions are committed before EVAL oracle scoring. Training curves and tensor/scaler hashes are retained.','',
        '## Primary fresh-family results','',
        '| Arm | Choices /120 | Both-correct pairs /60 | Both-wrong pairs /60 | Any switches /60 | Minimum correct-minus-other margin |',
        '|---|---:|---:|---:|---:|---:|']
    for arm,r in primary.items():
        lines.append(f"| {arm} | {r['correct']} | {r['both_correct_pairs']} | {r['both_wrong_pairs']} | {r['choice_changed_pairs']} | {r['correct_minus_other_margin']['minimum']:.6f} |")
    effect=m['paired_match_first_minus_shared']['mixed']['INPUT_ORDER']; d=effect['accuracy']; p=effect['both_correct']
    lines+=['',f"MATCH_FIRST minus SHARED_POOL: accuracy {100*d['estimate']:+.2f} pp, paired 95% family-bootstrap interval [{100*d['lo95']:+.2f}, {100*d['hi95']:+.2f}]; both-correct-pair rate {100*p['estimate']:+.2f} pp, interval [{100*p['lo95']:+.2f}, {100*p['hi95']:+.2f}]. Intervals use 5,000 resamples over 60 matched families. Perfect-score intervals do not establish zero population error.",'',
        'Correct paired switches require both worlds to be right. A reversed switch counts as both wrong. A finite visible-text join-plus-direction checker and independent graph oracle solve 120/120 and 60/60 pairs. Goal-name presence ties between candidates; fixed candidate-0 tie-breaking gives 60/120 and 0/60 pairs. These rule outputs never feed either neural head.','',
        '## Position, identity and grammar diagnostics','',
        '| Arm | Correct continuation in shared position 0 /60 | Shared position 1 /60 | Correct candidate 0 /60 | Correct candidate 1 /60 |',
        '|---|---:|---:|---:|---:|']
    for arm,r in primary.items():
        x=r['slices']; lines.append(f"| {arm} | {x['shared_matching_position']['0']['correct']} | {x['shared_matching_position']['1']['correct']} | {x['candidate_id']['0']['correct']} | {x['candidate_id']['1']['correct']} |")
    lines+=['','Position here is the correct candidate’s matching continuation position in the common SHARED_POOL ordering, used to compare arms on identical cases. Actual MATCH_FIRST matching position is always 0.','',
        '| View | Shared original /120 | Match-first /120 | Shared reversed /120 | Shared choices changed by reversal /120 |',
        '|---|---:|---:|---:|---:|']
    for view in VIEWS:
        r=m['results'][view]; lines.append(f"| {view.replace('__',' / ')} | {r['INPUT_ORDER']['SHARED_POOL']['correct']} | {r['INPUT_ORDER']['MATCH_FIRST']['correct']} | {r['REVERSED_ORDER']['SHARED_POOL']['correct']} | {m['pool_reversal'][view]['SHARED_POOL']['changed_choices']} |")
    lines+=['','FAILURE-SLICES.json retains actual/shared matching positions, correct candidate identity, candidate/pool-slot grammar triples, margins and the first failed menu in each cell. ERRORS.jsonl retains every failed menu and its visible packets. METRICS.json includes all paired outcomes, score responses and reversal effects. These are first-choice tasks, not rollouts; first error means first in frozen evaluation order.','',
        '## Interpretation','',
        'This experiment measures the benefit of an association-supplying ordering interface when fact quantity is held constant. It compares complete trained assemblies, including how contextual representations respond to order; it does not uniquely identify an internal neural join algorithm. If both arms are weak, the three-statement representation/readout itself remains a competing explanation. If the positive control is strong while the shared-pool arm fails, the missing association is localized more sharply.','',
        'Success of SHARED_POOL would demonstrate bounded learned use of an unsupplied candidate-continuation association on the tested grammar and family distribution. Coarse retrieval, the controlled renderer, role coordinates and exact graph verification remain engineered components. There is no general graph-search, unrestricted planning or unseen-grammar claim. Historical UB35 remains sealed as its original two-fact component.','',
        '## Costs, receipts and replay','',
        f"All {ext['unique_texts']} new three-statement texts were encoded under the new ABI; no old two-fact raw vectors were reused. Feature preparation took {ext['seconds']:.3f} seconds including loading; peak allocated CUDA bytes were {ext['peak_cuda_allocated_bytes']}. The raw array occupies {(OUT/'FEATURES.npy').stat().st_size} bytes.",'']
    for arm in ARMS:
        lines.append(f"- {arm}: 98,433 trained parameters, fit peak CUDA allocation {fits[arm]['peak_cuda_allocated_bytes']} bytes; cached-vector scoring {costs['arms'][arm]['seconds']:.6f} seconds for {costs['arms'][arm]['unique_inputs']} rows. Dispatch/load-order effects are included; these are run receipts, not a service benchmark.")
    lines+=['','Fresh-process replay regenerates all graphs, targets, coarse pools, positive-control joins, forms, orderings, text masks and split checks. It recomputes the shared TRAIN-only scaler, refits both heads for the exact 1,400 updates, checks weights/curves, re-encodes 32 feature rows, reproduces all predictions/metrics/errors/slices/bootstrap intervals and independently verifies graph reachability plus 40 view/order/arm pair groups and 20 reversal groups. Ancestor releases and backbone bytes are verified unchanged. Protected evaluation remains unopened.','',
        f'Parent UB35 manifest: `{UB35_MANIFEST}`. Frozen model revision: `{REVISION}`. RUN-MANIFEST.json binds the artifacts and RELEASE-IDENTITY.json binds that manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as h: h.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,primary_shared_both_correct=s['both_correct_pairs'],
        primary_match_first_both_correct=c['both_correct_pairs'],all_tested_presentations_shared_perfect=allshared,
        coarse_retrieval_programmed=True,backbone_frozen=True,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-36',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB35_MANIFEST,parameters_per_trained_head=98433,updates_per_arm=1400,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-36-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
