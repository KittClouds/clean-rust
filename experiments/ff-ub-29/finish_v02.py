"""Version02: match scorer FP32 margin arithmetic; preserve the original verifier."""
import time
from collections import defaultdict
import numpy as np
from common import *

def replay():
    from prepare import population,catalog,assignments,audit
    from extract import encode
    from predict import compute
    from score import committed,calculate
    check_freeze(); verify_parent(); committed()
    correction=read(OUT/'ENGINEERING-CORRECTION-v02.json')
    for name,h in correction['source_sha256'].items():
        assert sha(HERE/name)==sha(OUT/'source'/name)==h
    public,truth,families=population(); texts,ids=catalog(public); syntax=assignments(public)
    assert public==list(rows(OUT/'PUBLIC.jsonl')) and truth==list(rows(OUT/'EVAL-ORACLE.jsonl'))
    assert families==list(rows(OUT/'FAMILIES.jsonl'))
    assert np.array_equal(ids,np.load(OUT/'STATE-FEATURE-IDS.npy'))
    assert np.array_equal(syntax,np.load(OUT/'SYNTAX-ASSIGNMENTS.npy'))
    assert np.array_equal(assignments(list(rows(OUT/'PUBLIC.jsonl'))),syntax)
    assert audit(public,truth,families,texts,ids,syntax)==read(OUT/'INPUT-AUDIT.json')
    assert sha(OUT/'SELECTOR-head.pt')==sha(UB28/'TEACHING-head.pt')
    assert sha(OUT/'SELECTOR-SCALER.npz')==sha(UB28/'SELECTOR-SCALER.npz')
    assert sha(HERE/'executor.py')==sha(UB25/'source'/'executor.py')
    feature_deltas={}
    for a in ARMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r')
        sample=sorted(range(len(raw)),key=lambda i:stable(['UB29-replay',a,i]))[:24]
        fresh,_=encode(a,sample); delta=max(float(np.max(np.abs(fresh[i]-raw[i]))) for i in sample)
        assert delta<=1e-4,delta; feature_deltas[a]=delta
    preds,logits,catalog_scores,_=compute(); differences={}
    assert np.max(np.abs(catalog_scores-np.load(OUT/'CATALOG-SCORES.npy')))<=1e-6
    for a in CONDITIONS:
        assert preds[a]==list(rows(OUT/(a+'-PREDICTIONS.jsonl')))
        delta=float(np.max(np.abs(logits[a]-np.load(OUT/(a+'-LOGITS.npy')))))
        assert delta<=1e-6; differences[a]=delta
    # Independently assemble each mixed candidate from its chosen uniform form.
    for wi in range(len(public)):
        for j,form in enumerate(syntax[wi]):
            assert np.array_equal(logits['mixed'][wi,:,j],logits[ARMS[int(form)]][wi,:,j])
        assert np.array_equal(logits['mixed'][wi,:,12],logits['original'][wi,:,12])
    m,e,de=calculate(public,truth,preds,logits,syntax)
    assert m==read(OUT/'METRICS.json') and e==list(rows(OUT/'ERRORS.jsonl')) and de==list(rows(OUT/'DECISION-ERRORS.jsonl'))
    # Independent depth confusion, teacher-choice and complete/partial family arithmetic.
    for a in CONDITIONS:
        for d in (3,4,5):
            cm=np.zeros((3,4),int); steps=defaultdict(int); families=defaultdict(dict)
            for t in truth:
                if t['depth']!=d: continue
                i=t['world_index']; p=preds[a][i]; ok=t['label']==p['label']
                cm[t['label'],p['label']]+=1; families[t['family_id']][t['kind'],t['contract']]=ok
                for s in t['oracle_trace']:
                    k='STOP' if s['stop'] else 'edge'; steps[k+'_support']+=1
                    steps[k+'_correct']+=int(logits[a][i,s['current']].argmax()==s['target'])
            target=m['arms'][a][str(d)]
            assert cm.tolist()==target['confusion_TFU_by_TFU_INVALID'] and dict(steps)==target['teacher_forced_nextsteps']
            assert sum(v['unreachable_goal','complete'] and v['unreachable_goal','partial'] for v in families.values())==target['completeness_pairs_both_correct']
    # Independent minimum and sign of mixed correct-versus-competitor margins by form.
    margin=defaultdict(list)
    for t in truth:
        i=t['world_index']
        for s in t['oracle_trace']:
            y=s['target']; z=logits['mixed'][i,s['current']]
            name='STOP' if y==12 else ARMS[int(syntax[i,y])]
            competitor=max(float(v) for j,v in enumerate(z) if j!=y)
            margin[name].append(float(z[y]-np.float32(competitor)))
    for name,values in margin.items():
        r=m['ranking']['by_gold_form'][name]['gold_minus_best_competitor']
        assert min(values)==r['minimum'] and len(values)==r['support']
        assert sum(v>0 for v in values)/len(values)==r['strictly_positive_fraction']
    return dict(status='PASS',fresh_process=True,verifier_version='v02',original_verifier_failure_preserved=True,
        margin_arithmetic='FP32 subtraction followed by Python float conversion,matching scorer;no tolerance change',public_roots_regenerated=720,
        assignments_replayed_from_original_and_serialized_inputs=True,assignment_query_contract_independence=True,
        sampled_features_per_form=24,feature_max_abs_differences=feature_deltas,
        logit_max_abs_differences=differences,all_rollout_traces_exact=True,mixed_logit_routing_exact=True,
        all_metrics_errors_margins_and_bootstraps_exact=True,independent_depth_confusion_step_pair_checks=12,
        independent_margin_groups=len(margin),parent_head_scaler_executor_bytes_unchanged=True,
        training_updates=0,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); audit=read(OUT/'INPUT-AUDIT.json'); extraction=read(OUT/'EXTRACTION.json')
    lines=['# FF-UB-29: mixed-syntax premise competition','',
        'The sealed FF-UB-28 teaching selector, original TRAIN scaler, learned STOP bias, frozen UltraBERT backbone and exact UB-25 executor are unchanged. This experiment adds no training, head, grammar, applicability mask, role probe, score normalization, oracle fallback or symbolic selection aid.','',
        '## Prospective population and intervention','',
        'There are720 fresh public synthetic roots from180 independent seed families,60 families at each supported query depth3,4,5. Each family supplies positive TRUE controls under complete/partial contracts and an unreachable FALSE/UNKNOWN pair. The canonical candidates, IDs, ordering and worlds are shared across three uniform conditions and one mixed condition. All12 premises and all40 entities remain available. No global task or containment semantic change is introduced.','',
        'The mixed condition assigns exactly four candidates to each previously taught form: original inside, reversed-active contains, and passive contained-by. A single fixed permutation is seeded by a canonical hash of public entity names and observed fact records. It never consumes question/current/goal, completeness, depth, labels, path or role. The assignment persists for each premise across all loop states and all four siblings. Changing the question or closure flags leaves the assignment identical. Correct-premise syntax is not balanced after seeing labels.','',
        f"The panel has {audit['unique_mixed_assignments']} distinct mixed permutations across180 families. All candidate syntax counts are4/4/4. Seeds and full ordinal-world records are disjoint from previous panels. Semantic roundtrip, oracle/proof replay and query/closure-independent assignment checks passed before inference.",'',
        'The frozen interface encodes each premise jointly with the fixed current/goal question and pools final query768D+premise768D. It does not jointly encode a whole candidate menu. Mixed competition therefore routes each candidate to the score of its assigned English form and compares all12 scalars with the same learned STOP scalar. It tests cross-form score competition rather than contextual interaction among simultaneously encoded sentences. Exact raw feature caches are reused by text hash from sealed UB-28. All39 public non-goal states are enumerated without a gold path.','',
        'All four conditions’ logits and complete rollout traces were committed before scoring the new public oracle. The rejecting executor never corrects a bad choice. Transitivity, working memory, proof validation and closure-based FALSE/UNKNOWN remain programmed. Protected evaluation stays unopened.','',
        '## Full valid-chain success','',
        '| Menu condition | Depth3 /240 | Depth4 /240 | Depth5 /240 | All /720 |',
        '|---|---:|---:|---:|---:|']
    for a in CONDITIONS:
        r=m['arms'][a]; lines.append(f"| {a} | {r['3']['correct']} | {r['4']['correct']} | {r['5']['correct']} | {r['ALL']['correct']} |")
    lines+=['','| Menu condition | Edge choices /2880 | STOP /360 | FALSE/UNKNOWN pairs /180 | TRUE-control pairs /180 | Valid proof coverage /720 |',
        '|---|---:|---:|---:|---:|---:|']
    for a in CONDITIONS:
        r=m['arms'][a]['ALL']; s=r['teacher_forced_nextsteps']
        lines.append(f"| {a} | {s['edge_correct']} | {s['STOP_correct']} | {r['completeness_pairs_both_correct']} | {r['positive_controls_both_correct']} | {r['valid_proof_coverage']['valid']} |")
    lines+=['','Teacher-forced choices include every gold decision state even if an autonomous rollout fails earlier. Full-chain accuracy and proof coverage use actual uncorrected execution. INVALID is an error rather than an invented epistemic answer. Conditional proof validity is an executor guarantee; coverage is measured. Full depth confusions, first-failure positions/directions, family accuracies and denominator receipts are in METRICS.json.','',
        '## Mixed competition margins','',
        '| Correct decision form | Decisions | Correct | Minimum gold-minus-best margin | Mean margin |',
        '|---|---:|---:|---:|---:|']
    for name in list(ARMS)+['STOP']:
        r=m['ranking']['by_gold_form'][name]; margin=r['gold_minus_best_competitor']
        correct=round(r['correct']['mean']*r['correct']['support'])
        lines.append(f"| {name} | {margin['support']} | {correct} | {margin['minimum']:.6f} | {margin['mean']:.6f} |")
    lines+=['','The margin includes all competing candidates and STOP. The recorder also provides margins against each competitor syntax, gold-versus-chosen syntax confusion, candidate-score distributions stratified by actual semantic role, and matched-candidate score shifts across forms. These descriptive distributions use repeated states/candidates and dependent goal/closure siblings; they are not independent sample confidence intervals. Grammatical score offsets alone are not a failure when every needed ranking and STOP margin remains positive.','',
        '## Paired family comparisons','']
    for a in ARMS:
        e=m['paired_mixed_minus_uniform'][a]['ALL']
        lines.append(f"- Mixed minus {a}: {100*e['estimate']:+.2f}pp, paired family-bootstrap95% interval [{100*e['lo95']:+.2f},{100*e['hi95']:+.2f}],180 family units/5000replicates.")
    perfect=all(m['arms'][a]['ALL']['correct']==720 for a in CONDITIONS)
    disposition='MIXED_SYNTAX_COMPETITION_SURVIVES' if perfect else 'MIXED_SYNTAX_COMPETITION_BOUNDARY'
    lines+=['','## Disposition','',f'**{disposition}**','']
    if perfect:
        lines.append('The frozen direction-taught selector compares the three supported constructions within one candidate set without losing any tested edge, STOP or full-chain decision. This establishes an additional bounded form of composition: mixed taught-syntax competition in the same learned operation on fresh longer worlds. It does not establish unseen grammar, branching search, learned transitivity, or general robustness to arbitrary score shifts.')
    else:
        lines.append('Mixed-menu performance exposes a boundary of the frozen score competition. Failure records and syntax-stratified margins localize whether the error is premise choice, STOP or repeated-step accumulation. No calibration repair, new training or assignment search is performed after these results.')
    lines+=['','The local coordinate vocabulary and many exact local contexts remain familiar. New family seeds/full worlds and mixed score combinations are the intervention, not new relationship semantics. One predeclared permutation per family is tested; no robustness claim over all possible permutations is made. Repeated renderings and siblings are not additional independent families.','',
        '## Cost, artifacts and replay','',
        f"Feature-cache mapping/optional extraction took {extraction['seconds']:.3f}s. The encoder has151032576 frozen parameters; the selector98434. EXTRACTION.json records cache rows and any new encoding. INFERENCE-COST.json reports per-form scalar scoring and per-condition assembly/rollout times. No optimizer is instantiated.",'',
        'Raw features, exact texts, canonical score tables, public-state logits, syntax assignments, predictions and full proof records are retained. ERRORS.jsonl and DECISION-ERRORS.jsonl contain actual rollout and teacher-decision failures, respectively; empty files mean no failures. Fresh-process replay regenerates data/assignments and checks serialized-input invariance, re-encodes24 feature rows per form, reproduces all scores and traces, independently checks mixed routing, recomputes metrics/bootstraps and12 depth confusion/step/pair groups, and checks each correct-form margin minimum/sign. REPLAY.json records differences and timings.','',
        'The original verifier failed its exact margin-minimum assertion because it subtracted Python FP64 values while the scorer used FP32. REPLAY-FAILURE-v01.json preserves the discrepancy. Version02 performs the identical recorded FP32 subtraction before conversion,retaining exact assertions and unchanged tolerances. ENGINEERING-CORRECTION-v02.json binds the corrected verifier;the original frozen source,all inputs,model weights,predictions and metrics remain unchanged.','',
        f'Frozen UB-28 manifest:`{UB28_MANIFEST}`. Model revision:`{REVISION}`. RUN-MANIFEST.json binds all release files; RELEASE-IDENTITY.json binds that manifest.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=disposition,scope='One frozen head,four menu conditions,one predetermined4/4/4syntax assignment per fresh family',
        training_updates=0,executor_modified=False,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-29',status='COMPLETE_AND_REPLAYED',model_revision=REVISION,
        parent_manifest_sha256=UB28_MANIFEST,files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()},
        training_updates=0,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-29-20261016-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
