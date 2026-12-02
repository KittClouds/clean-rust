"""Fresh replay and seal for the second-join/five-statement experiment."""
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
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate'] and len(t['witness'])==3
    for n in ('SCORER-INITIAL.pt','FAMILY-SCHEDULE.npy'): assert sha(OUT/n)==sha(UB36/n)
    scale=scaler(); savedscale=np.load(OUT/'TRAIN-SCALER.npz')
    for k,value in scale.items(): assert np.array_equal(value,savedscale[k])
    refits={a:fit(a,replay=True) for a in ARMS}
    assert refits[ARMS[0]]['initial_state_sha256']==refits[ARMS[1]]['initial_state_sha256']
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r'); sample=sorted(range(len(raw)),key=lambda i:stable(['UB37-replay',i]))[:32]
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
        all_certified_positive_paths_have_three_transitions=True,all24_permutations_and_grammar_marginals_replayed=True,
        two_join_control_goal_and_direction_blind=True,all_five_statement_sets_and_token_budgets_matched=True,
        common_TRAIN_only_scaler_exact=True,matched_initialization_and_family_schedule_exact=True,training_replays=refits,
        feature_rows_reencoded=32,feature_max_abs_difference=delta,prediction_max_abs_differences=differences,
        all_metrics_errors_slices_and_bootstraps_exact=True,independent_menu_and_switch_checks=checked,
        independent_reversal_checks=20,all_parent_and_backbone_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); ext=read(OUT/'EXTRACTION.json')
    fits={arm:read(OUT/(arm+'-FIT.json')) for arm in ARMS}; costs=read(OUT/'INFERENCE-COST.json')
    primary=m['results']['mixed']['INPUT_ORDER']; s=primary['SHARED_POOL']; c=primary['JOIN_ORDERED']
    allshared=all(m['results'][v][o]['SHARED_POOL']['both_correct_pairs']==60 for v in VIEWS for o in ORDERS)
    if s['both_correct_pairs']==60:
        disposition='SECOND_JOIN_SHARED_POOL_SURVIVES_ALL_TESTED_PRESENTATIONS' if allshared else 'SECOND_JOIN_PRIMARY_SURVIVES_WITH_PRESENTATION_RESIDUAL'
    elif c['both_correct_pairs']==60: disposition='SECOND_JOIN_UNSUPPLIED_ASSOCIATION_RESIDUAL'
    else: disposition='SECOND_JOIN_INTERFACE_NOT_FULLY_ESTABLISHED'
    lines=['# FF-UB-37: the second join','',
        '**'+disposition+'**','',
        'Two new 98,433-parameter menu scorers operate on the same prospective three-transition task. SHARED_POOL receives one candidate and a common unordered four-fact continuation pool. JOIN_ORDERED receives the same statements reordered using two incidence joins, without a direction or reachability verdict. Both use frozen UltraBERT, the original head architecture, matched initialization, one shared TRAIN-only scaler and exactly 1,400 updates.','',
        '## Prospective task and input contract','',
        'THREE-TRANSITION-TWO-BRANCH-v1 has initial edges Start→A and Start→B, fixed middle edges A→C and B→D, and terminal edges C→Goal and Goal→D. The paired world reverses both terminal relationships, giving Goal→C and D→Goal. Only the terminal directions change; the unique successful initial branch switches. There are 40 vertices and 12 observed graph facts, including six disconnected nuisance facts. The designated public continuation channel exposes exactly the four middle/terminal facts to both candidates. Channel selection is programmed coarse observation, not learned retrieval or candidate-conditioned selection.','',
        'The correct route has exactly three transitions in TRAIN and EVAL. This experiment is not transfer to an unseen reasoning depth and does not run an iterative executor. The certified path is a teacher/diagnostic witness only; menu CE receives the initial-candidate target, never a preselected premise path. BFS supplies generation labels; independent transitive closure verifies them. A separate finite text rule checks the two directed source/destination joins and terminal goal. Neither rule feeds neural inference.','',
        'The new ABI jointly encodes Premise plus Continuation 1–4 and the question asking for two additional transitions. Final-layer question-token mean 768D concatenated with the union mean over all five statement spans 768D feeds the unchanged 1536→64 GELU/dropout 0.1→1 head. Both arms pool all five statements equally. There is no matching-span mask, auxiliary role head, recurrence, candidate attention, backbone training or oracle fallback.','',
        '## Exactly what the ordering control supplies','',
        'SHARED_POOL copies the same public pool permutation into both candidate packets and paired worlds. JOIN_ORDERED finds the edge incident to candidate.destination, takes its other endpoint, and finds the next incident edge excluding the first. Both tests are undirected equality checks: the second edge may point toward or away from the goal. The other branch is handled identically. The resulting order is candidate middle, candidate terminal, other middle, other terminal. It includes every fact and supplies both associations, not whether the terminal direction is useful. Replacing the query goal or reversing terminal directions leaves that ordering unchanged.','',
        'Each split contains all 24 pool permutations. TRAIN has 8 or 9 families per permutation and EVAL 2 or 3. Every canonical pool edge occurs equally often in each position, using a prespecified permutation quota assigned from public skeletons before the winner is chosen. Across paired winners the correct middle and terminal each occupy every shared position equally often: 30/120 EVAL worlds per position. Both arms have identical statement and word multisets, character counts and token budgets.','',
        'Every public edge slot has balanced original/contains/passive grammatical marginals (TRAIN 66 or 67 families per form; EVAL 20). Edge-specific forms remain fixed across paired worlds. Primary mixed grammar uses independent forms across candidate and pool facts. Nine secondary views cross candidate form with a uniform form for all pool facts; this is not an exhaustive 243-combination five-statement grammar sweep. A reversed-pool diagnostic is prespecified. JOIN_ORDERED is mechanically invariant to that reversal; its unchanged input is an engineering property.','',
        '## Matched populations and fit','',
        f"Both arms use the same 200 TRAIN families (400 paired worlds) and 60 fresh EVAL families (120 worlds). The versioned three-transition worlds are new and do not mutate earlier two-transition rows. Seeds are disjoint from prior public families. TRAIN nonquery coordinates 2–19 and EVAL coordinates 26–39, exact full graphs and rendered texts are disjoint. Unique texts: {a['unique_texts']['TRAIN']} TRAIN and {a['unique_texts']['EVAL']} EVAL. Every view and order reuses those 60 EVAL family units.",'',
        'The random initial checkpoint and 200-epoch paired-family schedule are copied byte-for-byte from UB36. The model/dropout RNG seed is shared. AdamW uses learning rate 0.001 and weight decay 0.01. Each arm receives 40,000 family exposures, 80,000 world exposures and 160,000 candidate exposures in 1,400 updates. One new shared TRAIN-only mean/std uses equal raw candidate exposures from both arms. No EVAL vector contributes. The fixed final epoch is frozen and predictions committed before opening EVAL oracle labels.','',
        '| Arm | Final TRAIN accuracy | TRAIN both-correct /200 | Updates | Fit seconds |',
        '|---|---:|---:|---:|---:|']
    for arm,f in fits.items():
        r=f['training_curve'][-1]; lines.append(f"| {arm} | {r['TRAIN_accuracy']:.2%} | {r['TRAIN_both_correct_pairs']} | {f['updates']} | {f['seconds']:.3f} |")
    lines+=['','## Primary fresh-family results','',
        '| Arm | Choices /120 | Both-correct pairs /60 | Both-wrong pairs /60 | Any switches /60 | Minimum correct-minus-other margin |',
        '|---|---:|---:|---:|---:|---:|']
    for arm,r in primary.items():
        lines.append(f"| {arm} | {r['correct']} | {r['both_correct_pairs']} | {r['both_wrong_pairs']} | {r['choice_changed_pairs']} | {r['correct_minus_other_margin']['minimum']:.6f} |")
    effect=m['paired_join_ordered_minus_shared']['mixed']['INPUT_ORDER']; d=effect['accuracy']; p=effect['both_correct']
    lines+=['',f"JOIN_ORDERED minus SHARED_POOL: accuracy {100*d['estimate']:+.2f} pp, 95% paired family-bootstrap interval [{100*d['lo95']:+.2f}, {100*d['hi95']:+.2f}]; both-correct-pair rate {100*p['estimate']:+.2f} pp, interval [{100*p['lo95']:+.2f}, {100*p['hi95']:+.2f}]. These use 5,000 resamples of 60 matched families. Perfect-score intervals do not establish zero population error.",'',
        'Both-correct means the successful branch switches correctly in both worlds. Any switch also includes inverted switches, which are counted separately as both wrong. Goal presence and candidate-plus-middle-only information cannot distinguish the paired labels; fixed candidate-0 tie-breaking gives 60/120 and 0/60 pairs. The complete finite text rule and graph oracle give 120/120 and 60/60 pairs.','',
        '## Presentation and position diagnostics','',
        '| View | Shared original /120 | Ordered control /120 | Shared reversed /120 | Shared choices changed by reversal /120 |',
        '|---|---:|---:|---:|---:|']
    for view in VIEWS:
        r=m['results'][view]; lines.append(f"| {view.replace('__',' / ')} | {r['INPUT_ORDER']['SHARED_POOL']['correct']} | {r['INPUT_ORDER']['JOIN_ORDERED']['correct']} | {r['REVERSED_ORDER']['SHARED_POOL']['correct']} | {m['pool_reversal'][view]['SHARED_POOL']['changed_choices']} |")
    lines+=['','| Arm / correct-fact shared position | 0 /30 | 1 /30 | 2 /30 | 3 /30 |','|---|---:|---:|---:|---:|']
    for arm,r in primary.items():
        for category in ('shared_matching_position','shared_terminal_position'):
            counts=[r['slices'][category][str(j)]['correct'] for j in range(4)]
            lines.append('| '+arm+' / '+category+' | '+' | '.join(map(str,counts))+' |')
    lines+=['','The position slices use the shared input order for identical cases in both arms. Actual JOIN_ORDERED middle/terminal positions are always 0/1. FAILURE-SLICES.json additionally records candidate identity, all 24 shared permutations, joint middle/terminal positions, candidate/four-pool grammar signatures, margins and first failed menus. ERRORS.jsonl retains each incorrect menu and its public packets. No error is corrected or retrained after scoring.','',
        '## Interpretation and computational limits','',
        f"The primary shared-pool scorer solves {s['both_correct_pairs']}/60 complete paired families; the ordering-assisted control solves {c['both_correct_pairs']}/60. This directly measures complete branch selection, not isolated recognition of individual relations.",'',
        'Strong shared-pool performance supports bounded use of evidence requiring two unsupplied associations in this frozen-encoder/readout assembly. It does not prove that the small head itself executes two explicit join operations, that the internal algorithm is symbolic, or that two independently learned operators have been composed. Contextual computation in frozen UltraBERT remains part of the effective system. A strong control with a weak shared arm would localize an association/presentation residual; if both fail, the longer pooled interface remains a competing explanation and an information ledger is needed before changing capacity.','',
        'This is a fully observed curated four-fact pool with taught finite grammar, fixed three-transition depth and a programmed observation channel. It is not generic graph search, open-ended planning, arbitrary-English reasoning or unseen-depth generalization. Prior successful one-join components remain sealed.','',
        '## Costs and integrity','',
        f"All {ext['unique_texts']} five-statement texts were newly encoded; no old raw vectors were reused across the changed context. Feature preparation took {ext['seconds']:.3f} seconds including loading, with {ext['peak_cuda_allocated_bytes']} peak allocated CUDA bytes. The raw mmap-compatible feature array occupies {(OUT/'FEATURES.npy').stat().st_size} bytes. The frozen backbone has 151,032,576 parameters; each new head has 98,433.",'']
    for arm in ARMS:
        lines.append(f"- {arm}: training peak CUDA allocation {fits[arm]['peak_cuda_allocated_bytes']} bytes; cached-vector scoring {costs['arms'][arm]['seconds']:.6f} seconds for {costs['arms'][arm]['unique_inputs']} rows. These are run receipts including dispatch/load-order effects, not end-to-end service benchmarks.")
    lines+=['','Fresh-process replay regenerates every graph, target, form, balanced permutation, control association, input mask and mapping; verifies positive paths have three transitions using independent transitive closure; recomputes the TRAIN-only scaler; repeats both complete 1,400-update fits and checks exact weights/curves; re-encodes 32 vectors; reproduces all scores, metrics, errors, slices and bootstrap intervals; independently checks 40 view/order/head pair groups and 20 reversal groups. Parent artifacts and backbone bytes are verified unchanged. Protected evaluation remains unopened.','',
        f'Parent UB36 manifest: `{UB36_MANIFEST}`. Frozen model revision: `{REVISION}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json bind the package.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as h: h.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,primary_shared_both_correct=s['both_correct_pairs'],
        primary_ordered_control_both_correct=c['both_correct_pairs'],all_tested_presentations_shared_perfect=allshared,
        three_transition_depth_in_TRAIN_and_EVAL=True,coarse_pool_programmed=True,backbone_frozen=True,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-37',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB36_MANIFEST,parameters_per_trained_head=98433,updates_per_arm=1400,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-37-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
