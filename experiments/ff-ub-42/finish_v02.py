"""Independent public graph/certificate replay and immutable release seal."""
import time
import numpy as np
from common import *

def check_certificate(row,p):
    if not p['valid']: return p['label']==3
    current=row['start']; seen={current}; supporting=[]; n=len(row['facts'])
    for step in p['steps']:
        assert step['current']==current and step['accepted']; choice=step['choice']
        if choice==n:
            assert not any(f['child']==current for f in row['facts']) and current!=row['goal']
            assert p['label']==(1 if row['complete'][current] else 2) and p['supporting']==supporting
            return True
        f=row['facts'][choice]; assert f['child']==current and f['parent'] not in seen
        current=f['parent']; seen.add(current); supporting.append(choice)
    assert current==row['goal'] and p['label']==0 and p['supporting']==supporting
    return True

def replay():
    from data import generate,catalogs,audit,closure
    from extract import encode
    from predict import compute
    from score import calculate,committed
    check_freeze(); verify_parent(); committed()
    public,truth,families=generate(); texts,ids=catalogs(public)
    assert families==list(rows(OUT/'FAMILIES.jsonl'))
    for n in COUNTS:
        assert public[n]==list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl')))
        assert truth[n]==list(rows(OUT/('EVAL-ORACLE-'+str(n)+'.jsonl')))
        assert np.array_equal(ids[n],np.load(OUT/('N'+str(n)+'-STATE-IDS.npy')))
    assert audit(public,truth,families,texts,ids)==read(OUT/'INPUT-AUDIT.json')
    for source,target in (('TEACHING-head.pt','UB40-head.pt'),('SELECTOR-SCALER.npz','SELECTOR-SCALER.npz')):
        assert sha(UB40/source)==sha(OUT/target)
    feature_deltas={}
    for a in FORMS:
        assert texts[a]==list(rows(OUT/(a+'-TEXTS.jsonl')))
        raw=np.load(OUT/(a+'-FEATURES.npy'),mmap_mode='r'); prior=np.load(UB41/(a+'-FEATURES.npy'),mmap_mode='r')
        assert np.array_equal(raw[:len(prior)],prior)
        sample=list(range(len(prior),len(raw)))+sorted(range(len(prior)),key=lambda i:stable(['UB42-replay',a,i]))[:24]
        value,_=encode(a,sample)
        delta=max(float(np.abs(value[i]-raw[i]).max()) for i in sample); assert delta<=1e-4
        feature_deltas[a]=dict(samples=len(sample),new_contexts=len(raw)-len(prior),max_abs=delta)
    p,z,s,cost=compute(); assert np.array_equal(s,np.load(OUT/'CATALOG-SCORES.npy')); differences={}; checked=0
    for name,pr in p.items():
        file=name.replace('|','-'); assert pr==list(rows(OUT/(file+'-PREDICTIONS.jsonl')))
        delta=float(np.abs(z[name]-np.load(OUT/(file+'-LOGITS.npy'))).max()); assert delta<=1e-6; differences[name]=delta
        n=int(name.split('|')[0][1:])
        for row,t,proof in zip(public[n],truth[n],pr):
            reach=closure(row); assert not reach[row['start'],row['goal']]
            outgoing=[f['premise_id'] for f in row['facts'] if f['child']==row['start']]
            assert (outgoing[0] if outgoing else n)==t['local_target']
            assert check_certificate(row,proof); checked+=int(proof['valid'])
    m,r,e,f=calculate(p,z)
    assert m==read(OUT/'METRICS.json') and r==list(rows(OUT/'INDIVIDUAL-SCORES.jsonl'))
    assert e==list(rows(OUT/'ERRORS.jsonl')) and f==list(rows(OUT/'FIRST-FALSE-POSITIVES.jsonl'))
    bench=read(OUT/'ONLINE-BENCHMARK.json'); br=list(rows(OUT/'ONLINE-BENCHMARK-ROWS.jsonl'))
    assert len(br)==108 and bench['exact_choice_agreement_with_committed_cache']
    for n in COUNTS:
        measured=[r['milliseconds'] for r in br if r['menu_size']==n]; b=bench['summary'][str(n)]
        assert len(measured)==b['measured_menus']==36
        assert float(np.median(measured))==b['median_ms'] and float(np.quantile(measured,.95))==b['p95_ms']
    assert sha(HERE/'executor.py')==sha(UB25/'source/executor.py')
    return dict(status='PASS',fresh_process=True,all_populations_catalogs_audits_reproduced=True,
        all_parent_model_checkpoint_scaler_bytes_unchanged=True,feature_replay=feature_deltas,
        scalar_scores_exact=True,logit_max_abs_differences=differences,all_uncorrected_rollouts_exact=True,
        metrics_margins_first_errors_and_bootstraps_exact=True,accepted_certificates_checked=checked,
        online_cost_aggregation_reproduced=True,online_timing_rerun=False,engineering_cost_version='v02-canonical-source-batch-arithmetic',
        no_training=True,no_fallback=True,protected_evaluation_opened=False)

