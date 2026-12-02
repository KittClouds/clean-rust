"""Fresh-process full replay, independent oracle/count checks, then immutable seal."""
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
    from data import generate,catalog,audit
    from extract import encode
    from fit import fit
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    worlds,truth,families=generate(); texts,ids,receipts=catalog(worlds)
    assert worlds==list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    assert [r for r in truth if r['split']=='EVAL']==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl')) and texts==list(rows(OUT/'TEXTS.jsonl'))
    assert receipts==list(rows(OUT/'RETRIEVAL-RECEIPT.jsonl'))
    for v in VIEWS: assert np.array_equal(ids[v],np.load(OUT/'FEATURE-IDS.npz')[v])
    assert audit(worlds,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for row,t in zip(worlds,truth): assert closure_oracle(row)==t['correct_candidate']
    teacher=list(rows(OUT/'TRAIN-TEACHER.jsonl'))
    for r in teacher:
        t=truth[r['world_index']]; assert t['split']=='TRAIN'
        assert r['label']==int(r['candidate']==t['correct_candidate'])
        assert r['feature_id']==ids[r['view']][r['world_index'],r['candidate']]
    assert sha(OUT/'SCORER-head.pt')==sha(UB31/'LOOKAHEAD-head.pt')
    assert sha(OUT/'TRAIN-SCALER.npz')==sha(UB31/'TRAIN-SCALER.npz')
    old=np.load(OUT/'FEATURES.npy',mmap_mode='r')
    sample=sorted(range(len(old)),key=lambda i:stable(['UB33-replay',i]))[:32]
    fresh,lengths,_=encode(sample); delta=max(float(np.max(np.abs(fresh[i]-old[i]))) for i in sample)
    assert delta<=1e-4 and np.array_equal(lengths,np.load(OUT/'TOKEN-LENGTHS.npy'))
    params,receipt=fit(); saved=np.load(OUT/'LINEAR-PROBE.npz')
    weightdelta={k:float(np.max(np.abs(params[k]-saved[k]))) for k in params}
    assert max(weightdelta.values())<=1e-10
    assert receipt['curve']==read(OUT/'FIT.json')['curve']
    pred,_=compute(); savedpred=dict(np.load(OUT/'PREDICTIONS.npz'))
    differences={k:float(np.max(np.abs(pred[k]-savedpred[k]))) for k in pred}
    assert max(differences.values())<=1e-6
    m,e=calculate(pred); assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl'))
    # Independent local label, complete-menu and paired-switch arithmetic.
    evaltruth=[r for r in truth if r['split']=='EVAL']; independently_checked=0
    for v in VIEWS:
        localcorrect=0
        for system in ('probe','production'):
            correct=both=wrong=switches=0
            for i in range(0,len(evaltruth),2):
                pair=evaltruth[i:i+2]; flags=[]; choices=[]
                for t in pair:
                    wi=t['world_index']; z=pred[system][ids[v][wi]]; choice=int(z.argmax())
                    choices.append(choice); flags.append(choice==closure_oracle(worlds[wi]))
                    if system=='probe':
                        for c in (0,1): localcorrect+=int((z[c]>=0)==(c==t['correct_candidate']))
                correct+=sum(flags); both+=int(all(flags)); wrong+=int(not any(flags)); switches+=int(choices[0]!=choices[1])
            r=m['views'][v][system+'_menu']
            assert (correct,both,wrong,switches)==(r['correct'],r['both_correct_pairs'],r['both_wrong_pairs'],r['choice_changed_pairs'])
            independently_checked+=1
        assert localcorrect==m['views'][v]['probe_local']['correct']
    return dict(status='PASS',fresh_process=True,public_graphs_regenerated=360,
        independent_transitive_closure_agreements=360,all_TRAIN_targets_replayed=len(teacher),
        all_retrievals_grammar_word_multisets_collisions_and_split_checks_replayed=True,
        feature_rows_reencoded=32,feature_max_abs_difference=delta,probe_refit_max_abs_difference=weightdelta,
        exact_TRAIN_optimization_curve_reproduced=True,prediction_max_abs_differences=differences,
        all_metrics_errors_and_bootstraps_exact=True,independent_menu_and_switch_checks=independently_checked,
        frozen_scorer_scaler_and_all_parent_bytes_unchanged=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); fitreceipt=read(OUT/'FIT.json'); a=read(OUT/'INPUT-AUDIT.json')
    ext=read(OUT/'EXTRACTION.json'); cost=read(OUT/'INFERENCE-COST.json'); rep=read(OUT/'REPLAY.json')
    strong=all(r['probe_local']['BA']>=.95 and r['probe_menu']['accuracy']>=.95 for r in m['views'].values())
    disposition='BOUNDED_COMPOSITION_DIRECTION_ACCESSIBLE_POLICY_RESIDUAL' if strong else 'LINEAR_COMPOSITION_ACCESSIBILITY_PARTIAL'
    lines=['# FF-UB-33: the composition direction ledger','',
        '**'+disposition+'**','',
        'This diagnostic trains exactly one1537parameter binary linear observer on the existing1536D UB31 feature surface. The98433parameter UB31 production scorer,its TRAIN-only standardizer,the151032576parameter UltraBERT,incident retrieval and pooling remain unchanged. No production repair or new execution policy is installed.','',
        '## Population and model-facing ABI','',
        '120new TRAIN families supply240 paired worlds;60new EVAL families supply120 paired worlds. The same initial edges,query,coordinates and nuisance facts occur in each pair. Only the two downstream edge directions switch. Each candidate packet mentions the goal;the correct first branch changes. Paired packet word multisets are identical. All graphs are DAGs with40vertices and12observed edges. Independent transitive closure verifies every label.','',
        'Nonquery coordinates2–19 are TRAIN-only;26–39 are EVAL-only. Current and goal remain Entity0 and Entity1. Seeds,families,exact full graphs and rendered TRAIN/EVAL inputs are disjoint. This is independent-family and coordinate transfer within the same fork motif,not a novel graph-reasoning schema. EVAL input text has zero overlap with the UB31 LOOKAHEAD head’s actual training texts.','',
        'The frozen UB32 incident retriever gathers the unique noninitial edge touching each candidate destination without consulting goal,direction or reachability. Each packet uses the exact UB31 Premise / Continuation / Question format. Final question-token mean768D and union-of-two-fact-token mean768D are concatenated. The original FP32 standardization is applied before FP64 linear fitting. Full graphs,oracle labels,parsed directions,split/family metadata and correctness flags never enter encoder inputs or prediction.','',
        'All nine candidate/continuation syntax combinations are taught and tested. Each TRAIN family contributes36 equally weighted packet exposures:two worlds,two candidates,nine constructions. Mixed menus are evaluation-only recombinations of these features and do not add training loss. All nine uniform-combination views plus one input-only mixed view reuse the same60 EVAL families.','',
        f"TRAIN supervision:4320packet exposures but only{a['unique_texts']['TRAIN']}unique texts. EVAL:{a['unique_texts']['EVAL']}unique texts,2160all-nine packet exposures and240mixed-view packet exposures. These view/candidate counts are not independent sample counts.",'',
        '## Fixed diagnostic fit','',
        'Binary logistic probe:FORWARD=1,BACKWARD=0;1536weights plus one bias. Zero initialization,CPU FP64 LBFGS strong_wolfe,C=1,meanBCE+.5*||W||²/N,bias unpenalized. One predetermined fit with no EVAL calibration or checkpoint selection. Threshold is fixed at0;complete-menu choice is unrestricted argmax of the two probe logits. The production scorer is evaluated by its original relative menu scores;its absolute logit0 has no calibrated binary meaning.','',
        f"TRAIN accuracy:{fitreceipt['TRAIN_accuracy']:.2%};optimizer iterations:{fitreceipt['optimizer_iterations']};closure evaluations:{fitreceipt['closure_evaluations']};final max gradient:{fitreceipt['curve'][-1]['gradient_max']:.6g}. The complete optimization curve is retained in FIT.json.",'',
        '## Held-out results','',
        '| Candidate / continuation wording | Probe local correct /240 | BA | Macro F1 | Probe menu /120 | Probe paired /60 | UB31 menu /120 | UB31 paired /60 |',
        '|---|---:|---:|---:|---:|---:|---:|---:|']
    for v in VIEWS:
        r=m['views'][v]; l=r['probe_local']; p=r['probe_menu']; o=r['production_menu']
        lines.append(f"| {v.replace('__',' / ')} | {l['correct']} | {l['BA']:.3f} | {l['macro_F1']:.3f} | {p['correct']} | {p['both_correct_pairs']} | {o['correct']} | {o['both_correct_pairs']} |")
    lines+=['',
        'All nine distinct grammatical cells and mixed-menu score competition are shown separately. METRICS.json retains confusion matrices,recall/precision,score margins,same-candidate forward-minus-backward responses,both-wrong counts,any-choice switches and5000replicate family-bootstrap intervals. Any switch is not necessarily a correct switch. ERRORS.jsonl retains every probe local failure and both systems’ menu failures with visible input packets.','',
        'The goal-name rule ties on both packets and achieves60/120world choices and0/60both-correct pairs. A separate finite direction checker achieves120/120and60/60in every view. Its outputs validate labels but are not input features or fallback predictions.','',
        '## Interpretation and limits','',
        'A successful probe establishes bounded linear decodability from the same standardized joint feature surface where the frozen production scorer fails. It does not identify the production head’s mechanism,prove that it internally reverses grammar,or repair its choices. The probe is explicitly taught all tested grammatical combinations;this is not unseen-grammar transfer.','',
        'The initial candidate is always a valid outward edge,and structural retrieval has already joined it to an incident continuation. Consequently,the FORWARD/BACKWARD label is also recoverable by decoding continuation direction relative to the goal. This population does not isolate general two-edge composition from that simpler conditional-direction operation. No learned transitivity,search,planning or unrestricted English claim follows. A failed probe would likewise not establish absence of information.','',
        '## Costs and integrity','',
        f"Feature catalog:{ext['cache_hits']}exact sealed UB31 cache hits,{ext['newly_encoded']}new encodings;extraction/cache time:{ext['seconds']:.3f}s. Probe fit:{fitreceipt['seconds']:.3f}s. Unique-row scoring:probe CPU{cost['probe_CPU_seconds']:.6f}s,production GPU{cost['frozen_production_GPU_seconds']:.6f}s. These include the fixed batch dispatch/copy costs and are not an end-to-end service benchmark.",'',
        f"New-encoding peak allocated CUDA bytes:{ext.get('new_extraction',{}).get('peak_cuda_allocated_bytes','cache only')}. Raw feature array:{(OUT/'FEATURES.npy').stat().st_size}bytes. The only newly trained parameters are1537;production98433and backbone151032576remain frozen.",'',
        f"Fresh-process replay regenerates360graphs,revalidates every target/retrieval/split/paired invariant,re-encodes32feature rows(max absolute difference{rep['feature_max_abs_difference']:.6g}),refits the probe with the identical TRAIN curve,and reproduces every prediction,metric,error and bootstrap. Independent transitive closure and separate menu/switch arithmetic pass. REPLAY.json records exact differences. All ancestor manifests/model bytes are verified before and after;protected evaluation remains unopened.",'',
        f'Frozen UB31 manifest:`{UB31_MANIFEST}`. Frozen incident ABI parent:`{UB32_MANIFEST}`. Model revision:`{REVISION}`. RUN-MANIFEST.json and RELEASE-IDENTITY.json bind this package.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,probe_only=True,production_repaired=False,
        scope='Taught nine-form incident two-edge packets with structural join supplied',protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-33',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=dict(UB31=UB31_MANIFEST,UB32=UB32_MANIFEST),
        files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        newly_trained_parameters=1537,production_training_updates=0,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-33-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
