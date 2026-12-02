"""Fresh-process semantic/feature/fit/metric replay, bounded report and seal."""
import time
import numpy as np
from common import *
from data import CASES,UNIFORM,key

def closure_oracle(row):
    reach=np.zeros((40,40),bool)
    for e in row['edges']: reach[e['source'],e['destination']]=True
    for k in range(40): reach|=reach[:,k,None]&reach[k,None,:]
    assert not reach.diagonal().any()
    choices=[c for c in (0,1) if reach[row['edges'][c]['destination'],row['goal']]]
    assert len(choices)==1; return choices[0]

def replay():
    from data import generate,catalog,audit,fit_records
    from extract import encode
    from fit import fit
    from predict import compute
    from score import calculate,committed,SYSTEMS
    check_freeze(); verify_parent(); committed()
    for n,h in read(OUT/'MODEL-FREEZE.json')['artifacts'].items(): assert sha(OUT/n)==h
    assert sha(OUT/'TRAIN-SCALER.npz')==sha(UB37/'TRAIN-SCALER.npz')
    assert sha(OUT/'SCORER-head.pt')==sha(UB37/'SHARED_POOL-head.pt')
    worlds,truth,families=generate(); texts,ids=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl')) and families==list(rows(OUT/'FAMILIES.jsonl'))
    assert texts==list(rows(OUT/'TEXTS.jsonl'))
    assert fit_records(worlds,truth,ids)==list(rows(OUT/'FIT-TEACHER.jsonl'))
    assert [t for t in truth if t['split']=='EVAL']==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    savedids=np.load(OUT/'FEATURE-IDS.npz')
    for n in ids: assert np.array_equal(ids[n],savedids[n])
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate'] and len(t['witness'])==3
    p,r=fit(); savedprobe=np.load(OUT/'LINEAR-PROBE.npz')
    parameter_delta=max(float(np.max(np.abs(p[n]-savedprobe[n]))) for n in p)
    assert parameter_delta<=1e-10
    oldfit=read(OUT/'FIT.json')
    assert r['curve']==oldfit['curve'] and r['FIT_accuracy']==oldfit['FIT_accuracy']
    raw=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    sample=sorted(range(len(raw)),key=lambda i:stable(['UB38-replay',i]))[:32]
    fresh,lengths,_=encode(sample)
    delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
    assert delta<=1e-4 and np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    pred,_=compute(); saved=dict(np.load(OUT/'PREDICTIONS.npz'))
    score_delta={s:float(np.max(np.abs(pred[s]-saved[s]))) for s in SYSTEMS}
    assert max(score_delta.values())<=1e-6
    m,e,d=calculate(pred)
    assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl')) and d==read(OUT/'FAILURE-SLICES.json')
    evaluation=[t for t in truth if t['split']=='EVAL']; checks=0
    for view,order in CASES+(('mixed','INPUT_ORDER'),('mixed','REVERSED_ORDER')):
        for s in SYSTEMS:
            good=both=wrong=flips=0
            for i in range(0,120,2):
                flags=[]; choices=[]
                for t in evaluation[i:i+2]:
                    wi=t['world_index']; z=pred[s][ids[key(view,order)][wi]]; y=closure_oracle(worlds[wi]); choice=int(z.argmax())
                    flags.append(choice==y); choices.append(choice)
                good+=sum(flags); both+=int(all(flags)); wrong+=int(not any(flags)); flips+=int(choices[0]!=choices[1])
            q=m['results'][key(view,order)][s]
            assert (good,both,wrong,flips)==(q['correct'],q['both_correct_pairs'],q['both_wrong_pairs'],q['choice_changed_pairs'])
            checks+=1
    return dict(status='PASS',fresh_process=True,graphs_regenerated=520,independent_closure_agreements=520,
        all24_permutations_per_family_replayed=True,FIT_records_replayed=19200,
        exact_UB37_feature_kernel=True,production_head_and_scaler_byte_identical=True,
        fresh_linear_refit_max_abs_difference=parameter_delta,linear_fit_curve_exact=True,
        reencoded_feature_rows=32,feature_max_abs_difference=delta,prediction_max_abs_differences=score_delta,
        metrics_errors_slices_bootstraps_exact=True,independent_menu_pair_checks=checks,
        all_parent_and_backbone_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); f=read(OUT/'FIT.json'); a=read(OUT/'INPUT-AUDIT.json')
    ext=read(OUT/'EXTRACTION.json'); cost=read(OUT/'INFERENCE-COST.json'); r=m['results'][m['primary']]
    all24=m['all24_mixed']; pm=r['probe']; old=r['production']; local=r['probe_local']; exhaustive=all24['systems']['probe']
    if exhaustive['families_all24_pairs_correct']==60:
        disposition='SECOND_JOIN_LINEARLY_ACCESSIBLE_ACROSS_ALL_TESTED_MIXED_POOL_ORDERS'
    elif pm['both_correct_pairs']>=48 and exhaustive['accuracy']>=.9:
        disposition='SECOND_JOIN_LINEARLY_ACCESSIBLE_WITH_PRESENTATION_RESIDUAL'
    else: disposition='SECOND_JOIN_LINEAR_ACCESSIBILITY_NOT_RELIABLY_ESTABLISHED'
    if exhaustive['accuracy']>=.9:
        conclusion='The diagnostic exposes a substantially usable linear decision on fresh families. The production training objective/policy is therefore a stronger suspect than complete loss of the tested distinction, while the remaining order/grammar errors bound that conclusion.'
    elif f['FIT_accuracy']>=.95:
        conclusion='The probe fits the diagnostic teaching population well but does not reliably transfer the two-join decision to held-out families. This does not reproduce the earlier information-ledger successes. Alongside UB37’s strong join-ordered control, the result motivates a presentation/binding investigation or a later sequential decomposition test; it does not prove information absent.'
    else:
        conclusion='The fixed linear diagnostic does not reliably solve even its FIT population. Its held-out result leaves localization unresolved and cannot establish information absence or an unavoidable composition limit. More suitable diagnostic instruments or a later decomposition test remain open.'
    # This descriptive disposition never controls fitting, checkpoint selection or scoring.
    lines=['# FF-UB-38: the second-join information ledger','', '**'+disposition+'**','',
        f"On 60 new paired EVAL families, the 1,537-parameter linear probe makes {pm['correct']}/120 primary choices and solves both worlds in {pm['both_correct_pairs']}/60 families. The frozen UB37 shared-pool scorer makes {old['correct']}/120 choices and solves {old['both_correct_pairs']}/60 complete pairs on exactly the same packets. Binary candidate decoding is {local['accuracy']:.2%} accuracy / {local['BA']:.2%} balanced accuracy / {local['macro_F1']:.2%} macro-F1.",'',
        '## Frozen instrument and diagnostic supervision','',
        'The model-facing contract is unchanged from UB37 SHARED_POOL: one initial candidate, the same four continuation facts for both candidates, and the original question. The exact pinned UB37 extraction kernel jointly encodes all five statements with frozen UltraBERT, then concatenates final-layer question-token mean768D and all-five-statement-token mean768D. There is no new pooling, attention, matching mask, candidate-specific retrieval, role head, join-supplying order or symbolic path in neural inference. The 151,032,576 backbone parameters remain frozen.','',
        'The UB37 shared-pool 98,433-parameter checkpoint and TRAIN scaler are copied byte-for-byte. Production FP32 standardization is retained before converting probe inputs to FP64. No scaler refit, production-head update or alternative surface is tried. The diagnostic receives only the resulting 1,536 features. Its binary teacher says whether this candidate begins the valid three-transition route. Labels, families, graph witnesses, directions and joins never become feature fields.','',
        'A single zero-initialized affine logit has 1,537 trained parameters, including bias. CPU FP64 LBFGS with strong-Wolfe search minimizes mean binary cross-entropy plus 0.5||W||²/N, with no bias penalty, fixed C1, max1,000 iterations/max1,250 evaluations, gradient tolerance1e-7 and change tolerance1e-9. Threshold0 and unrestricted two-candidate argmax are fixed in advance. No EVAL tuning or architecture repair occurs.','',
        f"There are 200 new FIT families /400 worlds and 60 new EVAL families /120 worlds. All24 pool permutations are included within every family. FIT has19,200 labeled candidate exposures, balanced9,600/9,600, and uses mixed per-edge grammar. Each family has equal weight. This is explicit diagnostic supervision across all orders, a substantially different objective/exposure budget from the historical menu scorer; it is not a matched teaching repair. FIT accuracy is {f['FIT_accuracy']:.2%}; LBFGS took {f['optimizer_iterations']} iterations / {f['closure_evaluations']} closure evaluations and {f['seconds']:.3f} seconds. Final gradient max is {f['curve'][-1]['gradient_max']:.8g}.",'',
        '## Population, truth custody and controls','',
        'The existing UB37 public generator is reused with a prospectively new namespace and family identities. Start→A and Start→B are initial candidates; A→C and B→D are fixed middle facts. Paired worlds reverse terminal edges C→Goal/Goal→D to Goal→C/D→Goal, switching the unique successful branch. No new graph semantics are introduced. A programmed public observation channel supplies all four downstream facts equally to both candidates; it does not attach continuations to candidates. Query-relative coordinates and finite grammar remain engineered structure.','',
        'FIT nonquery coordinates2–19 and EVAL26–39, full graphs, exact text and seeds are disjoint. Seeds are also disjoint from earlier UB25–37 public families. Both members retain candidate identities, grammar assignments, pool order and word multisets; only the two terminal directions change. Thus goal-name/word-bag policies cannot distinguish the paired winners: constant choice gives60/120 and0/60 pairs. BFS generates targets; an independent40-vertex transitive-closure evaluator and a finite text join-and-direction rule validate them. Neither supplies model decisions.','',
        f"Unique encoded texts: FIT {a['unique_texts']['FIT']}, EVAL {a['unique_texts']['EVAL']}. Exact text matches with the historical UB37 catalog: FIT {a['historical_UB37_exact_text_matches']['FIT']}, EVAL {a['historical_UB37_exact_text_matches']['EVAL']}. Name substitutions alone are not treated as fresh structure. Canonical short branch topology is shared by design; novel full families and coordinate configurations do not establish arbitrary-graph generalization.",'',
        'All executable sources, populations, labels and evaluation rules were frozen before extraction/fitting. The probe and unchanged production files were frozen and all logits committed before the scoring program opened EVAL-ORACLE.jsonl. Generator preparation necessarily validated synthetic labels; that contact is distinct from model fitting and prediction. Existing protected evaluation remains unopened.','',
        '## Primary balanced input-order subset','',
        '| System | Choices /120 | Both correct /60 | One correct /60 | Both wrong /60 | Any switches /60 | Min correct-minus-other margin |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for s in ('probe','production'):
        q=r[s]; lines.append(f"| {s} | {q['correct']} | {q['both_correct_pairs']} | {q['one_correct_pairs']} | {q['both_wrong_pairs']} | {q['choice_changed_pairs']} | {q['correct_minus_other_margin']['minimum']:.6f} |")
    effect=r['probe_minus_production']; ci=effect['accuracy_CI']; pci=effect['pair_CI']
    lines+=['',f"Probe minus production accuracy: {100*ci['estimate']:+.2f} pp,95% paired-family bootstrap [{100*ci['lo95']:+.2f},{100*ci['hi95']:+.2f}]. Both-correct pair rate: {100*pci['estimate']:+.2f} pp,[{100*pci['lo95']:+.2f},{100*pci['hi95']:+.2f}]. All intervals resample60 family units5,000 times, preserving both worlds and correlated orders.",'',
        'Probe local confusion, in unreachable/reachable order: `'+str(local['confusion_UNREACHABLE_REACHABLE'])+'`. The production scorer has no prespecified calibrated binary threshold, so only menu ranking and same-candidate counterfactual score responses are interpreted. A positive score response can exist without both menus being correct.','',
        '## Exhaustive mixed-grammar order test','',
        '| System | Choices /2880 | Correct pair exposures /1440 | Families correct under all24 orders /60 | Worlds whose choice varies across orders /120 |',
        '|---|---:|---:|---:|---:|']
    for s in ('probe','production'):
        q=all24['systems'][s]
        lines.append(f"| {s} | {q['menu_correct']} | {q['both_correct_pair_exposures']} | {q['families_all24_pairs_correct']} | {q['worlds_choice_changes_across_orders']} |")
    q=all24['probe_local']
    lines+=['',f"All-order local decoding: {q['accuracy']:.2%} accuracy / {q['BA']:.2%} BA / {q['macro_F1']:.2%} macro-F1 over5,760 correlated candidate exposures. These are still60 independent families, not5,760 independent tests. Each per-order result, confidence interval, counterfactual response, margin and first error is retained in METRICS.json and FAILURE-SLICES.json.",'',
        '## Grammar and reversal diagnostics','',
        'Nine secondary cells cross candidate form with one uniform pool form. They are scored only at each family’s balanced public order and its reverse. Primary mixed grammar independently varies per-edge forms; this is not an exhaustive3^5 grammar sweep. All three finite constructions occur in FIT.','',
        '| Candidate / pool form | Probe input /120 | Frozen scorer input /120 | Probe reverse /120 | Probe paired input /60 |',
        '|---|---:|---:|---:|---:|']
    for view in UNIFORM:
        a=m['results'][key(view,'INPUT_ORDER')]; b=m['results'][key(view,'REVERSED_ORDER')]
        lines.append(f"| {view.replace('__',' / ')} | {a['probe']['correct']} | {a['production']['correct']} | {b['probe']['correct']} | {a['probe']['both_correct_pairs']} |")
    lines+=['',f"Reversing the mixed public order changes {m['pool_reversal']['probe']['changed_choices']}/120 probe decisions and {m['pool_reversal']['production']['changed_choices']}/120 frozen-scorer decisions. Position/grammar/candidate slices and linked feature IDs expose these residuals without using them to alter fitting.",'',
        '## Interpretation','',conclusion,'',
        'Successful decoding would establish linear accessibility of this bounded binary decision under a newly taught diagnostic, while the frozen production scorer might still fail to use it. Order-dependent success would identify presentation-dependent accessibility. Weak held-out decoding, particularly alongside weak FIT fit, would leave localization unresolved: a failed linear instrument cannot prove information absent, nor rule out nonlinear decoding, alternative representations or sequential decomposition. No decomposition or capacity change is included here.','',
        'Even perfect decoding would not prove that UltraBERT internally executes two symbolic joins, that the readout implements a general joining algorithm, or that this is learned graph search. The tested surface includes frozen contextual encoder computation, coarse engineered retrieval, fixed coordinates, taught syntax and a curated four-fact pool. Binary diagnostic supervision and menu supervision are distinct interventions.','',
        '## Costs and reproducibility','',
        f"Encoding {ext['unique_texts']} fresh text contexts took {ext['seconds']:.3f} seconds including model load; peak CUDA allocation {ext['peak_cuda_allocated_bytes']} bytes. No feature cache was reused. Raw mmap-compatible FEATURES.npy occupies {(OUT/'FEATURES.npy').stat().st_size} bytes. Probe fitting took {f['seconds']:.3f} seconds; cached-vector probe scoring {cost['probe_CPU_seconds']:.6f} seconds, production GPU scoring {cost['frozen_production_GPU_seconds']:.6f} seconds. These are run receipts, not end-to-end serving benchmarks.",'',
        'Fresh-process replay regenerates all520 graphs, family identities, labels, texts, masks and exhaustive permutation mappings; independently verifies reachability; refits the linear probe and checks weights/curves; re-encodes32 feature rows; reproduces logits, metrics, errors, slices and bootstrap intervals; independently checks every view/order/system menu and paired switch count. Parent files, frozen head, scaler and model bytes are verified unchanged.','',
        f'Frozen model revision: `{REVISION}`. Parent UB37 manifest: `{UB37_MANIFEST}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json bind this release.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as h: h.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,primary_probe_pairs=pm['both_correct_pairs'],
        primary_production_pairs=old['both_correct_pairs'],probe_all24_robust_families=exhaustive['families_all24_pairs_correct'],
        probe_FIT_accuracy=f['FIT_accuracy'],probe_EVAL_all24_accuracy=exhaustive['accuracy'],
        failed_probe_does_not_prove_absence=True,backbone_and_production_frozen=True,protected_evaluation_opened=False))

def main():
    start=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-start; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-38',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB37_MANIFEST,probe_parameters=1537,production_parameters=98433,
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-38-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