def report():
    m=read(OUT/'METRICS.json'); a=read(OUT/'INPUT-AUDIT.json'); b=read(OUT/'ONLINE-BENCHMARK.json'); ex=read(OUT/'EXTRACTION.json')
    perfect=m['all_sizes_all_views_correct_families']==60
    status='BOUNDED_MENU_PRESSURE_PASSED' if perfect else 'MENU_PRESSURE_EXPOSED_SELECTION_BOUNDARY'
    lines=['# FF-UB-42: the menu pressure test','',f'**{status}**','',
        'One frozen UB40 teaching selector competes against increasingly crowded nested menus. No training, new parameter, scaler refit, threshold change or checkpoint selection.','',
        '## Primary paired decisions','',
        '| Premises | Original pairs /60 | Reversed-active pairs /60 | Passive pairs /60 | Mixed pairs /60 |',
        '|---:|---:|---:|---:|---:|']
    for n in COUNTS:
        counts=[m['results'][str(n)][c]['both_siblings_correct'] for c in CONDITIONS]
        lines.append('| '+str(n)+' | '+' | '.join(map(str,counts))+' |')
    lines+=['',f"All sizes and all four views jointly correct: {m['all_sizes_all_views_correct_families']}/60 independent families. The same families supply every sibling, menu size and grammar view;these are not independent replications.",'',
        '## Construction and exact controls','',
        'Each of60 fresh families has one STOP sibling (Goal->Current and Other->Current) and one CONTINUE sibling (Goal->Current unchanged,only Other->Current reversed). The first12 premises are fixed. Two blocks of12 public distractors are appended for24 and36. Each block has eight incomingCurrent edges,two incomingGoal edges and two incomingOther edges. All added sources are distinct and differ from Current,Goal and Other. Candidate IDs,existing syntax,question,coordinates and40-entity inventory remain fixed. Mixed blocks each contain four statements per taught grammar. Slot and grammar assignments are input-only.','',
        'All360 public states are strictly functional acyclic graphs;36 edges are near the39-edge limit for this40-node contract. No additional outgoing edge fromCurrent orOther is introduced. Both siblings remain unable to reachGoal. This is local applicability under curated menu pressure,not global reachability or arbitrary graph-size generalization. The continuation makes one valid move then stops;those uncorrected rollouts are secondary. The finite graph/parser rule is an exact ceiling.','',
        f"There are no matching prior family seeds or complete functional graph keys among {a['prior_functional_graph_keys_checked']} checked ancestor keys. Many exact canonical pointwise inputs are reused. New whole menus are distinct from new local feature packets. The UB41 raw-feature catalog remains an exact prefix;{a['pointwise_contexts']-a['old_prefix']} contexts are appended. Feature preparation took{ex['total_seconds']:.3f}s including any load time.",'',
        'The original1536D input,98,434-parameter UB40 head and original TRAIN scaler are unchanged. Every premise is encoded independently with the fixed canonical question;all scores compete against the learned STOP scalar. STOP retains its value but moves to index len(facts),using the old executor\'s existing dynamic STOP convention. No applicability mask or truth is supplied to the head. The executor rejects invalid choices without correction or fallback.','',
        f"Exact retained-score checks: {m['exact_nested_retained_score_checks']};all pass with zero difference. Unchanged sibling scores andSTOP also match exactly. Monotonicity checks for winning margins and strongest incorrect scores: {m['monotone_margin_and_invalid_max_checks']};all pass. These identities are engineered by pointwise input preservation and shared score lookup. Whether an added invalid score defeatsSTOP or the valid edge is the empirical result.",'',
        '## Margins and first false positives','',
        '| Premises / mixed | STOP correct /60 | CONTINUE correct /60 | Minimum STOP margin | Minimum CONTINUE margin | Maximum incorrect score | False-positive selections /120 |',
        '|---|---:|---:|---:|---:|---:|---:|']
    for n in COUNTS:
        r=m['results'][str(n)]['mixed']
        lines.append(f"| {n} | {r['STOP_correct']} | {r['CONTINUE_correct']} | {r['terminal_STOP_margin']['min']:.6f} | {r['CONTINUE_winning_margin']['min']:.6f} | {r['strongest_incorrect_score']['max']:.6f} | {r['false_positive_local_selections']} |")
    p=m['pressure']['mixed']['pair_rate_change_36_minus_12']
    lines+=['',f"Mixed paired-rate change36 minus12: {100*p['estimate']:+.2f}pp;95% whole-family bootstrap [{100*p['lo95']:+.2f},{100*p['hi95']:+.2f}],5,000 resamples. Degenerate all-success intervals do not establish perfect population accuracy.",'',
        f"First false-positive selection events across nested sizes: {m['first_false_positive_selection_events']}. INDIVIDUAL-SCORES.jsonl stores every score,the strongest incorrect fact/ID/grammar,first added score at or aboveSTOP,both margins and rollout outcome. FIRST-FALSE-POSITIVES.jsonl stores the first observed selected wrong premise per family/state/view. ERRORS.jsonl preserves local or downstream failures. Empty event/error files mean no observed event,not a guarantee for untested distractors.",'',
        '## Secondary uncorrected execution','',
        '| Premises | Mixed full sibling rollouts /60 | Mixed later STOP /60 |',
        '|---:|---:|---:|']
    for n in COUNTS:
        r=m['results'][str(n)]['mixed']['secondary']
        lines.append(f"| {n} | {r['full_sibling_rollouts_correct']} | {r['later_STOP_correct']} |")
    lines+=['','## Resident-model inference cost','',
        'Six families are selected by input-only hash before inference. Both sibling menus are encoded afresh under mixed grammar,three repeats per size,one warmup excluded. No feature cache is used. Versioned benchmark_v02.py replays each requested packet in its original sealed encoder batch,including public companion packets,and uses the original64-row head shape. Timings include rendering,source-batch lookup,tokenization,all companion encoding,pooling,unchanged scaling,head andSTOP arbitration,with CUDA synchronization. Model load is excluded. This is arithmetic-matched reference execution,not an optimized minimum-cost packing. Every timed action matches the committed cache result;score drift stays within the unchanged predeclared1e-4 bound.','',
        '| Premises | Mean source-batch passes /menu | Timed menus | Median ms | P95 ms |',
        '|---:|---:|---:|---:|---:|']
    for n in COUNTS:
        r=b['summary'][str(n)]
        lines.append(f"| {n} | {r['encoder_batch_passes_per_menu']} | {r['measured_menus']} | {r['median_ms']:.3f} | {r['p95_ms']:.3f} |")
    lines+=['',f"GPU:{b['GPU']};peak process CUDA allocation:{b['peak_cuda_allocated_bytes']}bytes. These are small resident-model measurements on a shared workstation,not service throughput or cold-start claims. ONLINE-BENCHMARK-ROWS.jsonl retains all108 timings and pass counts. Cached feature preparation/head timings are reported separately.",'',
        '## Freeze, replay and bounded conclusion','',
        'The original uncached timing attempt exceeded the declared score-parity tolerance because variable menu padding and head batch shapes changed FP32 arithmetic. engineering/BENCHMARK-FAILURE-v01.json and ARITHMETIC-DIAGNOSTIC-v02.json preserve it. The versioned cost wrapper restores original encoder source batches and64-row head shape,keeping all inputs,scientific predictions,metrics and tolerances unchanged. Extra companion computation is included in reported costs;no latency claim is made for the failed compact-packing attempt.','',
        'The full source,public menus,preparation-only graph oracles,model identities and plan are frozen before model contact. The inference worker reads no generator or EVAL oracle and commits all counts/views before metric scoring. Protected evaluation remains closed. There is no post-result repair or additional training.','',
        'Fresh-process replay regenerates all public graphs,catalogs,groupings and model-free audits;checks original model/head/scaler bytes;re-encodes every appended context plus24 old contexts per grammar;reproduces scalar scores,all-state logits,rollouts,raw margins,errors,first-failure identities and family bootstraps;independently checks graph labels and accepted certificates. Timing aggregation is replayed from raw measurements rather than pretending wall-clock durations are deterministic.','',
        'A pass supports bounded competition robustness through36 candidates for this frozen pointwise local operation and curated finite grammar. It does not establish an arbitrary menu-size guarantee,independent distractor-tail probabilities,document-context robustness,unseen grammar,learned search or neural necessity. Family diversity does not make repeated canonical score packets independent.','',
        f'Model revision `{REVISION}`. UB40 manifest `{UB40_MANIFEST}`. UB41 manifest `{UB41_MANIFEST}`. MODEL-FREEZE.json,RUN-MANIFEST.json andRELEASE-IDENTITY.json bind the receipts.','']
    with (OUT/'REPORT.md').open('x',encoding='utf-8') as f: f.write('\n'.join(lines))
    write(OUT/'DISPOSITION.json',dict(status=status,all_sizes_views_family_success=m['all_sizes_all_views_correct_families'],
        scope='Controlled40entity12/24/36candidate menus',training_updates=0,protected_evaluation_opened=False))

def main():
    started=time.perf_counter(); r=replay(); r['seconds']=time.perf_counter()-started; write(OUT/'REPLAY.json',r)
    report(); check_freeze(); verify_parent()
    files={str(p.relative_to(OUT)).replace('\\','/'):sha(p) for p in sorted(OUT.rglob('*')) if p.is_file()}
    write(OUT/'RUN-MANIFEST.json',dict(identity='FF-UB-42',status='COMPLETE_AND_REPLAYED',parents=dict(UB40=UB40_MANIFEST,UB41=UB41_MANIFEST),
        model_revision=REVISION,head_parameters=98434,training_updates=0,files=files,protected_evaluation_opened=False))
    write(OUT/'RELEASE-IDENTITY.json',dict(identity='FF-UB-42-20261017-v01',sealed_path=str(OUT),run_manifest_sha256=sha(OUT/'RUN-MANIFEST.json')))
    print('SEALED',sha(OUT/'RUN-MANIFEST.json'),flush=True)

if __name__=='__main__': main()
